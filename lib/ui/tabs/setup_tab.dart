import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../state/luna_controller.dart';
import '../screens/app_access_screen.dart';
import '../screens/automations_screen.dart';
import '../screens/assistant_settings.dart';
import '../screens/debug_screen.dart';
import '../widgets/connection_panel.dart';
import '../widgets/luna_components.dart';

class SetupTab extends StatelessWidget {
  final LunaController controller;
  final VoidCallback? onOpenActivity;
  const SetupTab({super.key, required this.controller, this.onOpenActivity});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheduled = c.automations.where((a) => a.enabled).length;
    void open(Widget page) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    }

    return LunaResponsiveBody(
      children: [
        _Readiness(controller: c, onOpenActivity: onOpenActivity),
        const SizedBox(height: 20),
        ConnectionPanel(controller: c),
        const SizedBox(height: 20),
        const LunaSectionLabel('Assistant'),
        LunaSectionCard(
          child: Column(
            children: [
              LunaSettingTile(
                icon: FontAwesomeIcons.powerOff,
                title: 'Shortcuts',
                value: c.status.powerButtonTrigger
                    ? 'Hold Power'
                    : c.status.isDefaultAssistant
                    ? 'Gestures'
                    : 'Set Up',
                onTap: () => open(ShortcutsScreen(controller: c)),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: FontAwesomeIcons.waveSquare,
                title: 'Voice',
                value: c.voiceProgress != null
                    ? '${c.voiceProgress}%'
                    : !c.voiceInstalled
                    ? 'Import Pack'
                    : c.voiceModelsEnabled
                    ? 'English'
                    : 'Off',
                onTap: () => open(VoiceScreen(controller: c)),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: FontAwesomeIcons.userShield,
                title: 'Permissions',
                value: !c.status.overlayPermission ? 'Allow Overlay' : null,
                onTap: c.openPermissionsOnboarding,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const LunaSectionLabel('Tasks'),
        LunaSectionCard(
          child: Column(
            children: [
              LunaSettingTile(
                icon: FontAwesomeIcons.mobileScreen,
                title: 'Display',
                value: !c.useBackground
                    ? 'This Screen'
                    : c.compactDisplay
                    ? 'Compact'
                    : 'Background',
                onTap: () => _chooseDisplay(context),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: FontAwesomeIcons.tableCellsLarge,
                title: 'App Access',
                value: c.allowAllApps
                    ? 'All Apps'
                    : '${c.allowedApps.length} Selected',
                onTap: () => open(AppAccessScreen(controller: c)),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: FontAwesomeIcons.calendarDays,
                title: 'Automations',
                value: scheduled == 0 ? 'Off' : '$scheduled Active',
                onTap: () => open(AutomationsScreen(controller: c)),
              ),
              if (c.history.isNotEmpty) ...[
                const Divider(indent: 56),
                LunaSettingTile(
                  icon: FontAwesomeIcons.clockRotateLeft,
                  title: 'Recent Tasks',
                  value: '${c.history.length}',
                  onTap: () => open(_History(controller: c)),
                ),
              ],
              const Divider(indent: 56),
              LunaSettingTile(
                icon: FontAwesomeIcons.bug,
                title: 'Debug Mode',
                value: c.bridge.debugging ? 'On' : 'Off',
                onTap: () => open(DebugScreen(controller: c)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _chooseDisplay(BuildContext context) async {
    final dpi = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              const LunaSectionLabel('Task Display'),
              for (final (value, title, figure, detail) in const [
                (320, 'Background', '360 × 640 dp', 'Apps run out of sight.'),
                (280, 'Compact', '411 × 731 dp', 'Fits more in each app.'),
                (0, 'This Screen', null, 'Works on your unlocked phone.'),
              ])
                LunaOption(
                  title: title,
                  figure: figure,
                  subtitle: detail,
                  selected:
                      value ==
                      (controller.useBackground ? controller.backgroundDpi : 0),
                  onTap: () => Navigator.pop(sheet, value),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(
                  'Applies to the next task. Background and Compact support scheduled tasks and keep working while locked. Unlock to approve actions.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (dpi != null) {
      await controller.setUseBackground(dpi != 0, compact: dpi == 280);
    }
  }
}

class _Readiness extends StatelessWidget {
  final LunaController controller;
  final VoidCallback? onOpenActivity;
  const _Readiness({required this.controller, this.onOpenActivity});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final backend = c.status.activeMode == 'shizuku' ? 'Shizuku' : 'Root';
    final (state, detail) = c.activeRun != null
        ? ('Working', 'Skyfall is running a task.')
        : !c.status.connected
        ? ('Not Connected', 'Connect Shizuku or Root to start.')
        : !c.apiConfig.isConfigured
        ? ('Model Needed', 'Add your API in Models.')
        : ('Ready', '$backend · ${c.apiConfig.model}');
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, top: 8),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(state, style: theme.headlineMedium!.copyWith(fontSize: 40)),
            const SizedBox(height: 4),
            Text(detail, style: theme.bodyLarge),
            if (c.activeRun != null && onOpenActivity != null) ...[
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: onOpenActivity,
                icon: const FaIcon(FontAwesomeIcons.commentDots, size: 16),
                label: const Text('View Task'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _History extends StatelessWidget {
  final LunaController controller;
  const _History({required this.controller});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Recent Tasks')),
    body: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => LunaResponsiveBody(
        children: [
          for (final item in controller.history) ...[
            LunaSectionCard(
              child: ExpansionTile(
                title: Text(item.goal),
                subtitle: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: LunaStatusPill(
                      label: switch (item.status) {
                        'report' => 'Report',
                        'error' => 'Failed',
                        'clarify' || 'confirm' => 'Needs Input',
                        _ =>
                          item.status.isEmpty
                              ? 'Unknown'
                              : item.status[0].toUpperCase() +
                                    item.status.substring(1),
                      },
                      active: item.status == 'done' || item.status == 'running',
                    ),
                  ),
                ),
                childrenPadding: const EdgeInsets.all(16),
                expandedAlignment: AlignmentDirectional.centerStart,
                children: [
                  SelectableText(
                    item.result.isEmpty ? 'No result recorded.' : item.result,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    ),
  );
}
