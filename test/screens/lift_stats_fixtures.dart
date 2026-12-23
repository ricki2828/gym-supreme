import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/lift_history.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/lift_stats_sheet.dart';

import 'progress_fixtures.dart' as pf;

/// The stats sheet over the real engine, before any set of the lift today.
const press = 'dumbbell-bench-press';
const pushup = 'pushups';
const cable = 'cable-crossover';

final liftCatalog = eng.Catalog.fromJson(
  File('assets/exercises_taxonomy.json').readAsStringSync(),
  File('assets/exercises.json').readAsStringSync(),
);

final int liftNow = DateTime.utc(2026, 11, 26, 9).millisecondsSinceEpoch;

/// Synthetic sessions: a press trend here, push-ups here, a cable lift at
/// another gym only.
List<eng.WorkoutRecord> pressWeeks(int n, {String gym = 'g1'}) => [
  for (var i = 0; i < n; i++)
    pf.workout('press-$gym-$i', (n - i) * 4, [
      pf.set(press, 1, 18 + i, 10),
      pf.set(press, 2, 18 + i, 9),
      pf.set(press, 3, 18 + i, 8),
    ], gym: gym),
];

eng.WorkoutRecord cableElsewhere() =>
    pf.workout('cable', 5, [pf.set(cable, 1, 15, 12)], gym: 'g2');

eng.WorkoutRecord pushups() => pf.workout('push-ups', 3, const [
  eng.SetRecord(
    setId: 'pu1',
    exerciseId: pushup,
    exerciseName: pushup,
    exercisePosition: 0,
    setOrdinal: 1,
    reps: 14,
    completion: eng.Completion.adjusted,
  ),
]);

eng.RestStats aheadStats(String lift, List<eng.WorkoutRecord> history) {
  final store = eng.MemoryStore();
  for (final w in history) {
    store.upsertWorkout(w);
  }
  return LiftHistory.read(store).stats(
    lift,
    today: eng.WorkoutRecord(
      uuid: '',
      gymId: 'g1',
      startedAtMs: liftNow,
      tzOffsetMin: 0,
      endedAtMs: liftNow,
      sets: const [],
    ),
    catalog: liftCatalog,
  );
}

LiftStatsSheet aheadSheet(
  String lift,
  List<eng.WorkoutRecord> history, {
  String name = 'Dumbbell bench press',
  LoadUnit unit = LoadUnit.kgEach,
}) => LiftStatsSheet(
  name: name,
  unit: unit,
  stats: aheadStats(lift, history),
  nowMs: liftNow,
  tzOffsetMin: 0,
);
