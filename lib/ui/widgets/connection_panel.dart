import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import 'luna_components.dart';

class ConnectionPanel extends StatelessWidget {
  final LunaController controller;
  const ConnectionPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final connected = c.status.connected;
    final mode = connected ? c.status.activeMode : c.preferredMode;
    final backend = mode == 'shizuku' ? 'Shizuku' : 'Root';
    return LunaSectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                connected ? backend : 'App Control',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              LunaStatusPill(
                label: connected
                    ? 'Connected'
                    : c.busy
                    ? 'Connecting'
                    : 'Offline',
                active: connected,
              ),
            ],
          ),
          if (!connected) ...[
            const SizedBox(height: 16),
            _BackendChoices(controller: c),
          ],
          const SizedBox(height: 12),
          if (connected)
            OutlinedButton(
              onPressed: c.busy ? null : c.stopDaemon,
              child: const Text('Disconnect'),
            )
          else
            FilledButton(
              onPressed: c.busy
                  ? null
                  : mode == 'shizuku'
                  ? c.activateShizuku
                  : c.activateRoot,
              child: Text(c.busy ? 'Connecting…' : 'Connect $backend'),
            ),
          if ((c.notice ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Semantics(liveRegion: true, child: Text(c.notice!)),
          ],
        ],
      ),
    );
  }
}

class _BackendChoices extends StatelessWidget {
  final LunaController controller;
  const _BackendChoices({required this.controller});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget choice(String mode, String label, IconData icon) {
      final selected = controller.preferredMode == mode;
      final foreground = selected
          ? scheme.onPrimaryContainer
          : LunaColors.muted;
      return Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: OutlinedButton.icon(
          onPressed: controller.busy
              ? null
              : () => controller.selectBackend(mode),
          style: OutlinedButton.styleFrom(
            backgroundColor: selected
                ? scheme.primaryContainer
                : scheme.surfaceContainerLowest,
            foregroundColor: foreground,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
            side: BorderSide(
              color: selected ? scheme.primary : LunaColors.border,
              width: 1.5,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: Icon(selected ? LucideIcons.circleCheck : icon, size: 20),
          label: Text(label),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final choices = [
          choice('shizuku', 'Shizuku', LucideIcons.terminal),
          choice('root', 'Root', LucideIcons.shield),
        ];
        if (box.maxWidth <
            14 * MediaQuery.textScalerOf(context).scale(16) + 36) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: choices,
          );
        }
        return Row(
          spacing: 12,
          children: [for (final child in choices) Expanded(child: child)],
        );
      },
    );
  }
}
