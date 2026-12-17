import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../state/luna_controller.dart';
import '../luna_theme.dart';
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
          appBar: AppBar(title: const Text('App access')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: LunaSectionCard(
                  child: SwitchListTile(
                    title: const Text(
                      'Allow all apps',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                    ),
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
                      prefixIcon: Icon(LucideIcons.search, size: 18),
                      hintText: 'Search apps',
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final app = filtered[i];
                      return CheckboxListTile(
                        title: Text(
                          app.label,
                          style: const TextStyle(fontSize: 14),
                        ),
                        subtitle: Text(
                          app.packageName,
                          style: const TextStyle(
                            fontSize: 12,
                            color: LunaColors.muted,
                          ),
                        ),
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
