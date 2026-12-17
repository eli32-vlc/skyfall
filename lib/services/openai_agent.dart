import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/luna_models.dart';
import 'luna_bridge.dart';

class AgentCallbacks {
  final void Function(TaskRun run) onUpdate;
  final void Function(String note) onMemoryNote;

  const AgentCallbacks({
    required this.onUpdate,
    required this.onMemoryNote,
  });
}

class OpenAiAgent {
  final LunaBridge bridge;
  http.Client _client = http.Client();

  bool _stopped = false;
  bool _paused = false;
  Completer<void>? _resumeCompleter;
  Completer<bool>? _confirmCompleter;
  final List<String> _steerQueue = [];
  bool _interruptCurrentRequest = false;

  OpenAiAgent(this.bridge);

  bool get isPaused => _paused;

  void pause() {
    _paused = true;
    _resumeCompleter ??= Completer<void>();
  }

  void resume() {
    _paused = false;
    final c = _resumeCompleter;
    _resumeCompleter = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  void stop() {
    _stopped = true;
    _interruptCurrentRequest = true;
    _abortInFlightHttp();
    resume();
    resolveConfirm(false);
  }

  void steer(String instruction) {
    _steerQueue.add(instruction);
    _interruptCurrentRequest = true;
    _abortInFlightHttp();
    if (_paused) resume();
  }

  void resolveConfirm(bool proceed) {
    final c = _confirmCompleter;
    _confirmCompleter = null;
    if (c != null && !c.isCompleted) c.complete(proceed);
  }

  void _abortInFlightHttp() {
    try {
      _client.close();
    } catch (_) {}
    _client = http.Client();
  }

  Future<String> testConnection(ApiConfig config) async {
    if (!config.isConfigured) {
      return 'Missing Base URL, API Key, or Model';
    }
    final uri = _chatCompletionsUri(config.baseUrl);
    final res = await _client
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer ${config.apiKey.trim()}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': config.effectiveVisionModel,
            'messages': [
              {'role': 'user', 'content': 'Reply with OK.'},
            ],
            'max_tokens': 8,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return 'OK (${res.statusCode})';
    }
    return 'HTTP ${res.statusCode}: ${_truncate(res.body, 140)}';
  }

  Future<TaskRun> runTask({
    required TaskRun initialRun,
    required ApiConfig config,
    required bool useBackgroundDisplay,
    required bool fastMode,
    required bool allowAllApps,
    required Set<String> allowedApps,
    required List<AppEntry> installedApps,
    required List<String> memories,
    required AgentCallbacks callbacks,
  }) async {
    _stopped = false;
    _paused = false;
    _steerQueue.clear();
    _interruptCurrentRequest = false;

    var run = initialRun;
    final steps = List<AgentStep>.from(run.steps);
    List<Map<String, String>> todos = [];

    void emit(TaskRun next) {
      run = next;
      callbacks.onUpdate(run);
    }

    int targetDisplayId = run.displayId;
    if (useBackgroundDisplay && targetDisplayId <= 0) {
      final status = await bridge.getStatus();
      if (status.virtualDisplayId > 0) {
        targetDisplayId = status.virtualDisplayId;
      } else {
        final vd = await bridge.createVirtualDisplay(
          width: 720,
          height: 1280,
          dpi: 320,
        );
        if (vd['ok'] == true && (vd['displayId'] as num?) != null) {
          targetDisplayId = (vd['displayId'] as num).toInt();
        } else {
          targetDisplayId = 0;
        }
      }
      emit(run.copyWith(displayId: targetDisplayId));
    }

    final appIndexText = installedApps
        .where((a) => allowAllApps || allowedApps.contains(a.packageName))
        .take(80)
        .map((a) => '${a.label}=${a.packageName}')
        .join(', ');

    final history = <String>[];
    int stepNum = 0;
    bool usingBackgroundApp = false;

    while (!_stopped) {
      if (_paused) {
        emit(run.copyWith(status: 'paused'));
        _resumeCompleter ??= Completer<void>();
        await _resumeCompleter!.future;
        if (_stopped) break;
        emit(run.copyWith(status: 'running'));
      }

      _interruptCurrentRequest = false;

      // See the user's current screen by default on the first turn; switch to background display once an app is opened there
      final captureDisplayId =
          (useBackgroundDisplay && usingBackgroundApp && targetDisplayId > 0)
              ? targetDisplayId
              : 0;
      var frame = await bridge.captureFrame(
        captureDisplayId,
        quality: fastMode ? 62 : 78,
        maxWidth: fastMode ? 540 : 720,
        grid: true,
      );

      if (frame['ok'] != true) {
        final errMsg = frame['error']?.toString() ?? 'unknown capture error';
        if (captureDisplayId > 0) {
          // Background display may still be rendering or invalid; fall back to main display and inform the model
          history.add(
            'SYSTEM_NOTE: Background display $captureDisplayId had no frame ($errMsg). Falling back to main display 0 so you can wait, reopen the app, or choose another action.',
          );
          frame = await bridge.captureFrame(
            0,
            quality: fastMode ? 62 : 78,
            maxWidth: fastMode ? 540 : 720,
            grid: true,
          );
        }
        if (frame['ok'] != true) {
          // Never hard-fail the task on capture error — let the model see the error and decide what to do next
          history.add(
            'SYSTEM_NOTE: Screen capture failed (${frame['error'] ?? errMsg}). No screenshot is attached for this turn; decide whether to wait, reopen the app, use a key action, or ask the user.',
          );
        }
      }

      final jpegB64 = frame['jpegBase64'] as String? ?? '';
      final srcW = (frame['sourceWidth'] as num?)?.toInt() ?? 720;
      final srcH = (frame['sourceHeight'] as num?)?.toInt() ?? 1280;

      // Always fetch the accessibility tree on display 0 for exact [cx, cy] grounding
      String uiSummary = '';
      if (captureDisplayId == 0) {
        try {
          final ui = await bridge.dumpUi(0).timeout(const Duration(seconds: 3));
          final nodes = ui['nodes'] as List<dynamic>? ?? const [];
          if (nodes.isNotEmpty) {
            uiSummary = nodes
                .take(45)
                .map((n) {
                  final m = n as Map<dynamic, dynamic>;
                  final label = (m['text'] as String? ?? '').isNotEmpty
                      ? m['text']
                      : (m['desc'] as String? ?? '');
                  final flags = [
                    if (m['clickable'] == true) 'click',
                    if (m['editable'] == true) 'edit',
                  ].join(',');
                  return '$label[${m['cx']},${m['cy']}${flags.isNotEmpty ? '|$flags' : ''}]';
                })
                .join('; ');
          }
        } catch (_) {}
      }

      final steerNotes = List<String>.from(_steerQueue);
      _steerQueue.clear();
      for (final s in steerNotes) {
        history.add('USER_STEER: $s');
      }

      Map<String, dynamic>? plan;
      Object? lastApiError;
      const maxApiRetries = 40;
      for (int attempt = 1; attempt <= maxApiRetries; attempt++) {
        if (_stopped || _interruptCurrentRequest) break;
        try {
          plan = await _callModel(
            config: config,
            goal: run.goal,
            screenW: srcW,
            screenH: srcH,
            jpegBase64: jpegB64,
            uiSummary: uiSummary,
            appIndexText: appIndexText,
            memories: memories,
            history: history,
            todos: todos,
            fastMode: fastMode,
          );
          break;
        } catch (e) {
          lastApiError = e;
          if (_stopped || _interruptCurrentRequest) break;
          if (attempt < maxApiRetries) {
            final delayMs = (400 * attempt).clamp(400, 3000);
            emit(run.copyWith(
              steps: [
                ...steps,
                AgentStep(
                  index: stepNum,
                  action: 'retry',
                  detail: 'Retrying ($attempt/$maxApiRetries)...',
                  timestamp: DateTime.now(),
                ),
              ],
            ));
            await Future<void>.delayed(Duration(milliseconds: delayMs));
          }
        }
      }

      if (_stopped) break;
      if (_interruptCurrentRequest) continue;
      if (plan == null) {
        final errRun = run.copyWith(
          status: 'error',
          result: lastApiError?.toString() ?? 'API request failed after $maxApiRetries retries',
          steps: steps,
        );
        emit(errRun);
        return errRun;
      }

      // Support single action OR Skydive-style batched micro-actions in one turn
      final rawActions = plan['actions'] as List<dynamic>?;
      final List<Map<String, dynamic>> actionList = rawActions != null && rawActions.isNotEmpty
          ? rawActions.map((e) => Map<String, dynamic>.from(e as Map)).toList()
          : [plan];

      // Check if we can execute a pure input batch in one daemon round-trip
      final canNativeBatch = actionList.length > 1 &&
          actionList.every((a) {
            final t = a['action'] as String? ?? '';
            return t == 'click' ||
                t == 'long_press' ||
                t == 'swipe' ||
                t == 'type' ||
                t == 'key' ||
                t == 'wait';
          });

      if (canNativeBatch) {
        stepNum++;
        final batchPayload = actionList.map((a) {
          final t = a['action'] as String;
          if (t == 'key') {
            return {'type': 'key', 'keyCode': _resolveKeyCode(a['key'])};
          }
          return {'type': t, ...a};
        }).toList();
        final summary = actionList
            .map((a) => '${a['action']}(${a['label'] ?? a['text'] ?? ''})')
            .join(' -> ');
        steps.add(AgentStep(
          index: stepNum,
          action: 'batch',
          detail: summary,
          timestamp: DateTime.now(),
        ));
        history.add('STEP $stepNum: batch $summary');
        emit(run.copyWith(steps: List.from(steps)));
        await bridge.daemonCall('batch', {
          'displayId': targetDisplayId,
          'actions': batchPayload,
        });
        await Future<void>.delayed(Duration(milliseconds: fastMode ? 180 : 350));
        continue;
      }

      bool finished = false;
      for (final act in actionList) {
        if (_stopped || _interruptCurrentRequest) break;
        final type = (act['action'] as String? ?? '').toLowerCase();
        final reason = act['reason'] as String? ?? '';
        stepNum++;

        switch (type) {
          case 'update_todo':
            final rawItems = act['items'] as List<dynamic>? ?? const [];
            final nextTodos = <Map<String, String>>[];
            for (int idx = 0; idx < rawItems.length; idx++) {
              final item = rawItems[idx];
              if (item is Map) {
                final task = (item['task'] ?? item['title'] ?? item['text'] ?? '')
                    .toString()
                    .trim();
                if (task.isEmpty) continue;
                final st = (item['status'] ?? 'pending').toString().trim();
                final id = (item['id'] ?? '${idx + 1}').toString();
                nextTodos.add({'id': id, 'task': task, 'status': st});
              } else if (item is String && item.trim().isNotEmpty) {
                nextTodos.add({
                  'id': '${idx + 1}',
                  'task': item.trim(),
                  'status': idx == 0 ? 'in_progress' : 'pending',
                });
              }
            }
            if (nextTodos.isNotEmpty) {
              todos = nextTodos;
              final active = nextTodos.firstWhere(
                (t) => t['status'] == 'in_progress',
                orElse: () => nextTodos.firstWhere(
                  (t) => t['status'] == 'pending',
                  orElse: () => nextTodos.last,
                ),
              );
              steps.add(AgentStep(
                index: stepNum,
                action: 'update_todo',
                detail: active['task'] ?? 'Planning steps',
                timestamp: DateTime.now(),
              ));
              history.add('STEP $stepNum: todo updated (${nextTodos.length} items)');
              emit(run.copyWith(steps: List.from(steps)));
            }
            break;

          case 'open_app':
            final pkg = act['package'] as String? ?? '';
            if (pkg.isEmpty) break;
            if (!allowAllApps && !allowedApps.contains(pkg)) {
              steps.add(AgentStep(
                index: stepNum,
                action: 'blocked',
                detail: '$pkg not in allowlist',
                timestamp: DateTime.now(),
                ok: false,
              ));
              history.add('BLOCKED: $pkg is not allowed');
              emit(run.copyWith(steps: List.from(steps)));
              break;
            }
            steps.add(AgentStep(
              index: stepNum,
              action: 'open_app',
              detail: pkg,
              timestamp: DateTime.now(),
            ));
            history.add('STEP $stepNum: open_app $pkg');
            emit(run.copyWith(currentApp: pkg, steps: List.from(steps)));
            if (useBackgroundDisplay && targetDisplayId > 0) {
              usingBackgroundApp = true;
            }
            await bridge.launchApp(pkg, targetDisplayId);
            await Future<void>.delayed(Duration(milliseconds: fastMode ? 450 : 800));
            break;

          case 'click':
          case 'tap':
            final x = _toDouble(act['x']);
            final y = _toDouble(act['y']);
            if (x == null || y == null) break;
            steps.add(AgentStep(
              index: stepNum,
              action: 'click',
              detail: '${x.toInt()}, ${y.toInt()} ${reason.isNotEmpty ? "($reason)" : ""}'.trim(),
              timestamp: DateTime.now(),
            ));
            history.add('STEP $stepNum: click ($x,$y) $reason');
            emit(run.copyWith(steps: List.from(steps)));
            await bridge.tap(targetDisplayId, x, y);
            await Future<void>.delayed(Duration(milliseconds: fastMode ? 180 : 350));
            break;

          case 'long_press':
            final x = _toDouble(act['x']);
            final y = _toDouble(act['y']);
            if (x == null || y == null) break;
            final dur = _toDouble(act['durationMs'])?.toInt() ?? 550;
            steps.add(AgentStep(
              index: stepNum,
              action: 'long_press',
              detail: '${x.toInt()}, ${y.toInt()}',
              timestamp: DateTime.now(),
            ));
            history.add('STEP $stepNum: long_press ($x,$y)');
            emit(run.copyWith(steps: List.from(steps)));
            await bridge.longPress(targetDisplayId, x, y, durationMs: dur);
            await Future<void>.delayed(Duration(milliseconds: fastMode ? 180 : 350));
            break;

          case 'swipe':
            final x1 = _toDouble(act['x1']);
            final y1 = _toDouble(act['y1']);
            final x2 = _toDouble(act['x2']);
            final y2 = _toDouble(act['y2']);
            if (x1 == null || y1 == null || x2 == null || y2 == null) break;
            final dur = _toDouble(act['durationMs'])?.toInt() ?? (fastMode ? 180 : 320);
            steps.add(AgentStep(
              index: stepNum,
              action: 'swipe',
              detail: '${x1.toInt()},${y1.toInt()} -> ${x2.toInt()},${y2.toInt()}',
              timestamp: DateTime.now(),
            ));
            history.add('STEP $stepNum: swipe ($x1,$y1)->($x2,$y2)');
            emit(run.copyWith(steps: List.from(steps)));
            await bridge.swipe(targetDisplayId, x1, y1, x2, y2, durationMs: dur);
            await Future<void>.delayed(Duration(milliseconds: fastMode ? 180 : 350));
            break;

          case 'type':
          case 'text':
            final text = act['text'] as String? ?? '';
            steps.add(AgentStep(
              index: stepNum,
              action: 'type',
              detail: text,
              timestamp: DateTime.now(),
            ));
            history.add('STEP $stepNum: type "$text"');
            emit(run.copyWith(steps: List.from(steps)));
            await bridge.text(targetDisplayId, text);
            await Future<void>.delayed(Duration(milliseconds: fastMode ? 150 : 300));
            break;

          case 'key':
          case 'back':
          case 'home':
          case 'enter':
            final code = type == 'key'
                ? _resolveKeyCode(act['key'])
                : _resolveKeyCode(type);
            steps.add(AgentStep(
              index: stepNum,
              action: 'key',
              detail: '${act['key'] ?? type} ($code)',
              timestamp: DateTime.now(),
            ));
            history.add('STEP $stepNum: key $code');
            emit(run.copyWith(steps: List.from(steps)));
            await bridge.key(targetDisplayId, code);
            await Future<void>.delayed(Duration(milliseconds: fastMode ? 180 : 350));
            break;

          case 'wait':
            final ms = ((act['ms'] as num?)?.toInt() ?? 1000).clamp(100, 10000);
            steps.add(AgentStep(
              index: stepNum,
              action: 'wait',
              detail: '${ms}ms',
              timestamp: DateTime.now(),
            ));
            emit(run.copyWith(steps: List.from(steps)));
            await Future<void>.delayed(Duration(milliseconds: ms));
            break;

          case 'take_notes':
            final note = act['note'] as String? ?? '';
            if (note.isNotEmpty) {
              callbacks.onMemoryNote(note);
              steps.add(AgentStep(
                index: stepNum,
                action: 'note',
                detail: note,
                timestamp: DateTime.now(),
              ));
              history.add('NOTE: $note');
              emit(run.copyWith(steps: List.from(steps)));
            }
            break;

          case 'request_takeover':
          case 'confirm':
            final prompt = (act['prompt'] as String?)?.trim().isNotEmpty == true
                ? (act['prompt'] as String).trim()
                : (reason.isNotEmpty ? reason : 'Confirm sensitive action');
            steps.add(AgentStep(
              index: stepNum,
              action: 'confirm',
              detail: prompt,
              timestamp: DateTime.now(),
            ));
            emit(run.copyWith(
              status: 'confirm',
              confirmPrompt: prompt,
              steps: List.from(steps),
            ));
            _confirmCompleter = Completer<bool>();
            final proceed = await _confirmCompleter!.future;
            if (!proceed || _stopped) {
              _stopped = true;
              break;
            }
            history.add('USER_CONFIRMED: $prompt');
            emit(run.copyWith(status: 'running', confirmPrompt: ''));
            break;

          case 'done':
            final summary = act['result'] as String? ?? reason;
            steps.add(AgentStep(
              index: stepNum,
              action: 'done',
              detail: summary,
              timestamp: DateTime.now(),
            ));
            final doneRun = run.copyWith(
              status: 'done',
              result: summary,
              steps: List.from(steps),
            );
            emit(doneRun);
            finished = true;
            break;

          default:
            history.add('UNKNOWN_ACTION: $type');
            break;
        }
        if (finished) return run;
      }
    }

    final stoppedRun = run.copyWith(status: 'stopped', steps: steps);
    emit(stoppedRun);
    return stoppedRun;
  }

  Future<Map<String, dynamic>> _callModel({
    required ApiConfig config,
    required String goal,
    required int screenW,
    required int screenH,
    required String jpegBase64,
    required String uiSummary,
    required String appIndexText,
    required List<String> memories,
    required List<String> history,
    required List<Map<String, String>> todos,
    required bool fastMode,
  }) async {
    final uri = _chatCompletionsUri(config.baseUrl);
    final sysPrompt = StringBuffer()
      ..writeln(
          'You are Luna, a fast Android phone automation agent. Use tool calls (or valid JSON) to act.')
      ..writeln('Screen size: ${screenW}x$screenH pixels.')
      ..writeln('Coordinate grounding (CRITICAL):')
      ..writeln(
          '- The screenshot has a cyan pixel coordinate grid drawn directly on it (top edge = X pixels, left edge = Y pixels, in exact ${screenW}x$screenH coordinates).')
      ..writeln(
          '- Whenever UI nodes (accessibility tree) are provided below, prefer their exact center [cx, cy] coordinates; otherwise read exact (x, y) from the cyan coordinate grid lines on the image.')
      ..writeln('Workflow (Strict, minimal steps):')
      ..writeln(
          '1. Start by calling update_todo to plan concise steps (you may pair update_todo with your first action).')
      ..writeln(
          '2. Take ONE verified UI action per turn so you see the updated screen before clicking again. Only batch click+type when tapping a visible text field and typing into it.')
      ..writeln(
          '3. STOP IMMEDIATELY and call done as soon as the user goal is achieved. Never perform extra unsolicited actions or keep clicking after the goal is complete.')
      ..writeln('Actions:')
      ..writeln('- {"action":"update_todo","items":[{"id":"1","task":"...","status":"in_progress|pending|done|skipped"}]}')
      ..writeln('- {"action":"open_app","package":"com.example.app"}')
      ..writeln('- {"action":"click","x":360,"y":640,"reason":"short"}')
      ..writeln('- {"action":"long_press","x":360,"y":640,"durationMs":550}')
      ..writeln('- {"action":"swipe","x1":360,"y1":900,"x2":360,"y2":300,"durationMs":180}')
      ..writeln('- {"action":"type","text":"hello"}')
      ..writeln('- {"action":"key","key":"back|home|enter|delete"}')
      ..writeln('- {"action":"wait","ms":500}')
      ..writeln('- {"action":"take_notes","note":"fact to remember"}')
      ..writeln(
          '- {"action":"request_takeover","prompt":"why user must confirm or take over"} (REQUIRED before payments, logins, passwords, or destructive actions)')
      ..writeln('- {"action":"done","result":"concise final answer"}');

    if (memories.isNotEmpty) {
      sysPrompt.writeln('User memory: ${memories.join(" | ")}');
    }
    if (appIndexText.isNotEmpty) {
      sysPrompt.writeln('Installed apps: $appIndexText');
    }
    if (config.systemPrompt.trim().isNotEmpty) {
      sysPrompt.writeln(config.systemPrompt.trim());
    }

    final userText = StringBuffer()..writeln('Goal: $goal');
    if (todos.isEmpty) {
      userText.writeln('Current todo list: (empty — call update_todo first to plan steps)');
    } else {
      userText.writeln('Current todo list:');
      for (final t in todos) {
        userText.writeln('- [${t['status']}] ${t['id']}: ${t['task']}');
      }
    }
    if (history.isNotEmpty) {
      userText.writeln('Recent steps:\n${history.take(12).join("\n")}');
    }
    if (uiSummary.isNotEmpty) {
      userText.writeln('UI nodes: $uiSummary');
    }

    final content = <Map<String, dynamic>>[
      {'type': 'text', 'text': userText.toString()},
    ];
    if (jpegBase64.isNotEmpty) {
      content.add({
        'type': 'image_url',
        'image_url': {
          'url': 'data:image/jpeg;base64,$jpegBase64',
          'detail': fastMode ? 'low' : 'auto',
        },
      });
    }

    final payload = <String, dynamic>{
      'model': config.effectiveVisionModel,
      'temperature': 0.1,
      'tools': _toolDefinitions,
      'tool_choice': 'auto',
      'messages': [
        {'role': 'system', 'content': sysPrompt.toString()},
        {'role': 'user', 'content': content},
      ],
    };

    var res = await _client.post(
      uri,
      headers: {
        'Authorization': 'Bearer ${config.apiKey.trim()}',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    );

    // Fallback for endpoints/models that reject `tools` or `temperature`
    if (res.statusCode == 400 &&
        (res.body.toLowerCase().contains('tool') ||
            res.body.toLowerCase().contains('temperature'))) {
      final fallbackPayload = <String, dynamic>{
        'model': config.effectiveVisionModel,
        'messages': payload['messages'],
      };
      res = await _client.post(
        uri,
        headers: {
          'Authorization': 'Bearer ${config.apiKey.trim()}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(fallbackPayload),
      );
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('API ${res.statusCode}: ${_truncate(res.body, 180)}');
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) {
      throw Exception('Empty choices from API');
    }
    final msg = (choices.first as Map<String, dynamic>)['message']
        as Map<String, dynamic>;
    return parseAssistantMessage(msg);
  }

  /// Parses an OpenAI-compatible assistant message supporting:
  /// - Standard `tool_calls` (single or parallel multi-action)
  /// - `reasoning_content` / `reasoning` (DeepSeek, Qwen, Kimi, o-series)
  /// - `<think>...</think>` tags inside `content`
  /// - Multi-part array `content` or raw JSON `content`
  Map<String, dynamic> parseAssistantMessage(Map<String, dynamic> msg) {
    final reasoning = (msg['reasoning_content'] as String? ??
            msg['reasoning'] as String? ??
            '')
        .trim();

    final toolCalls = msg['tool_calls'] as List<dynamic>?;
    if (toolCalls != null && toolCalls.isNotEmpty) {
      final parsedActions = <Map<String, dynamic>>[];
      for (final rawCall in toolCalls) {
        if (rawCall is! Map) continue;
        final fn = rawCall['function'];
        if (fn is! Map) continue;
        final name = (fn['name'] as String? ?? '').trim();
        if (name.isEmpty) continue;
        Map<String, dynamic> args = {};
        final rawArgs = fn['arguments'];
        if (rawArgs is String && rawArgs.trim().isNotEmpty) {
          try {
            final d = jsonDecode(rawArgs);
            if (d is Map) args = Map<String, dynamic>.from(d);
          } catch (_) {}
        } else if (rawArgs is Map) {
          args = Map<String, dynamic>.from(rawArgs);
        }
        parsedActions.add({'action': name, ...args});
      }
      if (parsedActions.length == 1) {
        return {
          ...parsedActions.first,
          if (reasoning.isNotEmpty) '_reasoning': reasoning,
        };
      }
      if (parsedActions.length > 1) {
        return {
          'actions': parsedActions,
          if (reasoning.isNotEmpty) '_reasoning': reasoning,
        };
      }
    }

    String rawText = '';
    final rawContent = msg['content'];
    if (rawContent is String) {
      rawText = rawContent;
    } else if (rawContent is List) {
      rawText = rawContent
          .whereType<Map>()
          .where((p) => p['type'] == 'text' || p['text'] is String)
          .map((p) => p['text']?.toString() ?? '')
          .join('\n');
    }

    // Strip inline <think>...</think> blocks from reasoning models before JSON extraction
    final withoutThink = rawText
        .replaceAll(RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false), '')
        .trim();

    if (withoutThink.isEmpty && reasoning.isNotEmpty) {
      return {'action': 'done', 'result': _truncate(reasoning, 220)};
    }
    return _extractJson(withoutThink);
  }

  static final List<Map<String, dynamic>> _toolDefinitions = [
    _tool(
      'update_todo',
      'Create or revise the dynamic todo list for the current goal. Call this first to plan steps, and update it whenever steps finish or the plan changes.',
      {
        'items': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'id': {'type': 'string'},
              'task': {'type': 'string'},
              'status': {
                'type': 'string',
                'enum': ['pending', 'in_progress', 'done', 'skipped'],
              },
            },
            'required': ['task', 'status'],
          },
        },
      },
      ['items'],
    ),
    _tool('open_app', 'Launch an installed Android app by package name', {
      'package': {'type': 'string', 'description': 'Android package name'},
    }, ['package']),
    _tool('click', 'Tap at pixel coordinates (x, y)', {
      'x': {'type': 'number'},
      'y': {'type': 'number'},
      'reason': {'type': 'string', 'description': 'Short human-readable label'},
    }, ['x', 'y']),
    _tool('long_press', 'Long press at pixel coordinates (x, y)', {
      'x': {'type': 'number'},
      'y': {'type': 'number'},
      'durationMs': {'type': 'integer'},
    }, ['x', 'y']),
    _tool('swipe', 'Swipe from (x1, y1) to (x2, y2)', {
      'x1': {'type': 'number'},
      'y1': {'type': 'number'},
      'x2': {'type': 'number'},
      'y2': {'type': 'number'},
      'durationMs': {'type': 'integer'},
    }, ['x1', 'y1', 'x2', 'y2']),
    _tool('type', 'Type text into the focused input field', {
      'text': {'type': 'string'},
    }, ['text']),
    _tool('key', 'Send an Android key event', {
      'key': {
        'type': 'string',
        'enum': ['back', 'home', 'enter', 'delete', 'recents'],
      },
    }, ['key']),
    _tool(
      'wait',
      'Wait for an app launch, page load, or animation to finish before taking the next action (100-10000 ms).',
      {
        'ms': {'type': 'integer'},
      },
      ['ms'],
    ),
    _tool('take_notes', 'Save a persistent user preference or note to memory', {
      'note': {'type': 'string'},
    }, ['note']),
    _tool('request_takeover', 'Ask user to confirm or take over before payments, logins, passwords, or destructive actions', {
      'prompt': {'type': 'string'},
    }, ['prompt']),
    _tool('done', 'Finish the task and give a concise final answer', {
      'result': {'type': 'string'},
    }, ['result']),
  ];

  static Map<String, dynamic> _tool(
    String name,
    String description,
    Map<String, dynamic> properties,
    List<String> required,
  ) =>
      {
        'type': 'function',
        'function': {
          'name': name,
          'description': description,
          'parameters': {
            'type': 'object',
            'properties': properties,
            'required': required,
          },
        },
      };

  Map<String, dynamic> _extractJson(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .replaceAll(RegExp(r'```$', multiLine: true), '')
        .trim();
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start >= 0 && end > start) {
      try {
        return jsonDecode(cleaned.substring(start, end + 1))
            as Map<String, dynamic>;
      } catch (_) {}
    }
    return {'action': 'done', 'result': cleaned};
  }

  int _resolveKeyCode(dynamic key) {
    if (key is int) return key;
    switch ((key?.toString() ?? '').toLowerCase()) {
      case 'home':
        return 3;
      case 'back':
        return 4;
      case 'enter':
        return 66;
      case 'delete':
      case 'backspace':
        return 67;
      case 'recents':
      case 'app_switch':
        return 187;
      default:
        return int.tryParse(key?.toString() ?? '') ?? 4;
    }
  }

  double? _toDouble(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.trim());
    return null;
  }

  Uri _chatCompletionsUri(String baseUrl) {
    var clean = baseUrl.trim();
    if (clean.endsWith('/')) clean = clean.substring(0, clean.length - 1);
    if (clean.endsWith('/chat/completions')) return Uri.parse(clean);
    return Uri.parse('$clean/chat/completions');
  }

  String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}...';
}
