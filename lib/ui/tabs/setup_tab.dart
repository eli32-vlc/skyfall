import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../screens/app_access_screen.dart';
import '../screens/automations_screen.dart';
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
                    mode == 'shizuku'
                        ? LucideIcons.terminal
                        : LucideIcons.shield,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'App control',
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
                          child: const Text('Disconnect'),
                        )
                      : FilledButton(
                          onPressed: c.busy
                              ? null
                              : () => mode == 'shizuku'
                                    ? c.activateShizuku()
                                    : c.activateRoot(),
                          child: Text(
                            c.busy
                                ? 'Connecting…'
                                : mode == 'root'
                                ? 'Connect Root'
                                : 'Connect Shizuku',
                          ),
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
          child: LunaSettingTile(
            icon: LucideIcons.calendarClock,
            title: 'Automations',
            subtitle: c.automations.isEmpty
                ? 'Schedule a recurring task'
                : '${c.automations.where((a) => a.enabled).length} enabled',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AutomationsScreen(controller: c)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const LunaSectionLabel('Voice'),
        LunaSectionCard(
          child: Column(
            children: [
              if (c.voiceProgress case final int progress) ...[
                LunaSettingTile(
                  icon: LucideIcons.packageOpen,
                  title: 'Importing English voice · $progress%',
                  subtitle: 'Checking model files',
                ),
                LinearProgressIndicator(value: progress / 100),
              ] else if (!c.voiceInstalled)
                LunaSettingTile(
                  icon: LucideIcons.fileArchive,
                  title: 'Import voice pack',
                  subtitle: c.importError ??
                      'Choose the Luna Voice ZIP for offline speech and dictation. Chat and automation work without it.',
                  trailing: FilledButton.tonal(
                    onPressed: c.importVoice,
                    child: const Text('Import'),
                  ),
                  onTap: c.importVoice,
                )
              else
                LunaToggleTile(
                  icon: LucideIcons.cpu,
                  title: 'On-device models',
                  subtitle: c.voiceModelsEnabled
                      ? 'English voice pack installed · 328 MB'
                      : 'Installed · Voice off',
                  value: c.voiceModelsEnabled,
                  onChanged: c.setVoiceModels,
                ),
              if (c.voiceModelsEnabled) ...[
                const Divider(indent: 56),
                LunaSettingTile(
                  icon: LucideIcons.audioLines,
                  title: 'Pocket TTS',
                  subtitle:
                      c.voiceError ??
                      (c.previewing
                          ? (c.speaking ? 'Playing preview' : 'Preparing voice…')
                          : 'English · On device'),
                  trailing: FilledButton.tonal(
                    onPressed: c.togglePreview,
                    child: Text(c.previewing ? 'Stop' : 'Preview'),
                  ),
                ),
                const Divider(indent: 56),
                LunaToggleTile(
                  icon: LucideIcons.volume2,
                  title: 'Read replies aloud',
                  subtitle: 'When the card is open',
                  value: c.autoSpeak,
                  onChanged: c.setAutoSpeak,
                ),
                const Divider(indent: 56),
                LunaSettingTile(
                  icon: LucideIcons.mic,
                  title: 'Moonshine v2',
                  subtitle: c.status.micPermission
                      ? 'English · Sends when you pause'
                      : 'Allow microphone access',
                  onTap: c.status.micPermission
                      ? c.bridge.appSettings
                      : c.requestMicPermission,
                  trailing: c.status.micPermission
                      ? null
                      : TextButton(
                          onPressed: c.bridge.appSettings,
                          child: const Text('Settings'),
                        ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        const LunaSectionLabel('Open Luna'),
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
                icon: LucideIcons.messageCircle,
                title: 'Default assistant',
                onTap: c.openAssistantSettings,
                subtitle: c.status.isDefaultAssistant
                    ? 'Swipe from a bottom corner or hold Home'
                    : 'Use Android’s assistant gesture',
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
              IgnorePointer(
                ignoring: c.settingPower,
                child: LunaToggleTile(
                  icon: LucideIcons.power,
                  title: 'Hold Power',
                  subtitle: c.settingPower
                      ? 'Checking Android settings…'
                      : c.powerNotice ??
                          (c.status.powerButtonTrigger
                              ? 'Set to Luna · Hold Power to try it'
                              : 'Use Luna as the power button assistant'),
                  value: c.status.powerButtonTrigger,
                  onChanged: c.setPowerButtonTrigger,
                ),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: LucideIcons.panelsTopLeft,
                title: 'Quick Settings tile',
                subtitle: 'Open Luna from the shade',
                onTap: () async {
                  final added = await c.bridge.addTile();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        added ? 'Luna is in Quick Settings' : 'Edit Quick Settings and drag Luna into your tiles.',
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const LunaSectionLabel('Tasks and privacy'),
        LunaSectionCard(
          child: Column(
            children: [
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
                subtitle: 'Open apps inside the floating card',
                value: c.useBackground,
                onChanged: (v) => c.setUseBackground(v),
              ),
              const Divider(indent: 56),
              LunaToggleTile(
                icon: LucideIcons.zap,
                title: 'Fast mode',
                subtitle: c.jev.enabled ? 'Jev available for navigation' : 'Smaller screenshots',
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
                    onTap: () {
                      final item = c.history[i];
                      showModalBottomSheet<void>(
                        context: context,
                        showDragHandle: true,
                        useSafeArea: true,
                        builder: (_) => SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
                          child: SelectionArea(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.goal,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  item.result.isEmpty ? 'Stopped' : item.result,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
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
                        'report' => 'Report',
                        'stopped' => 'Stopped',
                        'error' => 'Failed',
                        'running' => 'Running',
                        'paused' => 'Paused',
                        _ => c.history[i].status,
                      },
                      active:
                          c.history[i].status == 'done' ||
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
