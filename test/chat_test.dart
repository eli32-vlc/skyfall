import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/state/luna_controller.dart';

class _LocalServerBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _LocalServerBinding();
  test(
    'New chat drops context and cannot be overwritten by an old request',
    () async {
      const channel = MethodChannel('com.luna.luna/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final updates = <Map>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'updateOverlay') updates.add(call.arguments as Map);
        return {'ok': true, 'connected': true};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final pending = Completer<void>();
      final turns = <List>[];
      server.listen((request) async {
        final payload = jsonDecode(await utf8.decoder.bind(request).join());
        turns.add(payload['messages'] as List);
        if (turns.length == 2) {
          pending.complete();
          return;
        }
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'Answer ${turns.length}'},
              },
            ],
          }),
        );
        await request.response.close();
      });
      final c = LunaController()
        ..status = const DaemonStatus(connected: true)
        ..useBackground = false
        ..apiConfig = ApiConfig(
          apiKey: 'fixture',
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
        );
      addTearDown(c.dispose);
      await c.runTask('Previous question');
      final old = c.runTask('Explain');
      await pending.future;
      expect(turns.last[2]['content'], 'Answer 1');
      c.newChat();
      expect(updates.last['status'], 'idle');
      await c.runTask('Unrelated');
      await old;
      expect(turns.last, hasLength(2));
      expect(turns.last.toString(), isNot(contains('Previous question')));
      expect(updates.last['result'], 'Answer 3');
      expect(c.history, hasLength(2));
    },
    timeout: const Timeout(Duration(seconds: 6)),
  );
}
