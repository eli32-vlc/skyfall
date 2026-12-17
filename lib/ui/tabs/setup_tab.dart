import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../screens/app_access_screen.dart';
import '../widgets/luna_components.dart';

class SetupTab extends StatelessWidget {
  final LunaController controller;
  const SetupTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final running = c.status.connected;
    final mode = c.preferredMode;
    final scheme = Theme.of(context).colorScheme;

    return LunaResponsiveBody(
      children: [
        LunaSectionCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    mode == 'shizuku' ? LucideIcons.terminal : LucideIcons.shield,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Engine',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  LunaStatusPill(
                    label: running
                        ? '${c.status.activeMode == 'shizuku' ? 'Shizuku' : 'Root'} active'
                        : 'Inactive',
                    active: running,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'shizuku', label: Text('Shizuku')),
                    ButtonSegment(value: 'root', label: Text('Root')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (sel) {
                    c.preferredMode = sel.first;
                    c.storage.savePreferredMode(sel.first);
                    c.refreshStatus();
                  },
                ),
              ),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: SizedBox(
                  key: ValueKey('${running}_${c.busy}'),
                  width: double.infinity,
                  child: running
                      ? FilledButton.tonal(
                          onPressed: c.busy ? null : () => c.stopDaemon(),
                          child: const Text('Stop engine'),
                        )
                      : FilledButton(
                          onPressed: c.busy
                              ? null
                              : () => mode == 'shizuku'
                                  ? c.activateShizuku()
                                  : c.activateRoot(),
                          child: Text(c.busy ? 'Connecting...' : 'Enable engine'),
                        ),
                ),
              ),
              if ((c.notice ?? '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  c.notice!,
                  style: const TextStyle(fontSize: 13, color: LunaColors.muted),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        LunaSectionCard(
          child: Column(
            children: [
              if (!c.status.overlayPermission) ...[
                LunaSettingTile(
                  icon: LucideIcons.layers,
                  title: 'Draw over apps',
                  subtitle: 'Required to summon Luna anywhere',
                  trailing: FilledButton.tonal(
                    onPressed: () => c.bridge.requestOverlayPermission(),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Allow'),
                  ),
                ),
                const Divider(indent: 56),
              ],
              LunaSettingTile(
                icon: LucideIcons.mic,
                title: 'Default assistant',
                subtitle: c.status.isDefaultAssistant ? 'Active' : 'Not set',
                trailing: c.status.isDefaultAssistant
                    ? const Icon(
                        LucideIcons.check,
                        size: 18,
                        color: LunaColors.green,
                      )
                    : FilledButton.tonal(
                        onPressed: () => c.setDefaultAssistant(),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Set'),
                      ),
              ),
              const Divider(indent: 56),
              LunaToggleTile(
                icon: LucideIcons.power,
                title: 'Power button long-press',
                subtitle: 'Hold Power to summon Luna',
                value: c.status.powerButtonTrigger,
                onChanged: (v) => c.setPowerButtonTrigger(v),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: LucideIcons.layoutGrid,
                title: 'App access',
                subtitle: c.allowAllApps
                    ? 'All apps'
                    : '${c.allowedApps.length} selected',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AppAccessScreen(controller: c),
                  ),
                ),
              ),
              const Divider(indent: 56),
              LunaToggleTile(
                icon: LucideIcons.monitorSmartphone,
                title: 'Background display',
                subtitle: 'Run apps on virtual screen',
                value: c.useBackground,
                onChanged: (v) => c.setUseBackground(v),
              ),
              const Divider(indent: 56),
              LunaToggleTile(
                icon: LucideIcons.zap,
                title: 'Low-latency mode',
                subtitle: 'Smaller frames and batched actions',
                value: c.fastMode,
                onChanged: (v) => c.setFastMode(v),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: LucideIcons.shieldCheck,
                title: 'Permissions',
                subtitle: 'Overlay, mic, notifications, and assistant',
                onTap: () => c.openPermissionsOnboarding(),
              ),
            ],
          ),
        ),
        if (c.history.isNotEmpty) ...[
          const SizedBox(height: 16),
          const LunaSectionLabel('Recent'),
          LunaSectionCard(
            child: Column(
              children: [
                for (int i = 0; i < c.history.take(5).length; i++) ...[
                  if (i > 0) const Divider(indent: 16),
                  ListTile(
                    title: Text(
                      c.history[i].goal,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: c.history[i].result.isNotEmpty
                        ? Text(
                            c.history[i].result,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: LunaColors.muted,
                            ),
                          )
                        : null,
                    trailing: LunaStatusPill(
                      label: switch (c.history[i].status) {
                        'done' => 'Done',
                        'stopped' => 'Stopped',
                        'error' => 'Failed',
                        'running' => 'Running',
                        'paused' => 'Paused',
                        _ => c.history[i].status,
                      },
                      active: c.history[i].status == 'done' ||
                          c.history[i].status == 'running',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
