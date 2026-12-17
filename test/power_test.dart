import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna/state/luna_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
}
