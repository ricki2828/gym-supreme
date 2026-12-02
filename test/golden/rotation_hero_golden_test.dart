import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/fixtures.dart';

/// F1 Today hero, against the approved mockup (f1.png). New goldens: red on
/// the first CI run by design; commit `goldens-pr-<N>`.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    WorkoutType type,
    String title, {
    double textScale = 1,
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
              muscleLine: 'Chest · Shoulders · Triceps',
              plan: pushPlan,
              gymName: 'Condo gym',
              alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
              onStart: () {},
              onAlternative: (_) {},
              onPickMuscles: () {},
              onGymTap: () {},
              onRotation: () {},
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: runSoloTheme().copyWith(scaffoldBackgroundColor: Lit.ground),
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
    (t) => shot(t, 'today_hero_pull', WorkoutType.pull, 'Pull'),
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
}
