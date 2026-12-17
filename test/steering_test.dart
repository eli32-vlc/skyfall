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
  var swipes = 0;
  bool scrolling = false;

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
    captures.add(displayId);
    return {
      'ok': true,
      if (scrolling) 'jpegBase64': base64Encode([swipes]),
    };
  }

  @override
  Future<Map> dumpUi(int displayId) async => {};
  @override
  Future<Map> launchApp(String packageName, int displayId) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return {'ok': true};
  }
}

void main() {
  for (final moving in [true, false]) {
    test('repeated swipes with changing frames: $moving', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final screen = _Screen()..scrolling = moving;
      server.listen((request) async {
        final payload = jsonDecode(await utf8.decoder.bind(request).join());
        final content = payload['tools'] == null
            ? 'No progress.'
            : screen.swipes == 4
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
      expect(screen.swipes, moving ? 4 : 2);
      expect(run.result, moving ? 'Found it.' : 'No progress.');
    });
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

  test('repeating a plan transitions to a single no-tools report', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final agent = OpenAiAgent(_Screen());
    var calls = 0;
    server.listen((request) async {
      final payload = jsonDecode(await utf8.decoder.bind(request).join());
      calls++;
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
    expect(calls, 4);
    expect(run.status, 'error');
    expect(run.result, 'The app did not open.');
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
