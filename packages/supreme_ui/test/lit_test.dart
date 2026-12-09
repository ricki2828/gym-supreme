import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// Euclidean RGB distance, 0-441.
double _distance(Color a, Color b) {
  final dr = (a.r - b.r) * 255, dg = (a.g - b.g) * 255, db = (a.b - b.b) * 255;
  return math.sqrt(dr * dr + dg * dg + db * db);
}

void main() {
  test('PB cyan is reserved: every session type sits well away from it', () {
    for (final c in Lit.sessionTypes) {
      expect(
        _distance(c, Lit.pb),
        greaterThan(90),
        reason: '$c too close to PB cyan',
      );
    }
  });

  test('session type colours are distinct from each other', () {
    final types = Lit.sessionTypes;
    for (var i = 0; i < types.length; i++) {
      for (var j = i + 1; j < types.length; j++) {
        expect(_distance(types[i], types[j]), greaterThan(90));
      }
    }
  });

  test('ink on the LIT ground reads at 7:1 or better', () {
    final a = Lit.ground.computeLuminance() + 0.05;
    final b = Lit.ink.computeLuminance() + 0.05;
    expect(a > b ? a / b : b / a, greaterThan(7));
  });

  test('onColour reads on every pastel and type colour', () {
    double cr(Color x, Color y) {
      final p = x.computeLuminance() + 0.05, q = y.computeLuminance() + 0.05;
      return p > q ? p / q : q / p;
    }

    // Light type colours (spec v2 section 4) are data colours: the label on
    // one is white or text, whichever is higher, and must be readable.
    for (final c in Lit.sessionTypes) {
      expect(cr(c, Ledger.labelOn(c)), greaterThan(3.0), reason: '$c');
    }
    for (final c in [Lit.rest, Lit.pb, Ledger.hero]) {
      final a = c.computeLuminance() + 0.05;
      final b = Lit.onColour.computeLuminance() + 0.05;
      expect(a / b, greaterThan(4.5), reason: '$c');
    }
  });

  test('the copied theme builds in both brightnesses', () {
    expect(runSoloTheme().brightness, Brightness.light);
    expect(gymTheme().brightness, Brightness.light);
    expect(gymTheme().scaffoldBackgroundColor, Ledger.bg);
    expect(
      runSoloTheme(brightness: Brightness.dark).brightness,
      Brightness.dark,
    );
  });
}
