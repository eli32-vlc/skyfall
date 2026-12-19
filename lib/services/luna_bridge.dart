import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/automation.dart';
import 'jev.dart';
import '../models/luna_models.dart';

class LunaBridge {
  static const _channel = MethodChannel('com.luna.luna/bridge');
  static const _events = EventChannel('com.luna.luna/events');

  bool _debugging = false;
  bool get debugging => _debugging;

  Future<Map> debugLog({bool? enabled, bool clear = false}) async {
    final state = await _channel.invokeMethod<Map>('debugLog', {
      'enabled': enabled,
      'clear': clear,
    });
    _debugging = state?['enabled'] == true;
    return state ?? const {};
  }

  Future<bool> exportLog() async =>
      await _channel.invokeMethod<bool>('exportLog') ?? false;

  void trace(String event, [Map<String, int> fields = const {}]) {
    if (!_debugging) return;
    _channel
        .invokeMethod<void>('debugEvent', {'event': event, 'fields': fields})
        .catchError((Object _) {});
  }

  Future<JevConfig> loadJev() async {
    final json = await _channel.invokeMethod<String>('jevSettings');
    return json == null ? const JevConfig() : JevConfig.decode(json);
  }

  Future<void> saveJev(JevConfig config) => _channel.invokeMethod<void>(
    'jevSettings',
    {'config': config.apiKey.isEmpty ? '' : config.encode()},
  );

  Stream<Map<dynamic, dynamic>> get events =>
      _events.receiveBroadcastStream().map((e) => e as Map<dynamic, dynamic>);

  Future<List<Automation>> automations(
    String action,
    Map<String, dynamic> data,
  ) async {
    final raw = await _channel.invokeMethod<String>('automations', {
      'action': action,
      ...data,
    });
    return (jsonDecode(raw!) as List)
        .map((item) => Automation.fromJson(item))
        .toList();
  }

  Future<DaemonStatus> getStatus() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getStatus');
    return DaemonStatus.fromMap(res ?? const {});
  }

  Future<Map<dynamic, dynamic>> startRoot() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('startRoot');
    return res ?? const {'ok': false, 'error': 'null response'};
  }

  Future<Map<dynamic, dynamic>> autoGrantRootPermissions() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'autoGrantRootPermissions',
    );
    return res ?? const {'ok': false};
  }

  Future<Map<dynamic, dynamic>> requestShizukuPermission() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'requestShizukuPermission',
    );
    return res ?? const {'ok': false};
  }

  Future<Map<dynamic, dynamic>> requestMicPermission() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'requestMicPermission',
    );
    return res ?? const {'ok': false};
  }

  Future<Map<dynamic, dynamic>> requestNotificationPermission() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'requestNotificationPermission',
    );
    return res ?? const {'ok': false};
  }

  Future<String?> previewVoice() =>
      _channel.invokeMethod<String>('previewVoice');
  Future<bool> voiceInstalled() async =>
      await _channel.invokeMethod<bool>('voiceInstalled') ?? false;
  Future<bool> importVoice() async =>
      await _channel.invokeMethod<bool>('importVoice') ?? false;
  Future<void> stopSpeech() => _channel.invokeMethod<void>('stopSpeech');
  Future<bool> voiceModels([bool? enabled]) async =>
      await _channel.invokeMethod<bool>('voiceModels', {'enabled': enabled}) ??
      false;
  Future<bool> autoSpeak([bool? enabled]) async =>
      await _channel.invokeMethod<bool>('autoSpeak', {'enabled': enabled}) ??
      false;

  Future<bool> activationChime([bool? enabled]) async =>
      await _channel.invokeMethod<bool>('activationChime', {
        'enabled': enabled,
      }) ??
      false;
  Future<bool> addTile() async =>
      await _channel.invokeMethod<bool>('addTile') ?? false;
  Future<void> appSettings() => _channel.invokeMethod<void>('appSettings');

  Future<Map<dynamic, dynamic>> startShizuku() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'startShizuku',
    );
    return res ?? const {'ok': false, 'error': 'null response'};
  }

  Future<void> stopDaemon() async {
    await _channel.invokeMethod('stopDaemon');
  }

  Future<Map<dynamic, dynamic>> daemonCall(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'daemonCall',
      {'method': method, 'params': params},
    );
    return res ?? const {'ok': false, 'error': 'null response'};
  }

  Future<Map<dynamic, dynamic>> createVirtualDisplay({
    int width = 720,
    int height = 1280,
    int dpi = 320,
  }) => daemonCall('create_virtual_display', {
    'width': width,
    'height': height,
    'dpi': dpi,
  });

  Future<Map<dynamic, dynamic>> destroyVirtualDisplay() =>
      daemonCall('destroy_virtual_display');

  /// [resume] brings the app's existing task forward instead of restarting it.
  Future<Map<dynamic, dynamic>> launchApp(
    String packageName,
    int displayId, {
    bool resume = false,
  }) => daemonCall('launch_app', {
    'packageName': packageName,
    'displayId': displayId,
    'resume': resume,
  });

  Future<Map<dynamic, dynamic>> captureFrame(
    int displayId, {
    int quality = 70,
    int maxWidth = 720,
    bool grid = false,
  }) => daemonCall('capture_frame', {
    'displayId': displayId,
    'quality': quality,
    'maxWidth': maxWidth,
    'grid': grid,
  });

  Future<Map<dynamic, dynamic>> dumpUi(int displayId) =>
      daemonCall('dump_ui', {'displayId': displayId});

  Future<Map<dynamic, dynamic>> tap(int displayId, double x, double y) =>
      daemonCall('tap', {'displayId': displayId, 'x': x, 'y': y});

  Future<Map<dynamic, dynamic>> longPress(
    int displayId,
    double x,
    double y, {
    int durationMs = 600,
  }) => daemonCall('long_press', {
    'displayId': displayId,
    'x': x,
    'y': y,
    'durationMs': durationMs,
  });

  Future<Map<dynamic, dynamic>> swipe(
    int displayId,
    double x1,
    double y1,
    double x2,
    double y2, {
    int durationMs = 320,
  }) => daemonCall('swipe', {
    'displayId': displayId,
    'x1': x1,
    'y1': y1,
    'x2': x2,
    'y2': y2,
    'durationMs': durationMs,
  });

  Future<Map<dynamic, dynamic>> key(int displayId, int keyCode) =>
      daemonCall('key', {'displayId': displayId, 'keyCode': keyCode});

  Future<Map<dynamic, dynamic>> text(
    int displayId,
    String text,
    String fieldKey,
  ) => daemonCall('text', {
    'displayId': displayId,
    'text': text,
    'fieldKey': fieldKey,
  });

  Future<bool> requestOverlayPermission() async {
    return await _channel.invokeMethod<bool>('requestOverlayPermission') ??
        false;
  }

  Future<Map<dynamic, dynamic>> startOverlay() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'startOverlay',
    );
    return res ?? const {'ok': false};
  }

  Future<void> stopOverlay() async {
    await _channel.invokeMethod('stopOverlay');
  }

  Future<Map<dynamic, dynamic>> setDefaultAssistant() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setDefaultAssistant',
    );
    return res ?? const {'ok': false};
  }

  Future<Map<dynamic, dynamic>> setPowerButtonTrigger(
    bool enabled, {
    bool restoreWithRoot = false,
  }) async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'setPowerButtonTrigger',
      {'enabled': enabled, 'restoreWithRoot': restoreWithRoot},
    );
    return res ?? const {'ok': false};
  }

  Future<Map<dynamic, dynamic>> savePersistentConfig(String json) async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'savePersistentConfig',
      {'json': json},
    );
    return res ?? const {'ok': false};
  }

  Future<Map<dynamic, dynamic>> loadPersistentConfig() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'loadPersistentConfig',
    );
    return res ?? const {'ok': false, 'json': ''};
  }

  Future<void> openAssistantSettings() async {
    await _channel.invokeMethod('openAssistantSettings');
  }

  Future<bool> requestAssistantRole() async =>
      await _channel.invokeMethod<bool>('requestAssistantRole') ?? false;

  Future<bool> openPowerSettings() async =>
      await _channel.invokeMethod<bool>('openPowerSettings') ?? false;

  Future<bool> openAccessibilitySettings() async =>
      await _channel.invokeMethod<bool>('openAccessibilitySettings') ?? false;

  Future<bool> setAskLunaIcon(bool enabled) async =>
      await _channel.invokeMethod<bool>('setAskLunaIcon', {
        'enabled': enabled,
      }) ??
      false;

  Future<void> updateOverlay({
    String modelUsage = '',
    required String status,
    required String title,
    required String step,
    String app = '',
    int displayId = -1,
    String confirmPrompt = '',
    String result = '',
  }) async {
    await _channel.invokeMethod('updateOverlay', {
      'modelUsage': modelUsage,
      'status': status,
      'title': title,
      'step': step,
      'app': app,
      'displayId': displayId,
      'confirmPrompt': confirmPrompt,
      'result': result,
    });
  }

  Future<void> setOverlayExpanded(bool expanded) async {
    await _channel.invokeMethod('setOverlayExpanded', {'expanded': expanded});
  }

  Future<List<AppEntry>> listInstalledApps() async {
    final list = await _channel.invokeMethod<List<dynamic>>(
      'listInstalledApps',
    );
    if (list == null) return const [];
    return list
        .map((e) => e as Map<dynamic, dynamic>)
        .map(
          (m) => AppEntry(
            packageName: m['packageName'] as String? ?? '',
            label: m['label'] as String? ?? '',
          ),
        )
        .toList();
  }
}
