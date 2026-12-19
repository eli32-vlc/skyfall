class ApiConfig {
  final String baseUrl;
  final String apiKey;
  final String model;
  final String visionModel;
  final String systemPrompt;

  /// Sent as `reasoning_effort` (empty means the provider default).
  final String reasoningEffort;

  const ApiConfig({
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
    this.visionModel = '',
    this.systemPrompt = '',
    this.reasoningEffort = '',
  });

  String get effectiveVisionModel =>
      visionModel.trim().isNotEmpty ? visionModel.trim() : model.trim();

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      effectiveVisionModel.isNotEmpty;

  ApiConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    String? visionModel,
    String? systemPrompt,
    String? reasoningEffort,
  }) {
    return ApiConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      visionModel: visionModel ?? this.visionModel,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
    );
  }

  Map<String, dynamic> toJson() => {
    'baseUrl': baseUrl,
    'apiKey': apiKey,
    'model': model,
    'visionModel': visionModel,
    'systemPrompt': systemPrompt,
    'reasoningEffort': reasoningEffort,
  };

  factory ApiConfig.fromJson(Map<String, dynamic> json) => ApiConfig(
    baseUrl: json['baseUrl'] as String? ?? '',
    apiKey: json['apiKey'] as String? ?? '',
    model: json['model'] as String? ?? '',
    visionModel: json['visionModel'] as String? ?? '',
    systemPrompt: json['systemPrompt'] as String? ?? '',
    reasoningEffort: json['reasoningEffort'] as String? ?? '',
  );
}

class DaemonStatus {
  final String activeMode; // root | shizuku | none
  final bool connected;
  final int uid;
  final int virtualDisplayId;
  final int virtualWidth;
  final int virtualHeight;
  final bool rootAvailable;
  final bool shizukuRunning;
  final bool shizukuPermission;
  final bool overlayPermission;
  final bool overlayRunning;
  final bool isDefaultAssistant;
  final bool powerButtonTrigger;
  final bool askLunaIcon;
  final bool supportsVolumeShortcut;
  final bool micPermission;
  final bool notificationPermission;

  const DaemonStatus({
    this.activeMode = 'none',
    this.connected = false,
    this.uid = -1,
    this.virtualDisplayId = -1,
    this.virtualWidth = 0,
    this.virtualHeight = 0,
    this.rootAvailable = false,
    this.shizukuRunning = false,
    this.shizukuPermission = false,
    this.overlayPermission = false,
    this.overlayRunning = false,
    this.isDefaultAssistant = false,
    this.powerButtonTrigger = false,
    this.askLunaIcon = false,
    this.supportsVolumeShortcut = false,
    this.micPermission = false,
    this.notificationPermission = false,
  });

  factory DaemonStatus.fromMap(Map<dynamic, dynamic> map) => DaemonStatus(
    activeMode: map['activeMode'] as String? ?? 'none',
    connected: map['connected'] as bool? ?? false,
    uid: (map['uid'] as num?)?.toInt() ?? -1,
    virtualDisplayId: (map['virtualDisplayId'] as num?)?.toInt() ?? -1,
    virtualWidth: (map['virtualWidth'] as num?)?.toInt() ?? 0,
    virtualHeight: (map['virtualHeight'] as num?)?.toInt() ?? 0,
    rootAvailable: map['rootAvailable'] as bool? ?? false,
    shizukuRunning: map['shizukuRunning'] as bool? ?? false,
    shizukuPermission: map['shizukuPermission'] as bool? ?? false,
    overlayPermission: map['overlayPermission'] as bool? ?? false,
    overlayRunning: map['overlayRunning'] as bool? ?? false,
    isDefaultAssistant: map['isDefaultAssistant'] as bool? ?? false,
    powerButtonTrigger: map['powerButtonTrigger'] as bool? ?? false,
    askLunaIcon: map['askLunaIcon'] == true,
    supportsVolumeShortcut: map['supportsVolumeShortcut'] == true,
    micPermission: map['micPermission'] as bool? ?? false,
    notificationPermission: map['notificationPermission'] as bool? ?? false,
  );
}

class AgentStep {
  final int index;
  final String action;
  final String detail;
  final DateTime timestamp;
  final bool ok;

  const AgentStep({
    required this.index,
    required this.action,
    required this.detail,
    required this.timestamp,
    this.ok = true,
  });
}

class TaskRun {
  final int jevCalls;
  final int jevDecisions;
  final bool jevActive;
  final String jevSelection;

  /// Goal contract the Jev subagent is executing, if any.
  final String jevGoal;
  final int jevSteps;
  final int jevBudget;
  final double jevConfidence;

  String get jevLabel {
    if (jevActive && status == 'running') {
      return jevSelection.isNotEmpty ? jevSelection : 'Jev deciding…';
    }
    if (jevGoal.isNotEmpty) {
      final budget = jevBudget > 0 ? '/$jevBudget' : '';
      return 'Jev $jevSteps$budget steps';
    }
    if (jevSelection.isNotEmpty && status == 'running') return jevSelection;
    if (jevCalls == 0) return 'Main model only';
    if (jevDecisions == 0) return 'Main model · Jev fallback';
    final count = '$jevDecisions Jev decision${jevDecisions == 1 ? '' : 's'}';
    return jevDecisions == jevCalls ? count : '$count · Fallback used';
  }

  final String id;
  final String goal;
  final String status; // running | paused | confirm | done | stopped | error
  final int displayId;
  final String currentApp;
  final String confirmPrompt;
  final String result;
  final List<AgentStep> steps;
  final DateTime startedAt;

  const TaskRun({
    this.jevCalls = 0,
    this.jevDecisions = 0,
    this.jevActive = false,
    this.jevSelection = '',
    this.jevGoal = '',
    this.jevSteps = 0,
    this.jevBudget = 0,
    this.jevConfidence = 0,
    required this.id,
    required this.goal,
    required this.status,
    required this.displayId,
    this.currentApp = '',
    this.confirmPrompt = '',
    this.result = '',
    this.steps = const [],
    required this.startedAt,
  });

  TaskRun copyWith({
    int? jevCalls,
    int? jevDecisions,
    bool? jevActive,
    String? jevSelection,
    String? jevGoal,
    int? jevSteps,
    int? jevBudget,
    double? jevConfidence,
    String? status,
    int? displayId,
    String? currentApp,
    String? confirmPrompt,
    String? result,
    List<AgentStep>? steps,
  }) {
    return TaskRun(
      jevCalls: jevCalls ?? this.jevCalls,
      jevDecisions: jevDecisions ?? this.jevDecisions,
      jevActive: jevActive ?? this.jevActive,
      jevSelection: jevSelection ?? this.jevSelection,
      jevGoal: jevGoal ?? this.jevGoal,
      jevSteps: jevSteps ?? this.jevSteps,
      jevBudget: jevBudget ?? this.jevBudget,
      jevConfidence: jevConfidence ?? this.jevConfidence,
      id: id,
      goal: goal,
      status: status ?? this.status,
      displayId: displayId ?? this.displayId,
      currentApp: currentApp ?? this.currentApp,
      confirmPrompt: confirmPrompt ?? this.confirmPrompt,
      result: result ?? this.result,
      steps: steps ?? this.steps,
      startedAt: startedAt,
    );
  }
}

class AppEntry {
  final String packageName;
  final String label;

  const AppEntry({required this.packageName, required this.label});
}
