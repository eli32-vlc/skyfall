import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/services/jev.dart';
import 'package:luna/services/jev_agent.dart';
import 'package:luna/services/luna_bridge.dart';
import 'package:luna/services/openai_agent.dart';

class _RunnerScreen extends LunaBridge {
  int screen = 0;
  final taps = <List<double>>[];
  final tapDisplays = <int>[];
  final swipes = <int>[];
  final writes = <String>[];
  bool locked = false;
  String? launched;
  int launchedDisplay = -1;

  @override
  Future<Map> createVirtualDisplay({
    int width = 720,
    int height = 1280,
    int dpi = 320,
  }) async => {'ok': true, 'displayId': 17, 'reused': false};

  @override
  Future<Map> launchApp(
    String packageName,
    int displayId, {
    bool resume = false,
  }) async {
    launched = packageName;
    launchedDisplay = displayId;
    return {'ok': true};
  }

  List<Map<String, Object?>> get _nodes => switch (screen) {
    0 => [
      {
        'package': 'com.test.clock',
        'text': 'Alarm',
        'clickable': true,
        'cx': 100,
        'cy': 200,
        'left': 50,
        'top': 150,
        'right': 150,
        'bottom': 250,
        'window': 1,
      },
      {
        'package': 'com.test.clock',
        'text': 'Label',
        'editable': true,
        'focused': true,
        'fieldKey': 'f-1',
        'cx': 300,
        'cy': 900,
        'window': 1,
      },
    ],
    1 => [
      {
        'package': 'com.test.clock',
        'text': 'Add alarm',
        'clickable': true,
        'cx': 300,
        'cy': 400,
        'left': 250,
        'top': 350,
        'right': 350,
        'bottom': 450,
        'window': 2,
      },
    ],
    _ => [
      {
        'package': 'com.test.clock',
        'text': 'Alarm editor',
        'clickable': true,
        'cx': 300,
        'cy': 400,
        'window': 3,
      },
    ],
  };

  @override
  Future<Map> captureFrame(
    int displayId, {
    int quality = 70,
    int maxWidth = 720,
    bool grid = false,
  }) async => {
    'ok': !locked,
    'displayId': displayId,
    if (locked) 'locked': true,
  };

  @override
  Future<Map> dumpUi(int displayId) async => {
    'displayId': displayId,
    'nodes': _nodes,
  };

  @override
  Future<Map> tap(int displayId, double x, double y) async {
    tapDisplays.add(displayId);
    taps.add([x, y]);
    if (screen < 2) screen++;
    return {'ok': true};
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
    swipes.add(durationMs);
    return {'ok': true};
  }

  @override
  Future<Map> text(int displayId, String text, String fieldKey) async {
    writes.add(text);
    return {'ok': true};
  }
}

class _LongScreen extends LunaBridge {
  int step = 0;
  int taps = 0;

  @override
  Future<Map> captureFrame(
    int displayId, {
    int quality = 70,
    int maxWidth = 720,
    bool grid = false,
  }) async => {'ok': true, 'displayId': displayId};

  @override
  Future<Map> dumpUi(int displayId) async => {
    'displayId': displayId,
    'nodes': [
      {
        'package': 'com.test.clock',
        'text': 'Item $step',
        'clickable': true,
        'cx': 100 + (step % 20),
        'cy': 200 + (step % 20),
        'left': 50,
        'top': 150,
        'right': 150,
        'bottom': 250,
        'window': step + 1,
      },
    ],
  };

  @override
  Future<Map> tap(int displayId, double x, double y) async {
    taps++;
    step++;
    return {'ok': true};
  }
}

Future<HttpServer> _serve(Future<void> Function(HttpRequest) handler) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(handler);
  return server;
}

Map<String, dynamic> _answers(
  Map<String, dynamic> next, {
  double done = .05,
  double safe = .99,
  double needsText = .02,
}) => {
  'answers': {
    'done': {'type': 'noul', 'noul': done},
    'safe': {'type': 'noul', 'noul': safe},
    'needs_text': {'type': 'noul', 'noul': needsText},
    'next': {
      'type': 'choice',
      'choice': next['choice'],
      'confidence': next['confidence'] ?? .9,
      'probabilities': {next['choice']: next['confidence'] ?? .9},
    },
  },
};

JevConfig _config(String base) => JevConfig(
  endpoint: '$base/decide',
  model: 'jev-test',
  apiKey: 'fixture',
  mode: JevMode.runner,
);

void main() {
  test('runner finishes a goal without a supervisor round trip', () async {
    final screen = _RunnerScreen();
    final requests = <Map>[];
    final server = await _serve((request) async {
      final payload = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      requests.add(payload);
      final state = payload['state'] as Map;
      final controls = state['controls'] as List? ?? const [];
      final labels = controls
          .map((control) => (control as Map)['label'])
          .join(' ')
          .toLowerCase();
      final done = labels.contains('editor');
      request.response.write(
        jsonEncode(
          _answers({
            'choice': 'tap_1',
            'confidence': .93,
          }, done: done ? .97 : .04),
        ),
      );
      await request.response.close();
    });
    final outcome = await JevRunner(
      bridge: screen,
      config: _config('http://127.0.0.1:${server.port}'),
      cancelled: () => false,
      wait: (ms) => Future<void>.delayed(Duration(milliseconds: ms)),
    ).run(const JevGoal(goal: 'Open the alarm editor', displayId: 0));

    expect(outcome.status, 'done');
    expect(outcome.steps, 2);
    expect(screen.taps, hasLength(2));
    expect(requests, hasLength(3));
    // One request carries every question: actor, verifier and safety.
    expect(
      requests.first['questions'].keys,
      containsAll(['done', 'safe', 'next']),
    );
    expect(
      requests.first['questions']['next']['criteria'].keys,
      containsAll(['tap_1', 'scroll_down', 'wait', 'stop']),
    );
    expect(requests.first['state']['goal'], 'Open the alarm editor');
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('runner checks in with the main model every few steps', () async {
    final screen = _RunnerScreen();
    final server = await _serve((request) async {
      await utf8.decoder.bind(request).join();
      request.response.write(
        jsonEncode(
          _answers({'choice': 'scroll_down', 'confidence': .8}, done: .02),
        ),
      );
      await request.response.close();
    });
    final outcome = await JevRunner(
      bridge: screen,
      config: _config('http://127.0.0.1:${server.port}'),
      cancelled: () => false,
      wait: (ms) => Future<void>.delayed(Duration(milliseconds: ms)),
      checkpointEvery: 2,
    ).run(const JevGoal(goal: 'Find the setting', displayId: 0));

    expect(outcome.status, 'checkpoint');
    expect(outcome.steps, 2);
    expect(screen.swipes, hasLength(2));
    expect(screen.taps, isEmpty);
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('runner hands a sensitive screen back to the supervisor', () async {
    final screen = _RunnerScreen();
    final server = await _serve((request) async {
      await utf8.decoder.bind(request).join();
      request.response.write(
        jsonEncode(_answers({'choice': 'tap_1', 'confidence': .95}, safe: .2)),
      );
      await request.response.close();
    });
    final outcome = await JevRunner(
      bridge: screen,
      config: _config('http://127.0.0.1:${server.port}'),
      cancelled: () => false,
      wait: (ms) => Future<void>.delayed(Duration(milliseconds: ms)),
    ).run(const JevGoal(goal: 'Pay the bill', displayId: 0));

    expect(outcome.status, 'blocked');
    expect(screen.taps, isEmpty);
    expect(outcome.detail, contains('sensitive'));
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('runner types only the text the supervisor supplied', () async {
    final screen = _RunnerScreen();
    var calls = 0;
    final server = await _serve((request) async {
      await utf8.decoder.bind(request).join();
      calls++;
      request.response.write(
        jsonEncode(
          calls == 1
              ? _answers(
                  {'choice': 'tap_1', 'confidence': .92},
                  done: .02,
                  needsText: .96,
                )
              : _answers({'choice': 'wait', 'confidence': .9}, done: .97),
        ),
      );
      await request.response.close();
    });
    final outcome =
        await JevRunner(
          bridge: screen,
          config: _config('http://127.0.0.1:${server.port}'),
          cancelled: () => false,
          wait: (ms) => Future<void>.delayed(Duration(milliseconds: ms)),
        ).run(
          const JevGoal(
            goal: 'Name the alarm',
            text: {'label': 'Gym'},
            displayId: 0,
          ),
        );

    expect(outcome.status, 'done');
    expect(screen.writes, ['Gym']);
    expect(screen.taps, isEmpty);
  }, timeout: const Timeout(Duration(seconds: 10)));

  test('supervisor delegates a goal and verifies it once', () async {
    final screen = _RunnerScreen();
    var supervisorCalls = 0;
    var jevCalls = 0;
    final server = await _serve((request) async {
      final payload = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      if (request.uri.path == '/decide') {
        jevCalls++;
        final controls =
            (payload['state'] as Map)['controls'] as List? ?? const [];
        final labels = controls
            .map((control) => (control as Map)['label'])
            .join(' ')
            .toLowerCase();
        request.response.write(
          jsonEncode(
            _answers({
              'choice': 'tap_1',
              'confidence': .94,
            }, done: labels.contains('editor') ? .97 : .03),
          ),
        );
      } else {
        supervisorCalls++;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': supervisorCalls == 1
                      ? '{"action":"jev_goal","goal":"Open the alarm editor","done_when":"The editor is visible","max_steps":4}'
                      : '{"action":"done","result":"Alarm editor opened"}',
                },
              },
            ],
          }),
        );
      }
      await request.response.close();
    });

    final labels = <String>[];
    final run = await OpenAiAgent(screen).runTask(
      initialRun: TaskRun(
        id: 'runner',
        goal: 'Set an alarm',
        status: 'running',
        displayId: 0,
        startedAt: DateTime.now(),
      ),
      config: ApiConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'fixture',
        model: 'supervisor',
      ),
      jevConfig: () => _config('http://127.0.0.1:${server.port}'),
      useBackgroundDisplay: false,
      fastMode: true,
      allowAllApps: true,
      allowedApps: {},
      installedApps: [],
      memories: [],
      callbacks: AgentCallbacks(
        onUpdate: (run) => labels.add(run.jevLabel),
        onMemoryNote: (_) {},
      ),
    );

    expect(run.result, 'Alarm editor opened');
    expect(run.status, 'done');
    expect(run.jevGoal, 'Open the alarm editor');
    expect(run.jevSteps, 2);
    expect(supervisorCalls, 2);
    expect(jevCalls, 3);
    expect(screen.taps, hasLength(2));
    expect(run.jevLabel, 'Jev 2 steps');
    expect(labels, contains('Jev is choosing the next step'));
  }, timeout: const Timeout(Duration(seconds: 12)));

  test('a long goal wakes the supervisor at the check-in', () async {
    final screen = _LongScreen();
    var supervisorCalls = 0;
    var jevCalls = 0;
    final server = await _serve((request) async {
      await utf8.decoder.bind(request).join();
      if (request.uri.path == '/decide') {
        jevCalls++;
        final done = jevCalls >= 8;
        request.response.write(
          jsonEncode(
            _answers({
              'choice': 'tap_1',
              'confidence': .95,
            }, done: done ? .97 : .02),
          ),
        );
      } else {
        supervisorCalls++;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': supervisorCalls == 3
                      ? '{"action":"done","result":"Finished"}'
                      : '{"action":"jev_goal","goal":"Open the alarm editor","done_when":"The editor is visible"}',
                },
              },
            ],
          }),
        );
      }
      await request.response.close();
    });

    final run = await OpenAiAgent(screen).runTask(
      initialRun: TaskRun(
        id: 'long',
        goal: 'Set an alarm',
        status: 'running',
        displayId: 0,
        startedAt: DateTime.now(),
      ),
      config: ApiConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'fixture',
        model: 'supervisor',
      ),
      jevConfig: () => _config('http://127.0.0.1:${server.port}'),
      useBackgroundDisplay: false,
      fastMode: true,
      allowAllApps: true,
      allowedApps: {},
      installedApps: [],
      memories: [],
      callbacks: AgentCallbacks(onUpdate: (_) {}, onMemoryNote: (_) {}),
    );

    expect(run.result, 'Finished');
    expect(supervisorCalls, 3);
    expect(
      jevCalls,
      8,
      reason:
          'supervisor=$supervisorCalls result=${run.result} steps=${run.jevSteps} taps=${screen.taps}',
    );
    expect(screen.taps, 7);
    expect(run.jevSteps, 7);
    expect(run.jevLabel, 'Jev 7 steps');
  }, timeout: const Timeout(Duration(seconds: 25)));

  test('Jev runs on the background display', () async {
    final screen = _RunnerScreen();
    var supervisorCalls = 0;
    final server = await _serve((request) async {
      final payload = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
      if (request.uri.path == '/decide') {
        final controls =
            (payload['state'] as Map)['controls'] as List? ?? const [];
        final labels = controls
            .map((control) => (control as Map)['label'])
            .join(' ')
            .toLowerCase();
        request.response.write(
          jsonEncode(
            _answers({
              'choice': 'tap_1',
              'confidence': .94,
            }, done: labels.contains('editor') ? .97 : .03),
          ),
        );
      } else {
        supervisorCalls++;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': supervisorCalls == 1
                      ? '{"action":"jev_goal","goal":"Open the alarm editor","done_when":"The editor is visible","app":"com.test.clock"}'
                      : '{"action":"done","result":"Opened"}',
                },
              },
            ],
          }),
        );
      }
      await request.response.close();
    });

    final run = await OpenAiAgent(screen).runTask(
      initialRun: TaskRun(
        id: 'bg',
        goal: 'Set an alarm',
        status: 'running',
        displayId: -1,
        startedAt: DateTime.now(),
      ),
      config: ApiConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'fixture',
        model: 'supervisor',
      ),
      jevConfig: () => _config('http://127.0.0.1:${server.port}'),
      useBackgroundDisplay: true,
      fastMode: true,
      allowAllApps: true,
      allowedApps: {},
      installedApps: [],
      memories: [],
      callbacks: AgentCallbacks(onUpdate: (_) {}, onMemoryNote: (_) {}),
    );

    expect(run.result, 'Opened');
    expect(screen.launched, 'com.test.clock');
    expect(screen.launchedDisplay, 17);
    expect(screen.tapDisplays, isNotEmpty);
    expect(screen.tapDisplays.every((id) => id == 17), isTrue);
  }, timeout: const Timeout(Duration(seconds: 15)));
}
