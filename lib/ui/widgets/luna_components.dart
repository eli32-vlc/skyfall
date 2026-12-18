import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../luna_theme.dart';

class LunaResponsiveBody extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  const LunaResponsiveBody({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 32),
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 640;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 600 : double.infinity),
            child: ListView(
              padding: padding,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: children,
            ),
          ),
        );
      },
    );
  }
}

class LunaSectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const LunaSectionCard({super.key, required this.child, this.padding});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
  }
}

class LunaSectionLabel extends StatelessWidget {
  final String text;
  const LunaSectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10, top: 12),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleLarge),
      ),
    );
  }
}

class LunaStatusPill extends StatelessWidget {
  final String label;
  final bool active;

  const LunaStatusPill({super.key, required this.label, required this.active});

  @override
  Widget build(BuildContext context) {
    final color = active ? LunaColors.green : LunaColors.muted;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active ? LunaColors.greenTint : LunaColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            active ? LucideIcons.check : LucideIcons.minus,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One choice in a short exclusive list, with an optional measurement.
class LunaOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? figure;
  final bool selected;
  final VoidCallback onTap;

  const LunaOption({
    super.key,
    required this.title,
    required this.subtitle,
    this.figure,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? LunaColors.bg : LunaColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? LunaColors.text : LunaColors.border,
            width: selected ? 2 : 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(title, style: theme.titleMedium),
                          if (figure != null)
                            Text(
                              figure!,
                              style: theme.bodyMedium!.copyWith(
                                fontFeatures: lunaFigures,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: theme.bodyMedium),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  selected ? LucideIcons.circleCheck : LucideIcons.circle,
                  size: 24,
                  color: selected ? LunaColors.text : LunaColors.border,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LunaSettingTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  const LunaSettingTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) {
        final stack =
            trailing != null &&
            box.maxWidth < MediaQuery.textScalerOf(context).scale(16) * 19;
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          leading: Icon(icon, size: 23, color: LunaColors.text),
          title: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: theme.titleMedium),
              if (value != null)
                Text(
                  value!,
                  style: theme.bodyMedium!.copyWith(fontFeatures: lunaFigures),
                ),
            ],
          ),
          subtitle: subtitle == null && !stack
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (subtitle != null)
                      Text(subtitle!, style: theme.bodyMedium),
                    if (stack)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: trailing!,
                      ),
                  ],
                ),
          trailing: stack
              ? null
              : trailing ??
                    (onTap != null
                        ? const Icon(
                            LucideIcons.chevronRight,
                            size: 20,
                            color: LunaColors.subtle,
                          )
                        : null),
          onTap: onTap,
        );
      },
    );
  }
}

class LunaToggleTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const LunaToggleTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      secondary: Icon(icon, size: 23, color: LunaColors.text),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: Theme.of(context).textTheme.bodyMedium),
      value: value,
      onChanged: onChanged,
    );
  }
}
