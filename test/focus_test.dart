import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/services/luna_bridge.dart';
import 'package:luna/services/openai_agent.dart';

class _Form extends LunaBridge {
  bool focused = false;
  int transition = 0;
  int? postTapReads;
  bool moved = false;
  final writes = <String>[];

  @override
  Future<Map> captureFrame(
    int displayId, {
    int quality = 70,
    int maxWidth = 720,
    bool grid = false,
  }) async {
    expect(transition, 0, reason: 'Captured the previous screen');
    if (postTapReads != null) {
      expect(
        postTapReads,
        lessThanOrEqualTo(5),
        reason: 'Exhausted polling budget',
      );
      postTapReads = null;
    }
    return {'ok': true, 'displayId': displayId};
  }

  @override
  Future<Map> dumpUi(int displayId) async {
    if (postTapReads != null) postTapReads = postTapReads! + 1;
    if (transition > 0) transition--;
    if (transition == 2) focused = true;
    return {
      'displayId': displayId,
      'frameAgeMs': 10,
      'nodes': [
        {
          'text': 'Query',
          'editable': true,
          'focused': focused,
          'cx': 210,
          'cy': 100,
          if (focused) 'fieldKey': 'private-field',
        },
      ],
    };
  }

  @override
  Future<Map> tap(int displayId, double x, double y) async {
    transition = 4;
    postTapReads = 0;
    return {'ok': true};
  }

  @override
  Future<Map> text(int displayId, String text, String fieldKey) async {
    if (moved || fieldKey != 'private-field' || displayId != 0) {
      focused = false;
      return {'ok': false};
    }
    writes.add(text);
    return {'ok': true};
  }
}

void main() {
  test(
    'typing requires a fresh focused observation and native acceptance',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final form = _Form();
      final payloads = <Map>[];
      const click = {'action': 'click_node', 'id': 1};
      const replies = [
        {'action': 'type', 'text': 'unfocused'},
        {
          'actions': [
            click,
            {'action': 'type', 'text': 'premature'},
          ],
        },
        {'action': 'type', 'text': 'moved'},
        click,
        {'action': 'type', 'text': 'wifi'},
        {'action': 'done', 'result': 'Finished'},
      ];
      server.listen((request) async {
        final payload =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final index = payloads.length;
        payloads.add(payload);
        form.moved = index == 2;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': jsonEncode(replies[index])},
              },
            ],
          }),
        );
        await request.response.close();
      });
      final run = await OpenAiAgent(form)
          .runTask(
            initialRun: TaskRun(
              id: 'focus',
              goal: 'Search',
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
          .timeout(const Duration(seconds: 6));
      expect(run.result, 'Finished');
      expect(form.writes, ['wifi']);
      expect(
        payloads.map(
          (p) =>
              (p['tools'] as List).any((t) => t['function']['name'] == 'type'),
        ),
        [false, false, true, false, true, true],
      );
      expect(payloads[2].toString(), contains('Input focus: #1'));
      expect(payloads[3].toString(), contains('Typing not confirmed'));
      expect(payloads.toString(), isNot(contains('private-field')));
      expect(run.steps.where((s) => s.action == 'type').length, 1);
    },
  );

  test('input focuses the field, types and submits in one turn', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final search = _Search();
    final payloads = <Map>[];
    const replies = [
      {'action': 'input', 'id': 1, 'text': 'wifi', 'submit': true},
      {'action': 'done', 'result': 'Searched'},
    ];
    server.listen((request) async {
      final payload =
          jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      final index = payloads.length;
      payloads.add(payload);
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {'content': jsonEncode(replies[index])},
            },
          ],
        }),
      );
      await request.response.close();
    });
    final run = await OpenAiAgent(search)
        .runTask(
          initialRun: TaskRun(
            id: 'input',
            goal: 'Search for wifi',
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
        .timeout(const Duration(seconds: 6));
    expect(run.result, 'Searched');
    expect(search.writes, ['wifi']);
    expect(search.keys, [66]);
    expect(
      payloads.first['tools'].toString(),
      contains('Focuses the field first'),
    );
    expect(
      payloads.first.toString(),
      contains('Prefer scrolling and browsing'),
    );
    expect(run.steps.any((step) => step.action == 'type'), isTrue);
  });
}

class _Search extends LunaBridge {
  bool focused = false;
  final writes = <String>[];
  final keys = <int>[];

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
        'text': 'Search',
        'editable': true,
        'focused': focused,
        if (focused) 'fieldKey': 'search-field',
        'cx': 200,
        'cy': 100,
        'window': 1,
      },
    ],
  };

  @override
  Future<Map> tap(int displayId, double x, double y) async {
    focused = true;
    return {'ok': true};
  }

  @override
  Future<Map> text(int displayId, String text, String fieldKey) async {
    if (!focused || fieldKey != 'search-field') return {'ok': false};
    writes.add(text);
    return {'ok': true};
  }

  @override
  Future<Map> key(int displayId, int keyCode) async {
    keys.add(keyCode);
    return {'ok': true};
  }
}
