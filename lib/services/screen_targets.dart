import 'dart:convert';

import 'luna_bridge.dart';

class ScreenTargets {
  final int display;
  final bool _hasImage;
  final int width, height, sourceWidth, sourceHeight;
  final List<Map<String, dynamic>> controls = [];
  final _blocked = <Map>[];
  final List<String> _lines = [];
  final List<String> texts = [];
  final _focusedFields = <int, String>{};
  String? layout;
  String packageName = '';

  static String? layoutOf(List nodes, {String? package}) {
    final controls = [
      for (final node in nodes.whereType<Map>())
        if ((package == null || node['package'] == package) &&
            node['password'] != true &&
            (node['clickable'] == true || node['editable'] == true))
          [
            node['window'],
            node['viewId'],
            node['text'],
            node['focused'],
            node['cx'],
            node['cy'],
            node['left'],
            node['top'],
            node['right'],
            node['bottom'],
          ],
    ];
    return controls.isEmpty ? null : jsonEncode(controls);
  }

  ScreenTargets(this.display, Map frame)
    : _hasImage =
          frame['ok'] != false &&
          (frame['displayId'] == null || frame['displayId'] == display),
      sourceWidth = frame['sourceWidth'] ?? 720,
      sourceHeight = frame['sourceHeight'] ?? 1280,
      width = frame['width'] ?? frame['sourceWidth'] ?? 720,
      height = frame['height'] ?? frame['sourceHeight'] ?? 1280;

  String get summary => _lines.join('; ');
  int? get focusedId =>
      _focusedFields.length == 1 ? _focusedFields.keys.single : null;
  String? get fieldKey => _focusedFields[focusedId];

  /// Label of the single focused editable field, for the model's prompt.
  String? get focusedLabel {
    final id = focusedId;
    if (id == null || id > controls.length) return null;
    final label = controls[id - 1]['label']?.toString().trim() ?? '';
    return label.isEmpty ? null : label;
  }

  /// The native field key for an editable control, when it is focused.
  String? fieldKeyFor(int id) => _focusedFields[id];

  /// Focused field key whose control contains a source-space point. Handles
  /// apps that briefly report more than one focused editable node.
  String? fieldKeyAt(double x, double y) {
    for (final entry in _focusedFields.entries) {
      if (entry.key < 1 || entry.key > controls.length) continue;
      if (_contains(controls[entry.key - 1], x, y)) return entry.value;
    }
    return fieldKey;
  }

  bool isEditable(int id) =>
      id >= 1 && id <= controls.length && controls[id - 1]['edit'] == true;

  String imagePoint(double x, double y) =>
      '(${(x * width / sourceWidth).floor()},${(y * height / sourceHeight).floor()})';

  Future<void> read(LunaBridge bridge) async {
    try {
      final ui = await bridge
          .dumpUi(display)
          .timeout(const Duration(seconds: 3));
      absorb(ui);
    } on Exception {
      // The screenshot is still usable when Android has no accessibility window.
    }
  }

  /// Reads UI nodes that were already dumped, so a caller can capture the
  /// frame and the node tree in parallel instead of dumping twice.
  void absorb(Map ui) {
    if (ui['displayId'] != null && ui['displayId'] != display) return;
    final nodes = ui['nodes'] as List? ?? const [];
    layout = layoutOf(nodes);
    for (final node in nodes.whereType<Map>()) {
      final pkg = node['package'];
      if (pkg is String && pkg.isNotEmpty) {
        packageName = pkg;
        break;
      }
    }
    for (final node in nodes.whereType<Map>().take(100)) {
      final x = node['cx'], y = node['cy'];
      if (x is! int ||
          y is! int ||
          x < 0 ||
          x >= sourceWidth ||
          y < 0 ||
          y >= sourceHeight ||
          node['password'] == true) {
        continue;
      }
      final text = node['text']?.toString().trim() ?? '';
      final label = text.isEmpty ? node['desc']?.toString().trim() ?? '' : text;
      if (label.isEmpty) continue;
      if (ui['homePackage'] != null &&
          node['package'] == ui['homePackage'] &&
          const {
            'zenith skyfall',
            'ask skyfall',
          }.contains(label.toLowerCase()) &&
          node['clickable'] == true) {
        _blocked.add(node);
        continue;
      }
      final editable = node['editable'] == true;
      var prefix = '';
      if (node['clickable'] == true || editable) {
        controls.add({
          'label': label,
          'cx': x,
          'cy': y,
          'edit': editable,
          'window': node['window'],
          'viewId': node['viewId'],
          for (final edge in ['left', 'right', 'top', 'bottom'])
            if (node[edge] is int) edge: node[edge],
        });
        prefix = '#${controls.length} ${editable ? 'edit' : 'tap'} ';
        final key = node['fieldKey'];
        if (editable &&
            node['focused'] == true &&
            key is String &&
            key.isNotEmpty) {
          _focusedFields[controls.length] = key;
        }
      }
      final location = _hasImage
          ? ' [${x * width ~/ sourceWidth},${y * height ~/ sourceHeight}]'
          : '';
      _lines.add('$prefix${jsonEncode(label)}$location');
      if (texts.length < 60 && !texts.contains(label)) texts.add(label);
    }
  }

  Future<bool> _stillVisible(Map target, LunaBridge bridge) async {
    final fresh = ScreenTargets(display, {
      'sourceWidth': sourceWidth,
      'sourceHeight': sourceHeight,
    });
    await fresh.read(bridge);
    return fresh.controls.any(
      (node) => target.keys.every((key) => node[key] == target[key]),
    );
  }

  Future<Map<String, dynamic>?> resolve(
    Map<String, dynamic> action,
    LunaBridge bridge,
  ) async {
    final type = action['action']?.toString().toLowerCase();
    if (type == 'click_node') {
      final id = action['id'];
      if (id is! int || id < 1 || id > controls.length) return null;
      final target = controls[id - 1];
      if (!await _stillVisible(target, bridge)) return null;
      return {
        'action': 'click',
        'x': target['cx'],
        'y': target['cy'],
        'reason': target['label'],
      };
    }
    if (!const {'click', 'tap', 'long_press', 'swipe'}.contains(type)) {
      return action;
    }
    if (!_hasImage) return null;
    final result = {...action};
    for (final suffix in type == 'swipe' ? ['1', '2'] : ['']) {
      final x = double.tryParse('${action['x$suffix']}');
      final y = double.tryParse('${action['y$suffix']}');
      if (x == null ||
          y == null ||
          !x.isFinite ||
          !y.isFinite ||
          x < 0 ||
          x >= width ||
          y < 0 ||
          y >= height) {
        return null;
      }
      result['x$suffix'] = x * sourceWidth / width;
      result['y$suffix'] = y * sourceHeight / height;
    }
    final start = type == 'swipe' ? '1' : '';
    if (_blocked.any(
      (node) => _contains(node, result['x$start'], result['y$start']),
    )) {
      return null;
    }
    if (type != 'swipe') {
      final x = result['x'] as double, y = result['y'] as double;
      // Never snap to a nearby row. Recheck the control under the requested point.
      final hit = controls.reversed
          .where((node) => _contains(node, x, y))
          .firstOrNull;
      if (hit != null && !await _stillVisible(hit, bridge)) return null;
    }
    return result;
  }

  static bool _contains(Map node, double x, double y) =>
      x >= (node['left'] ?? node['cx']) &&
      x < (node['right'] ?? node['cx'] + 1) &&
      y >= (node['top'] ?? node['cy']) &&
      y < (node['bottom'] ?? node['cy'] + 1);
}
