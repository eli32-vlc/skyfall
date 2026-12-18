import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luna/models/luna_models.dart';
import 'package:luna/state/luna_controller.dart';
import 'package:luna/ui/home_screen.dart';
import 'package:luna/ui/luna_theme.dart';

void main() {
  for (final (width, scale) in [(320.0, 1.45), (400.0, 1.0), (900.0, 1.25)]) {
    testWidgets('Settings routes at $width dp and text scale $scale', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1800);
      addTearDown(tester.view.reset);
      final c = LunaController()
        ..initialized = true
        ..status = DaemonStatus.fromMap({'supportsVolumeShortcut': true});
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLunaTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: HomeScreen(controller: c),
        ),
      );
      expect(
        find.byType(NavigationRail),
        width >= 720 ? findsOneWidget : findsNothing,
      );
      Future<void> tap(String text) async {
        final target = find.text(text).last;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      for (final (label, detail) in [
        ('Voice', 'Import'),
        ('Shortcuts', 'Hold Power'),
        ('Display', 'This Screen'),
        ('Models', 'Fast Mode'),
        ('Main Model', 'API Key'),
        ('Jev', 'API Format'),
      ]) {
        await tap(label);
        expect(find.text(detail), findsOneWidget);
        if (label == 'Shortcuts') {
          const channel = MethodChannel('com.luna.luna/bridge');
          final messenger = tester.binding.defaultBinaryMessenger;
          final calls = <String>[];
          messenger.setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return true;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          await tap('Volume Keys');
          expect(calls, ['openAccessibilitySettings']);
        }
        expect(tester.takeException(), isNull);
        if (label != 'Models') {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
      }
      await tap('Memory');
      expect(find.text('Saved Notes'), findsOneWidget);
      c.openPermissionsOnboarding();
      await tester.pumpAndSettle();
      expect(find.text('Connect Shizuku'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Agent tracing starts disabled and stops on opt-out', (
    tester,
  ) async {
    const channel = MethodChannel('com.luna.luna/bridge');
    final messenger = tester.binding.defaultBinaryMessenger;
    final events = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'debugLog') {
        return {'enabled': call.arguments['enabled'] == true};
      }
      if (call.method == 'debugEvent') events.add(call.arguments['event']);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final c = LunaController();
    addTearDown(c.dispose);
    c.bridge.trace('start');
    await c.debugLog(enabled: true);
    c.bridge.trace('edit_rejected');
    await c.debugLog(enabled: false);
    c.bridge.trace('stop');
    await tester.pump();
    expect(events, ['edit_rejected']);
  });
}
