import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/services/luna_bridge.dart';
import 'package:luna/services/openai_agent.dart';

class _Screen extends LunaBridge {
  final taps = <int>[];
  final captures = <int>[];
  final launchPositions = <int?>[];
  String? launched;
  final resumes = <bool>[];
  var swipes = 0;
  bool scrolling = false;
  bool locked = false;
  int? requestedDpi;

  @override
  Future<Map> createVirtualDisplay({
    int width = 720,
    int height = 1280,
    int dpi = 320,
  }) async {
    expect([width, height], [720, 1280]);
    requestedDpi = dpi;
    return {'ok': true, 'displayId': 17, 'reused': launched != null};
  }

  @override
  Future<Map> swipe(
    int displayId,
    double x1,
    double y1,
    double x2,
    double y2, {
    int durationMs = 320,
  }) async {
    swipes++;
    return {'ok': true};
  }

  @override
  Future<Map> tap(int displayId, double x, double y) async {
    taps.add(displayId);
    return {'ok': true};
  }

  @override
  Future<Map> captureFrame(
    int displayId, {
    int quality = 70,
    int maxWidth = 720,
    bool grid = false,
  }) async {
    expect(launchPositions, isEmpty, reason: 'Captured during app launch');
    captures.add(displayId);
    if (locked && displayId == 0) return {'ok': false, 'locked': true};
    return {
      'ok': true,
      if (scrolling) 'jpegBase64': base64Encode([swipes]),
    };
  }

  @override
  Future<Map> dumpUi(int displayId) async {
    if (locked) expect(displayId, greaterThan(0));
    if (launched == null) return {};
    final top = launchPositions.isEmpty ? 405 : launchPositions.removeAt(0);
    return {
      'displayId': displayId,
      'nodes': [
        if (top != null)
          {
            'package': launched,
            'clickable': true,
            'text': 'Search',
            'cx': 286,
            'cy': top + 10,
            'top': top,
          },
      ],
    };
  }

  @override
  Future<Map> launchApp(
    String packageName,
    int displayId, {
    bool resume = false,
  }) async {
    expect(packageName, isNot('com.luna.luna'));
    resumes.add(resume);
    launched = packageName;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return {'ok': true};
  }
}

void main() {
  test(
    'locking pauses foreground input but allows a background launch and tap',
    () async {
      final screen = _Screen()..locked = true;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final agent = OpenAiAgent(screen);
      final paused = Completer<void>();
      final replies = [
        {'action': 'open_app', 'package': 'clock'},
        {'action': 'tap', 'x': 20, 'y': 30},
        {'action': 'done', 'result': 'Ready'},
      ];
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        if (replies.length == 3) expect(body, contains('Phone locked'));
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': jsonEncode(replies.removeAt(0))},
              },
            ],
          }),
        );
        await request.response.close();
      });
      Future<TaskRun> run(int display) => agent.runTask(
        initialRun: TaskRun(
          id: 'lock',
          goal: 'Open Clock',
          status: 'running',
          displayId: display,
          startedAt: DateTime.now(),
        ),
        config: ApiConfig(
          apiKey: 'fixture',
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
        ),
        useBackgroundDisplay: display != 0,
        backgroundDpi: 280,
        fastMode: true,
        allowAllApps: true,
        allowedApps: {},
        installedApps: [],
        memories: [],
        callbacks: AgentCallbacks(
          onUpdate: (run) {
            if (run.status == 'paused') paused.complete();
          },
          onMemoryNote: (_) {},
        ),
      );
      final foreground = run(0);
      await paused.future;
      agent.stop();
      expect((await foreground).status, 'stopped');
      expect(replies, hasLength(3));
      expect((await run(-1)).result, 'Ready');
      expect(screen.requestedDpi, 280);
      expect(screen.taps, [17]);
      expect(screen.captures, [0, 0, 17, 17]);
    },
    timeout: const Timeout(Duration(seconds: 6)),
  );

  test('scheduled runs never use the foreground or manual chat', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final screen = _Screen()..launchPositions.addAll([null, 458, 405, 405]);
    final prompts = <String>[];
    const replies = [
      '{"action":"tap","x":2,"y":3}',
      '{"action":"open_app","package":"com.luna.luna"}',
      '{"action":"open_app","package":"clock"}',
      '{"action":"tap","x":10,"y":20}',
      '{"action":"done","result":"Checked"}',
      '{"action":"confirm","prompt":"Proceed with this change?"}',
    ];
    server.listen((request) async {
      prompts.add(await utf8.decoder.bind(request).join());
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {'content': replies[prompts.length - 1]},
            },
          ],
        }),
      );
      await request.response.close();
    });
    final initial = TaskRun(
      id: 'scheduled',
      goal: 'Check Clock',
      status: 'running',
      displayId: 17,
      startedAt: DateTime.now(),
    );
    final agent = OpenAiAgent(screen)
      ..remember(initial.copyWith(result: 'private chat'));
    Future<TaskRun> run(bool background) => agent.runTask(
      initialRun: initial,
      scheduled: true,
      config: ApiConfig(
        apiKey: 'fixture',
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
      ),
      useBackgroundDisplay: background,
      fastMode: true,
      allowAllApps: true,
      allowedApps: {},
      installedApps: [],
      memories: [],
      callbacks: AgentCallbacks(onUpdate: (_) {}, onMemoryNote: (_) {}),
    );
    expect((await run(false)).status, 'error');
    expect(prompts, isEmpty);
    expect((await run(true)).result, 'Checked');
    expect(prompts.join(), isNot(contains('private chat')));
    expect(prompts.join(), contains('BLOCKED: com.luna.luna is not allowed'));
    expect(screen.captures, [17, 17]);
    expect(screen.taps, [17]);
    final pending = await run(true);
    expect(pending.status, 'report');
    expect(pending.result, contains('Proceed with this change?'));
  }, timeout: const Timeout(Duration(seconds: 6)));

  test(
    'a follow-up continues in the app left open in the background',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final screen = _Screen();
      final prompts = <String>[];
      const replies = [
        '{"action":"open_app","package":"clock"}',
        '{"action":"done","result":"Opened"}',
        '{"action":"tap","x":10,"y":20}',
        '{"action":"open_app","package":"clock"}',
        '{"action":"done","result":"Set"}',
        '{"action":"done","result":"Fresh"}',
      ];
      server.listen((request) async {
        prompts.add(await utf8.decoder.bind(request).join());
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': replies[prompts.length - 1]},
              },
            ],
          }),
        );
        await request.response.close();
      });
      Future<TaskRun> run(OpenAiAgent agent, String goal) => agent.runTask(
        initialRun: TaskRun(
          id: goal,
          goal: goal,
          status: 'running',
          displayId: -1,
          startedAt: DateTime.now(),
        ),
        config: ApiConfig(
          apiKey: 'fixture',
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
        ),
        useBackgroundDisplay: true,
        fastMode: true,
        allowAllApps: true,
        allowedApps: {},
        installedApps: [],
        memories: [],
        callbacks: AgentCallbacks(onUpdate: (_) {}, onMemoryNote: (_) {}),
      );
      final agent = OpenAiAgent(screen);
      expect((await run(agent, 'Open Clock')).result, 'Opened');
      screen.captures.clear();
      final next = await run(agent, 'Set an alarm');
      expect(next.result, 'Set');
      expect(next.currentApp, 'clock');
      expect(screen.captures, everyElement(17));
      expect(screen.taps, [17]);
      expect(prompts[2], contains('clock is still open'));
      expect(screen.resumes, [false, true]);
      // New Chat replaces the agent and starts from the visible screen.
      screen.captures.clear();
      await run(OpenAiAgent(screen), 'Something else');
      expect(screen.captures.first, 0);
      expect(prompts.last, isNot(contains('still open')));
    },
    timeout: const Timeout(Duration(seconds: 8)),
  );

  for (final moving in [true, false]) {
    test(
      moving
          ? 'progress continues past 32 turns'
          : 'unchanged frames do not stop repeated actions',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final screen = _Screen()..scrolling = moving;
        var summaries = 0;
        var sawSummary = false;
        server.listen((request) async {
          final payload = jsonDecode(await utf8.decoder.bind(request).join());
          final messages = payload['messages'] as List;
          if (payload['tools'] == null) {
            summaries++;
            expect(messages.first['content'], contains('Summarize'));
            expect(messages.last['content'], contains('swipe'));
          } else if (messages.last.toString().contains('Page ten reached')) {
            sawSummary = true;
          }
          final content = payload['tools'] == null
              ? 'Page ten reached.'
              : screen.swipes == (moving ? 35 : 5)
              ? '{"action":"done","result":"Found it."}'
              : '{"action":"swipe","x1":300,"y1":900,"x2":300,"y2":200}';
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': content},
                },
              ],
            }),
          );
          await request.response.close();
        });
        final run = await OpenAiAgent(screen).runTask(
          initialRun: TaskRun(
            id: 'test',
            goal: 'Scroll to item',
            status: 'running',
            displayId: 0,
            startedAt: DateTime.now(),
          ),
          config: ApiConfig(
            apiKey: 'fixture',
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
          ),
          useBackgroundDisplay: false,
          fastMode: true,
          allowAllApps: true,
          allowedApps: {},
          installedApps: [],
          memories: [],
          callbacks: AgentCallbacks(onUpdate: (_) {}, onMemoryNote: (_) {}),
        );
        expect(screen.swipes, moving ? 35 : 5);
        expect(summaries, moving ? 2 : 0);
        expect(sawSummary, moving);
        expect(run.status, 'done');
        expect(run.result, 'Found it.');
      },
    );
  }

  test(
    'input follows the observed display and handoff requires a fresh turn',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final screen = _Screen();
      final agent = OpenAiAgent(screen);
      final prompts = <String>[];
      final click = {'action': 'click', 'x': 150, 'y': 125};
      final replies = [
        {
          'actions': [
            click,
            click,
            {'action': 'done', 'result': 'Stale'},
          ],
        },
        {'action': 'open_app', 'package': 'test.clock'},
        {'action': 'request_takeover', 'prompt': 'Select a time'},
        click,
        {'action': 'done', 'result': 'Verified'},
      ];
      server.listen((request) async {
        final payload = jsonDecode(await utf8.decoder.bind(request).join());
        prompts.add(
          payload['messages'].last['content'].first['text'] as String,
        );
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': jsonEncode(replies[prompts.length - 1])},
              },
            ],
          }),
        );
        await request.response.close();
      });
      final run = await agent
          .runTask(
            initialRun: TaskRun(
              id: 'test',
              goal: 'Clock',
              status: 'running',
              displayId: 8,
              startedAt: DateTime.now(),
            ),
            config: ApiConfig(
              apiKey: 'fixture',
              baseUrl: 'http://127.0.0.1:${server.port}/v1',
            ),
            useBackgroundDisplay: true,
            fastMode: true,
            allowAllApps: true,
            allowedApps: {},
            installedApps: [],
            memories: [],
            callbacks: AgentCallbacks(
              onUpdate: (run) {
                if (run.status == 'takeover') agent.resolveConfirm(true);
              },
              onMemoryNote: (_) {},
            ),
          )
          .timeout(const Duration(seconds: 6));
      expect(screen.captures, [0, 0, 8, 8, 8]);
      expect(screen.taps, [0, 8]);
      expect(prompts[3], contains('User returned control'));
      expect(prompts[3], isNot(contains('USER_CONFIRMED')));
      expect(run.result, 'Verified');
    },
  );

  test('Stop interrupts a repeating plan without a forced report', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final agent = OpenAiAgent(_Screen());
    var calls = 0;
    server.listen((request) async {
      final payload = jsonDecode(await utf8.decoder.bind(request).join());
      calls++;
      if (calls == 5) {
        agent.stop();
        return;
      }
      final content = payload['tools'] == null
          ? 'The app did not open.'
          : '{"action":"update_todo","items":["Try again"]}';
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {'content': content},
            },
          ],
        }),
      );
      await request.response.close();
    });
    final run = await agent
        .runTask(
          initialRun: TaskRun(
            id: 'test',
            goal: 'Open clock',
            status: 'running',
            displayId: 0,
            startedAt: DateTime.now(),
          ),
          config: ApiConfig(
            apiKey: 'fixture',
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
          ),
          useBackgroundDisplay: false,
          fastMode: true,
          allowAllApps: true,
          allowedApps: {},
          installedApps: [],
          memories: [],
          callbacks: AgentCallbacks(onUpdate: (_) {}, onMemoryNote: (_) {}),
        )
        .timeout(const Duration(seconds: 4));
    expect(calls, 5);
    expect(run.status, 'stopped');
    expect(
      agent.parseAssistantMessage({
        'content': '{"answer":"Found it"}',
      })['result'],
      'Found it',
    );
  });
  for (final phase in [
    'clarify',
    'confirm',
    'wait',
    'in flight',
    'paused',
    'open_app',
  ]) {
    test(
      'steering interrupts $phase and replaces stale todos after 12 steps',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final agent = OpenAiAgent(_Screen());
        final requests = <String>[];
        server.listen((request) async {
          final payload = jsonDecode(await utf8.decoder.bind(request).join());
          requests.add(
            payload['messages'].last['content'].first['text'] as String,
          );
          if (requests.length == 2 &&
              (phase == 'in flight' || phase == 'paused')) {
            if (phase == 'paused') {
              agent.pause();
              await Future<void>.delayed(const Duration(milliseconds: 30));
            }
            agent.steer('Only show the price');
            return;
          }
          final reply = switch (requests.length) {
            1 => {
              'actions': List.generate(
                14,
                (i) => {
                  'action': 'update_todo',
                  'items': ['Old plan $i'],
                },
              ),
            },
            2 => {
              'actions': [
                {
                  'action': phase,
                  'prompt': 'Order?',
                  'ms': 10000,
                  'package': 'test.clock',
                },
                {'action': 'done', 'result': 'Stale result'},
              ],
            },
            _ => {'action': 'done', 'result': 'Price only'},
          };
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': jsonEncode(reply)},
                },
              ],
            }),
          );
          await request.response.close();
        });
        var sent = false;
        final finalRun = await agent
            .runTask(
              initialRun: TaskRun(
                id: 'test',
                goal: 'Find a gift',
                status: 'running',
                displayId: 0,
                startedAt: DateTime.now(),
              ),
              config: ApiConfig(
                apiKey: 'fixture',
                baseUrl: 'http://127.0.0.1:${server.port}/v1',
              ),
              useBackgroundDisplay: false,
              fastMode: true,
              allowAllApps: true,
              allowedApps: {},
              installedApps: [],
              memories: [],
              callbacks: AgentCallbacks(
                onUpdate: (run) {
                  if (!sent && run.steps.lastOrNull?.action == phase) {
                    sent = true;
                    scheduleMicrotask(() => agent.steer('Only show the price'));
                  }
                },
                onMemoryNote: (_) {},
              ),
            )
            .timeout(const Duration(seconds: 4));
        expect(finalRun.result, 'Price only');
        expect(requests, hasLength(3));
        expect(requests.last, contains('User update: Only show the price'));
        expect(requests.last, isNot(contains('Old plan')));
        expect(requests.last, isNot(contains('USER_CONFIRMED')));
        expect(requests.last, contains('STEP 14'));
      },
    );
  }
}
