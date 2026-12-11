import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/fixtures.dart';

/// F1 Today hero, against the approved mockup (f1.png). New goldens: red on
/// the first CI run by design; commit `goldens-pr-<N>`.
const _pullPlan = SessionPlanView(
  type: WorkoutType.pull,
  minutes: 45,
  items: [
    PlanItem(
      exerciseId: 'lat-pulldown',
      name: 'Lat pulldown',
      sets: 3,
      reps: 10,
      loadG: 45000,
      unit: LoadUnit.kg,
    ),
    PlanItem(
      exerciseId: 'one-arm-dumbbell-row',
      name: 'One-arm dumbbell row',
      sets: 3,
      reps: 10,
      loadG: 24000,
      unit: LoadUnit.kgEach,
    ),
    PlanItem(
      exerciseId: 'seated-cable-row',
      name: 'Seated cable row',
      sets: 3,
      reps: 12,
      loadG: 40000,
      unit: LoadUnit.kg,
    ),
    PlanItem(
      exerciseId: 'face-pull',
      name: 'Face pull',
      sets: 3,
      reps: 15,
      loadG: 20000,
      unit: LoadUnit.kg,
    ),
    PlanItem(
      exerciseId: 'dumbbell-curl',
      name: 'Dumbbell curl',
      sets: 3,
      reps: 12,
      loadG: 12000,
      unit: LoadUnit.kgEach,
    ),
  ],
);

void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    WorkoutType type,
    String title, {
    SessionPlanView plan = pushPlan,
    String muscles = 'Chest · Shoulders · Triceps',
    List<(String, String)> alternatives = const [
      ('pull', 'Pull'),
      ('legs', 'Legs'),
    ],
    double textScale = 1,
    bool shaped = false,
    String? warning,
  }) async {
    phone(tester, textScale: textScale);
    final home = Scaffold(
      backgroundColor: Lit.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            RotationHeroCard(
              type: type,
              title: title,
              dayLine: 'ROTATION · DAY 1 OF 3',
              muscleLine: muscles,
              plan: plan,
              gymName: 'Condo gym',
              alternatives: alternatives,
              onStart: () {},
              onAlternative: (_) {},
              onPickMuscles: () {},
              onGymTap: () {},
              onRotation: () {},
              minutes: shaped ? 45 : null,
              onMinutes: shaped ? (_) {} : null,
              editing: shaped,
              onToggleEdit: shaped ? () {} : null,
              onSwapItem: shaped ? (_) {} : null,
              onRemoveItem: shaped ? (_) {} : null,
              onAddItem: shaped ? () {} : null,
              warning: warning,
              onWarningAccept: warning == null ? null : () {},
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: gymAppTheme(),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets(
    'today hero: push',
    (t) => shot(t, 'today_hero_push', WorkoutType.push, 'Push'),
  );
  testWidgets(
    'today hero: pull',
    (t) => shot(
      t,
      'today_hero_pull',
      WorkoutType.pull,
      'Pull',
      plan: _pullPlan,
      muscles: 'Back · Rear delts · Biceps',
      alternatives: const [('push', 'Push'), ('legs', 'Legs')],
    ),
  );
  testWidgets(
    'today hero: push at 1.3x',
    (t) => shot(
      t,
      'today_hero_push_large_font',
      WorkoutType.push,
      'Push',
      textScale: 1.3,
    ),
  );
  // F9: shape mode (Swap / Remove per lift, + Add exercise, 30-45-60 chips).
  testWidgets(
    'today hero: shaped',
    (t) => shot(t, 'today_hero_shaped', WorkoutType.push, 'Push', shaped: true),
  );
  testWidgets(
    'today hero: warning',
    (t) => shot(
      t,
      'today_hero_warning',
      WorkoutType.push,
      'Push',
      warning: 'Chest · Triceps trained yesterday — do Pull instead?',
    ),
  );
}
