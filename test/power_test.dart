import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna/state/luna_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final accept in [true, false]) {
    test(
      'Hold Power retries only after accepting Android picker: $accept',
      () async {
        const channel = MethodChannel('com.luna.luna/bridge');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var writes = 0;
        var picker = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'requestAssistantRole':
              expect(writes, 1);
              picker = true;
              return accept;
            case 'setPowerButtonTrigger':
              expect(call.arguments['restoreWithRoot'], isFalse);
              writes++;
              return {
                'ok': picker && accept,
                'isDefaultAssistant': picker && accept,
              };
            case 'getStatus':
              return {
                'connected': true,
                'isDefaultAssistant': picker && accept,
                'powerButtonTrigger': writes == 2,
              };
            default:
              fail('Unexpected fallback: ${call.method}');
          }
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final controller = LunaController();
        addTearDown(controller.dispose);
        await controller.setPowerButtonTrigger(true);
        expect(picker, isTrue);
        expect(writes, accept ? 2 : 1);
        expect(controller.status.powerButtonTrigger, accept);
      },
    );
  }
  test(
    'Hold Power uses Shizuku and checks Android state after a write',
    () async {
      SharedPreferences.setMockInitialValues({});
      const channel = MethodChannel('com.luna.luna/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var connected = false;
      var enabled = false;
      var blocked = true;
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'setPowerButtonTrigger') {
          expect(call.arguments['restoreWithRoot'], isFalse);
        }
        if (call.method == 'startShizuku') connected = true;
        if (call.method == 'stopDaemon') connected = false;
        if (call.method == 'setPowerButtonTrigger' && !blocked) {
          enabled = call.arguments['enabled'];
        }
        return {
          'ok': true,
          'connected': connected,
          'shizukuRunning': true,
          'shizukuPermission': true,
          'powerButtonTrigger': enabled,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final controller = LunaController();
      addTearDown(controller.dispose);
      await controller.setPowerButtonTrigger(true);
      expect(controller.status.powerButtonTrigger, isFalse);
      expect(controller.powerNotice, isNotNull);
      expect(
        methods,
        containsAllInOrder(['startShizuku', 'setPowerButtonTrigger']),
      );
      expect(methods, isNot(contains('startRoot')));
      blocked = false;
      await controller.setPowerButtonTrigger(true);
      expect(controller.status.powerButtonTrigger, isTrue);
      expect(controller.powerNotice, isNull);
      await controller.setPowerButtonTrigger(false);
      expect(controller.status.powerButtonTrigger, isFalse);
      await controller.stopDaemon();
      expect(await controller.storage.disconnected(), isTrue);
    },
  );

  test(
    'disconnected Root can restore Power without starting a daemon',
    () async {
      const channel = MethodChannel('com.luna.luna/bridge');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var enabled = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setPowerButtonTrigger') {
          expect(call.arguments, {'enabled': false, 'restoreWithRoot': true});
          enabled = false;
        } else {
          expect(call.method, 'getStatus');
        }
        return {'ok': true, 'connected': false, 'powerButtonTrigger': enabled};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final controller = LunaController()..preferredMode = 'root';
      addTearDown(controller.dispose);
      await controller.setPowerButtonTrigger(false);
      expect(controller.status.powerButtonTrigger, isFalse);
      expect(controller.status.connected, isFalse);
      expect(controller.powerNotice, isNull);
    },
  );
}
