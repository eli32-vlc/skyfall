import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../models/luna_models.dart';
import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../screens/jev_screen.dart';
import '../widgets/luna_components.dart';

class ModelTab extends StatefulWidget {
  final LunaController controller;
  const ModelTab({super.key, required this.controller});

  @override
  State<ModelTab> createState() => _ModelTabState();
}

class _ModelTabState extends State<ModelTab> {
  late final TextEditingController _baseUrl;
  late final TextEditingController _apiKey;
  late final TextEditingController _model;
  late final TextEditingController _prompt;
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
    widget.controller.addListener(_syncRestoredConfig);
  }

  void _syncRestoredConfig() {
    final cfg = widget.controller.apiConfig;
    if (_apiKey.text.trim().isEmpty && cfg.apiKey.trim().isNotEmpty) {
      _baseUrl.text = cfg.baseUrl;
      _apiKey.text = cfg.apiKey;
      _model.text = cfg.model;
      _prompt.text = cfg.systemPrompt;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncRestoredConfig);
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _prompt.dispose();
    super.dispose();
  }

  ApiConfig _currentConfig() => ApiConfig(
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        model: _model.text.trim(),
        systemPrompt: _prompt.text.trim(),
      );

  Future<void> _save() async {
    await widget.controller.saveApiConfig(_currentConfig());
    if (!mounted) return;
    setState(() {
      _statusOk = true;
      _statusMsg = 'Saved';
    });
  }

  Future<void> _test() async {
    final cfg = _currentConfig();
    await widget.controller.saveApiConfig(cfg);
    setState(() {
      _testing = true;
      _statusMsg = null;
    });
    final res = await widget.controller.testApiConfig(cfg);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _statusOk = !res.toLowerCase().contains('failed') &&
          !res.toLowerCase().contains('error');
      _statusMsg = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LunaResponsiveBody(
      children: [
        LunaSectionCard(
          child: LunaSettingTile(
            icon: LucideIcons.zap,
            title: 'Jev',
            subtitle: !widget.controller.jev.enabled
                ? 'Optional decision model'
                : !widget.controller.fastMode ? 'Fast mode is off'
                : widget.controller.activeRun?.jevLabel ?? 'Ready · ${widget.controller.jev.model}',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => JevScreen(controller: widget.controller)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const LunaSectionLabel('Main LLM'),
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
                  hintText: 'https://api.openai.com/v1',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _apiKey,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: 'API key',
                  hintText: 'sk-...',
                  suffixIcon: IconButton(
                    tooltip: _obscureKey ? 'Show key' : 'Hide key',
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                    icon: Icon(
                      _obscureKey ? LucideIcons.eye : LucideIcons.eyeOff,
                      size: 18,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _model,
                decoration: const InputDecoration(
                  labelText: 'Model',
                  hintText: 'gpt-4o',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _prompt,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'System prompt',
                  hintText: 'Optional instructions',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: _testing ? null : _test,
                      child: Text(_testing ? 'Testing...' : 'Test'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _save,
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
                            fontSize: 13,
                            color: _statusOk ? LunaColors.green : LunaColors.red,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
