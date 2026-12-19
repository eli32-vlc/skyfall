import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/services/jev.dart';
import 'package:luna/state/luna_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mode changes keep the Jev key', () {
    const saved = JevConfig(
      mode: JevMode.runner,
      apiKey: 'jev-secret',
      model: 'jev-latest',
    );
    final off = saved.copyWith(mode: JevMode.off);
    expect(off.apiKey, 'jev-secret');
    final reread = JevConfig.decode(off.encode());
    expect(reread.apiKey, 'jev-secret');
    expect(reread.mode, JevMode.off);
  });

  test('Jev settings are written to the persistent config', () async {
    const channel = MethodChannel('com.luna.luna/bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? saved;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'savePersistentConfig') {
        saved = (call.arguments as Map)['json'] as String?;
        return {'ok': true};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final controller = LunaController()
      ..status = const DaemonStatus(connected: true);
    addTearDown(controller.dispose);
    await controller.saveJev(
      const JevConfig(
        mode: JevMode.runner,
        apiKey: 'jev-secret',
        model: 'jev-latest',
      ),
    );

    expect(saved, isNotNull);
    expect(saved, contains('jev-secret'));
    expect(saved, contains('jev-latest'));
    expect(saved, contains('runner'));
  });
}
