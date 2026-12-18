import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../services/jev.dart';
import '../../state/luna_controller.dart';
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
  late bool enabled = saved.enabled;
  late bool images = saved.images;
  late bool openRouter = saved.openRouter;
  bool busy = false;
  String? feedback;

  @override
  void dispose() {
    url.dispose();
    model.dispose();
    key.dispose();
    super.dispose();
  }

  Future<void> submit({bool test = false, bool clear = false}) async {
    final config = clear
        ? direct
        : JevConfig(
            endpoint: url.text.trim(),
            model: model.text.trim(),
            apiKey: key.text.trim(),
            enabled: enabled,
            images: images,
            openRouter: openRouter,
          );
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
    return Scaffold(
      appBar: AppBar(title: const Text('Jev')),
      body: IgnorePointer(
        ignoring: busy,
        child: LunaResponsiveBody(
          children: [
            LunaSectionCard(
              child: Column(
                children: [
                  LunaToggleTile(
                    icon: FontAwesomeIcons.bolt,
                    title: 'Use in Fast Mode',
                    subtitle: 'Only when your main model delegates a step. Jev sees the target and visible controls.',
                    value: enabled,
                    onChanged: (value) => setState(() => enabled = value),
                  ),
                  const Divider(indent: 56),
                  LunaToggleTile(
                    icon: FontAwesomeIcons.expand,
                    title: 'Share Screenshots',
                    subtitle:
                        'Let Jev locate controls missing from Android’s list',
                    value: images,
                    onChanged: (value) => setState(() => images = value),
                  ),
                ],
              ),
            ),
            if (!widget.controller.fastMode && enabled)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Turn on Fast Mode in Models to use Jev.'),
              ),
            const SizedBox(height: 16),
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
                      child: Text(feedback!),
                    ),
                ],
              ),
            ),
            if (saved.apiKey.isNotEmpty)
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
