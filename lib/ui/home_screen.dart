import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/luna_models.dart';
import '../state/luna_controller.dart';
import 'luna_theme.dart';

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
        if (c.needsOnboarding) {
          return _PermissionsOnboardingScreen(controller: c);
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
                  label: const Text('Open'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
          ),
          body: IndexedStack(
            index: _tab,
            children: [
              _SetupTab(controller: c),
              _ModelTab(controller: c),
              _MemoryTab(controller: c),
            ],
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

class _SetupTab extends StatelessWidget {
  final LunaController controller;
  const _SetupTab({required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final running = c.status.connected;
    final mode = c.preferredMode;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.terminal,
                      size: 18,
                      color: running ? scheme.primary : LunaColors.muted,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Engine',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: LunaColors.text,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: running ? scheme.primaryContainer : LunaColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        running
                            ? (c.status.activeMode == 'root' ? 'Root active' : 'Shizuku active')
                            : 'Inactive',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: running ? scheme.onPrimaryContainer : LunaColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'shizuku', label: Text('Shizuku')),
                      ButtonSegment(value: 'root', label: Text('Root')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (s) {
                      c.preferredMode = s.first;
                      c.storage.savePreferredMode(s.first);
                      c.refreshStatus();
                    },
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: running
                      ? FilledButton.tonal(
                          onPressed: c.busy ? null : () => c.stopDaemon(),
                          child: const Text('Stop engine'),
                        )
                      : FilledButton(
                          onPressed: c.busy
                              ? null
                              : () => mode == 'root'
                                  ? c.activateRoot()
                                  : c.activateShizuku(),
                          child: Text(c.busy ? 'Connecting...' : 'Enable engine'),
                        ),
                ),
                if (c.notice != null && c.notice!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    c.notice!,
                    style: const TextStyle(fontSize: 12, color: LunaColors.muted),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(LucideIcons.mic, size: 20, color: LunaColors.text),
                title: const Text('Default assistant', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                subtitle: Text(
                  c.status.isDefaultAssistant ? 'Luna is default' : 'Not set',
                  style: const TextStyle(fontSize: 13, color: LunaColors.muted),
                ),
                trailing: c.status.isDefaultAssistant
                    ? Icon(LucideIcons.check, size: 18, color: scheme.primary)
                    : FilledButton.tonal(
                        onPressed: c.busy ? null : () => c.setDefaultAssistant(),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Set'),
                      ),
              ),
              const Divider(indent: 56),
              SwitchListTile(
                secondary: const Icon(LucideIcons.power, size: 20, color: LunaColors.text),
                title: const Text('Power button long-press', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                subtitle: const Text('Hold Power to summon Luna', style: TextStyle(fontSize: 13, color: LunaColors.muted)),
                value: c.status.powerButtonTrigger,
                onChanged: c.busy ? null : (v) => c.setPowerButtonTrigger(v),
              ),
              const Divider(indent: 56),
              ListTile(
                leading: const Icon(LucideIcons.layoutGrid, size: 20, color: LunaColors.text),
                title: const Text('App access', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                subtitle: Text(
                  c.allowAllApps ? 'All apps' : '${c.allowedApps.length} selected',
                  style: const TextStyle(fontSize: 13, color: LunaColors.muted),
                ),
                trailing: const Icon(LucideIcons.chevronRight, size: 18, color: LunaColors.subtle),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => _AppAccessPage(controller: c)),
                ),
              ),
              const Divider(indent: 56),
              SwitchListTile(
                secondary: const Icon(LucideIcons.layers, size: 20, color: LunaColors.text),
                title: const Text('Background display', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                subtitle: const Text('Run apps on virtual screen', style: TextStyle(fontSize: 13, color: LunaColors.muted)),
                value: c.useBackground,
                onChanged: (v) => c.setUseBackground(v),
              ),
              const Divider(indent: 56),
              SwitchListTile(
                secondary: const Icon(LucideIcons.zap, size: 20, color: LunaColors.text),
                title: const Text('Low-latency mode', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                subtitle: const Text('Smaller frames and batched actions', style: TextStyle(fontSize: 13, color: LunaColors.muted)),
                value: c.fastMode,
                onChanged: (v) => c.setFastMode(v),
              ),
            ],
          ),
        ),
        if (c.history.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Recent',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: LunaColors.muted,
              ),
            ),
          ),
          Card(
            child: Column(
              children: [
                for (int i = 0; i < c.history.take(5).length; i++) ...[
                  if (i > 0) const Divider(indent: 16),
                  ListTile(
                    title: Text(
                      c.history[i].goal,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                    subtitle: c.history[i].result.isNotEmpty
                        ? Text(
                            c.history[i].result,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: LunaColors.muted),
                          )
                        : null,
                    trailing: Text(
                      c.history[i].status == 'done' ? 'Done' : c.history[i].status,
                      style: const TextStyle(fontSize: 12, color: LunaColors.muted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ModelTab extends StatefulWidget {
  final LunaController controller;
  const _ModelTab({required this.controller});

  @override
  State<_ModelTab> createState() => _ModelTabState();
}

class _ModelTabState extends State<_ModelTab> {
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        Card(
          child: Padding(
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
                if (_statusMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _statusMsg!,
                    style: TextStyle(
                      fontSize: 13,
                      color: _statusOk ? LunaColors.green : LunaColors.red,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MemoryTab extends StatefulWidget {
  final LunaController controller;
  const _MemoryTab({required this.controller});

  @override
  State<_MemoryTab> createState() => _MemoryTabState();
}

class _MemoryTabState extends State<_MemoryTab> {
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        Card(
          child: Padding(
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
        ),
        const SizedBox(height: 14),
        if (c.memories.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 28),
            child: Center(
              child: Text(
                'No saved notes',
                style: TextStyle(fontSize: 14, color: LunaColors.muted),
              ),
            ),
          )
        else
          Card(
            child: Column(
              children: [
                for (int i = 0; i < c.memories.length; i++) ...[
                  if (i > 0) const Divider(indent: 16),
                  ListTile(
                    title: Text(c.memories[i], style: const TextStyle(fontSize: 14)),
                    trailing: IconButton(
                      onPressed: () => c.removeMemory(i),
                      icon: const Icon(LucideIcons.x, size: 18, color: LunaColors.muted),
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

class _AppAccessPage extends StatefulWidget {
  final LunaController controller;
  const _AppAccessPage({required this.controller});

  @override
  State<_AppAccessPage> createState() => _AppAccessPageState();
}

class _AppAccessPageState extends State<_AppAccessPage> {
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
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              Card(
                child: SwitchListTile(
                  title: const Text('Allow all apps', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  value: c.allowAllApps,
                  onChanged: (v) => c.setAllowAllApps(v),
                ),
              ),
              if (!c.allowAllApps) ...[
                const SizedBox(height: 12),
                TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(LucideIcons.search, size: 18),
                    hintText: 'Search apps',
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      for (int i = 0; i < filtered.length; i++) ...[
                        if (i > 0) const Divider(indent: 16),
                        CheckboxListTile(
                          title: Text(filtered[i].label, style: const TextStyle(fontSize: 14)),
                          subtitle: Text(
                            filtered[i].packageName,
                            style: const TextStyle(fontSize: 12, color: LunaColors.muted),
                          ),
                          value: c.allowedApps.contains(filtered[i].packageName),
                          onChanged: (_) => c.toggleAllowedApp(filtered[i].packageName),
                        ),
                      ],
                    ],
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

class _PermissionsOnboardingScreen extends StatelessWidget {
  final LunaController controller;
  const _PermissionsOnboardingScreen({required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final st = c.status;
    final scheme = Theme.of(context).colorScheme;
    final engineReady = st.connected;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Set up Luna',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.4,
                    ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Grant permissions so Luna can run in the background and respond from anywhere.',
                style: TextStyle(fontSize: 14, color: LunaColors.muted),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: ListView(
                  children: [
                    _PermissionTile(
                      icon: LucideIcons.layers,
                      title: 'Draw over apps',
                      subtitle: 'Show the Ask Luna bar and Dynamic Island.',
                      granted: st.overlayPermission,
                      actionLabel: 'Allow',
                      onTap: () => c.bridge.requestOverlayPermission(),
                    ),
                    const SizedBox(height: 10),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(LucideIcons.terminal, size: 20, color: scheme.primary),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Engine access',
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                      ),
                                      Text(
                                        'Shizuku or Root for background virtual screen.',
                                        style: TextStyle(fontSize: 12.5, color: LunaColors.muted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (engineReady)
                                  Icon(LucideIcons.check, size: 18, color: scheme.primary),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<String>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(value: 'shizuku', label: Text('Shizuku')),
                                  ButtonSegment(value: 'root', label: Text('Root')),
                                ],
                                selected: {c.preferredMode},
                                onSelectionChanged: (s) {
                                  c.preferredMode = s.first;
                                  c.storage.savePreferredMode(s.first);
                                  c.refreshStatus();
                                },
                              ),
                            ),
                            if (!engineReady) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.tonal(
                                  onPressed: c.busy
                                      ? null
                                      : () => c.preferredMode == 'root'
                                          ? c.activateRoot()
                                          : c.activateShizuku(),
                                  child: Text(
                                    c.preferredMode == 'shizuku' ? 'Grant & enable Shizuku' : 'Enable Root',
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _PermissionTile(
                      icon: LucideIcons.mic,
                      title: 'Microphone',
                      subtitle: 'Speak commands with the mic button.',
                      granted: st.micPermission,
                      actionLabel: 'Allow',
                      onTap: () => c.requestMicPermission(),
                    ),
                    const SizedBox(height: 10),
                    _PermissionTile(
                      icon: LucideIcons.sparkles,
                      title: 'Default assistant',
                      subtitle: 'Summon Luna with Power long-press or gesture.',
                      granted: st.isDefaultAssistant,
                      actionLabel: 'Set',
                      onTap: engineReady ? () => c.setDefaultAssistant() : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => c.completeOnboarding(),
                  child: const Text('Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool granted;
  final String actionLabel;
  final VoidCallback? onTap;

  const _PermissionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: granted ? scheme.primary : LunaColors.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(subtitle, style: const TextStyle(fontSize: 12.5, color: LunaColors.muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (granted)
              Icon(LucideIcons.check, size: 18, color: scheme.primary)
            else
              FilledButton.tonal(
                onPressed: onTap,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(actionLabel),
              ),
          ],
        ),
      ),
    );
  }
}
