import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/recency.dart';
import 'package:supreme_ui/supreme_ui.dart';

void main() {
  test('band edges', () {
    const want = {
      0: RecencyBand.recent,
      3: RecencyBand.recent,
      4: RecencyBand.week,
      7: RecencyBand.week,
      8: RecencyBand.month,
      30: RecencyBand.month,
      31: RecencyBand.neglected,
      400: RecencyBand.neglected,
    };
    for (final e in want.entries) {
      expect(recencyBand(e.key), e.value, reason: '${e.key} days');
    }
    expect(recencyBand(null), RecencyBand.neglected);
  });

  test('fills leave neglected muscles out so they draw unlit', () {
    final f = recencyFills({
      'chest': 1,
      'lats': 5,
      'quads': 20,
      'calves': 31,
      'abs': null,
    });
    expect(f, {
      'chest': RecencyColours.recent,
      'lats': RecencyColours.week,
      'quads': RecencyColours.month,
    });
  });

  test('recency colours stay clear of every colour with a meaning', () {
    double dist(Color a, Color b) {
      final dr = (a.r - b.r) * 255, dg = (a.g - b.g) * 255;
      final db = (a.b - b.b) * 255;
      return math.sqrt(dr * dr + dg * dg + db * db);
    }

    final taken = <String, Color>{
      'push': Ledger.push,
      'pull': Ledger.pull,
      'legs': Ledger.legs,
      'core': Ledger.core,
      'engine': Ledger.engine,
      'unlit': Ledger.card2,
      'error': Ledger.error,
      'pb': Lit.pb,
      'resting ground': const Color(0xFFC2E8AE), // body_map.dart
    };
    final bands = [for (final b in RecencyBand.values) ?RecencyColours.of(b)];
    for (final c in bands) {
      for (final t in taken.entries) {
        // The 4-7 day amber may sit nearer Core: chosen by Ricki, 29-Dec.
        final near = c == RecencyColours.week && t.key == 'core';
        expect(
          dist(c, t.value),
          greaterThanOrEqualTo(near ? 49 : 60),
          reason: t.key,
        );
      }
    }
    // And from each other, so neighbouring bands stay apart.
    for (var i = 0; i < bands.length; i++) {
      for (var k = i + 1; k < bands.length; k++) {
        // Same choice: amber and gold are nearer, and gold has its edge.
        final near =
            bands[i] == RecencyColours.week && bands[k] == RecencyColours.month;
        expect(dist(bands[i], bands[k]), greaterThanOrEqualTo(near ? 44 : 60));
      }
    }
  });

  // P1-6: 4-7 d was 2.04:1 and 8-30 d 1.27:1 on the white card.
  test('every band reaches 3:1 on the card, by its fill or its edge', () {
    double ratio(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    for (final b in RecencyBand.values) {
      final fill = RecencyColours.of(b);
      if (fill == null) continue; // unlit: ringed in text3
      expect(
        ratio(RecencyColours.edgeOf(fill) ?? fill, Ledger.card),
        greaterThanOrEqualTo(3),
        reason: '$b',
      );
    }
  });

  group('longestWithout', () {
    test('never trained comes first, in map order', () {
      expect(longestWithout({'chest': 40, 'calves': null, 'abs': null}), (
        'calves',
        null,
      ));
    });
    test('otherwise the most days', () {
      expect(longestWithout({'chest': 2, 'hamstrings': 12, 'abs': 9}), (
        'hamstrings',
        12,
      ));
    });
    test('nothing trained at all: no line', () {
      expect(longestWithout({'chest': null, 'abs': null}), isNull);
      expect(longestWithout({}), isNull);
    });
  });

  testWidgets('legend says every band in words', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: RecencyLegend())),
    );
    for (final b in RecencyBand.values) {
      expect(find.text(recencyLabel(b)), findsOneWidget);
    }
  });

  testWidgets('the key reads every band out, built from the bands', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: RecencyLegend())),
    );
    final label = tester.getSemantics(find.byType(RecencyLegend)).label;
    for (final b in RecencyBand.values) {
      expect(label, contains(recencyColourName(b)), reason: '$b');
      expect(label, contains(recencyLabel(b).toLowerCase()), reason: '$b');
    }
    handle.dispose();
  });

  test('map semantics name the muscles in each band', () {
    final s = recencySemantics(
      {'chest': 1, 'lats': 5, 'quads': 20, 'calves': null},
      {'chest': 'Chest', 'lats': 'Lats', 'quads': 'Quads', 'calves': 'Calves'},
    );
    expect(s, contains('Trained 0-3 days ago: chest.'));
    expect(s, contains('Trained 4-7 days ago: lats.'));
    expect(s, contains('Trained 8-30 days ago: quads.'));
    expect(s, contains('Over 30 days or never: calves.'));
  });
}
