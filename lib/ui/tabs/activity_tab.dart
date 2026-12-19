import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../models/luna_models.dart';
import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../widgets/luna_components.dart';

/// Chat-style workspace: write a request, watch the live run, and see the Jev
/// subagent work without opening the floating card.
class ActivityTab extends StatefulWidget {
  final LunaController controller;
  const ActivityTab({super.key, required this.controller});

  @override
  State<ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<ActivityTab> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  Timer? _clock;

  LunaController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && c.activeRun != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    unawaited(c.runTask(text));
    setState(() {});
  }

  void _example(String text) {
    _input.text = text;
    _send();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final run = c.activeRun;
        return Column(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (run != null)
                        _LiveTask(controller: c, run: run)
                      else
                        _EmptyState(onExample: _example),
                      if (c.history.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        const LunaSectionLabel('Recent Tasks'),
                        for (final item in c.history.take(8)) ...[
                          _HistoryCard(item: item),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
            _Composer(
              controller: _input,
              focusNode: _focus,
              onSend: _send,
              ready: c.status.connected && c.apiConfig.isConfigured,
              hint: !c.status.connected
                  ? 'Connect Shizuku or Root to send requests.'
                  : !c.apiConfig.isConfigured
                  ? 'Add a model under Models to send requests.'
                  : null,
              openCard: c.openFloatingCard,
            ),
          ],
        );
      },
    );
  }
}

String _statusLabel(String status) => switch (status) {
  'running' => 'Working',
  'paused' => 'Paused',
  'manual' => 'Your Turn',
  'confirm' => 'Needs Approval',
  'takeover' => 'Your Turn',
  'done' => 'Done',
  'report' => 'Progress Report',
  'error' => 'Failed',
  _ => 'Stopped',
};

FaIconData _stepIcon(String action) => switch (action) {
  'open_app' => FontAwesomeIcons.squareArrowUpRight,
  'click' || 'tap' => FontAwesomeIcons.handPointer,
  'long_press' => FontAwesomeIcons.handPointer,
  'swipe' => FontAwesomeIcons.arrowsUpDown,
  'type' => FontAwesomeIcons.keyboard,
  'key' => FontAwesomeIcons.arrowLeft,
  'wait' => FontAwesomeIcons.hourglassHalf,
  'navigate' => FontAwesomeIcons.route,
  'jev_goal' => FontAwesomeIcons.bolt,
  'note' => FontAwesomeIcons.bookmark,
  'confirm' => FontAwesomeIcons.shieldHalved,
  'clarify' || 'takeover' => FontAwesomeIcons.userShield,
  'blocked' => FontAwesomeIcons.ban,
  'steer' => FontAwesomeIcons.penToSquare,
  'done' => FontAwesomeIcons.circleCheck,
  _ => FontAwesomeIcons.circleDot,
};

class _LiveTask extends StatelessWidget {
  final LunaController controller;
  final TaskRun run;

  const _LiveTask({required this.controller, required this.run});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final steer = run.steps.where((s) => s.action == 'steer').lastOrNull;
    final goal = steer?.detail ?? run.goal;
    final active = const {'running', 'paused', 'manual'}.contains(run.status);
    final elapsed = DateTime.now().difference(run.startedAt);
    final minutes = elapsed.inMinutes;
    final seconds = elapsed.inSeconds.remainder(60);
    final steps = run.steps.skip(
      (run.steps.length - 8).clamp(0, run.steps.length),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            LunaStatusPill(label: _statusLabel(run.status), active: active),
            const Spacer(),
            Text(
              '$minutes:${seconds.toString().padLeft(2, '0')}',
              style: theme.bodyMedium?.copyWith(fontFeatures: lunaFigures),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(goal, style: theme.headlineMedium?.copyWith(fontSize: 26)),
        if (run.currentApp.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(controller.appNameFor(run.currentApp), style: theme.bodyMedium),
        ],
        if (run.jevGoal.isNotEmpty) ...[
          const SizedBox(height: 16),
          _JevCard(run: run),
        ],
        if (run.status == 'confirm' || run.status == 'takeover') ...[
          const SizedBox(height: 16),
          LunaSectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  run.confirmPrompt.isEmpty
                      ? 'Skyfall needs your approval to continue.'
                      : run.confirmPrompt,
                  style: theme.bodyLarge,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: controller.stopTask,
                        child: const Text('Stop'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: controller.confirmContinue,
                        child: Text(
                          run.status == 'takeover' ? 'I’m Done' : 'Allow',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (steps.isNotEmpty)
          LunaSectionCard(
            child: Column(
              children: [
                for (final (index, step) in steps.indexed) ...[
                  if (index > 0) const Divider(indent: 52, endIndent: 16),
                  ListTile(
                    dense: true,
                    leading: FaIcon(
                      _stepIcon(step.action),
                      size: 16,
                      color: step.ok ? LunaColors.muted : LunaColors.red,
                    ),
                    title: Text(
                      controller.describeStep(step),
                      style: theme.bodyLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (const {'running', 'paused', 'manual'}.contains(run.status))
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: run.status == 'running'
                      ? () => controller.pauseTask()
                      : controller.resumeTask,
                  icon: FaIcon(
                    run.status == 'running'
                        ? FontAwesomeIcons.pause
                        : FontAwesomeIcons.play,
                    size: 16,
                  ),
                  label: Text(run.status == 'running' ? 'Pause' : 'Resume'),
                ),
              )
            else
              const Spacer(),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: controller.stopTask,
                icon: const FaIcon(FontAwesomeIcons.stop, size: 16),
                label: const Text('Stop'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _JevCard extends StatelessWidget {
  final TaskRun run;
  const _JevCard({required this.run});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final progress = run.jevBudget <= 0
        ? null
        : (run.jevSteps / run.jevBudget).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: LunaColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: run.jevActive ? LunaColors.seed : LunaColors.border,
          width: run.jevActive ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const FaIcon(
                FontAwesomeIcons.bolt,
                size: 16,
                color: LunaColors.seed,
              ),
              const SizedBox(width: 8),
              Text('Jev Subagent', style: theme.titleMedium),
              const Spacer(),
              Text(
                run.jevBudget > 0
                    ? '${run.jevSteps}/${run.jevBudget}'
                    : '${run.jevSteps}',
                style: theme.bodyMedium?.copyWith(fontFeatures: lunaFigures),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(run.jevGoal, style: theme.bodyMedium),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: progress, minHeight: 6),
          ),
          if (run.jevSelection.isNotEmpty) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: Text(run.jevSelection, style: theme.bodyLarge),
            ),
          ],
          if (run.jevConfidence > 0) ...[
            const SizedBox(height: 4),
            Text(
              'Certainty ${(run.jevConfidence * 100).round()}%'
              '${run.jevDecisions > 0 ? ' · ${run.jevDecisions} decision${run.jevDecisions == 1 ? '' : 's'}' : ''}',
              style: theme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final void Function(String text) onExample;
  const _EmptyState({required this.onExample});

  static const _examples = [
    'Set a 7:00 alarm for tomorrow',
    'Text Sam that I’m running late',
    'Turn on battery saver',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What should Skyfall do?', style: theme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Skyfall works in the background display while you keep using your phone. '
            'In Runner mode, Jev does the tapping and the main model checks the result.',
            style: theme.bodyLarge,
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final example in _examples)
                ActionChip(
                  label: Text(example),
                  avatar: const FaIcon(
                    FontAwesomeIcons.wandMagicSparkles,
                    size: 14,
                  ),
                  onPressed: () => onExample(example),
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              const FaIcon(
                FontAwesomeIcons.layerGroup,
                size: 15,
                color: LunaColors.muted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Prefer the floating card? Open it any time and keep chatting there.',
                  style: theme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final TaskRun item;
  const _HistoryCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final active = item.status == 'done';
    final steps = item.steps.where((s) => s.action != 'update_todo').length;
    return LunaSectionCard(
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(item.goal, style: theme.bodyLarge),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              LunaStatusPill(label: _statusLabel(item.status), active: active),
              Text(
                '$steps step${steps == 1 ? '' : 's'}',
                style: theme.bodySmall?.copyWith(fontFeatures: lunaFigures),
              ),
            ],
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedAlignment: AlignmentDirectional.centerStart,
        children: [
          SelectableText(
            item.result.isEmpty ? 'No result recorded.' : item.result,
            style: theme.bodyLarge,
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;
  final bool ready;
  final String? hint;
  final VoidCallback openCard;

  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.onSend,
    required this.ready,
    required this.hint,
    required this.openCard,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hint != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    hint!,
                    style: theme.bodySmall?.copyWith(color: LunaColors.red),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      focusNode: focusNode,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => onSend(),
                      decoration: InputDecoration(
                        hintText: ready
                            ? 'Ask Skyfall to do something'
                            : 'Write the request',
                        fillColor: LunaColors.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: onSend,
                    tooltip: 'Send',
                    icon: const FaIcon(FontAwesomeIcons.arrowUp, size: 18),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: openCard,
                    tooltip: 'Open floating card',
                    icon: const FaIcon(
                      FontAwesomeIcons.arrowUpRightFromSquare,
                      size: 18,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
