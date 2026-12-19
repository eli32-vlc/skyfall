import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../state/luna_controller.dart';
import 'onboarding_screen.dart';
import 'tabs/activity_tab.dart';
import 'tabs/memory_tab.dart';
import 'tabs/model_tab.dart';
import 'tabs/setup_tab.dart';

class HomeScreen extends StatefulWidget {
  final LunaController controller;
  const HomeScreen({super.key, required this.controller});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _tab = 0;

  LunaController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      c.refreshStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        if (!c.initialized) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (c.needsOnboarding) {
          return PermissionsOnboardingScreen(controller: c);
        }
        final wide = MediaQuery.sizeOf(context).width >= 720;
        final compact =
            MediaQuery.sizeOf(context).width <
            MediaQuery.textScalerOf(context).scale(16) * 21;
        final action = c.activeRun == null ? 'Ask Skyfall' : 'View Task';
        const tabs = [
          ('Setup', FontAwesomeIcons.sliders),
          ('Activity', FontAwesomeIcons.commentDots),
          ('Models', FontAwesomeIcons.microchip),
          ('Memory', FontAwesomeIcons.bookmark),
        ];
        void select(int index) {
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _tab = index);
        }

        return Scaffold(
          appBar: AppBar(
            title: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(_tab == 0 ? 'Zenith Skyfall' : tabs[_tab].$1),
            ),
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: compact
                    ? IconButton.filled(
                        onPressed: c.openFloatingCard,
                        tooltip: action,
                        icon: const FaIcon(FontAwesomeIcons.comment),
                      )
                    : FilledButton.icon(
                        onPressed: c.openFloatingCard,
                        icon: const FaIcon(
                          FontAwesomeIcons.arrowUpRightFromSquare,
                          size: 20,
                        ),
                        label: Text(action),
                      ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Row(
              children: [
                if (wide)
                  NavigationRail(
                    selectedIndex: _tab,
                    onDestinationSelected: select,
                    labelType: NavigationRailLabelType.all,
                    scrollable: true,
                    selectedLabelTextStyle: Theme.of(context)
                        .textTheme
                        .labelLarge,
                    unselectedLabelTextStyle: Theme.of(context)
                        .textTheme
                        .bodyMedium,
                    destinations: [
                      for (final (index, (label, icon)) in tabs.indexed)
                        NavigationRailDestination(
                          icon: Badge(
                            isLabelVisible: index == 1 && c.activeRun != null,
                            child: FaIcon(icon),
                          ),
                          label: Text(label),
                        ),
                    ],
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _tab,
                    children: [
                      SetupTab(controller: c, onOpenActivity: () => select(1)),
                      ActivityTab(controller: c),
                      ModelTab(controller: c),
                      MemoryTab(controller: c),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _tab,
                  onDestinationSelected: select,
                  destinations: [
                    for (final (index, (label, icon)) in tabs.indexed)
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: index == 1 && c.activeRun != null,
                          child: FaIcon(icon, size: 24),
                        ),
                        label: label,
                      ),
                  ],
                ),
        );
      },
    );
  }
}
