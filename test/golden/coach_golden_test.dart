import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/widgets/coach_widgets.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import '../screens/fixtures.dart' show pushPlan;
import 'ledger_fixture.dart';

/// The coach's three surfaces at 360 wide, text scale 1.0 and 1.3: the Today
/// chip (and what it shows once accepted), the Progress suggestion row (and
/// its empty state) and the plan-edit review. Synthetic copy and numbers
/// only. New goldens are red on the first CI run by design; commit
/// `goldens-pr-<N>`. Names: coach_*.png.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    double textScale = 1.0,
    double height = 640,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height);
    await tester.pumpWidget(
      ledgerWrap(
        Scaffold(
          backgroundColor: SupremeColors.bgPaper,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: build(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  void both(String name, Widget Function() build, {double height = 640}) {
    testWidgets(
      '$name at 1.0',
      (t) => shot(t, '${name}_1', build, height: height),
    );
    testWidgets(
      '$name at 1.3',
      (t) => shot(t, '${name}_13', build, textScale: 1.3, height: height),
    );
  }

  both(
    'coach_chip',
    () => Column(
      children: [
        CoachChip(
          title: '3 × 10 Cable crunch at the end, +6 min',
          why: 'No direct core work in 3 weeks',
          onAccept: () {},
          onSkip: () {},
        ),
        const SizedBox(height: 12),
        CoachAdded(
          text: 'Added to your next session: core finisher at the end.',
          onUndo: () {},
        ),
      ],
    ),
    height: 420,
  );

  both(
    'coach_row',
    () => Column(
      children: [
        CoachSuggestionRow(
          title: 'Add a set to your next Legs day',
          why: 'Legs ran behind the other lanes in 4 of 4 weeks',
          evidenceLabel: 'LEGS SETS · 4 WEEKS',
          values: const [5, 4, 6, 5],
          usual: 12,
          onApply: () {},
          onNotNow: () {},
        ),
        const CoachEmpty(days: 12, needed: 21),
      ],
    ),
    height: 760,
  );

  both(
    'coach_review',
    () => CoachReview(
      kicker: 'PLAN EDIT · PUSH DAY',
      before: const [
        CoachLine('Bench press 3 × 8'),
        CoachLine('Incline dumbbell press 3 × 10'),
        CoachLine('Triceps pushdown 3 × 12'),
      ],
      beforeMinutes: '40 min',
      after: const [
        CoachLine('Bench press 3 × 8'),
        CoachLine('Incline dumbbell press 3 × 10'),
        CoachLine('Triceps pushdown 3 × 12'),
        CoachLine('Cable crunch 3 × 10', tag: 'new'),
      ],
      afterMinutes: '46 min',
      minutesDelta: '+6',
      onDone: () {},
      onUndo: () {},
    ),
    height: 1100,
  );

  both(
    'coach_today',
    () => RotationHeroCard(
      type: WorkoutType.push,
      title: 'Push',
      dayLine: 'ROTATION · DAY 1 OF 3',
      muscleLine: 'Chest · Shoulders · Triceps',
      plan: pushPlan,
      gymName: 'Condo gym',
      alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
      onStart: () {},
      onAlternative: (_) {},
      onPickMuscles: () {},
      coach: CoachChip(
        title: '3 × 10 Cable crunch at the end, +6 min',
        why: 'No direct core work in 3 weeks',
        onAccept: () {},
        onSkip: () {},
      ),
    ),
    height: 1300,
  );
}
