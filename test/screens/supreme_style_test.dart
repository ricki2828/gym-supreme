import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/gym_setup_screen.dart';
import 'package:gym_supreme/screens/picker_screen.dart';
import 'package:gym_supreme/screens/post_workout_screen.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/supreme_icon.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/theme/supreme_widgets.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'gym_setup_fixtures.dart';
import 'progress_fixtures.dart' as pf;
import 'session_summary_fixtures.dart';
import 'summary_fixtures.dart';

void main() {
  testWidgets(
    'the rotation hero is one field in its lane colour (Gym Today design A)',
    (tester) async {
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
              ),
            ),
          ),
        ),
      );
      final box = tester.widget<Container>(find.byKey(const Key('today.hero')));
      expect((box.decoration! as BoxDecoration).color, WorkoutType.push.colour);
    },
  );

  testWidgets('cold Today: mascot, and the tabs use the system icons', (
    tester,
  ) async {
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: eng.Catalog.fromJson(
        File('assets/exercises_taxonomy.json').readAsStringSync(),
        File('assets/exercises.json').readAsStringSync(),
      ),
      store: store,
      nowMs: () => pf.progressNow,
      tzOffsetMin: () => 0,
      random: Random(5),
    );
    engine.saveGym(engine.gymFromPreset('condo'));
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: GymRoot(
          deps: GymDeps(
            engine: engine,
            port: FlakyPort(),
            catalog: pf.progressCatalog,
            nowMs: () => pf.progressNow,
            tzOffsetMin: () => 0,
            store: store,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SupremeIcon), findsNWidgets(4));
    // The rotation hero (flag on) is its own picture; it may sit above.
    await tester.scrollUntilVisible(
      find.byType(SupremeSpotArt),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(SupremeSpotArt), findsOneWidget);
  });

  testWidgets('empty Progress: mascot', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressScreen(
          view: pf.view(const []),
          onOpenProfile: () {},
          onOpenLift: (_) {},
          onConfirm: (_) {},
        ),
      ),
    );
    expect(find.byType(SupremeSpotArt), findsOneWidget);
  });

  Future<Color?> ground(WidgetTester tester, Widget home) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
    return tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor;
  }

  testWidgets('picker is on Supreme paper', (tester) async {
    final c = await ground(
      tester,
      PickerScreen(
        gym: condo,
        days: storyDays,
        selected: pushSelection,
        plan: pushPlan,
      ),
    );
    expect(c, SupremeColors.bgPaper);
  });

  testWidgets('gym setup is on Supreme paper', (tester) async {
    final c = await ground(
      tester,
      GymSetupScreen(
        gyms: const [condo],
        currentGymId: condo.id,
        kit: condo.kit,
        equipment: equipmentFixture,
        presets: presetsFixture,
      ),
    );
    expect(c, SupremeColors.bgPaper);
  });

  testWidgets('session summary leads with a tinted hero', (tester) async {
    final c = await ground(tester, SessionSummaryScreen(view: fullSummary));
    expect(c, SupremeColors.bgPaper);
    expect(find.byType(SupremeHeroCard), findsOneWidget);
  });

  testWidgets('post-workout leads with a tinted hero, not a flood', (
    tester,
  ) async {
    final c = await ground(tester, PostWorkoutScreen(view: pushDone));
    expect(c, SupremeColors.bgPaper);
    expect(find.byType(SupremeHeroCard), findsOneWidget);
  });

  test('workout-type colours stay clearly apart', () {
    double apart(Color a, Color b) {
      final r = a.r - b.r, g = a.g - b.g, bl = a.b - b.b;
      return sqrt(r * r + g * g + bl * bl) * 255;
    }

    // Chips, dots and the heatmap use the first; heroes use the second.
    final sets = <String, Color Function(WorkoutType)>{
      'data': (t) => t.colour,
      'accent': supremeAccent,
    };
    for (final set in sets.entries) {
      for (final a in WorkoutType.values) {
        for (final b in WorkoutType.values.skip(a.index + 1)) {
          expect(
            apart(set.value(a), set.value(b)),
            greaterThan(60),
            reason: '${set.key}: ${a.name} and ${b.name}',
          );
        }
      }
    }
  });
}
