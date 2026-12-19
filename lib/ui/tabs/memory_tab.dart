import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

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
        TextField(
          controller: _ctrl,
          onSubmitted: (_) => _add(),
          minLines: 1,
          maxLines: 4,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            hintText: 'Add a Note',
            fillColor: LunaColors.surface,
            suffixIcon: IconButton(
              icon: const FaIcon(FontAwesomeIcons.plus),
              tooltip: 'Add Note',
              onPressed: _add,
            ),
          ),
        ),
        const SizedBox(height: 20),
        const LunaSectionLabel('Saved Notes'),
        if (c.memories.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 36),
            child: Column(
              children: [
                FaIcon(
                  FontAwesomeIcons.bookmark,
                  size: 28,
                  color: LunaColors.subtle,
                ),
                SizedBox(height: 8),
                Text(
                  'Save a preference for future tasks.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: LunaColors.muted),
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
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete Note',
                      onPressed: () => c.removeMemory(i),
                      icon: const FaIcon(
                        FontAwesomeIcons.trashCan,
                        size: 22,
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
