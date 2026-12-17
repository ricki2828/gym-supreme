import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/body_map.dart';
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

  test('recency colours collide with no workout-type or resting colour', () {
    final taken = <Color>[
      Ledger.push,
      Ledger.pull,
      Ledger.legs,
      Ledger.core,
      Ledger.engine,
      Ledger.card2,
      Lit.pb,
      const Color(0xFFC2E8AE), // resting hatch ground (body_map.dart)
    ];
    for (final b in RecencyBand.values) {
      final c = RecencyColours.of(b);
      if (c != null) expect(taken.contains(c), isFalse, reason: '$b');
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

  testWidgets('a recency map passes no resting or no-kit set', (tester) async {
    // The contract the screens follow: fills only.
    final map = BodyMap(ledger: true, fills: recencyFills({'chest': 0}));
    expect(map.resting, isEmpty);
    expect(map.noKit, isEmpty);
  });
}
