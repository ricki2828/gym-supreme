import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/session_strain.dart';
import 'package:gym_supreme/screens/engine_adapter.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';

/// The adapters pass a store value through to the view models, and say
/// nothing when there is none.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  var now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
  final store = eng.MemoryStore();
  final engine = eng.GymEngine(
    catalog: catalog,
    store: store,
    nowMs: () => now,
    tzOffsetMin: () => 480,
    random: Random(3),
  );
  final gym = engine.gymFromPreset('condo').withWeights('dumbbells', [
    for (var kg = 2; kg <= 24; kg += 2) kg * 1000,
  ]);
  engine.saveGym(gym);

  final plan = engine.suggest(
    gymId: gym.id,
    muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
    typeId: 'push',
  );
  var s = eng.Session.start(plan, nowMs: now, tzOffsetMin: 480);
  final steps = engine.loadSteps(
    gymId: gym.id,
    exerciseId: plan.items.first.exerciseId,
  );
  s = eng.Session.retarget(s, s.currentSet!.setId, loadG: steps.next(null));
  s = eng.Session.done(s, s.currentSet!.setId, nowMs: now += 40000);
  s = eng.Session.finish(s, nowMs: now += 600000);
  engine.saveFinished(s);
  final uuid = s.workoutUuid;
  final rows = engine.history();

  const sv = SessionStrain(
    id: 'x',
    startTs: 1,
    endTs: 2,
    strain: 11.4,
    covered: 0.99,
    isFinal: true,
    scoredAt: 3,
  );

  test('history row carries the value, or null', () {
    expect(historyRowOf(rows.single).strain, isNull);
    expect(historyRowOf(rows.single, strain: sv).strain, sv);
  });

  test('post-workout view carries the value, or null', () {
    final sum = engine.summary(uuid);
    postOf(SessionStrain? st) => postWorkoutViewOf(
      sum,
      row: rows.single,
      weekTypes: const {},
      unitByExercise: const {},
      strain: st,
    );
    expect(postOf(null).strain, isNull);
    expect(postOf(sv).strain, sv);
  });

  test('session summary view carries the value, or null', () {
    final sum = engine.summary(uuid);
    final insights = engine.insightsOrNull(uuid)!;
    SessionSummaryView v(SessionStrain? st) => sessionSummaryViewOf(
      insights,
      sum,
      type: null,
      startedAt: DateTime.utc(2026, 11, 24),
      gymName: 'g',
      weekTypes: const {},
      unitByExercise: const {},
      strain: st,
    );
    expect(v(null).strain, isNull);
    expect(v(sv).strain, sv);
  });

  test('workout detail view carries the value and the waiting flag', () {
    final w = store.workout(uuid)!;
    final plain = workoutDetailOf(w, gymName: 'g', catalog: catalog);
    expect(plain.strain, isNull);
    expect(plain.strainWaiting, isFalse);
    final both = workoutDetailOf(
      w,
      gymName: 'g',
      catalog: catalog,
      strain: sv,
      strainWaiting: true,
    );
    expect(both.strain, sv);
    expect(both.strainWaiting, isTrue);
  });
}
