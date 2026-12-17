import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../state/luna_controller.dart';
import '../luna_theme.dart';
import '../widgets/luna_components.dart';

class MemoryTab extends StatefulWidget {
  final LunaController controller;
  const MemoryTab({super.key, required this.controller});

  @override
  State<MemoryTab> createState() => _MemoryTabState();
}

class _MemoryTabState extends State<MemoryTab> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _add() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    widget.controller.addMemory(text);
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return LunaResponsiveBody(
      children: [
        LunaSectionCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  onSubmitted: (_) => _add(),
                  decoration: const InputDecoration(
                    hintText: 'Add a preference or note',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: _add,
                child: const Text('Add'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (c.memories.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 36),
            child: Column(
              children: [
                Icon(LucideIcons.bookmark, size: 28, color: LunaColors.subtle),
                SizedBox(height: 8),
                Text(
                  'No saved notes',
                  style: TextStyle(fontSize: 14, color: LunaColors.muted),
                ),
              ],
            ),
          )
        else
          LunaSectionCard(
            child: Column(
              children: [
                for (int i = 0; i < c.memories.length; i++) ...[
                  if (i > 0) const Divider(indent: 16),
                  ListTile(
                    title: Text(
                      c.memories[i],
                      style: const TextStyle(fontSize: 14),
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete note',
                      onPressed: () => c.removeMemory(i),
                      icon: const Icon(
                        LucideIcons.x,
                        size: 18,
                        color: LunaColors.muted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
