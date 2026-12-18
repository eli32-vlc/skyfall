import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../models/automation.dart';
import '../../state/luna_controller.dart';
import '../widgets/luna_components.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _repeat(int mask) => switch (mask) {
  127 => 'Every day',
  31 => 'Weekdays',
  96 => 'Weekends',
  _ => [
    for (var i = 0; i < 7; i++)
      if (mask & (1 << i) != 0) _days[i],
  ].join(', '),
};

TimeOfDay _time(int minute) =>
    TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

class AutomationsScreen extends StatelessWidget {
  final LunaController controller;
  const AutomationsScreen({super.key, required this.controller});

  Future<void> _change(
    BuildContext context,
    String action,
    Map<String, dynamic> data,
  ) async {
    try {
      await controller.updateAutomations(action, data);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t update automation. Try again.'),
          ),
        );
      }
    }
  }

  Future<void> _edit(BuildContext context, [Automation? task]) async {
    final values = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => _Editor(task: task)),
    );
    if (values == null || !context.mounted) return;
    await _change(
      context,
      values['remove'] == true ? 'remove' : 'save',
      values,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Automations')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => LunaResponsiveBody(
          children: [
            FilledButton.icon(
              onPressed: () => _edit(context),
              icon: const FaIcon(FontAwesomeIcons.plus, size: 18),
              label: const Text('New Automation'),
            ),
            const SizedBox(height: 16),
            for (final task in controller.automations) ...[
              _card(context, task),
              const SizedBox(height: 12),
            ],
            Text(
              'Use Background or Compact and keep Skyfall connected. Android may delay runs to save battery.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(BuildContext context, Automation task) {
    final running = task.state == 'Running';
    final last = DateTime.fromMillisecondsSinceEpoch(task.last);
    final date = MaterialLocalizations.of(context).formatShortDate(last);
    final time = TimeOfDay.fromDateTime(last).format(context);
    return LunaSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            onTap: running ? null : () => _edit(context, task),
            title: Text(
              task.goal,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${_time(task.minute).format(context)} · ${_repeat(task.days)}',
            ),
            trailing: Switch(
              value: task.enabled,
              onChanged: (value) =>
                  _change(context, 'save', task.toggle(value)),
            ),
          ),
          if (task.last != 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '${task.state} · $date, $time',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (task.result.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SelectableText(task.result),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: running
                    ? controller.openFloatingCard
                    : controller.activeRun != null
                    ? null
                    : () => _change(context, 'run', {'id': task.id}),
                icon: FaIcon(
                  running
                      ? FontAwesomeIcons.arrowUpRightFromSquare
                      : FontAwesomeIcons.play,
                  size: 16,
                ),
                label: Text(running ? 'View Task' : 'Run Now'),
              ),
              IconButton(
                tooltip: 'Edit',
                icon: const FaIcon(FontAwesomeIcons.pen, size: 18),
                onPressed: running ? null : () => _edit(context, task),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  final Automation? task;
  const _Editor({this.task});
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late String goal = widget.task?.goal ?? '';
  late int days = widget.task?.days ?? 127;
  late TimeOfDay time = _time(widget.task?.minute ?? 540);

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete automation?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      Navigator.pop(context, <String, dynamic>{
        'remove': true,
        'id': widget.task!.id,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.task == null ? 'New Automation' : 'Edit Automation'),
        actions: [
          if (widget.task != null)
            IconButton(
              onPressed: _delete,
              tooltip: 'Delete',
              icon: const FaIcon(FontAwesomeIcons.trashCan),
            ),
        ],
      ),
      body: LunaResponsiveBody(
        children: [
          TextFormField(
            initialValue: goal,
            onChanged: (value) => setState(() => goal = value),
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(
              labelText: 'Task',
              hintText: 'Check my calendar for today’s meetings',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
          LunaSectionCard(
            child: LunaSettingTile(
              icon: FontAwesomeIcons.clock,
              title: time.format(context),
              subtitle: 'Local Time',
              onTap: () async {
                final selected = await showTimePicker(
                  context: context,
                  initialTime: time,
                );
                if (mounted && selected != null) {
                  setState(() => time = selected);
                }
              },
            ),
          ),
          const SizedBox(height: 16),
          LunaSectionLabel(
            days == 0 ? 'Choose at least one day' : _repeat(days),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < 7; i++)
                FilterChip(
                  label: Text(_days[i]),
                  showCheckmark: false,
                  selected: days & (1 << i) != 0,
                  onSelected: (_) => setState(() => days ^= 1 << i),
                ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: goal.trim().isEmpty || days == 0
                ? null
                : () => Navigator.pop(context, <String, dynamic>{
                    if (widget.task != null) 'id': widget.task!.id,
                    'goal': goal.trim(),
                    'minute': time.hour * 60 + time.minute,
                    'days': days,
                    'enabled': widget.task?.enabled ?? true,
                  }),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
