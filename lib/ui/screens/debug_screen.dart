import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../state/luna_controller.dart';
import '../widgets/luna_components.dart';

class DebugScreen extends StatefulWidget {
  final LunaController controller;
  const DebugScreen({super.key, required this.controller});

  @override
  State<DebugScreen> createState() => _DebugScreenState();
}

class _DebugScreenState extends State<DebugScreen> {
  bool busy = false;
  int? bytes;
  String? message;

  @override
  void initState() {
    super.initState();
    update();
  }

  Future<void> update({
    bool? enabled,
    bool clear = false,
    bool export = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (export && await widget.controller.bridge.exportLog()) {
        message = 'Log saved.';
      }
      final state = await widget.controller.debugLog(
        enabled: enabled,
        clear: clear,
      );
      bytes = state['bytes'] as int?;
      if (state['failed'] == true) {
        message = 'Some events could not be saved. Check available storage.';
      }
    } on PlatformException catch (error) {
      message = error.message ?? 'Could not access the log.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> clearLog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Debug Log?'),
        content: const Text(
          'This deletes all saved events in Luna. Exported copies stay where you saved them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await update(clear: true);
  }

  @override
  Widget build(BuildContext context) {
    final empty = (bytes ?? 0) == 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Debug Mode')),
      body: LunaResponsiveBody(
        children: [
          LunaSectionCard(
            child: LunaToggleTile(
              icon: FontAwesomeIcons.bug,
              title: 'Log Agent Activity',
              subtitle: 'Save actions, coordinates, request times and outcomes on this device.',
              value: widget.controller.bridge.debugging,
              onChanged: busy ? null : (value) => update(enabled: value),
            ),
          ),
          const SizedBox(height: 20),
          const LunaSectionLabel('Local Log'),
          LunaSectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        bytes == null
                            ? 'Checking Size'
                            : '${(bytes! / 1000).ceil()} KB of 8 MB',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      onPressed: busy ? null : () => update(),
                      tooltip: 'Refresh',
                      icon: const FaIcon(FontAwesomeIcons.arrowsRotate),
                    ),
                  ],
                ),
                LinearProgressIndicator(value: (bytes ?? 0) / 8000000),
                const SizedBox(height: 16),
                const Text(
                  'Oldest events are removed first. Logs exclude screenshots, messages, typed text and API keys.',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  icon: const FaIcon(FontAwesomeIcons.download),
                  label: const Text('Export Log'),
                  onPressed: busy || empty ? null : () => update(export: true),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const FaIcon(FontAwesomeIcons.trashCan),
                  label: const Text('Clear Log'),
                  onPressed: busy || empty ? null : clearLog,
                ),
              ],
            ),
          ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Semantics(liveRegion: true, child: Text(message!)),
            ),
        ],
      ),
    );
  }
}
