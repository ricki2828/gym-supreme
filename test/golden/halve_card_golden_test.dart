import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';

import 'ledger_fixture.dart';

/// D2: the "Check your dumbbell weights" card on a workout detail screen, at
/// 1.0 and 1.3 text. Synthetic workout and loads; no real data.
void main() {
  Widget screen() => WorkoutDetailScreen(
    view: WorkoutDetailView(
      type: WorkoutType.push,
      startedAt: DateTime(2026, 12, 2, 9),
      gymName: 'Condo',
      durationS: 3300,
      volumeKg: 3480,
      lifts: [
        for (final n in ['Dumbbell bench press', 'Incline dumbbell press'])
          DetailLift(
            name: n,
            unit: LoadUnit.kgEach,
            sets: const [
              DetailSet(loadG: 40000, reps: 10, setId: 'a'),
              DetailSet(loadG: 40000, reps: 10, setId: 'b'),
              DetailSet(loadG: 40000, reps: 10, setId: 'c'),
            ],
          ),
      ],
    ),
    onEditSet: (_, _, _) {},
    onRemoveSet: (_) {},
    onDelete: () {},
    halveLines: const [
      HalveLineView(
        name: 'Dumbbell bench press',
        logged: 'logged 3 × 10 · 40 kg each hand',
        to: '20 kg',
      ),
      HalveLineView(
        name: 'Incline dumbbell press',
        logged: 'logged 3 × 10 · 36 kg each hand',
        to: '18 kg',
      ),
      HalveLineView(
        name: 'Barbell Bench Press - Medium Grip Dumbbell Variation Long Name',
        logged: 'logged 3 sets · 32 kg each hand',
        to: '16 kg',
      ),
    ],
    onHalve: () {},
    onKeep: () {},
  );

  for (final c in [(1.0, 'default', 900.0), (1.3, '1_3x', 1300.0)]) {
    testWidgets('halve card ${c.$2}', (tester) async {
      ledgerPhone(tester, textScale: c.$1, height: c.$3);
      final home = screen();
      await tester.pumpWidget(ledgerWrap(home));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byWidget(home),
        matchesGoldenFile('goldens/halve_card_${c.$2}.png'),
      );
    });
  }
}
