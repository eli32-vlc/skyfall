import 'dart:convert';

import 'luna_bridge.dart';

class ScreenTargets {
  final int display;
  final int width, height, sourceWidth, sourceHeight;
  final List<Map<String, dynamic>> controls = [];
  final List<String> _lines = [];

  ScreenTargets(this.display, Map frame)
    : sourceWidth = frame['sourceWidth'] ?? 720,
      sourceHeight = frame['sourceHeight'] ?? 1280,
      width = frame['width'] ?? frame['sourceWidth'] ?? 720,
      height = frame['height'] ?? frame['sourceHeight'] ?? 1280;

  String get summary => _lines.join('; ');

  Future<void> read(LunaBridge bridge) async {
    try {
      final ui = await bridge
          .dumpUi(display)
          .timeout(const Duration(seconds: 3));
      if (ui['displayId'] != null && ui['displayId'] != display) return;
      final nodes = ui['nodes'] as List? ?? const [];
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
        final label = text.isEmpty
            ? node['desc']?.toString().trim() ?? ''
            : text;
        if (label.isEmpty) continue;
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
          });
          prefix = '#${controls.length} ${editable ? 'edit' : 'tap'} ';
        }
        final px = (x * width ~/ sourceWidth);
        final py = (y * height ~/ sourceHeight);
        _lines.add('$prefix${jsonEncode(label)} [$px,$py]');
      }
    } on Exception {
      // The screenshot is still usable when Android has no accessibility window.
    }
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
      final fresh = ScreenTargets(display, {
        'sourceWidth': sourceWidth,
        'sourceHeight': sourceHeight,
      });
      await fresh.read(bridge);
      if (!fresh.controls.any(
        (node) => target.keys.every((key) => node[key] == target[key]),
      )) {
        return null;
      }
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
    return result;
  }
}
