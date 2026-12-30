import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/progress_model.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

/// Switching `flex` off again after he used it: his history stays readable,
/// and nothing of his setup shows up in a plan. Runs in every suite without
/// the flag.
void main() {
  testWidgets('flag off after use: history reads, plans are the app\'s own', (
    tester,
  ) async {
    final catalog = eng.Catalog.fromJson(
      File('assets/exercises_taxonomy.json').readAsStringSync(),
      File('assets/exercises.json').readAsStringSync(),
    );
    progressRunner = (i) async => buildProgressFrom(i);
    liftDetailRunner = buildLiftDetailInline;
    var now = DateTime.utc(2026, 12, 1, 1).millisecondsSinceEpoch;
    final store = eng.MemoryStore();
    eng.GymEngine make(bool on) => eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(5),
      extrasLeavePlan: on,
    );
    final on = make(true);
    final g = on.gymFromPreset('condo', name: 'Condo gym');
    on.saveGym(g);
    eng.saveCustomExercise(
      store,
      catalog,
      eng.CustomExercise(
        id: 'custom-1',
        name: 'Ring rows',
        log: eng.CustomLog.weight,
        primary: eng.workoutType('push')!.muscles,
        appMayPlan: true,
      ),
    );
    eng.keepLift(
      store,
      const eng.KeptLift(exerciseId: 'pullups', scope: eng.KeptScope.all),
      today: 0,
    );
    // An own workout, saved to repeat.
    var s = eng.Session.start(
      eng.emptyWorkout(g.id),
      nowMs: now,
      tzOffsetMin: 480,
      workoutUuid: 'own-1',
    );
    for (final id in ['custom-1', 'pullups']) {
      final add = on.plannedAdd(gymId: g.id, exerciseId: id, openReps: true)!;
      s = eng.Session.queueEnd(s, add.item, loadKind: add.loadKind);
    }
    eng.setSaveToRepeat(store, 'own-1', 'Ups');
    while (s.currentSet != null) {
      now += 60000;
      final kg = s.exercises[s.current!.exercise].exerciseId == 'custom-1';
      s = eng.Session.done(
        s,
        s.currentSet!.setId,
        nowMs: now,
        loadG: kg ? 20000 : null,
        reps: 6,
      );
    }
    on.finishWorkout(eng.Session.finish(s, nowMs: now), rotation: true);
    now += 86400000;

    final deps = GymDeps(
      engine: make(false),
      port: FlakyPort(),
      catalog: catalog,
      appVersion: 'test',
      nowMs: () => now,
      tzOffsetMin: () => 480,
      store: store,
    );
    phone(tester);
    await tester.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await tester.pumpAndSettle();
    final lifts = find.byKey(const Key('today.hero.lifts'));
    for (final name in ['Ring rows', 'Pullups']) {
      expect(
        find.descendant(of: lifts, matching: find.text(name)),
        findsNothing,
      );
    }
    expect(find.byKey(const Key('today.hero.empty')), findsNothing);

    for (final tab in ['History', 'Progress', 'Settings', 'Today']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    // The stored workout still names his exercise.
    final w = store.workouts().single;
    expect(w.doneSets, hasLength(6));
    expect(catalog.exercise('custom-1')?.name, 'Ring rows');
    await tester.tap(find.text('History').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('6 sets'), findsWidgets);
  }, skip: Features.flex);
}
