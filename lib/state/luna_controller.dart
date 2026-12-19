import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/luna_models.dart';
import '../models/automation.dart';
import '../services/luna_bridge.dart';
import '../services/jev.dart';
import '../services/luna_storage.dart';
import '../services/openai_agent.dart';

class LunaController extends ChangeNotifier {
  final LunaBridge bridge = LunaBridge();
  final LunaStorage storage = LunaStorage();
  late OpenAiAgent agent;

  DaemonStatus status = const DaemonStatus();
  ApiConfig apiConfig = const ApiConfig();
  JevConfig jev = const JevConfig();
  String preferredMode = 'shizuku';
  bool useBackground = true;
  bool compactDisplay = false;
  int get backgroundDpi => compactDisplay ? 280 : 320;
  bool fastMode = true;
  bool allowAllApps = true;
  Set<String> allowedApps = {};
  List<AppEntry> installedApps = [];
  List<String> memories = [];

  TaskRun? activeRun;
  final List<TaskRun> history = [];
  List<Automation> automations = [];

  bool busy = false;
  bool onboardingDone = true;
  bool initialized = false;
  bool autoSpeak = false;
  bool activationChime = true;
  bool voiceModelsEnabled = false;
  bool voiceInstalled = false;
  int? voiceProgress;
  String? importError;
  bool previewing = false;
  bool speaking = false;
  String? voiceError;
  String? notice;
  String? powerNotice;
  bool settingPower = false;

  bool get needsOnboarding => !onboardingDone;

  StreamSubscription<Map<dynamic, dynamic>>? _eventSub;

  LunaController() {
    agent = OpenAiAgent(bridge);
  }

  Future<void> init() async {
    try {
      await bridge.debugLog();
    } on PlatformException {
      notice = 'Debug log unavailable.';
    }
    onboardingDone = await storage.loadOnboardingDone();
    fastMode = await storage.loadFastMode();
    voiceInstalled = await bridge.voiceInstalled();
    voiceModelsEnabled = await bridge.voiceModels();
    autoSpeak = await bridge.autoSpeak();
    activationChime = await bridge.activationChime();
    apiConfig = await storage.loadApiConfig();
    try {
      jev = await bridge.loadJev();
    } catch (_) {
      notice = 'Couldn’t load Jev. Enter its key again in Model.';
    }
    preferredMode = await storage.loadPreferredMode();
    useBackground = await storage.loadUseBackground();
    compactDisplay = await storage.loadCompact();
    allowAllApps = await storage.loadAllowAllApps();
    allowedApps = await storage.loadAllowedApps();
    memories = await storage.loadMemories();

    _eventSub = bridge.events.listen(_handleNativeEvent);
    await refreshStatus();
    await _restorePersistentStateIfEmpty();
    await _ensureOverlayStarted();
    initialized = true;
    notifyListeners();
    installedApps = await bridge.listInstalledApps();
    await updateAutomations();
  }

  Future<void> requestMicPermission() async {
    await bridge.requestMicPermission();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await refreshStatus();
  }

  Future<Map> debugLog({bool? enabled, bool clear = false}) async {
    final state = await bridge.debugLog(enabled: enabled, clear: clear);
    if (enabled != null) notifyListeners();
    return state;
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

  Future<void> importVoice() async {
    if (voiceProgress != null) return;
    voiceProgress = 0;
    importError = null;
    notifyListeners();
    try {
      if (await bridge.importVoice()) {
        voiceInstalled = await bridge.voiceInstalled();
        voiceModelsEnabled = await bridge.voiceModels();
      }
    } on PlatformException catch (e) {
      importError = e.message ?? 'Could not import the voice pack.';
    } finally {
      voiceProgress = null;
      notifyListeners();
    }
  }

  Future<void> setVoiceModels(bool enabled) async {
    voiceModelsEnabled = await bridge.voiceModels(enabled);
    if (!voiceModelsEnabled) {
      speaking = previewing = false;
      voiceError = null;
    }
    notifyListeners();
  }

  Future<void> setAutoSpeak(bool value) async {
    autoSpeak = await bridge.autoSpeak(value);
    notifyListeners();
  }

  Future<void> setActivationChime(bool value) async {
    activationChime = await bridge.activationChime(value);
    notifyListeners();
  }

  Future<void> togglePreview() async {
    if (!voiceModelsEnabled) return;
    if (previewing) return bridge.stopSpeech();
    previewing = true;
    voiceError = null;
    notifyListeners();
    try {
      voiceError = await bridge.previewVoice();
    } catch (_) {
      voiceError = 'Voice preview failed. Try again.';
    } finally {
      speaking = previewing = false;
      notifyListeners();
    }
  }

  Future<void> completeOnboarding() async {
    onboardingDone = true;
    await storage.saveOnboardingDone(true);
    await _ensureOverlayStarted();
    notifyListeners();
  }

  Future<void> _backupPersistentState() async {
    if (!status.connected) return;
    if (!apiConfig.isConfigured && memories.isEmpty && jev.apiKey.isEmpty) {
      return;
    }
    try {
      final payload = jsonEncode({
        'apiConfig': apiConfig.toJson(),
        'memories': memories,
        'jev': jsonDecode(jev.encode()),
      });
      await bridge.savePersistentConfig(payload);
    } catch (_) {}
  }

  Future<void> _restorePersistentStateIfEmpty() async {
    if (!status.connected) return;
    try {
      final res = await bridge.loadPersistentConfig();
      if (res['ok'] == true) {
        final raw = res['json']?.toString() ?? '';
        if (raw.isNotEmpty) {
          final decoded = jsonDecode(raw) as Map<String, dynamic>;
          if (!apiConfig.isConfigured) {
            final cfgMap = decoded['apiConfig'];
            if (cfgMap is Map) {
              final restored = ApiConfig.fromJson(
                Map<String, dynamic>.from(cfgMap),
              );
              if (restored.isConfigured) {
                apiConfig = restored;
                await storage.saveApiConfig(restored);
                notice = 'Restored saved API settings';
              }
            }
          }
          final mems = decoded['memories'];
          if (mems is List && memories.isEmpty) {
            memories = mems.map((e) => e.toString()).toList();
            await storage.saveMemories(memories);
          }
          final jevMap = decoded['jev'];
          if (jev.apiKey.isEmpty && jevMap is Map) {
            final restored = JevConfig.decode(jsonEncode(jevMap));
            if (restored.apiKey.isNotEmpty) {
              jev = restored;
              await bridge.saveJev(restored);
            }
          }
        }
      }
    } catch (_) {}
    await _backupPersistentState();
  }

  Future<void> _ensureOverlayStarted() async {
    if (status.overlayRunning) return;
    if (status.overlayPermission) {
      await bridge.startOverlay();
      await refreshStatus();
      await _syncOverlay();
    }
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    agent.stop();
    super.dispose();
  }

  void clearNotice() {
    notice = null;
    notifyListeners();
  }

  Future<void> refreshStatus() async {
    status = await bridge.getStatus();
    notifyListeners();
  }

  Future<void> selectBackend(String mode) async {
    if (busy || status.connected || preferredMode == mode) return;
    preferredMode = mode;
    notice = null;
    notifyListeners();
    await storage.savePreferredMode(mode);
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

  Future<void> activateShizuku({bool reconnect = false}) async {
    if (busy) return;
    busy = true;
    notice = null;
    notifyListeners();
    try {
      preferredMode = 'shizuku';
      await storage.savePreferredMode('shizuku');
      await refreshStatus();
      if (!status.shizukuRunning) {
        notice = 'Start Shizuku in its app, then tap Connect.';
        return;
      }
      if (!status.shizukuPermission) {
        if (!reconnect) await requestShizukuPermission();
        return;
      }
      final res = await bridge.startShizuku();
      if (res['ok'] != true) {
        notice = res['error']?.toString() ?? 'Shizuku activation failed';
      } else {
        await storage.setDisconnected(false);
        await refreshStatus();
        if (!reconnect) await _restorePersistentStateIfEmpty();
        await _ensureOverlayStarted();
      }
      await refreshStatus();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> stopDaemon() async {
    await storage.setDisconnected(true);
    await bridge.stopDaemon();
    await refreshStatus();
  }

  Future<void> setDefaultAssistant() async {
    final res = await bridge.setDefaultAssistant();
    if (res['ok'] == true ||
        res['isDefaultAssistant'] == true ||
        await bridge.requestAssistantRole()) {
      notice = 'Skyfall set as default assistant';
    } else {
      notice = res['error']?.toString() ?? 'Failed to set default assistant';
    }
    await refreshStatus();
  }

  Future<void> setPowerButtonTrigger(bool enabled) async {
    if (settingPower) return;
    settingPower = true;
    powerNotice = null;
    notifyListeners();
    try {
      await refreshStatus();
      if (!status.connected && preferredMode == 'shizuku') {
        await activateShizuku();
        if (!status.connected) {
          powerNotice = notice ?? 'Connect Shizuku, then try again.';
          return;
        }
      }
      var res = await bridge.setPowerButtonTrigger(
        enabled,
        restoreWithRoot:
            !enabled && !status.connected && preferredMode == 'root',
      );
      await refreshStatus();
      if (enabled &&
          res['isDefaultAssistant'] == false &&
          !status.isDefaultAssistant &&
          await bridge.requestAssistantRole()) {
        res = await bridge.setPowerButtonTrigger(true);
        await refreshStatus();
      }
      if (res['ok'] != true || status.powerButtonTrigger != enabled) {
        powerNotice =
            res['error']?.toString() ?? 'Check Android’s assistant settings.';
      }
    } on PlatformException {
      powerNotice = 'Could not change Hold Power. Check your connection.';
    } finally {
      settingPower = false;
      notifyListeners();
    }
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
      dpi: backgroundDpi,
    );
    if (res['ok'] != true) {
      notice = res['error']?.toString() ?? 'Virtual display failed';
    }
    await refreshStatus();
    await _syncOverlay();
  }

  Future<void> stopVirtualDisplay() async {
    await bridge.destroyVirtualDisplay();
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
    final targetDisplay = status.virtualDisplayId > 0
        ? status.virtualDisplayId
        : 0;
    final res = await bridge.launchApp(packageName, targetDisplay);
    if (res['ok'] != true) {
      notice = res['stderr']?.toString() ?? 'Launch failed';
    } else {
      notice = 'Launched $packageName on display #$targetDisplay';
    }
    await _syncOverlay(
      overrideStep: 'Running $packageName',
      overrideApp: packageName,
    );
    notifyListeners();
  }

  Future<void> openFloatingCard() async {
    if (!status.overlayPermission) {
      await bridge.requestOverlayPermission();
      return;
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
    await bridge.setOverlayExpanded(true);
  }

  Future<void> toggleOverlay() async {
    await openFloatingCard();
  }

  Future<void> setUseBackground(bool value, {bool compact = false}) async {
    useBackground = value;
    compactDisplay = compact;
    await storage.saveUseBackground(value, compact: compact);
    notifyListeners();
  }

  void setFastMode(bool value) {
    fastMode = value;
    storage.saveFastMode(value);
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

  Future<void> saveJev(JevConfig value) async {
    await bridge.saveJev(value);
    jev = value;
    await _backupPersistentState();
    notifyListeners();
  }

  Future<void> saveApiConfig(ApiConfig cfg) async {
    apiConfig = cfg;
    await storage.saveApiConfig(cfg);
    await _backupPersistentState();
    notifyListeners();
  }

  Future<String> testApiConfig(ApiConfig cfg) async {
    try {
      return await agent.testConnection(cfg);
    } catch (e) {
      return e.toString();
    }
  }

  void newChat() {
    agent.stop();
    agent = OpenAiAgent(bridge);
    activeRun = null;
    bridge.stopSpeech();
    _syncOverlay();
    notifyListeners();
  }

  Future<void> updateAutomations([
    String action = 'list',
    Map<String, dynamic> data = const {},
  ]) async {
    automations = await bridge.automations(action, data);
    notifyListeners();
  }

  Future<void> _onAutomation(String id, int last) async {
    final session = agent;
    String outcome = 'Interrupted';
    String result = '';
    try {
      await refreshStatus();
      await updateAutomations();
      final item = automations
          .where((a) => a.id == id && a.last == last)
          .firstOrNull;
      if (item == null || item.state != 'Running' || agent != session) return;
      if (activeRun != null || busy) {
        outcome = 'Skipped · Skyfall is busy';
      } else if (!status.connected ||
          !status.overlayRunning ||
          !status.overlayPermission) {
        outcome = 'Skipped · Open Skyfall and connect';
      } else if (!apiConfig.isConfigured) {
        outcome = 'Skipped · Set up a model';
      } else if (!useBackground) {
        outcome = 'Skipped · Enable Background display';
      } else {
        final run = await runTask(item.goal, scheduled: true);
        outcome = switch (run?.status) {
          'done' => 'Done',
          'report' => 'Progress report',
          'error' => 'Failed',
          _ => 'Stopped',
        };
        result = run?.status == 'error'
            ? 'Check Recent activity'
            : run?.result ?? '';
      }
    } on Exception {
      outcome = 'Failed';
    } finally {
      await updateAutomations('finish', {
        'id': id,
        'last': last,
        'state': outcome,
        'result': result,
      });
    }
  }

  Future<TaskRun?> runTask(
    String goal, {
    bool forceForeground = false,
    bool scheduled = false,
  }) async {
    final cleanGoal = goal.trim();
    if (cleanGoal.isEmpty) return null;
    if (activeRun != null) {
      if (!scheduled) steerTask(cleanGoal);
      return null;
    }
    if (!status.connected) {
      notice =
          'Open Skyfall and connect ${preferredMode == "root" ? "Root" : "Shizuku"}.';
      notifyListeners();
      await _syncOverlay(overrideStep: notice);
      return null;
    }
    if (!apiConfig.isConfigured) {
      notice = 'Open Models → Main Model to add your API key.';
      notifyListeners();
      await _syncOverlay(overrideStep: notice);
      return null;
    }

    final initial = TaskRun(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      goal: cleanGoal,
      status: 'running',
      displayId: forceForeground || !useBackground ? 0 : -1,
      startedAt: DateTime.now(),
    );
    activeRun = initial;
    bridge.trace(scheduled ? 'scheduled' : 'start', {
      'displayId': initial.displayId,
    });
    notifyListeners();
    final session = agent;
    _syncOverlay();

    final finalRun = await session
        .runTask(
          initialRun: initial,
          scheduled: scheduled,
          jevConfig: () => jev.enabled ? jev : null,
          config: apiConfig,
          useBackgroundDisplay: !forceForeground && useBackground,
          backgroundDpi: backgroundDpi,
          fastMode: fastMode,
          allowAllApps: allowAllApps,
          allowedApps: allowedApps,
          installedApps: installedApps,
          memories: memories,
          callbacks: AgentCallbacks(
            onUpdate: (updated) {
              if (agent != session) return;
              if (const {
                'done',
                'report',
                'error',
                'stopped',
              }.contains(updated.status)) {
                return;
              }
              if (activeRun?.status != updated.status) {
                bridge.trace(updated.status);
              }
              activeRun = updated;
              notifyListeners();
              _syncOverlay();
            },
            onMemoryNote: (note) {
              if (agent == session) addMemory(note);
            },
          ),
        )
        .catchError(
          (Object error) => (activeRun ?? initial).copyWith(
            status: 'error',
            result: 'Couldn’t complete this task. Check the model connection and try again.',
          ),
        );

    if (agent != session) return null;
    activeRun = null;
    if (!scheduled &&
        (finalRun.status == 'done' || finalRun.status == 'report')) {
      session.remember(finalRun);
    } else if (!scheduled) {
      // Keep unfinished work in the chat so "continue" can pick it up.
      final recent = finalRun.steps
          .skip((finalRun.steps.length - 12).clamp(0, finalRun.steps.length))
          .map(_formatStepForUser)
          .join('; ');
      session.remember(
        finalRun.copyWith(
          result:
              'This request ${finalRun.status == 'error' ? 'failed' : 'was stopped'} before finishing. Last steps: ${recent.isEmpty ? 'none' : recent}',
        ),
      );
    }
    history.insert(0, finalRun);
    final finishStatus = finalRun.status;
    bridge.trace(finishStatus, {'step': finalRun.steps.length});
    final shortBadge = switch (finishStatus) {
      'done' => 'Done',
      'report' => 'Progress report',
      'error' => 'Error',
      _ => 'Stopped',
    };
    await _syncOverlay(
      overrideStatus: finishStatus,
      overrideTitle:
          finalRun.steps.where((s) => s.action == 'steer').lastOrNull?.detail ??
          finalRun.goal,
      overrideStep: shortBadge,
      completedRun: finalRun,
      overrideApp: finalRun.currentApp,
      overrideResult: finalRun.result.isNotEmpty
          ? (finishStatus == 'error'
                ? _friendlyError(finalRun.result)
                : finalRun.result)
          : '',
    );
    notifyListeners();
    await refreshStatus();
    return finalRun;
  }

  void pauseTask({bool manual = false}) {
    if (activeRun?.status != 'running') return;
    agent.pause(manual: manual);
    activeRun = activeRun!.copyWith(status: manual ? 'manual' : 'paused');
    notifyListeners();
    _syncOverlay();
  }

  void resumeTask() {
    if (!const {'manual', 'paused'}.contains(activeRun?.status)) return;
    agent.resume();
    if (activeRun != null) {
      activeRun = activeRun!.copyWith(status: 'running');
      notifyListeners();
      _syncOverlay();
    }
  }

  void stopTask() {
    bridge.stopSpeech();
    agent.stop();
  }

  void steerTask(String text) {
    if (activeRun != null) {
      agent.steer(text);
      _syncOverlay(
        overrideStatus: 'running',
        overrideStep: 'Updating plan…',
        overrideTitle: text,
      );
    } else {
      runTask(text);
    }
  }

  void confirmContinue() {
    if (const {'confirm', 'takeover'}.contains(activeRun?.status)) {
      agent.resolveConfirm(true);
    }
  }

  Future<void> _submitFromCard(String text, {bool foreground = false}) async {
    final session = agent;
    await refreshStatus();
    if (!status.connected &&
        preferredMode == 'shizuku' &&
        status.powerButtonTrigger &&
        status.shizukuPermission &&
        !busy &&
        !await storage.disconnected() &&
        session == agent) {
      await _syncOverlay(overrideStep: 'Reconnecting Shizuku…');
      await activateShizuku(reconnect: true);
    }
    if (session == agent) await runTask(text, forceForeground: foreground);
  }

  void _handleNativeEvent(Map<dynamic, dynamic> event) {
    final type = event['type'] as String? ?? '';
    bridge.trace(type);
    switch (type) {
      case 'automation':
        unawaited(_onAutomation(event['id'] as String, event['last'] as int));
        break;
      case 'schedules_changed':
        unawaited(updateAutomations());
        break;
      case 'auto_speak':
        autoSpeak = event['enabled'] == true;
        notifyListeners();
        break;
      case 'voice_import':
        if (voiceProgress != null) {
          voiceProgress = event['percent'] as int;
          notifyListeners();
        }
        break;
      case 'speaking':
        speaking = true;
        notifyListeners();
        break;
      case 'new_task':
        final text = event['text'] as String? ?? '';
        unawaited(_submitFromCard(text));
        break;
      case 'new_chat':
        newChat();
        break;
      case 'steer':
        final text = event['text'] as String? ?? '';
        steerTask(text);
        break;
      case 'see_screen':
        _submitFromCard(
          'Describe what is currently on my screen and help with it.',
          foreground: true,
        );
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
        pauseTask(manual: true);
        break;
      case 'preview_tap':
      case 'preview_swipe':
        final id = event['displayId'] as int;
        final run = activeRun;
        if (run == null ||
            id <= 0 ||
            id != run.displayId ||
            !const {'manual', 'takeover'}.contains(run.status)) {
          break;
        }
        double point(String key) => (event[key] as num).toDouble();
        if (type == 'preview_tap') {
          bridge.tap(id, point('x'), point('y'));
        } else {
          bridge.swipe(
            id,
            point('x1'),
            point('y1'),
            point('x2'),
            point('y2'),
            durationMs: event['durationMs'] as int,
          );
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
        if (event['granted'] == true && preferredMode == 'shizuku') {
          activateShizuku();
        } else {
          notice = 'Allow Skyfall in Shizuku → Authorized applications.';
          refreshStatus();
        }
        break;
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
      case 'navigate':
        return 'Finding $detail';
      case 'update_todo':
        return step.detail.isNotEmpty ? step.detail : 'Planning steps';
      case 'steer':
        return 'Updating plan…';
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
        return 'Needs confirmation';
      case 'clarify':
        return 'Needs your input';
      case 'takeover':
        return 'Your turn';
      case 'error':
        return _friendlyError(detail);
      case 'done':
        return detail.isNotEmpty ? detail : 'Done';
      default:
        return detail.isNotEmpty ? _friendlyError(detail) : 'Working';
    }
  }

  Future<void> _syncOverlay({
    TaskRun? completedRun,
    String? overrideStatus,
    String? overrideTitle,
    String? overrideStep,
    String? overrideApp,
    String? overrideResult,
  }) async {
    final run = activeRun;
    final usage = completedRun ?? run;
    final lastStep = run != null && run.steps.isNotEmpty
        ? _formatStepForUser(run.steps.last)
        : (run != null ? 'Looking at screen' : '');
    await bridge.updateOverlay(
      modelUsage: usage != null && (usage.jevCalls > 0 || jev.enabled)
          ? usage.jevLabel
          : '',
      status: overrideStatus ?? run?.status ?? 'idle',
      title:
          overrideTitle ??
          run?.steps.where((s) => s.action == 'steer').lastOrNull?.detail ??
          run?.goal ??
          'Zenith Skyfall',
      step: overrideStep ?? lastStep,
      app: overrideApp ?? run?.currentApp ?? '',
      displayId: run != null && run.currentApp.isNotEmpty ? run.displayId : -1,
      confirmPrompt: run?.confirmPrompt ?? '',
      result: overrideResult ?? '',
    );
  }
}
