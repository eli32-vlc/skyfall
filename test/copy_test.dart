import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Keeps user-facing copy plain. Scans only lib/ui.
void main() {
  test('UI copy has no filler or banned punctuation', () {
    final banned = <RegExp>[
      RegExp('—'),
      RegExp(r'\bworth\b', caseSensitive: false),
      RegExp(r'\bthe whole\b', caseSensitive: false),
      RegExp(r'\bnot just\b', caseSensitive: false),
      RegExp(r"\bhere's\b", caseSensitive: false),
      RegExp(r'\bquietly\b', caseSensitive: false),
      RegExp(r'\bsettled\b', caseSensitive: false),
      RegExp(r'\bmost people\b', caseSensitive: false),
      RegExp(r'\bhonest\b', caseSensitive: false),
      RegExp(r'\bdelve\b', caseSensitive: false),
      RegExp(r'\bleverage\b', caseSensitive: false),
      RegExp(r'\bseamless\b', caseSensitive: false),
      RegExp(r'\brobust\b', caseSensitive: false),
      RegExp(r'\bunpack\b', caseSensitive: false),
      RegExp(r'\bat the end of the day\b', caseSensitive: false),
    ];
    final files = Directory('lib/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    for (final file in files) {
      final text = file.readAsStringSync();
      for (final pattern in banned) {
        expect(
          pattern.hasMatch(text),
          isFalse,
          reason: '${file.path} contains ${pattern.pattern}',
        );
      }
    }
  });
}
