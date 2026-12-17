import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/luna_models.dart';
import '../services/luna_bridge.dart';
import '../services/luna_storage.dart';
import '../services/openai_agent.dart';

class LunaController extends ChangeNotifier {
  final LunaBridge bridge = LunaBridge();
  final LunaStorage storage = LunaStorage();
  late final OpenAiAgent agent;

  DaemonStatus status = const DaemonStatus();
  ApiConfig apiConfig = const ApiConfig();
  String preferredMode = 'shizuku';
  bool useBackground = true;
  bool fastMode = true;
  bool allowAllApps = true;
  Set<String> allowedApps = {};
  List<AppEntry> installedApps = [];
  List<String> memories = [];

  TaskRun? activeRun;
  final List<TaskRun> history = [];
  Uint8List? latestPreviewBytes;

  bool busy = false;
  bool onboardingDone = true;
  bool islandBehindCamera = false;
  String? notice;

  bool get needsOnboarding => !onboardingDone;

  StreamSubscription<Map<dynamic, dynamic>>? _eventSub;
  Timer? _previewTimer;

  LunaController() {
    agent = OpenAiAgent(bridge);
  }

  Future<void> init() async {
    onboardingDone = await storage.loadOnboardingDone();
    islandBehindCamera = await storage.loadIslandBehindCamera();
    apiConfig = await storage.loadApiConfig();
    preferredMode = await storage.loadPreferredMode();
    useBackground = await storage.loadUseBackground();
    allowAllApps = await storage.loadAllowAllApps();
    allowedApps = await storage.loadAllowedApps();
    memories = await storage.loadMemories();

    _eventSub = bridge.events.listen(_handleNativeEvent);
    await refreshStatus();
    await _restorePersistentStateIfEmpty();
    await _ensureOverlayStarted();
    await bridge.setIslandPosition(islandBehindCamera);
    installedApps = await bridge.listInstalledApps();
    notifyListeners();
  }

  Future<void> requestMicPermission() async {
    await bridge.requestMicPermission();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await refreshStatus();
  }

  Future<void> requestNotificationPermission() async {
    await bridge.requestNotificationPermission();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await refreshStatus();
  }

  void openPermissionsOnboarding() {
    onboardingDone = false;
    notifyListeners();
  }

  Future<void> setIslandBehindCamera(bool behind) async {
    islandBehindCamera = behind;
    await storage.saveIslandBehindCamera(behind);
    await bridge.setIslandPosition(behind);
    notifyListeners();
  }

  Future<void> completeOnboarding() async {
    onboardingDone = true;
    await storage.saveOnboardingDone(true);
    await _ensureOverlayStarted();
    notifyListeners();
  }

  Future<void> _backupPersistentState() async {
    if (!apiConfig.isConfigured && memories.isEmpty) return;
    try {
      final payload = jsonEncode({
        'apiConfig': apiConfig.toJson(),
        'memories': memories,
      });
      await bridge.savePersistentConfig(payload);
    } catch (_) {}
  }

  Future<void> _restorePersistentStateIfEmpty() async {
    if (apiConfig.isConfigured) {
      await _backupPersistentState();
      return;
    }
    try {
      final res = await bridge.loadPersistentConfig();
      if (res['ok'] != true) return;
      final raw = res['json']?.toString() ?? '';
      if (raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final cfgMap = decoded['apiConfig'];
      if (cfgMap is Map) {
        final restored = ApiConfig.fromJson(Map<String, dynamic>.from(cfgMap));
        if (restored.isConfigured) {
          apiConfig = restored;
          await storage.saveApiConfig(restored);
          notice = 'Restored saved API settings';
        }
      }
      final mems = decoded['memories'];
      if (mems is List && memories.isEmpty) {
        memories = mems.map((e) => e.toString()).toList();
        await storage.saveMemories(memories);
      }
    } catch (_) {}
  }

  Future<void> _ensureOverlayStarted() async {
    if (status.overlayRunning) return;
    if (!status.overlayPermission && status.rootAvailable) {
      await bridge.autoGrantRootPermissions();
      await refreshStatus();
    }
    if (status.overlayPermission) {
      await bridge.startOverlay();
      await refreshStatus();
      await _syncOverlay();
    }
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _previewTimer?.cancel();
    super.dispose();
  }

  void clearNotice() {
    notice = null;
    notifyListeners();
  }

  Future<void> refreshStatus() async {
    status = await bridge.getStatus();
    if (status.virtualDisplayId > 0) {
      _startPreviewPolling();
    } else {
      _stopPreviewPolling();
    }
    notifyListeners();
  }

  Future<void> activateRoot() async {
    busy = true;
    notice = null;
    notifyListeners();
    try {
      preferredMode = 'root';
      await storage.savePreferredMode('root');
      final res = await bridge.startRoot();
      if (res['ok'] != true) {
        notice = res['error']?.toString() ?? 'Root activation failed';
      } else {
        await bridge.autoGrantRootPermissions();
        await refreshStatus();
        await _restorePersistentStateIfEmpty();
        await _ensureOverlayStarted();
      }
      await refreshStatus();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> grantRootPermissions() async {
    final res = await bridge.autoGrantRootPermissions();
    notice = res['ok'] == true ? 'Permissions granted' : 'Grant failed';
    await refreshStatus();
  }

  Future<void> requestShizukuPermission() async {
    final res = await bridge.requestShizukuPermission();
    if (res['ok'] != true) {
      notice = res['error']?.toString() ?? 'Shizuku unavailable';
    }
    await refreshStatus();
  }

  Future<void> activateShizuku() async {
    busy = true;
    notice = null;
    notifyListeners();
    try {
      preferredMode = 'shizuku';
      await storage.savePreferredMode('shizuku');
      if (status.shizukuRunning && !status.shizukuPermission) {
        await bridge.requestShizukuPermission();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await refreshStatus();
      }
      final res = await bridge.startShizuku();
      if (res['ok'] != true) {
        notice = res['error']?.toString() ?? 'Shizuku activation failed';
      } else {
        await refreshStatus();
        await _restorePersistentStateIfEmpty();
        await _ensureOverlayStarted();
      }
      await refreshStatus();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> stopDaemon() async {
    await bridge.stopDaemon();
    latestPreviewBytes = null;
    await refreshStatus();
  }

  Future<void> setDefaultAssistant() async {
    final res = await bridge.setDefaultAssistant();
    if (res['ok'] == true || res['isDefaultAssistant'] == true) {
      notice = 'Luna set as default assistant';
    } else {
      notice = res['error']?.toString() ?? 'Failed to set default assistant';
    }
    await refreshStatus();
  }

  Future<void> setPowerButtonTrigger(bool enabled) async {
    final res = await bridge.setPowerButtonTrigger(enabled);
    if (res['ok'] == true) {
      notice = enabled
          ? 'Hold Power button to summon Luna'
          : 'Power button restored';
    } else {
      notice = res['error']?.toString() ?? 'Failed to update power button trigger';
    }
    await refreshStatus();
  }

  Future<void> openAssistantSettings() async {
    await bridge.openAssistantSettings();
  }

  Future<void> startVirtualDisplay() async {
    if (!status.connected) {
      notice = 'Activate Root or Shizuku first';
      notifyListeners();
      return;
    }
    final res = await bridge.createVirtualDisplay(
      width: 720,
      height: 1280,
      dpi: 320,
    );
    if (res['ok'] != true) {
      notice = res['error']?.toString() ?? 'Virtual display failed';
    }
    await refreshStatus();
    await _syncOverlay();
  }

  Future<void> stopVirtualDisplay() async {
    await bridge.destroyVirtualDisplay();
    latestPreviewBytes = null;
    await refreshStatus();
    await _syncOverlay();
  }

  Future<void> launchTestApp(String packageName) async {
    if (!status.connected) {
      notice = 'Activate Root or Shizuku first';
      notifyListeners();
      return;
    }
    if (status.virtualDisplayId <= 0) {
      await startVirtualDisplay();
    }
    final targetDisplay = status.virtualDisplayId > 0 ? status.virtualDisplayId : 0;
    final res = await bridge.launchApp(packageName, targetDisplay);
    if (res['ok'] != true) {
      notice = res['stderr']?.toString() ?? 'Launch failed';
    } else {
      notice = 'Launched $packageName on display #$targetDisplay';
    }
    await _syncOverlay(overrideStep: 'Running $packageName', overrideApp: packageName);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _pollPreviewOnce();
    notifyListeners();
  }

  Future<void> openFloatingCard() async {
    if (!status.overlayPermission) {
      if (status.rootAvailable) {
        await bridge.autoGrantRootPermissions();
        await refreshStatus();
      }
      if (!status.overlayPermission) {
        await bridge.requestOverlayPermission();
        return;
      }
    }
    if (!status.overlayRunning) {
      final res = await bridge.startOverlay();
      if (res['ok'] != true) {
        notice = res['error']?.toString() ?? 'Overlay start failed';
        notifyListeners();
        return;
      }
      await refreshStatus();
    }
    await _syncOverlay();
    await bridge.setOverlayExpanded(true);
  }

  Future<void> toggleOverlay() async {
    await openFloatingCard();
  }

  Future<void> setUseBackground(bool value) async {
    useBackground = value;
    await storage.saveUseBackground(value);
    notifyListeners();
  }

  void setFastMode(bool value) {
    fastMode = value;
    notifyListeners();
  }

  Future<void> setAllowAllApps(bool value) async {
    allowAllApps = value;
    await storage.saveAllowAllApps(value);
    notifyListeners();
  }

  Future<void> toggleAllowedApp(String pkg) async {
    if (allowedApps.contains(pkg)) {
      allowedApps.remove(pkg);
    } else {
      allowedApps.add(pkg);
    }
    await storage.saveAllowedApps(allowedApps);
    notifyListeners();
  }

  Future<void> addMemory(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    memories = [...memories, trimmed];
    await storage.saveMemories(memories);
    await _backupPersistentState();
    notifyListeners();
  }

  Future<void> removeMemory(int index) async {
    if (index < 0 || index >= memories.length) return;
    final next = List<String>.from(memories)..removeAt(index);
    memories = next;
    await storage.saveMemories(memories);
    await _backupPersistentState();
    notifyListeners();
  }

  Future<void> saveApiConfig(ApiConfig cfg) async {
    apiConfig = cfg;
    await storage.saveApiConfig(cfg);
    await _backupPersistentState();
    notice = 'Saved';
    notifyListeners();
  }

  Future<String> testApiConfig(ApiConfig cfg) async {
    try {
      return await agent.testConnection(cfg);
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> runTask(String goal, {bool forceForeground = false}) async {
    final cleanGoal = goal.trim();
    if (cleanGoal.isEmpty) return;
    if (!status.connected) {
      notice = 'Enable Root or Shizuku first';
      notifyListeners();
      await _syncOverlay(overrideStep: notice);
      return;
    }
    if (!apiConfig.isConfigured) {
      notice = 'Set Base URL, API Key, and Model in Model tab';
      notifyListeners();
      await _syncOverlay(overrideStep: notice);
      return;
    }

    final initial = TaskRun(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      goal: cleanGoal,
      status: 'running',
      displayId: forceForeground ? 0 : status.virtualDisplayId,
      startedAt: DateTime.now(),
    );
    activeRun = initial;
    notifyListeners();
    await _syncOverlay();

    final finalRun = await agent.runTask(
      initialRun: initial,
      config: apiConfig,
      useBackgroundDisplay: !forceForeground && useBackground,
      fastMode: fastMode,
      allowAllApps: allowAllApps,
      allowedApps: allowedApps,
      installedApps: installedApps,
      memories: memories,
      callbacks: AgentCallbacks(
        onUpdate: (updated) {
          activeRun = updated;
          notifyListeners();
          _syncOverlay();
        },
        onMemoryNote: (note) {
          addMemory(note);
        },
      ),
    );

    activeRun = null;
    history.insert(0, finalRun);
    await refreshStatus();
    final finishStatus = finalRun.status;
    final shortBadge = finishStatus == 'done'
        ? 'Done'
        : (finishStatus == 'stopped' ? 'Stopped' : 'Error');
    await _syncOverlay(
      overrideStatus: finishStatus,
      overrideStep: shortBadge,
      overrideApp: finalRun.currentApp,
      overrideResult: finalRun.result.isNotEmpty
          ? (finishStatus == 'error' ? _friendlyError(finalRun.result) : finalRun.result)
          : '',
    );
    notifyListeners();
  }

  void pauseTask() {
    agent.pause();
    if (activeRun != null) {
      activeRun = activeRun!.copyWith(status: 'paused');
      notifyListeners();
      _syncOverlay();
    }
  }

  void resumeTask() {
    agent.resume();
    if (activeRun != null) {
      activeRun = activeRun!.copyWith(status: 'running');
      notifyListeners();
      _syncOverlay();
    }
  }

  void stopTask() {
    agent.stop();
  }

  void steerTask(String text) {
    if (activeRun != null) {
      agent.steer(text);
    } else {
      runTask(text);
    }
  }

  void confirmContinue() {
    agent.resolveConfirm(true);
  }

  void _handleNativeEvent(Map<dynamic, dynamic> event) {
    final type = event['type'] as String? ?? '';
    switch (type) {
      case 'new_task':
        final text = event['text'] as String? ?? '';
        runTask(text);
        break;
      case 'steer':
        final text = event['text'] as String? ?? '';
        steerTask(text);
        break;
      case 'see_screen':
        runTask('Describe what is currently on my screen and help with it.',
            forceForeground: true);
        break;
      case 'pause':
        pauseTask();
        break;
      case 'resume':
        resumeTask();
        break;
      case 'stop':
        stopTask();
        break;
      case 'confirm_continue':
        confirmContinue();
        break;
      case 'takeover_toggle':
        if (event['enabled'] == true && activeRun?.status == 'running') {
          pauseTask();
        }
        break;
      case 'open_foreground':
        final rawPkg = event['app'] as String? ?? '';
        String pkg = rawPkg.isNotEmpty
            ? rawPkg
            : (activeRun?.currentApp.isNotEmpty == true
                ? activeRun!.currentApp
                : '');
        if (pkg.isEmpty) {
          for (final run in history) {
            if (run.currentApp.isNotEmpty) {
              pkg = run.currentApp;
              break;
            }
          }
        }
        if (pkg.isNotEmpty) {
          bridge.launchApp(pkg, 0);
        }
        break;
      case 'shizuku_permission':
      case 'permissions_updated':
        refreshStatus();
        break;
    }
  }

  String _appNameForPackage(String pkg) {
    final trimmed = pkg.trim();
    if (trimmed.isEmpty) return 'app';
    for (final app in installedApps) {
      if (app.packageName == trimmed && app.label.trim().isNotEmpty) {
        return app.label.trim();
      }
    }
    final seg = trimmed.split('.').last;
    if (seg.isEmpty) return trimmed;
    final clean = seg
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .replaceAll(RegExp(r'^desk'), '');
    if (clean.isEmpty) return seg[0].toUpperCase() + seg.substring(1);
    return clean[0].toUpperCase() + clean.substring(1);
  }

  String _friendlyError(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return '';
    final lower = text.toLowerCase();
    if (lower.contains('clientexception') ||
        lower.contains('socketexception') ||
        lower.contains('connection closed') ||
        lower.contains('connection refused') ||
        lower.contains('failed host lookup')) {
      return 'Could not reach API server';
    }
    if (lower.contains('http 401') || lower.contains('unauthorized')) {
      return 'Invalid API key';
    }
    if (lower.contains('http 404')) {
      return 'Model or endpoint not found';
    }
    if (lower.contains('http 429')) {
      return 'API rate limit reached';
    }
    return text;
  }

  String _formatStepForUser(AgentStep step) {
    final detail = step.detail.trim();
    switch (step.action) {
      case 'update_todo':
        return step.detail.isNotEmpty ? step.detail : 'Planning steps';
      case 'retry':
        return step.detail.isNotEmpty ? step.detail : 'Retrying...';
      case 'open_app':
        return 'Opening ${_appNameForPackage(detail)}';
      case 'click':
      case 'tap':
        final parenMatch = RegExp(r'\(([^)]+)\)').firstMatch(detail);
        if (parenMatch != null && parenMatch.group(1)!.trim().isNotEmpty) {
          return parenMatch.group(1)!.trim();
        }
        return 'Tapping screen';
      case 'long_press':
        return 'Pressing and holding';
      case 'swipe':
        return 'Scrolling';
      case 'type':
        return detail.isNotEmpty ? 'Typing "$detail"' : 'Typing';
      case 'key':
        final lower = detail.toLowerCase();
        if (lower.startsWith('back')) return 'Going back';
        if (lower.startsWith('home')) return 'Going home';
        if (lower.startsWith('enter')) return 'Submitting';
        return 'Pressing key';
      case 'wait':
        return 'Waiting';
      case 'batch':
        return 'Running steps';
      case 'note':
        return 'Saved to memory';
      case 'blocked':
        return 'App blocked by access rules';
      case 'confirm':
        return detail.isNotEmpty ? detail : 'Needs confirmation';
      case 'error':
        return _friendlyError(detail);
      case 'done':
        return detail.isNotEmpty ? detail : 'Done';
      default:
        return detail.isNotEmpty ? _friendlyError(detail) : 'Working';
    }
  }

  Future<void> _syncOverlay({
    String? overrideStatus,
    String? overrideStep,
    String? overrideApp,
    String? overrideResult,
  }) async {
    if (!status.overlayRunning) return;
    final run = activeRun;
    final lastStep = run != null && run.steps.isNotEmpty
        ? _formatStepForUser(run.steps.last)
        : (run != null ? 'Looking at screen' : '');
    await bridge.updateOverlay(
      status: overrideStatus ?? run?.status ?? 'idle',
      title: run?.goal ?? 'Luna',
      step: overrideStep ?? lastStep,
      app: overrideApp ?? run?.currentApp ?? '',
      displayId: run != null && run.displayId > 0
          ? run.displayId
          : status.virtualDisplayId,
      confirmPrompt: run?.confirmPrompt ?? '',
      result: overrideResult ?? '',
    );
  }

  void _startPreviewPolling() {
    _previewTimer?.cancel();
    _previewTimer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      _pollPreviewOnce();
    });
  }

  void _stopPreviewPolling() {
    _previewTimer?.cancel();
    _previewTimer = null;
  }

  Future<void> _pollPreviewOnce() async {
    if (status.virtualDisplayId <= 0) return;
    final res = await bridge.captureFrame(
      status.virtualDisplayId,
      quality: 50,
      maxWidth: 360,
    );
    if (res['ok'] == true) {
      final b64 = res['jpegBase64'] as String? ?? '';
      if (b64.isNotEmpty) {
        latestPreviewBytes = base64Decode(b64);
        notifyListeners();
      }
    }
  }
}
