import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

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
    if (connected) {
      return LunaSectionCard(
        child: LunaSettingTile(
          icon: mode == 'shizuku'
              ? FontAwesomeIcons.terminal
              : FontAwesomeIcons.shieldHalved,
          title: backend,
          subtitle: 'Connected',
          trailing: TextButton(
            onPressed: c.busy ? null : c.stopDaemon,
            child: const Text('Disconnect'),
          ),
        ),
      );
    }
    return LunaSectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('App Control', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 2),
          const Text('Lets Skyfall open apps, tap and type for you.'),
          const SizedBox(height: 16),
          _BackendChoices(controller: c),
          const SizedBox(height: 12),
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
    Widget choice(String mode, String label, FaIconData icon) {
      final selected = controller.preferredMode == mode;
      final foreground = selected ? LunaColors.text : LunaColors.muted;
      return Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: OutlinedButton.icon(
          onPressed: controller.busy
              ? null
              : () => controller.selectBackend(mode),
          style: OutlinedButton.styleFrom(
            backgroundColor: selected ? LunaColors.bg : LunaColors.surface,
            foregroundColor: foreground,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
            side: BorderSide(
              color: selected ? LunaColors.text : LunaColors.border,
              width: selected ? 2 : 1.5,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: FaIcon(
            selected ? FontAwesomeIcons.circleCheck : icon,
            size: 20,
          ),
          label: Text(label),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final choices = [
          choice('shizuku', 'Shizuku', FontAwesomeIcons.terminal),
          choice('root', 'Root', FontAwesomeIcons.shieldHalved),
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
