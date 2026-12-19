import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../widgets/luna_components.dart';

class VoiceScreen extends StatelessWidget {
  final LunaController controller;
  const VoiceScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Scaffold(
      appBar: AppBar(title: const Text('Voice')),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) => LunaResponsiveBody(
          children: [
            const LunaSectionLabel('Activation'),
            LunaSectionCard(
              child: LunaToggleTile(
                icon: FontAwesomeIcons.bell,
                title: 'Activation Chime',
                subtitle: 'A short swell when the assistant card opens. Works without the voice pack.',
                value: c.activationChime,
                onChanged: c.setActivationChime,
              ),
            ),
            const SizedBox(height: 20),
            const LunaSectionLabel('English Voice Pack'),
            if (c.voiceProgress case final int progress)
              LunaSectionCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text('Checking Files · $progress%'),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: progress / 100),
                  ],
                ),
              )
            else if (!c.voiceInstalled)
              LunaSectionCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Import the Skyfall Voice ZIP for offline dictation and spoken replies. Chat and automation work without it.',
                    ),
                    if (c.importError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        c.importError!,
                        style: const TextStyle(color: LunaColors.red),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      icon: const FaIcon(FontAwesomeIcons.fileZipper),
                      onPressed: c.importVoice,
                      label: const Text('Import'),
                    ),
                  ],
                ),
              )
            else
              LunaSectionCard(
                child: LunaToggleTile(
                  icon: FontAwesomeIcons.microchip,
                  title: 'On-Device Models',
                  subtitle: c.voiceModelsEnabled
                      ? 'Installed · 328 MB'
                      : 'Installed · Voice Off',
                  value: c.voiceModelsEnabled,
                  onChanged: c.setVoiceModels,
                ),
              ),
            if (c.voiceModelsEnabled) ...[
              const SizedBox(height: 20),
              const LunaSectionLabel('Output'),
              LunaSectionCard(
                child: Column(
                  children: [
                    LunaSettingTile(
                      icon: FontAwesomeIcons.waveSquare,
                      title: 'Spoken Replies',
                      subtitle:
                          c.voiceError ??
                          (c.previewing
                              ? (c.speaking
                                    ? 'Playing Preview'
                                    : 'Preparing Voice…')
                              : null),
                      trailing: OutlinedButton(
                        onPressed: c.togglePreview,
                        child: Text(c.previewing ? 'Stop' : 'Preview'),
                      ),
                    ),
                    const Divider(indent: 56),
                    LunaToggleTile(
                      icon: FontAwesomeIcons.volumeHigh,
                      title: 'Read Aloud',
                      subtitle: 'Read replies when the card is open.',
                      value: c.autoSpeak,
                      onChanged: c.setAutoSpeak,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const LunaSectionLabel('Input'),
              LunaSectionCard(
                child: LunaSettingTile(
                  icon: FontAwesomeIcons.microphone,
                  title: 'Dictation',
                  subtitle: c.status.micPermission
                      ? 'Sends when you pause.'
                      : 'Allow Microphone Access',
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
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ShortcutsScreen extends StatelessWidget {
  final LunaController controller;
  const ShortcutsScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Scaffold(
      appBar: AppBar(title: const Text('Shortcuts')),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) => LunaResponsiveBody(
          children: [
            const LunaSectionLabel('Open Skyfall'),
            LunaSectionCard(
              child: Column(
                children: [
                  if (!c.status.overlayPermission) ...[
                    LunaSettingTile(
                      icon: FontAwesomeIcons.layerGroup,
                      title: 'Draw Over Apps',
                      subtitle: 'Required for the floating card.',
                      trailing: OutlinedButton(
                        onPressed: c.bridge.requestOverlayPermission,
                        child: const Text('Allow'),
                      ),
                    ),
                    const Divider(indent: 56),
                  ],
                  LunaSettingTile(
                    icon: FontAwesomeIcons.comment,
                    title: 'Default Assistant',
                    onTap: c.openAssistantSettings,
                    subtitle: c.status.isDefaultAssistant
                        ? 'Swipe from a bottom corner or hold Home.'
                        : 'Select Skyfall in Android settings.',
                    trailing: c.status.isDefaultAssistant
                        ? const FaIcon(
                            FontAwesomeIcons.circleCheck,
                            color: LunaColors.green,
                          )
                        : OutlinedButton(
                            onPressed: c.setDefaultAssistant,
                            child: const Text('Set'),
                          ),
                  ),
                  const Divider(indent: 56),
                  if (c.status.supportsVolumeShortcut) ...[
                    LunaSettingTile(
                      icon: FontAwesomeIcons.volumeHigh,
                      title: 'Volume Keys',
                      subtitle: 'In Accessibility, select Skyfall and choose Hold Volume Keys. Hold both keys for 3 seconds to open the card.',
                      onTap: () async {
                        final opened = await c.bridge
                            .openAccessibilitySettings();
                        if (!opened && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Open Android Settings → Accessibility → Luna.',
                              ),
                            ),
                          );
                        }
                      },
                    ),
                    const Divider(indent: 56),
                  ],
                  LunaToggleTile(
                    icon: FontAwesomeIcons.powerOff,
                    title: 'Hold Power',
                    subtitle: c.settingPower
                        ? 'Checking Android settings…'
                        : c.powerNotice ??
                              (c.status.powerButtonTrigger
                                  ? 'Configured. Hold Power to test it.'
                                  : 'Use Skyfall as your digital assistant.'),
                    value: c.status.powerButtonTrigger,
                    onChanged: c.settingPower ? null : c.setPowerButtonTrigger,
                  ),
                  const Divider(indent: 56),
                  LunaSettingTile(
                    icon: FontAwesomeIcons.gear,
                    title: 'Power Button Settings',
                    subtitle: 'Choose Digital Assistant for a long press.',
                    onTap: () async {
                      final opened = await c.bridge.openPowerSettings();
                      if (!opened && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Search Android Settings for “Power button” or “Side key”.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  const Divider(indent: 56),
                  LunaToggleTile(
                    icon: FontAwesomeIcons.windowMaximize,
                    title: 'Ask Skyfall Icon',
                    subtitle: 'Add a second app icon that opens the card. If your phone supports double or triple press, choose Ask Skyfall in Side Key settings.',
                    value: c.status.askLunaIcon,
                    onChanged: (enabled) async {
                      final changed = await c.bridge.setAskLunaIcon(enabled);
                      await c.refreshStatus();
                      if (!changed && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Android couldn’t change the Ask Skyfall icon.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  const Divider(indent: 56),
                  LunaSettingTile(
                    icon: FontAwesomeIcons.tableColumns,
                    title: 'Quick Settings Tile',
                    onTap: () async {
                      final added = await c.bridge.addTile();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            added ? 'Skyfall is in Quick Settings.' : 'Edit Quick Settings and drag Skyfall into your tiles.',
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'If your phone reserves the power button, use the Skyfall tile in Quick Settings.',
            ),
          ],
        ),
      ),
    );
  }
}
