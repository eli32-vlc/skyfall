import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../state/luna_controller.dart';
import 'luna_theme.dart';
import 'widgets/luna_components.dart';

class PermissionsOnboardingScreen extends StatelessWidget {
  final LunaController controller;
  const PermissionsOnboardingScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final st = c.status;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LunaResponsiveBody(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                children: [
                  const Text(
                    'Set up Luna',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.4,
                      color: LunaColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose what Luna can access. You can change this later in Setup.',
                    style: TextStyle(fontSize: 14, color: LunaColors.muted),
                  ),
                  const SizedBox(height: 20),
                  LunaSectionCard(
                    child: Column(
                      children: [
                        _PermRow(
                          icon: LucideIcons.layers,
                          title: 'Draw over apps',
                          subtitle: 'Show Luna over your current app',
                          granted: st.overlayPermission,
                          actionLabel: 'Allow',
                          onAction: () => c.bridge.requestOverlayPermission(),
                        ),
                        if (c.voiceModelsEnabled) ...[
                          const Divider(indent: 56),
                          _PermRow(
                            icon: LucideIcons.mic,
                            title: 'Microphone',
                            subtitle: 'Transcribe English on this device',
                            granted: st.micPermission,
                            actionLabel: 'Allow',
                            onAction: () => c.requestMicPermission(),
                          ),
                        ],
                        const Divider(indent: 56),
                        _PermRow(
                          icon: LucideIcons.bell,
                          title: 'Notifications',
                          subtitle: 'Return to a running task',
                          granted: st.notificationPermission,
                          actionLabel: 'Allow',
                          onAction: () => c.requestNotificationPermission(),
                        ),
                        const Divider(indent: 56),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(value: 'shizuku', label: Text('Shizuku')),
                                ButtonSegment(value: 'root', label: Text('Root')),
                              ],
                              selected: {c.preferredMode},
                              onSelectionChanged: (s) {
                                c.preferredMode = s.first;
                                c.storage.savePreferredMode(s.first);
                                c.refreshStatus();
                              },
                            ),
                          ),
                        ),
                        _PermRow(
                          icon: LucideIcons.terminal,
                          title: 'Engine access',
                          subtitle: st.connected
                              ? '${st.activeMode == 'shizuku' ? 'Shizuku' : 'Root'} connected'
                              : c.preferredMode == 'shizuku'
                                  ? 'Connect via Shizuku (no root required)'
                                  : 'Connect via Root (su)',
                          granted: st.connected,
                          actionLabel: 'Connect',
                          onAction: () => c.preferredMode == 'shizuku'
                              ? c.activateShizuku()
                              : c.activateRoot(),
                        ),
                        const Divider(indent: 56),
                        _PermRow(
                          icon: LucideIcons.sparkles,
                          title: 'Default assistant',
                          subtitle: 'Open Luna with a gesture',
                          granted: st.isDefaultAssistant,
                          actionLabel: 'Set',
                          onAction: () => c.setDefaultAssistant(),
                        ),
                      ],
                    ),
                  ),
                  if ((c.notice ?? '').isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      c.notice!,
                      style: const TextStyle(fontSize: 13, color: LunaColors.muted),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => c.completeOnboarding(),
                  child: const Text('Continue'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool granted;
  final String actionLabel;
  final VoidCallback onAction;

  const _PermRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return LunaSettingTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: granted
            ? const Icon(
                LucideIcons.circleCheck,
                key: ValueKey('granted'),
                size: 20,
                color: LunaColors.green,
              )
            : FilledButton.tonal(
                key: const ValueKey('action'),
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(actionLabel),
              ),
      ),
    );
  }
}
