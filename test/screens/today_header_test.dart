import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

/// The Today header owns the gym chip now (the flooded hero has no small
/// text): with the hero on it still opens the switcher, and a long gym name
/// ellipsizes instead of overflowing at large text.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );

  GymDeps depsWith(List<String> names) {
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => DateTime.utc(2026, 12, 1, 1).millisecondsSinceEpoch,
      tzOffsetMin: () => 480,
      random: Random(5),
    );
    for (final n in names) {
      engine.saveGym(engine.gymFromPreset('condo', name: n));
    }
    return GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      appVersion: 'test',
      nowMs: () => DateTime.utc(2026, 12, 1, 1).millisecondsSinceEpoch,
      tzOffsetMin: () => 480,
      store: store,
    );
  }

  Widget hero() => RotationHeroCard(
    type: WorkoutType.push,
    title: 'Push',
    dayLine: 'ROTATION · DAY 1 OF 3',
    muscleLine: 'Chest · Shoulders · Triceps',
    plan: pushPlan,
    alternatives: const [('pull', 'Pull')],
    onStart: () {},
    onAlternative: (_) {},
    onPickMuscles: () {},
  );

  testWidgets('hero on, two gyms: the header chip opens the switcher', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final deps = depsWith(['Condo gym', 'Hotel gym']);
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: GymRoot(deps: deps, todayHero: hero()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('today.hero')), findsOneWidget);
    final chip = find.byType(GymChip);
    expect(chip, findsOneWidget);
    expect(tester.getSemantics(chip).label, contains('Change gym'));
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('SWITCH GYM'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('one gym: its name is plain text, not a button', (tester) async {
    final handle = tester.ensureSemantics();
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: GymRoot(deps: depsWith(['Condo gym']), todayHero: hero()),
      ),
    );
    await tester.pumpAndSettle();
    final chip = find.byType(GymChip);
    expect(tester.getSemantics(chip).label, 'Gym: Condo gym');
    expect(
      find.descendant(of: chip, matching: find.byType(InkWell)),
      findsNothing,
    );
    expect(
      find.descendant(of: chip, matching: find.byType(DecoratedBox)),
      findsNothing,
      reason: 'no pill border',
    );
    expect(tester.getSize(chip).height, 48, reason: 'the row does not move');
    handle.dispose();
  });

  testWidgets('a long gym name does not overflow the header at 1.3', (
    tester,
  ) async {
    final deps = depsWith(['The Very Long Named Garage Gym Annex Building']);
    phone(tester, textScale: 1.3);
    await tester.pumpWidget(
      MaterialApp(
        home: GymRoot(deps: deps, todayHero: hero()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('GYM SUPREME'), findsOneWidget);
  });
}
