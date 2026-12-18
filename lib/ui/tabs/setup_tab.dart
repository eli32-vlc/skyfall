import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../state/luna_controller.dart';
import '../screens/app_access_screen.dart';
import '../screens/automations_screen.dart';
import '../screens/assistant_settings.dart';
import '../screens/debug_screen.dart';
import '../widgets/connection_panel.dart';
import '../widgets/luna_components.dart';

class SetupTab extends StatelessWidget {
  final LunaController controller;
  const SetupTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final scheduled = c.automations.where((a) => a.enabled).length;
    void open(Widget page) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    }

    return LunaResponsiveBody(
      children: [
        ConnectionPanel(controller: c),
        const SizedBox(height: 20),
        const LunaSectionLabel('Assistant'),
        LunaSectionCard(
          child: Column(
            children: [
              LunaSettingTile(
                icon: LucideIcons.power,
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
                icon: LucideIcons.audioLines,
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
                icon: LucideIcons.shieldCheck,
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
                icon: LucideIcons.monitorSmartphone,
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
                icon: LucideIcons.layoutGrid,
                title: 'App Access',
                value: c.allowAllApps
                    ? 'All Apps'
                    : '${c.allowedApps.length} Selected',
                onTap: () => open(AppAccessScreen(controller: c)),
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: LucideIcons.calendarClock,
                title: 'Automations',
                value: scheduled == 0 ? 'Off' : '$scheduled Active',
                onTap: () => open(AutomationsScreen(controller: c)),
              ),
              if (c.history.isNotEmpty) ...[
                const Divider(indent: 56),
                LunaSettingTile(
                  icon: LucideIcons.history,
                  title: 'Recent Tasks',
                  value: '${c.history.length}',
                  onTap: () => open(_History(controller: c)),
                ),
              ],
              const Divider(indent: 56),
              LunaSettingTile(
                icon: LucideIcons.bug,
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
          child: RadioGroup<int>(
            groupValue: controller.useBackground ? controller.backgroundDpi : 0,
            onChanged: (choice) => Navigator.pop(sheet, choice),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LunaSectionLabel('Task Display'),
                RadioListTile<int>(
                  value: 320,
                  title: Text('Background'),
                  subtitle: Text('720 × 1280 · 320 dpi'),
                ),
                RadioListTile<int>(
                  value: 280,
                  title: Text('Compact'),
                  subtitle: Text(
                    '720 × 1280 · 280 dpi\nFit more in each background app.',
                  ),
                ),
                RadioListTile<int>(
                  value: 0,
                  title: Text('This Screen'),
                  subtitle: Text('Work directly on your unlocked phone.'),
                ),
                Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Changes apply to the next task. Both background sizes support scheduled tasks and can keep working while locked. Unlock to approve actions.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (dpi != null) {
      await controller.setUseBackground(dpi != 0, compact: dpi == 280);
    }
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
