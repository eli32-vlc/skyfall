import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:luna/models/luna_models.dart';
import 'package:luna/services/jev.dart';
import 'package:luna/services/luna_bridge.dart';
import 'package:luna/services/openai_agent.dart';

class _Screen extends LunaBridge {
  int taps = 0;
  bool moved = false;

  @override
  Future<Map> captureFrame(
    int displayId, {
    int quality = 70,
    int maxWidth = 720,
    bool grid = false,
  }) async => {'ok': true, 'jpegBase64': 'c2NyZWVu'};

  @override
  Future<Map> dumpUi(int displayId) async => {
    'nodes': [
      {'text': 'Alarms', 'clickable': true, 'cx': moved ? 11 : 10, 'cy': 20},
    ],
  };

  @override
  Future<Map> tap(int displayId, double x, double y) async {
    expect([displayId, x, y], [0, 10, 20]);
    taps++;
    return {'ok': true};
  }
}

void main() {
  for (final scenario in [
    'delegate',
    'moved',
    'offline',
    'disabled',
    'uncertain',
    'wait',
  ]) {
    test('Jev uses its own endpoint and key: $scenario', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://127.0.0.1:${server.port}';
      final config = JevConfig(
        endpoint: '$base/custom/decide',
        apiKey: 'fixture-jev',
        model: 'custom-model',
        mode: JevMode.assistant,
      );
      final jev = JevConfig.decode(config.encode());
      final screen = _Screen();
      var mainCalls = 0, jevCalls = 0;
      server.listen((req) async {
        final data = jsonDecode(await utf8.decoder.bind(req).join());
        final auth = req.headers.value('authorization');
        if (req.uri.path == '/custom/decide') {
          jevCalls++;
          expect(auth, 'Bearer fixture-jev');
          expect(data['model'], 'custom-model');
          expect(data['state'], {'target': 'Alarms'});
          expect(data['questions']['next']['criteria']['item0'], 'Tap Alarms');
          expect(data.toString(), isNot(contains('c2NyZWVu')));
          expect(data.toString(), isNot(contains('private')));
          screen.moved = scenario == 'moved';
          if (scenario == 'offline') req.response.statusCode = 503;
          req.response.write(
            jsonEncode({
              'answers': {
                'next': {
                  'type': 'choice',
                  'choice': scenario == 'wait' ? 'wait' : 'item0',
                  'confidence': scenario == 'uncertain' ? .5 : .99,
                },
              },
            }),
          );
        } else {
          expect(req.uri.path, '/v1/chat/completions');
          expect(auth, 'Bearer fixture-main');
          expect(data['model'], 'supervisor');
          mainCalls++;
          if (mainCalls == 1) {
            expect(
              data['tools'].toString().contains('navigate'),
              scenario != 'disabled',
            );
          }
          final content = mainCalls == 1 && scenario != 'disabled'
              ? '{"action":"navigate","target":"Alarms"}'
              : 'Supervisor reply';
          req.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': content},
                },
              ],
            }),
          );
        }
        await req.response.close();
      });
      final labels = <String>[];
      final run = await OpenAiAgent(screen).runTask(
        initialRun: TaskRun(
          id: '1',
          goal: 'private goal',
          status: 'running',
          displayId: 0,
          startedAt: DateTime.now(),
        ),
        config: ApiConfig(
          baseUrl: '$base/v1',
          apiKey: 'fixture-main',
          model: 'supervisor',
        ),
        jevConfig: () => scenario == 'disabled' ? null : jev,
        useBackgroundDisplay: false,
        fastMode: scenario != 'disabled',
        allowAllApps: true,
        allowedApps: {},
        installedApps: [],
        memories: ['private memory'],
        callbacks: AgentCallbacks(
          onUpdate: (run) => labels.add(run.jevLabel),
          onMemoryNote: (_) {},
        ),
      );
      expect(labels.contains('Jev deciding…'), scenario != 'disabled');
      expect(run.jevCalls, jevCalls);
      expect(run.jevActive, isFalse);
      if (scenario == 'delegate') {
        expect(run.jevLabel, '1 Jev decision');
        expect(
          labels,
          containsAllInOrder([
            'Jev deciding…',
            'Jev chose a tap',
            'Main model checking Jev’s step',
          ]),
        );
      }
      if (scenario == 'offline') expect(run.jevLabel, contains('fallback'));
      if (scenario == 'disabled') expect(run.jevLabel, 'Main model only');
      expect(jevCalls, scenario == 'disabled' ? 0 : 1);
      expect(mainCalls, scenario == 'disabled' ? 1 : 2);
      expect(screen.taps, scenario == 'delegate' ? 1 : 0);
      expect(run.result, 'Supervisor reply');
    }, timeout: const Timeout(Duration(seconds: 6)));
  }
  for (final router in [true, false]) {
    test(
      'Jev image format, grounding and presence validation: openRouter=$router',
      () async {
        var present = true;
        final client = MockClient((request) async {
          final payload = jsonDecode(request.body);
          expect(payload.containsKey('assets'), !router);
          expect(
            request.headers.containsKey('TypeSafe-Danger-Zone-Images'),
            !router,
          );
          if (router) expect(payload['state']['screen']['type'], 'image_url');
          return http.Response(
            jsonEncode({
              'answers': {
                'next': {
                  'type': 'choice',
                  'choice': 'locate',
                  'confidence': .98,
                },
                'present': {'noul': present ? .99 : .4},
                'position': {
                  'confidence': .96,
                  'box': {'left': .2, 'top': .3, 'right': .8, 'bottom': .7},
                },
              },
            }),
            200,
          );
        });
        final api = Jev(
          JevConfig(
            apiKey: 'fixture',
            openRouter: router,
            images: true,
            mode: JevMode.assistant,
          ),
          client,
        );
        Future<Map?> locate() => api.navigate(
          target: 'Alarms',
          controls: [],
          jpeg: 'c2NyZWVu',
          width: 720,
          height: 1280,
        );
        final tap = await locate();
        expect(tap?['x'], 360);
        expect(tap?['y'], 640);
        present = false;
        expect(await locate(), isNull);
      },
    );
  }
}
