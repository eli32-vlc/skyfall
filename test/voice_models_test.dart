import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna/state/luna_controller.dart';
import 'package:luna/ui/tabs/setup_tab.dart';

void main() {
  testWidgets('On-device models gates both voice features, not the agent', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('com.luna.luna/bridge');
    final messenger = tester.binding.defaultBinaryMessenger;
    var enabled = true;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'voiceModels') {
        enabled = call.arguments['enabled'] ?? enabled;
        return enabled;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final controller = LunaController()..autoSpeak = true;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => SetupTab(controller: controller),
          ),
        ),
      ),
    );
    final toggle = find.text('On-device models');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(enabled, isFalse);
    expect(find.text('Moonshine v2'), findsNothing);
    expect(find.text('Pocket TTS'), findsNothing);
    expect(find.text('Read replies aloud'), findsNothing);
    expect(find.text('Automations'), findsOneWidget);
    await controller.togglePreview();
    expect(calls, ['voiceModels']);
    expect(await controller.bridge.voiceModels(), isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
    expect(find.text('Moonshine v2'), findsOneWidget);
    expect(find.text('Pocket TTS'), findsOneWidget);
    expect(controller.autoSpeak, isTrue);
  });
}
