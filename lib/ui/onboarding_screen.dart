import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../state/luna_controller.dart';
import 'luna_theme.dart';

class PermissionsOnboardingScreen extends StatelessWidget {
  final LunaController controller;
  const PermissionsOnboardingScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final st = c.status;
    final scheme = Theme.of(context).colorScheme;
    final engineReady = st.connected;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Set up Luna',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.4,
                    ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Grant permissions so Luna can run in the background and listen when summoned.',
                style: TextStyle(fontSize: 14, color: LunaColors.muted),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: ListView(
                  children: [
                    _PermissionCard(
                      icon: LucideIcons.layers,
                      title: 'Draw over apps',
                      subtitle: 'Show the Ask Luna bar and Dynamic Island.',
                      granted: st.overlayPermission,
                      actionLabel: 'Allow',
                      onTap: () => c.bridge.requestOverlayPermission(),
                    ),
                    const SizedBox(height: 10),
                    _PermissionCard(
                      icon: LucideIcons.mic,
                      title: 'Microphone',
                      subtitle: 'Speak commands with the mic button.',
                      granted: st.micPermission,
                      actionLabel: 'Allow',
                      onTap: () => c.requestMicPermission(),
                    ),
                    const SizedBox(height: 10),
                    _PermissionCard(
                      icon: LucideIcons.bell,
                      title: 'Notifications',
                      subtitle: 'Keep the background service alive.',
                      granted: st.notificationPermission,
                      actionLabel: 'Allow',
                      onTap: () => c.requestNotificationPermission(),
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(LucideIcons.terminal, size: 20, color: scheme.primary),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Engine access',
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                      ),
                                      Text(
                                        'Shizuku or Root for background virtual screen.',
                                        style: TextStyle(fontSize: 12.5, color: LunaColors.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (engineReady)
                                  Icon(LucideIcons.check, size: 18, color: scheme.primary),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<String>(
                                showSelectedIcon: false,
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
                            if (!engineReady) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.tonal(
                                  onPressed: c.busy
                                      ? null
                                      : () => c.preferredMode == 'root'
                                          ? c.activateRoot()
                                          : c.activateShizuku(),
                                  child: Text(
                                    c.preferredMode == 'shizuku'
                                        ? 'Grant & enable Shizuku'
                                        : 'Enable Root',
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _PermissionCard(
                      icon: LucideIcons.sparkles,
                      title: 'Default assistant',
                      subtitle: 'Summon Luna with Power long-press or gesture.',
                      granted: st.isDefaultAssistant,
                      actionLabel: 'Set',
                      onTap: engineReady ? () => c.setDefaultAssistant() : null,
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(LucideIcons.smartphone, size: 20, color: scheme.primary),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Dynamic Island position',
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                      ),
                                      Text(
                                        'Place the live pill below or around the front camera.',
                                        style: TextStyle(fontSize: 12.5, color: LunaColors.muted),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<bool>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(value: false, label: Text('Below camera')),
                                  ButtonSegment(value: true, label: Text('Behind camera')),
                                ],
                                selected: {c.islandBehindCamera},
                                onSelectionChanged: (s) => c.setIslandBehindCamera(s.first),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => c.completeOnboarding(),
                  child: const Text('Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool granted;
  final String actionLabel;
  final VoidCallback? onTap;

  const _PermissionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: granted ? scheme.primary : LunaColors.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(subtitle, style: const TextStyle(fontSize: 12.5, color: LunaColors.muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (granted)
              Icon(LucideIcons.check, size: 18, color: scheme.primary)
            else
              FilledButton.tonal(
                onPressed: onTap,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(actionLabel),
              ),
          ],
        ),
      ),
    );
  }
}
