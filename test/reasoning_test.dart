import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/services/luna_bridge.dart';
import 'package:luna/services/openai_agent.dart';

class _Plain extends LunaBridge {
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
    'nodes': const [],
  };
}

Future<TaskRun> _run(OpenAiAgent agent, int port, ApiConfig config) =>
    agent.runTask(
      initialRun: TaskRun(
        id: 'reasoning',
        goal: 'Say hello',
        status: 'running',
        displayId: 0,
        startedAt: DateTime.now(),
      ),
      config: config,
      useBackgroundDisplay: false,
      fastMode: true,
      allowAllApps: true,
      allowedApps: {},
      installedApps: [],
      memories: [],
      callbacks: AgentCallbacks(onUpdate: (_) {}, onMemoryNote: (_) {}),
    );

void main() {
  test('reasoning effort round trips through ApiConfig', () {
    const config = ApiConfig(
      baseUrl: 'https://example.com/v1',
      apiKey: 'key',
      model: 'model',
      reasoningEffort: 'high',
    );
    expect(ApiConfig.fromJson(config.toJson()).reasoningEffort, 'high');
    expect(config.copyWith(reasoningEffort: 'low').reasoningEffort, 'low');
    expect(ApiConfig.fromJson(const {}).reasoningEffort, '');
  });

  test('reasoning effort is sent with each planning request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final payloads = <Map>[];
    server.listen((request) async {
      payloads.add(jsonDecode(await utf8.decoder.bind(request).join()) as Map);
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {'content': '{"action":"done","result":"Hello"}'},
            },
          ],
        }),
      );
      await request.response.close();
    });
    final run = await _run(
      OpenAiAgent(_Plain()),
      server.port,
      ApiConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'fixture',
        model: 'supervisor',
        reasoningEffort: 'medium',
      ),
    ).timeout(const Duration(seconds: 6));

    expect(run.result, 'Hello');
    expect(payloads.first['reasoning_effort'], 'medium');
  });

  test('an endpoint that rejects reasoning effort still works', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final payloads = <Map>[];
    server.listen((request) async {
      payloads.add(jsonDecode(await utf8.decoder.bind(request).join()) as Map);
      if (payloads.length == 1) {
        request.response.statusCode = 400;
        request.response.write(
          '{"error":"unsupported parameter: reasoning_effort"}',
        );
      } else {
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '{"action":"done","result":"Still here"}',
                },
              },
            ],
          }),
        );
      }
      await request.response.close();
    });
    final run = await _run(
      OpenAiAgent(_Plain()),
      server.port,
      ApiConfig(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
        apiKey: 'fixture',
        model: 'supervisor',
        reasoningEffort: 'high',
      ),
    ).timeout(const Duration(seconds: 6));

    expect(run.result, 'Still here');
    expect(payloads, hasLength(2));
    expect(payloads.first['reasoning_effort'], 'high');
    expect(payloads.last.containsKey('reasoning_effort'), isFalse);
    expect(payloads.last.containsKey('tools'), isFalse);
  });
}
