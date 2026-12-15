import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/widgets/coach_widgets.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/fixtures.dart' show pushPlan;
import 'ledger_fixture.dart';

/// Gym Today, design A, at 360 wide and text scale 1.0 and 1.3: the planned
/// session with the coach line, the same with long lift names, the shaping
/// state, and the session in progress. Sample data only. New goldens are red
/// on the first CI run by design; commit `goldens-pr-<N>`.
const _longPlan = SessionPlanView(
  type: WorkoutType.legs,
  minutes: 50,
  items: [
    PlanItem(
      exerciseId: 'bulgarian-split-squat',
      name: 'Dumbbell Bulgarian split squat',
      sets: 3,
      reps: 8,
      loadG: 20000,
      unit: LoadUnit.kgEach,
    ),
    PlanItem(
      exerciseId: 'romanian-deadlift',
      name: 'Barbell Romanian deadlift',
      sets: 3,
      reps: 10,
      loadG: 60000,
      unit: LoadUnit.kg,
    ),
    PlanItem(
      exerciseId: 'leg-press',
      name: 'Leg press',
      sets: 3,
      reps: 12,
      loadG: 120000,
      unit: LoadUnit.kg,
    ),
  ],
);

Widget _hero({
  WorkoutType type = WorkoutType.push,
  SessionPlanView plan = pushPlan,
  String title = 'Push',
  bool coach = false,
  bool shaped = false,
}) => RotationHeroCard(
  type: type,
  title: title,
  dayLine: 'ROTATION · DAY 1 OF 3',
  muscleLine: type == WorkoutType.legs
      ? 'Quads · Hamstrings · Glutes'
      : 'Chest · Shoulders · Triceps',
  plan: plan,
  gymName: 'Condo gym',
  alternatives: type == WorkoutType.legs
      ? const [('push', 'Push'), ('pull', 'Pull')]
      : const [('pull', 'Pull'), ('legs', 'Legs')],
  onStart: () {},
  onAlternative: (_) {},
  onPickMuscles: () {},
  readyLine: 'Rested: last trained 5 days ago.',
  minutes: shaped ? 45 : null,
  onMinutes: shaped ? (_) {} : null,
  editing: shaped,
  onToggleEdit: shaped ? () {} : null,
  onSwapItem: shaped ? (_) {} : null,
  onRemoveItem: shaped ? (_) {} : null,
  onAddItem: shaped ? () {} : null,
  coach: coach
      ? CoachChip(
          title: '3 × 10 Cable crunch at the end, +6 min',
          why: 'No direct core work in 3 weeks',
          onAccept: () {},
          onSkip: () {},
        )
      : null,
);

Widget _page(Widget body) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Row(
      children: [
        Expanded(child: Text('GYM SUPREME', style: LedgerType.title())),
        GymChip(name: 'Condo gym', onTap: () {}, dark: true),
      ],
    ),
    const SizedBox(height: 16),
    body,
  ],
);

void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    double textScale = 1.0,
    double height = 1900,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height);
    await tester.pumpWidget(
      ledgerWrap(
        Scaffold(
          backgroundColor: SupremeColors.bgPaper,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: _page(build()),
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

  void both(String name, Widget Function() build, {double height = 1900}) {
    testWidgets(
      '$name at 1.0',
      (t) => shot(t, '${name}_1', build, height: height),
    );
    testWidgets(
      '$name at 1.3',
      (t) => shot(t, '${name}_13', build, textScale: 1.3, height: height),
    );
  }

  both('today_a_planned', () => _hero(coach: true));
  both(
    'today_a_legs_long_names',
    () => _hero(
      type: WorkoutType.legs,
      title: 'Legs',
      plan: _longPlan,
      shaped: true,
    ),
  );
  both(
    'today_a_resume_push',
    () => ResumeCard(
      type: WorkoutType.push,
      lift: 3,
      lifts: 5,
      set: 2,
      pausedWhen: 'Sunday',
      onResume: () {},
      onDiscard: () {},
    ),
    height: 700,
  );
  both(
    'today_a_resume_legs',
    () => ResumeCard(
      type: WorkoutType.legs,
      lift: 3,
      lifts: 6,
      set: 2,
      pausedWhen: 'Sunday',
      onResume: () {},
      onDiscard: () {},
    ),
    height: 700,
  );
}
