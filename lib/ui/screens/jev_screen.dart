import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../services/jev.dart';
import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../widgets/luna_components.dart';

class JevScreen extends StatefulWidget {
  final LunaController controller;
  const JevScreen({super.key, required this.controller});
  @override
  State<JevScreen> createState() => _JevScreenState();
}

class _JevScreenState extends State<JevScreen> {
  static const router = 'https://openrouter.ai/api/v1/decisions';
  static const direct = JevConfig();
  late final saved = widget.controller.jev;
  late final url = TextEditingController(text: saved.endpoint);
  late final model = TextEditingController(text: saved.model);
  late final key = TextEditingController(text: saved.apiKey);
  late JevMode mode = saved.mode;
  late bool images = saved.images;
  late bool openRouter = saved.openRouter;
  late int maxSteps = saved.maxSteps;
  late double minConfidence = saved.minConfidence;
  bool busy = false;
  String? feedback;

  @override
  void dispose() {
    url.dispose();
    model.dispose();
    key.dispose();
    super.dispose();
  }

  JevConfig _config() => JevConfig(
    endpoint: url.text.trim(),
    model: model.text.trim(),
    apiKey: key.text.trim(),
    mode: mode,
    images: images,
    openRouter: openRouter,
    maxSteps: maxSteps,
    minConfidence: minConfidence,
  );

  Future<void> submit({bool test = false, bool clear = false}) async {
    final config = clear ? direct : _config();
    if (!clear && config.validationError != null) {
      setState(() => feedback = config.validationError);
      return;
    }
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      if (test) {
        final client = http.Client();
        try {
          await Jev(config, client).test();
          feedback = 'Connected · Decision verified';
        } finally {
          client.close();
        }
      } else {
        await widget.controller.saveJev(config);
        if (mounted) Navigator.pop(context);
      }
    } on JevFailure catch (e) {
      feedback = e.message;
    } catch (_) {
      feedback = test
          ? 'Couldn’t verify Jev. Check the endpoint.'
          : 'Couldn’t save Jev settings.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Jev')),
      body: IgnorePointer(
        ignoring: busy,
        child: LunaResponsiveBody(
          children: [
            const LunaSectionLabel('How Jev Works'),
            LunaSectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<JevMode>(
                    direction:
                        MediaQuery.textScalerOf(context).scale(16) * 19 >
                            MediaQuery.sizeOf(context).width - 64
                        ? Axis.vertical
                        : Axis.horizontal,
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: JevMode.off, label: Text('Off')),
                      ButtonSegment(
                        value: JevMode.assistant,
                        label: Text('Assistant'),
                      ),
                      ButtonSegment(
                        value: JevMode.runner,
                        label: Text('Runner'),
                      ),
                    ],
                    selected: {mode},
                    onSelectionChanged: (values) =>
                        setState(() => mode = values.first),
                  ),
                  const SizedBox(height: 14),
                  Text(switch (mode) {
                    JevMode.off => 'Your main model does every step itself. Choose Assistant or Runner to hand navigation to Jev.',
                    JevMode.assistant => 'Your main model asks Jev to find one control at a time, then checks each result. Slower, but the main model sees every screen.',
                    JevMode.runner => 'Your main model writes a goal, and Jev executes it on its own: taps, scrolls, waits and types the text you prepared. The main model only verifies the outcome, so a task finishes in a fraction of the steps.',
                  }, style: theme.bodyMedium),
                  if (mode == JevMode.runner) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const FaIcon(
                          FontAwesomeIcons.shieldHalved,
                          size: 16,
                          color: LunaColors.muted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Jev still stops for payments, logins, permissions and deletions, and it never types text you did not supply.',
                            style: theme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (mode != JevMode.off) ...[
              const SizedBox(height: 20),
              const LunaSectionLabel('Runner Limits'),
              LunaSectionCard(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SliderRow(
                      title: 'Steps per goal',
                      value: '$maxSteps',
                      detail: 'How many taps or scrolls Jev may take before it hands back.',
                      child: Slider(
                        value: maxSteps.toDouble(),
                        min: 2,
                        max: 20,
                        divisions: 18,
                        label: '$maxSteps',
                        onChanged: (value) =>
                            setState(() => maxSteps = value.round()),
                      ),
                    ),
                    const Divider(),
                    _SliderRow(
                      title: 'Minimum certainty',
                      value: '${(minConfidence * 100).round()}%',
                      detail: 'Below this, Jev scrolls, waits or asks instead of tapping.',
                      child: Slider(
                        value: minConfidence,
                        min: .3,
                        max: .95,
                        divisions: 13,
                        label: '${(minConfidence * 100).round()}%',
                        onChanged: (value) =>
                            setState(() => minConfidence = value),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              LunaSectionCard(
                child: LunaToggleTile(
                  icon: FontAwesomeIcons.expand,
                  title: 'Share Screenshots',
                  subtitle: 'Let Jev locate controls missing from Android’s accessibility list. Uses more input tokens.',
                  value: images,
                  onChanged: (value) => setState(() => images = value),
                ),
              ),
            ],
            const SizedBox(height: 20),
            const LunaSectionLabel('API Format'),
            LunaSectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<bool>(
                    direction:
                        MediaQuery.textScalerOf(context).scale(16) * 17 >
                            MediaQuery.sizeOf(context).width - 64
                        ? Axis.vertical
                        : Axis.horizontal,
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('TypeSafe')),
                      ButtonSegment(value: true, label: Text('OpenRouter')),
                    ],
                    selected: {openRouter},
                    onSelectionChanged: (values) => setState(() {
                      openRouter = values.first;
                      url.text = openRouter ? router : direct.endpoint;
                      model.text = openRouter
                          ? 'typesafe/jev-1.14'
                          : direct.model;
                      key.clear();
                      feedback = null;
                    }),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: url,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    onChanged: (_) => setState(() {
                      key.clear();
                      feedback = null;
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Full Endpoint URL',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: model,
                    autocorrect: false,
                    onChanged: (_) => setState(() => feedback = null),
                    decoration: const InputDecoration(labelText: 'Model ID'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: key,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => setState(() => feedback = null),
                    decoration: const InputDecoration(labelText: 'Jev API Key'),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy ? null : () => submit(test: true),
                          child: const Text('Test'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: busy ? null : () => submit(),
                          child: const Text('Save'),
                        ),
                      ),
                    ],
                  ),
                  if (busy) const LinearProgressIndicator(),
                  if (feedback != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(feedback!),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Jev sees the goal, the visible controls and, if enabled, a screenshot. '
              'It never receives your API keys, saved notes or the full chat.',
              style: theme.bodySmall,
            ),
            if (saved.apiKey.isNotEmpty || mode != JevMode.off)
              TextButton(
                onPressed: () => submit(clear: true),
                child: const Text('Remove Jev Settings'),
              ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String title;
  final String value;
  final String detail;
  final Widget child;

  const _SliderRow({
    required this.title,
    required this.value,
    required this.detail,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
          child: Wrap(
            spacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: theme.titleMedium),
              Text(value, style: theme.bodyMedium),
            ],
          ),
        ),
        Text(detail, style: theme.bodySmall),
        child,
      ],
    );
  }
}
