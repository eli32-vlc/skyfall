import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../models/luna_models.dart';
import '../../services/jev.dart';
import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../screens/jev_screen.dart';
import '../widgets/luna_components.dart';

class ModelTab extends StatelessWidget {
  final LunaController controller;
  const ModelTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return LunaResponsiveBody(
      children: [
        const LunaSectionLabel('Chat & Planning'),
        LunaSectionCard(
          child: LunaSettingTile(
            icon: FontAwesomeIcons.microchip,
            title: 'Main Model',
            subtitle: c.apiConfig.isConfigured
                ? c.apiConfig.model
                : 'Set Up API',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => _MainModelScreen(controller: c),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        const LunaSectionLabel('Speed'),
        LunaSectionCard(
          child: Column(
            children: [
              LunaToggleTile(
                icon: FontAwesomeIcons.bolt,
                title: 'Fast Mode',
                subtitle:
                    'Smaller screenshots and shorter waits for every step.',
                value: c.fastMode,
                onChanged: c.setFastMode,
              ),
              const Divider(indent: 56),
              LunaSettingTile(
                icon: FontAwesomeIcons.route,
                title: 'Jev',
                subtitle: switch (c.jev.mode) {
                  JevMode.off => 'Off · the main model acts on its own',
                  JevMode.assistant => 'Assistant · one control at a time',
                  JevMode.runner =>
                    'Runner · executes whole goals · up to ${c.jev.maxSteps} steps',
                },
                value: c.activeRun?.jevLabel,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => JevScreen(controller: c),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'The main model plans and checks results. In Runner mode Jev does the tapping, scrolling and waiting on its own, so a task needs far fewer model round trips.',
        ),
      ],
    );
  }
}

class _MainModelScreen extends StatefulWidget {
  final LunaController controller;
  const _MainModelScreen({required this.controller});

  @override
  State<_MainModelScreen> createState() => _MainModelScreenState();
}

class _MainModelScreenState extends State<_MainModelScreen> {
  static const _efforts = <(String, String, String)>[
    ('', 'Auto', 'Leave the provider default. Best for most models.'),
    ('minimal', 'Minimal', 'Fastest replies for simple taps.'),
    ('low', 'Low', 'Light planning for short tasks.'),
    ('medium', 'Medium', 'Balanced planning for multi-step tasks.'),
    ('high', 'High', 'Deepest planning. Slowest and most expensive.'),
  ];

  late final TextEditingController _baseUrl;
  late final TextEditingController _apiKey;
  late final TextEditingController _model;
  late final TextEditingController _prompt;
  late String _effort;
  bool _obscureKey = true;
  bool _testing = false;
  String? _statusMsg;
  bool _statusOk = true;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.apiConfig;
    _baseUrl = TextEditingController(text: cfg.baseUrl);
    _apiKey = TextEditingController(text: cfg.apiKey);
    _model = TextEditingController(text: cfg.model);
    _prompt = TextEditingController(text: cfg.systemPrompt);
    _effort = cfg.reasoningEffort;
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _prompt.dispose();
    super.dispose();
  }

  (String, String, String) get _effortChoice => _efforts.firstWhere(
    (choice) => choice.$1 == _effort,
    orElse: () => _efforts.first,
  );

  Future<void> _pickEffort() async {
    final picked = await showModalBottomSheet<String>(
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
              const LunaSectionLabel('Reasoning Effort'),
              for (final (value, label, detail) in _efforts)
                LunaOption(
                  title: label,
                  subtitle: detail,
                  selected: value == _effort,
                  onTap: () => Navigator.pop(sheet, value),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(
                  'Sent as reasoning_effort with each planning request. Jev steps stay fast because Jev is not an LLM. Providers that reject the field fall back automatically.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) setState(() => _effort = picked);
  }

  ApiConfig _currentConfig() => ApiConfig(
    baseUrl: _baseUrl.text.trim(),
    apiKey: _apiKey.text.trim(),
    model: _model.text.trim(),
    systemPrompt: _prompt.text.trim(),
    reasoningEffort: _effort,
  );

  Future<void> _save() async {
    await widget.controller.saveApiConfig(_currentConfig());
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _test() async {
    final cfg = _currentConfig();
    setState(() {
      _testing = true;
      _statusMsg = null;
    });
    final res = await widget.controller.testApiConfig(cfg);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _statusOk = res.startsWith('OK (');
      _statusMsg = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Main Model')),
      body: LunaResponsiveBody(
        children: [
          const LunaSectionLabel('Chat Completions API'),
          LunaSectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _baseUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Base URL',
                    hintText: 'https://example.com/v1',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _apiKey,
                  enableSuggestions: false,
                  autocorrect: false,
                  obscureText: _obscureKey,
                  decoration: InputDecoration(
                    labelText: 'API Key',
                    hintText: 'sk-...',
                    suffixIcon: IconButton(
                      tooltip: _obscureKey ? 'Show Key' : 'Hide Key',
                      onPressed: () =>
                          setState(() => _obscureKey = !_obscureKey),
                      icon: FaIcon(
                        _obscureKey
                            ? FontAwesomeIcons.eye
                            : FontAwesomeIcons.eyeSlash,
                        size: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _model,
                  decoration: const InputDecoration(
                    labelText: 'Model ID',
                    hintText: 'Model Name',
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const FaIcon(FontAwesomeIcons.brain, size: 18),
                  title: const Text('Reasoning Effort'),
                  subtitle: Text(_effortChoice.$3),
                  trailing: Text(
                    _effortChoice.$2,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  onTap: _pickEffort,
                ),
                const Divider(),
                const SizedBox(height: 8),
                TextField(
                  controller: _prompt,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'System Prompt',
                    hintText: 'Optional instructions',
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _testing ? null : _test,
                        child: Text(_testing ? 'Testing…' : 'Test'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _testing ? null : _save,
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _statusMsg == null
                      ? const SizedBox.shrink()
                      : Padding(
                          key: ValueKey(_statusMsg),
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _statusMsg!,
                            style: TextStyle(
                              fontSize: 16,
                              color: _statusOk
                                  ? LunaColors.green
                                  : LunaColors.red,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
