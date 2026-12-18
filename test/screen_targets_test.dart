import 'package:flutter_test/flutter_test.dart';
import 'package:luna/services/luna_bridge.dart';
import 'package:luna/services/screen_targets.dart';

class _Display extends LunaBridge {
  int window = 21;
  int display = 7;
  List<Map> fields = [];

  @override
  Future<Map> dumpUi(int displayId) async {
    expect(displayId, 7);
    return {
      'displayId': display,
      'homePackage': 'example.launcher',
      'nodes': [
        ...fields,
        {'text': 'Clock', 'cx': 300, 'cy': 120},
        {
          'text': 'Timers',
          'clickable': true,
          'cx': 541,
          'cy': 900,
          'left': 500,
          'top': 860,
          'right': 580,
          'bottom': 940,
          'window': window,
        },
        {
          'text': 'secret',
          'editable': true,
          'cx': 122,
          'cy': 900,
          'password': true,
        },
      ],
    };
  }
}

void main() {
  late _Display phone;
  late ScreenTargets screen;
  setUp(() {
    phone = _Display();
    screen = ScreenTargets(7, {
      'sourceWidth': 1080,
      'sourceHeight': 2400,
      'width': 720,
      'height': 1600,
    });
  });

  test('Skyfall icon cannot be selected by ID or image coordinates', () async {
    phone.fields.add({
      'text': 'Ask Skyfall',
      'package': 'example.launcher',
      'clickable': true,
      'cx': 50,
      'cy': 50,
    });
    phone.fields.add({
      'text': 'Zenith Skyfall',
      'package': 'example.launcher',
      'clickable': true,
      'cx': 150,
      'cy': 150,
      'left': 100,
      'right': 200,
      'top': 100,
      'bottom': 200,
    });
    await screen.read(phone);
    expect(screen.summary, isNot(contains('Zenith Skyfall')));
    expect(screen.controls.single['label'], 'Timers');
    expect(
      await screen.resolve({'action': 'tap', 'x': 33.5, 'y': 33.5}, phone),
      isNull,
    );
    for (final type in ['tap', 'click', 'long_press']) {
      expect(
        await screen.resolve({'action': type, 'x': 91, 'y': 105}, phone),
        isNull,
      );
    }
  });

  test(
    'a contact named Skyfall remains selectable by ID and position',
    () async {
      phone.fields.add({
        'package': 'example.contacts',
        'text': 'Zenith Skyfall',
        'clickable': true,
        'cx': 150,
        'cy': 150,
      });
      await screen.read(phone);
      expect(screen.controls.first['label'], 'Zenith Skyfall');
      expect(
        (await screen.resolve({'action': 'click_node', 'id': 1}, phone))?['x'],
        150,
      );
      expect(
        (await screen.resolve({
          'action': 'tap',
          'x': 100,
          'y': 100,
        }, phone))?['y'],
        150,
      );
    },
  );

  test('the virtual display supplies exact native centers, not rounded grid points', () async {
    await screen.read(phone);
    expect(screen.summary, contains('#1 tap "Timers" [360,600]'));
    expect(screen.summary, isNot(contains('secret')));
    const click = {'action': 'click_node', 'id': 1};
    expect((await screen.resolve(click, phone))?['x'], 541);
    phone.window++;
    expect(await screen.resolve(click, phone), isNull);
    phone.display = 0;
    final other = ScreenTargets(7, {});
    await other.read(phone);
    expect(other.summary, isEmpty);
  });

  test(
    'scale image coordinates once for taps, long presses and swipes',
    () async {
      for (final type in ['tap', 'click', 'long_press']) {
        final point = await screen.resolve({
          'action': type,
          'x': 400,
          'y': 1500,
        }, phone);
        expect([point?['x'], point?['y']], [600, 2250]);
      }
      final drag = await screen.resolve({
        'action': 'swipe',
        'x1': 240,
        'y1': 1500,
        'x2': 460,
        'y2': 100,
      }, phone);
      expect(
        [drag?['x1'], drag?['y1'], drag?['x2'], drag?['y2']],
        [360, 2250, 690, 150],
      );
    },
  );

  test('raw taps recheck the row under the point without snapping', () async {
    await screen.read(phone);
    const tap = {'action': 'click', 'x': 350, 'y': 590};
    final result = await screen.resolve(tap, phone);
    expect([result?['x'], result?['y']], [525, 885]);
    phone.window++;
    expect(await screen.resolve(tap, phone), isNull);
    expect(screen.imagePoint(541, 900), '(360,600)');
  });

  test('no raw touches on a missing or mismatched frame', () async {
    for (final frame in [
      {'ok': false},
      {'ok': true, 'displayId': 0},
    ]) {
      final targets = ScreenTargets(7, frame);
      await targets.read(phone);
      expect(targets.summary, contains('#1 tap "Timers"'));
      expect(targets.summary, isNot(contains('[541,900]')));
      expect(
        await targets.resolve({'action': 'tap', 'x': 10, 'y': 20}, phone),
        isNull,
      );
      expect(
        (await targets.resolve({'action': 'click_node', 'id': 1}, phone))?['x'],
        541,
      );
    }
  });

  test('only a single focused non-password editor enables typing', () async {
    const editor = {
      'text': 'Search',
      'editable': true,
      'focused': true,
      'fieldKey': 'local-only',
      'cx': 33,
      'cy': 54,
    };
    for (final invalid in [
      {...editor, 'password': true},
      {...editor, 'focused': false},
      {...editor, 'editable': false},
      {...editor, 'fieldKey': ''},
    ]) {
      phone.fields = [invalid];
      final observed = ScreenTargets(7, {});
      await observed.read(phone);
      expect(observed.fieldKey, isNull);
      expect(observed.focusedId, isNull);
    }
    phone.fields = [editor, editor];
    final ambiguous = ScreenTargets(7, {});
    await ambiguous.read(phone);
    expect(ambiguous.fieldKey, isNull);
    phone.fields = [editor];
    await screen.read(phone);
    expect(screen.focusedId, 1);
    expect(screen.fieldKey, 'local-only');
    expect(screen.summary, isNot(contains('local-only')));
  });

  test('bad points and unknown IDs do not dispatch', () async {
    for (final x in [-1, 720, double.nan, double.infinity]) {
      expect(
        await screen.resolve({'action': 'click', 'x': x, 'y': 0}, phone),
        isNull,
      );
    }
    expect(
      await screen.resolve({'action': 'click_node', 'id': 1}, phone),
      isNull,
    );
  });
}
