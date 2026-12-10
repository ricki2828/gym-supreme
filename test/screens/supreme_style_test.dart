import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/supreme_icon.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/theme/supreme_widgets.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'progress_fixtures.dart' as pf;

void main() {
  testWidgets('the rotation hero is a soft tint, not a flood', (tester) async {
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
    expect((box.decoration! as BoxDecoration).color, SupremeColors.gymSoft);
  });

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
}
