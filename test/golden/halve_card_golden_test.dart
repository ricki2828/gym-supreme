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
      volumeKg: 2280,
      lifts: [
        for (final l in [
          ('Dumbbell bench press', 40000),
          ('Incline dumbbell press', 36000),
        ])
          DetailLift(
            name: l.$1,
            unit: LoadUnit.kgEach,
            sets: [
              for (final id in ['a', 'b', 'c'])
                DetailSet(loadG: l.$2, reps: 10, setId: id),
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
        logged: 'logged 3 × 10 at 40\u00A0kg',
        to: '20\u00A0kg each hand',
      ),
      HalveLineView(
        name: 'Incline dumbbell press',
        logged: 'logged 3 × 10 at 36\u00A0kg',
        to: '18\u00A0kg each hand',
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
