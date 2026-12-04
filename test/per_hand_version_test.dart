import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart';

/// The halve card's era cutoff must not drift from the app's own version: a
/// build that says "each hand" must be at or above firstEachHandVersion.
void main() {
  test('pubspec version is at or above firstEachHandVersion', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    final v = parseAppVersion(line.substring('version:'.length).trim());
    expect(v, isNotNull, reason: line);
    final (a, b, c) = v!;
    final (x, y, z) = firstEachHandVersion;
    final ok = a != x ? a > x : (b != y ? b > y : c >= z);
    expect(ok, isTrue, reason: 'pubspec $a.$b.$c < $x.$y.$z');
  });
}
