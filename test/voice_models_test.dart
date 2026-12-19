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
    var attempts = 0;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'importVoice') {
        attempts++;
        if (attempts == 1) return false;
        if (attempts == 2) {
          throw PlatformException(code: 'voice', message: 'Invalid ZIP');
        }
        return true;
      }
      if (call.method == 'voiceInstalled') return true;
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
    final toggle = find.text('On-Device Models');
    expect(find.text('Automations'), findsOneWidget);
    await tester.tap(find.text('Voice'));
    await tester.pumpAndSettle();
    expect(find.text('Spoken Replies'), findsNothing);
    for (var i = 0; i < 3; i++) {
      expect(toggle, findsNothing);
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      if (i == 1) expect(find.text('Invalid ZIP'), findsOneWidget);
    }
    expect(find.text('Import'), findsNothing);
    expect(find.text('Spoken Replies'), findsOneWidget);
    calls.clear();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(enabled, isFalse);
    expect(find.text('Dictation'), findsNothing);
    expect(find.text('Spoken Replies'), findsNothing);
    expect(find.text('Read Aloud'), findsNothing);
    await controller.togglePreview();
    expect(calls, ['voiceModels']);
    expect(await controller.bridge.voiceModels(), isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
    expect(find.text('Dictation'), findsOneWidget);
    expect(find.text('Spoken Replies'), findsOneWidget);
    expect(controller.autoSpeak, isTrue);
    calls.clear();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Dictation'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(
      calls,
      containsAllInOrder([
        'requestMicPermission',
        'requestMicPermission',
        'appSettings',
      ]),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Automations'), findsOneWidget);
  });
}
