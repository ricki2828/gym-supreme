import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Icons, timings and haptics come from packages/supreme_kit. What is still
/// outside it is counted here and may only go down: a count above its number
/// fails. After removing some, lower the number.
const _limits = {
  'Icons.': 0,
  'Duration(milliseconds:': 67,
  'HapticFeedback.': 3,
};

final _patterns = {
  'Icons.': RegExp(r'\bIcons\.\w'),
  'Duration(milliseconds:': RegExp(r'\bDuration\(\s*milliseconds:'),
  'HapticFeedback.': RegExp(r'\bHapticFeedback\.\w'),
};

int _count(RegExp pattern, String source) => pattern
    .allMatches(source.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), ''))
    .length;

/// The app's own code and its packages, the kit and generated files left out.
Iterable<File> _sources() sync* {
  final roots = [
    Directory('lib'),
    for (final package in Directory('packages').listSync())
      if (package is Directory && !package.path.endsWith('supreme_kit'))
        Directory('${package.path}/lib'),
  ];
  for (final root in roots) {
    if (!root.existsSync()) continue;
    for (final file in root.listSync(recursive: true)) {
      if (file is File &&
          file.path.endsWith('.dart') &&
          !file.path.endsWith('.g.dart')) {
        yield file;
      }
    }
  }
}

void main() {
  test('the counter sees code, not comments or the kit\'s own names', () {
    final icons = _patterns['Icons.']!;
    expect(_count(icons, 'Icon(Icons.add);\n  // Icons.add\n'), 1);
    expect(_count(icons, 'LaneIcon(LaneIcons.plus)'), 0);
    final durations = _patterns['Duration(milliseconds:']!;
    expect(_count(durations, 'Duration(\n  milliseconds: 80,\n)'), 1);
  });

  for (final MapEntry(key: name, value: limit) in _limits.entries) {
    test('$name outside the kit: $limit at most', () {
      final sources = _sources().toList();
      expect(sources.length, greaterThan(50), reason: 'found the code');
      final found = <String, int>{
        for (final file in sources)
          file.path: _count(_patterns[name]!, file.readAsStringSync()),
      }..removeWhere((_, n) => n == 0);
      final total = found.values.fold(0, (a, b) => a + b);
      expect(
        total,
        lessThanOrEqualTo(limit),
        reason:
            'Use the kit instead (LaneIcons, SupremeMotion, SupremeHaptics). '
            'Where they are: $found',
      );
    });
  }
}
