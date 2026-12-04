import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:gym_engine/sqlite_store.dart';
import 'package:test/test.dart';

/// D2 on an OLD-SCHEMA log: the pinned 0.1 database (schema v1, written by the
/// v0.1.0-dogfood code from synthetic data; never anyone's real log) is copied,
/// migrated by SqliteStore.open, and put through the halve card's exact edits.
/// Halve then undo must give back byte-equal set rows, nothing else may change,
/// and another workout must not move.
const fixtures = 'test/fixtures/db';

final catalog = Catalog.fromJson(
  File('../../assets/exercises_taxonomy.json').readAsStringSync(),
  File('../../assets/exercises.json').readAsStringSync(),
);

String freshCopy() {
  final dir = Directory.systemTemp.createTempSync('gs-d2');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = '${dir.path}/gym.db';
  File('$fixtures/v0_1.db').copySync(db);
  return db;
}

/// Every column of every set row of [uuid], in set_id order.
List<List<Object?>> setRows(SqliteStore s, String uuid) => [
  for (final r in s.db.select(
    'SELECT * FROM set_row WHERE workout_uuid = ? ORDER BY set_id',
    [uuid],
  ))
    [for (final k in r.keys) r[k]],
];

/// The workout row without edited_at_ms (the one column an edit moves).
List<Object?> workoutRow(SqliteStore s, String uuid) {
  final r = s.db.select('SELECT * FROM workout WHERE uuid = ?', [uuid]).first;
  return [
    for (final k in r.keys)
      if (k != 'edited_at_ms') r[k],
  ];
}

List<List<Object?>> hrRows(SqliteStore s, String uuid) => [
  for (final r in s.db.select(
    'SELECT * FROM hr_sample WHERE workout_uuid = ? ORDER BY t_ms',
    [uuid],
  ))
    [for (final k in r.keys) r[k]],
];

void main() {
  late SqliteStore store;
  late GymEngine engine;
  late int now;

  setUp(() {
    store = SqliteStore.open(freshCopy());
    addTearDown(store.close);
    now = DateTime.utc(2026, 12, 4).millisecondsSinceEpoch;
    engine = GymEngine(catalog: catalog, store: store, nowMs: () => now);
  });

  List<int> stepsOf(WorkoutRecord w, String id) =>
      engine.loadSteps(gymId: w.gymId, exerciseId: id).loadsG;

  test('the migrated 0.1 log has several workouts with dumbbell lifts', () {
    expect(store.schemaVersion, greaterThanOrEqualTo(2));
    final withDb = [
      for (final w in store.workouts())
        if (halveLines(w, catalog, (id) => stepsOf(w, id)).isNotEmpty) w,
    ];
    expect(withDb.length, greaterThanOrEqualTo(2));
    final lifts = {
      for (final w in withDb)
        for (final l in halveLines(w, catalog, (id) => stepsOf(w, id)))
          l.exerciseId,
    };
    expect(lifts.length, greaterThanOrEqualTo(2), reason: 'several lifts');
  });

  test('show card, halve, undo: set rows byte-equal, nothing else moves', () {
    // Every workout in the fixture ended before "now": stamp the build launch.
    ensurePerHandLabelSince(store, now);
    final all = store.workouts();
    final a = all.firstWhere(
      (w) => halveLines(w, catalog, (id) => stepsOf(w, id)).isNotEmpty,
    );
    final b = all.lastWhere(
      (w) =>
          w.uuid != a.uuid &&
          halveLines(w, catalog, (id) => stepsOf(w, id)).isNotEmpty,
    );
    final card = halveCardFor(a, catalog, store, (id) => stepsOf(a, id));
    expect(card, isNotNull, reason: 'the card shows on the old workout');

    final before = setRows(store, a.uuid);
    final workoutBefore = workoutRow(store, a.uuid);
    final hrBefore = hrRows(store, a.uuid);
    final otherBefore = (
      setRows(store, b.uuid),
      workoutRow(store, b.uuid),
      store.workout(b.uuid)!.editedAtMs,
    );
    expect(store.workout(a.uuid)!.editedAtMs, isNull, reason: 'untouched');

    // Showing the card wrote nothing: still byte-equal and unedited.
    expect(setRows(store, a.uuid), before);
    expect(store.workout(a.uuid)!.editedAtMs, isNull);

    // Halve: one editWorkout, exactly the app's edits.
    now += 1000;
    engine.editWorkout(a.uuid, halveEdits(card!));
    final halved = setRows(store, a.uuid);
    expect(halved, isNot(before));
    for (final l in card) {
      for (final e in l.edits) {
        final s = store
            .workout(a.uuid)!
            .sets
            .firstWhere((x) => x.setId == e.setId);
        expect(s.loadG, e.toG);
        expect(s.reps, e.reps, reason: 'reps never change');
      }
    }
    expect(store.workout(a.uuid)!.editedAtMs, now);
    // Another workout did not move.
    expect(setRows(store, b.uuid), otherBefore.$1);
    expect(workoutRow(store, b.uuid), otherBefore.$2);
    expect(store.workout(b.uuid)!.editedAtMs, otherBefore.$3);

    // Undo: the exact logged rows come back.
    now += 1000;
    engine.editWorkout(a.uuid, undoHalveEdits(card));
    expect(setRows(store, a.uuid), before, reason: 'byte-equal set rows');
    expect(workoutRow(store, a.uuid), workoutBefore);
    expect(hrRows(store, a.uuid), hrBefore);
    expect(setRows(store, b.uuid), otherBefore.$1);
    // The only difference left is the edited mark, as for any manual edit.
    expect(store.workout(a.uuid)!.editedAtMs, now);
  });

  test('halved sets equal a manual edit to the same loads (rows, volume)', () {
    final w = store.workouts().firstWhere(
      (w) => halveLines(w, catalog, (id) => stepsOf(w, id)).isNotEmpty,
    );
    final card = halveLines(w, catalog, (id) => stepsOf(w, id));
    // Manual: one edit per set, as History -> tap a set -> Change load.
    final manual = SqliteStore.open(freshCopy());
    addTearDown(manual.close);
    final me = GymEngine(catalog: catalog, store: manual, nowMs: () => now);
    engine.editWorkout(w.uuid, halveEdits(card));
    for (final l in card) {
      for (final e in l.edits) {
        me.editWorkout(w.uuid, [
          WorkoutEdit.setValues(e.setId, loadG: e.toG, reps: e.reps),
        ]);
      }
    }
    expect(setRows(store, w.uuid), setRows(manual, w.uuid));
    // Best e1RM and PBs, from the same calls the lift page reads
    // (StrengthAnalysis.bestFor / pbHistory / liftDetail), per halved lift.
    StrengthAnalysis analysis(SqliteStore st) => StrengthAnalysis(
      workouts: st.workouts(),
      catalog: catalog,
      nowMs: now,
      deletedUuids: st.deletedWorkoutUuids().toSet(),
    );
    final halvedA = analysis(store);
    final manualA = analysis(manual);
    for (final l in card) {
      final h = halvedA.bestFor(l.exerciseId);
      final m = manualA.bestFor(l.exerciseId);
      expect(h?.best.e1rm, m?.best.e1rm, reason: '${l.exerciseId} best e1RM');
      expect(h?.bestSolid?.e1rm, m?.bestSolid?.e1rm, reason: 'best solid');
      expect(
        [for (final p in halvedA.pbHistory(l.exerciseId)) p.point.e1rm],
        [for (final p in manualA.pbHistory(l.exerciseId)) p.point.e1rm],
        reason: '${l.exerciseId} PBs',
      );
      expect(
        halvedA.liftDetail(l.exerciseId)?.best?.e1rm,
        manualA.liftDetail(l.exerciseId)?.best?.e1rm,
        reason: '${l.exerciseId} lift page best',
      );
    }
    expect(
      store.workout(w.uuid)!.volumeGReps,
      manual.workout(w.uuid)!.volumeGReps,
    );
    expect(
      [for (final r in engine.history(limit: 50)) r.volumeKg],
      [for (final r in me.history(limit: 50)) r.volumeKg],
    );
  });
}
