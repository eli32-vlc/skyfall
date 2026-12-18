import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../state/luna_controller.dart';
import 'luna_theme.dart';
import 'widgets/connection_panel.dart';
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
                  Text(
                    'Set Up Zenith Skyfall',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 20),
                  ConnectionPanel(controller: c),
                  const SizedBox(height: 20),
                  const LunaSectionLabel('Permissions'),
                  LunaSectionCard(
                    child: Column(
                      children: [
                        _PermRow(
                          icon: FontAwesomeIcons.layerGroup,
                          title: 'Draw Over Apps',
                          subtitle: 'Show Skyfall over your current app',
                          granted: st.overlayPermission,
                          actionLabel: 'Allow',
                          onAction: () => c.bridge.requestOverlayPermission(),
                        ),
                        if (c.voiceModelsEnabled) ...[
                          const Divider(indent: 56),
                          _PermRow(
                            icon: FontAwesomeIcons.microphone,
                            title: 'Microphone',
                            subtitle: 'Transcribe English on this device',
                            granted: st.micPermission,
                            actionLabel: 'Allow',
                            onAction: () => c.requestMicPermission(),
                          ),
                        ],
                        const Divider(indent: 56),
                        _PermRow(
                          icon: FontAwesomeIcons.bell,
                          title: 'Notifications',
                          subtitle: 'Show task status on the lock screen',
                          granted: st.notificationPermission,
                          actionLabel: 'Allow',
                          onAction: () => c.requestNotificationPermission(),
                        ),
                        const Divider(indent: 56),
                        _PermRow(
                          icon: FontAwesomeIcons.wandMagicSparkles,
                          title: 'Default Assistant',
                          subtitle: 'Open Skyfall with a gesture',
                          granted: st.isDefaultAssistant,
                          actionLabel: 'Set',
                          onAction: () => c.setDefaultAssistant(),
                        ),
                      ],
                    ),
                  ),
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
  final FaIconData icon;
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
            ? const FaIcon(
                FontAwesomeIcons.circleCheck,
                key: ValueKey('granted'),
                size: 20,
                color: LunaColors.green,
              )
            : OutlinedButton(
                key: const ValueKey('action'),
                onPressed: onAction,
                child: Text(actionLabel),
              ),
      ),
    );
  }
}
