import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../state/luna_controller.dart';
import '../widgets/luna_components.dart';

class AppAccessScreen extends StatefulWidget {
  final LunaController controller;
  const AppAccessScreen({super.key, required this.controller});

  @override
  State<AppAccessScreen> createState() => _AppAccessScreenState();
}

class _AppAccessScreenState extends State<AppAccessScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        final filtered = c.installedApps.where((app) {
          if (_query.isEmpty) return true;
          final q = _query.toLowerCase();
          return app.label.toLowerCase().contains(q) ||
              app.packageName.toLowerCase().contains(q);
        }).toList();

        return Scaffold(
          appBar: AppBar(title: const Text('App Access')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: LunaSectionCard(
                  child: SwitchListTile(
                    title: const Text('Allow All Apps'),
                    value: c.allowAllApps,
                    onChanged: (v) => c.setAllowAllApps(v),
                  ),
                ),
              ),
              if (!c.allowAllApps) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      prefixIcon: FaIcon(
                        FontAwesomeIcons.magnifyingGlass,
                        size: 18,
                      ),
                      hintText: 'Search Apps',
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final app = filtered[i];
                      return CheckboxListTile(
                        title: Text(app.label),
                        subtitle: Text(app.packageName),
                        value: c.allowedApps.contains(app.packageName),
                        onChanged: (_) => c.toggleAllowedApp(app.packageName),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
