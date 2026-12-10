import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/body_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import 'fixtures.dart';
import 'summary_fixtures.dart';

/// [days] by workout type; null = never. Under 2 days is resting.
Map<String, eng.MuscleStatus> status({int? push, int? pull, int? legs}) => {
  for (final (type, d) in [('push', push), ('pull', pull), ('legs', legs)])
    for (final m in eng.workoutType(type)!.muscles)
      m: eng.MuscleStatus(
        muscleId: m,
        lastTrainedAtMs: d == null ? null : 1,
        daysSince: d,
        resting: d != null && d < 2,
        uncoveredAtGym: false,
      ),
};

void main() {
  group('readinessOf', () {
    test('rotation: the next type when it is rested', () {
      final r = readinessOf(
        status(push: 5, pull: 1, legs: 9),
        upcoming: ['push', 'pull', 'legs'],
      );
      expect(r.headline, 'Ready for Push');
      expect(r.detail, 'Last trained 5 days ago.');
    });

    test('rotation: skips a resting next type, and says so', () {
      final r = readinessOf(
        status(push: 1, pull: 4, legs: 9),
        upcoming: ['push', 'pull', 'legs'],
      );
      expect(r.headline, 'Ready for Pull');
      expect(r.detail, 'Last trained 4 days ago. Push is still resting.');
    });

    test('no rotation: the longest rested', () {
      final r = readinessOf(status(push: 3, pull: 4, legs: 9));
      expect(r.headline, 'Ready for Legs');
      expect(r.detail, 'Last trained 9 days ago.');
    });

    test('never trained: no rested-days claim', () {
      final r = readinessOf(status(), upcoming: ['push', 'pull', 'legs']);
      expect(r.headline, 'Ready for Push');
      expect(r.detail, 'No hard sets yet.');
    });

    test('Engine next: says Engine, like Today', () {
      final r = readinessOf(
        status(push: 5, pull: 5, legs: 5),
        upcoming: ['engine', 'push', 'pull'],
        plannable: {'push', 'pull'},
      );
      expect(r.headline, 'Ready for Engine');
      expect(r.detail, 'Next in your rotation.');
    });

    test('a type this gym has no lifts for is not offered', () {
      final r = readinessOf(
        status(push: 5, pull: 4, legs: 9),
        upcoming: ['push', 'pull', 'legs'],
        plannable: {'pull', 'legs'},
      );
      expect(r.headline, 'Ready for Pull');
    });

    test('a date ahead of the clock makes no days claim', () {
      final s = status(push: 5);
      final ahead = {
        for (final e in s.entries)
          e.key: eng.MuscleStatus(
            muscleId: e.key,
            lastTrainedAtMs: 1,
            daysSince: 0,
            resting: false,
            uncoveredAtGym: false,
          ),
      };
      final r = readinessOf(ahead, upcoming: ['push']);
      expect(r.headline, 'Ready for Push');
      expect(r.detail, '');
    });

    test('everything resting: rest day', () {
      final r = readinessOf(status(push: 0, pull: 1, legs: 1));
      expect(r.headline, 'Rest day');
      expect(r.detail, 'Each workout has a muscle trained in the last 48 h.');
    });
  });

  testWidgets('body section: verdict on top, muscle list behind a tap', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BodySection(
              muscles: bodyMuscles,
              verdict: Readiness('Ready for Push', 'Last trained 5 days ago.'),
              collapseList: true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('READY FOR PUSH'), findsOneWidget);
    expect(find.text('Last trained 5 days ago.'), findsOneWidget);
    expect(find.text('Abs', findRichText: true), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('body.every')));
    await tester.tap(find.byKey(const Key('body.every')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Abs', findRichText: true), findsWidgets);
  });

  testWidgets('hero card: ready line shows, footnote gone', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RotationHeroCard(
              type: WorkoutType.push,
              title: 'Push',
              dayLine: 'ROTATION · DAY 1 OF 3',
              muscleLine: 'Chest',
              plan: pushPlan,
              gymName: 'Condo gym',
              alternatives: const [('pull', 'Pull')],
              onStart: () {},
              onAlternative: (_) {},
              onPickMuscles: () {},
              readyLine: 'Rested: last trained 5 days ago.',
            ),
          ),
        ),
      ),
    );
    expect(find.text('Rested: last trained 5 days ago.'), findsOneWidget);
    expect(find.textContaining('Picking muscles'), findsNothing);
  });
}
