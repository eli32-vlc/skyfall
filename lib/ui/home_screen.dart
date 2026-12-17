import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../state/luna_controller.dart';
import 'onboarding_screen.dart';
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
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (c.needsOnboarding) {
          return PermissionsOnboardingScreen(controller: c);
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('Luna'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: FilledButton.tonalIcon(
                  onPressed: () => c.openFloatingCard(),
                  icon: const Icon(LucideIcons.arrowUpRight, size: 16),
                  label: Text(c.activeRun == null ? 'Ask Luna' : 'View task'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
          ),
          body: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: KeyedSubtree(
              key: ValueKey(_tab),
              child: switch (_tab) {
                0 => SetupTab(controller: c),
                1 => ModelTab(controller: c),
                _ => MemoryTab(controller: c),
              },
            ),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: const [
              NavigationDestination(
                icon: Icon(LucideIcons.slidersHorizontal, size: 20),
                label: 'Setup',
              ),
              NavigationDestination(
                icon: Icon(LucideIcons.cpu, size: 20),
                label: 'Model',
              ),
              NavigationDestination(
                icon: Icon(LucideIcons.bookmark, size: 20),
                label: 'Memory',
              ),
            ],
          ),
        );
      },
    );
  }
}
