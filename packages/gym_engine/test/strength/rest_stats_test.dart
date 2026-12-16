import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const day = 86400000;
final t0 = DateTime.utc(2026, 11, 1, 9).millisecondsSinceEpoch;

const bench = 'db-bench';

/// One workout on day [d]; [sets] are (reps, kg).
WorkoutRecord w(
  String id,
  int d,
  List<(int, int)> sets, {
  String ex = bench,
  String gym = 'g',
  Completion completion = Completion.tapUnchanged,
}) => WorkoutRecord(
  uuid: id,
  gymId: gym,
  startedAtMs: t0 + d * day,
  tzOffsetMin: 0,
  endedAtMs: t0 + d * day + 3600000,
  sets: [
    for (var i = 0; i < sets.length; i++)
      SetRecord(
        setId: '$id-$i',
        exerciseId: ex,
        exerciseName: ex,
        exercisePosition: 0,
        setOrdinal: i + 1,
        completion: completion,
        reps: sets[i].$1,
        loadG: sets[i].$2 * 1000,
      ),
  ],
);

void main() {
  final catalog = Catalog.fromJson(
    File('../../assets/exercises_taxonomy.json').readAsStringSync(),
    File('../../assets/exercises.json').readAsStringSync(),
  );
  final dumbbell = catalog.exercises.firstWhere((e) => e.load == 'dumbbell').id;
  final stack = catalog.exercises.firstWhere((e) => e.load == 'stack').id;

  RestStats run(
    List<WorkoutRecord> history,
    WorkoutRecord today, {
    String? ex,
    Set<String> confirmed = const {},
  }) => restStats(
    exerciseId: ex ?? dumbbell,
    history: history,
    today: today,
    catalog: catalog,
    confirmedSetIds: confirmed,
  );

  WorkoutRecord d(String id, int n, List<(int, int)> s, {String gym = 'g'}) =>
      w(id, n, s, ex: dumbbell, gym: gym);

  final history = [
    d('a', 0, [(10, 20), (10, 20)]),
    d('b', 3, [(10, 22), (9, 22), (8, 22)]),
  ];

  test('this set against the same set last time', () {
    final r = run(history, d('t', 7, [(10, 22), (10, 22)]));
    expect(r.todaySets, const [
      RestSet(reps: 10, loadG: 22000),
      RestSet(reps: 10, loadG: 22000),
    ]);
    expect(r.lastSets[1], const RestSet(reps: 9, loadG: 22000));
    expect(r.lastAtMs, t0 + 3 * day);
  });

  test('a lift entered twice today keeps its sets in order', () {
    final first = d('t', 7, [(10, 22), (10, 22)]);
    final again = d('u', 7, [(6, 24)]).sets.single;
    final r = run(
      history,
      WorkoutRecord(
        uuid: 't',
        gymId: 'g',
        startedAtMs: first.startedAtMs,
        tzOffsetMin: 0,
        endedAtMs: first.endedAtMs,
        sets: [
          ...first.sets,
          SetRecord(
            setId: 't-again',
            exerciseId: dumbbell,
            exerciseName: dumbbell,
            exercisePosition: 3,
            setOrdinal: again.setOrdinal,
            completion: again.completion,
            reps: again.reps,
            loadG: again.loadG,
          ),
        ],
      ),
    );
    expect(r.todaySets.last, const RestSet(reps: 6, loadG: 24000));
    expect(r.todaySets.map((s) => s.no), [1, 2, 3]);
  });

  test('a timed entry of the same lift does not shift set numbers', () {
    final t = d('t', 7, [(10, 22)]);
    final reps = t.sets.single;
    final r = run(
      history,
      WorkoutRecord(
        uuid: 't',
        gymId: 'g',
        startedAtMs: t.startedAtMs,
        tzOffsetMin: 0,
        endedAtMs: t.endedAtMs,
        sets: [
          SetRecord(
            setId: 't-timed',
            exerciseId: dumbbell,
            exerciseName: dumbbell,
            exercisePosition: 0,
            setOrdinal: 1,
            kind: SetKind.timed,
            completion: reps.completion,
          ),
          SetRecord(
            setId: 't-reps',
            exerciseId: dumbbell,
            exerciseName: dumbbell,
            exercisePosition: 2,
            setOrdinal: 1,
            completion: reps.completion,
            reps: reps.reps,
            loadG: reps.loadG,
          ),
        ],
      ),
    );
    expect(r.todaySets.single.no, 1);
  });

  test('last time is this gym only', () {
    final r = run([
      ...history,
      d('c', 5, [(5, 30)], gym: 'other'),
    ], d('t', 7, [(10, 22)]));
    expect(r.lastAtMs, t0 + 3 * day);
  });

  test('the trend ends with today and reports the change since its first', () {
    final r = run(history, d('t', 7, [(10, 22)]));
    expect(r.points.map((p) => p.today), [false, false, true]);
    expect(r.points.last.e1rmG, closeTo(22000 * (1 + 10 / 30), 0.01));
    expect(r.changePct, closeTo(0.1, 0.0001));
    expect(r.firstTrend, isFalse);
  });

  test('the trend keeps the newest $restChartPoints sessions', () {
    final r = run([
      for (var i = 0; i < 12; i++) d('h$i', i, [(8, 20)]),
    ], d('t', 20, [(8, 20)]));
    expect(r.points.length, restChartPoints);
    expect(r.points.last.today, isTrue);
    expect(r.points.first.atMs, t0 + 5 * day);
  });

  test('a set over the best est. 1RM is a new best; equalling it is not', () {
    final equal = run(history, d('t', 7, [(10, 22)]));
    expect(equal.newBest, isFalse);
    final over = run(history, d('t', 7, [(10, 22), (9, 24)]));
    expect(over.newBest, isTrue);
    expect(over.bestG, closeTo(24000 * 1.3, 0.01));
    expect(over.previousBestG, closeTo(22000 * (1 + 10 / 30), 0.01));
  });

  test('a likely typo is not a new best and is not drawn', () {
    final r = run(history, d('t', 7, [(10, 80)]));
    expect(r.newBest, isFalse);
    expect(r.points.any((p) => p.today), isFalse);
    expect(r.repMaxesG[10], 22000);
  });

  test('12 reps is rough: drawn, never a new best', () {
    final r = run(history, d('t', 7, [(12, 22)]));
    expect(r.newBest, isFalse);
    expect(r.points.last.today, isTrue);
  });

  test('first time: no trend, no best, today still listed', () {
    final r = run(
      const [],
      w('t', 0, [(10, 20)], ex: dumbbell, completion: Completion.coldStart),
    );
    expect(r.firstTrend, isTrue);
    expect(r.newBest, isFalse);
    expect(r.points, isEmpty);
    expect(r.lastSets, isEmpty);
    expect(r.todaySets.single, const RestSet(reps: 10, loadG: 20000));
  });

  test('a stack lift is judged against this gym only', () {
    final r = run(
      [
        w('a', 0, [(10, 60)], ex: stack, gym: 'big'),
        w('b', 1, [(10, 30)], ex: stack),
      ],
      w('t', 3, [(10, 35)], ex: stack),
      ex: stack,
    );
    expect(r.newBest, isTrue);
    expect(r.points.length, 2);
  });

  test('heaviest for at least 5, 8, 10 and 12 reps, today included', () {
    final r = run(history, d('t', 7, [(5, 24)]));
    expect(r.repMaxesG, {5: 24000, 8: 22000, 10: 22000});
  });

  test('liftHistory keeps one lift and drops empty workouts', () {
    final cut = liftHistory([
      ...history,
      w('z', 9, [(5, 100)], ex: stack),
    ], dumbbell);
    expect(cut.map((x) => x.uuid), ['a', 'b']);
  });

  test('a lone light set is a warm-up: no point for today yet', () {
    final r = run(history, d('t', 7, [(8, 10)]));
    expect(r.points.any((p) => p.today), isFalse);
    expect(r.points.length, 2);
    expect(r.todaySets.single, const RestSet(reps: 8, loadG: 10000));
  });

  test('a skipped set does not shift the set numbers', () {
    final last = w('b', 3, [(10, 22), (9, 22)], ex: dumbbell);
    final skipped = WorkoutRecord(
      uuid: last.uuid,
      gymId: last.gymId,
      startedAtMs: last.startedAtMs,
      tzOffsetMin: 0,
      endedAtMs: last.endedAtMs,
      sets: [
        SetRecord(
          setId: 'skip',
          exerciseId: dumbbell,
          exerciseName: dumbbell,
          exercisePosition: 0,
          setOrdinal: 1,
          skipped: true,
        ),
        last.sets[1],
      ],
    );
    final r = run([skipped], d('t', 7, [(10, 22), (10, 22)]));
    expect(r.lastSets.map((x) => x.no), [2]);
    expect(r.todaySets.map((x) => x.no), [1, 2]);
  });

  test('timer blocks of the same lift are not sets to compare', () {
    final timed = WorkoutRecord(
      uuid: 't',
      gymId: 'g',
      startedAtMs: t0 + 7 * day,
      tzOffsetMin: 0,
      endedAtMs: t0 + 7 * day + 1,
      sets: [
        SetRecord(
          setId: 'block',
          exerciseId: dumbbell,
          exerciseName: dumbbell,
          exercisePosition: 0,
          setOrdinal: 1,
          kind: SetKind.timed,
          completion: Completion.tapUnchanged,
        ),
        ...d('t', 7, [(10, 22)]).sets,
      ],
    );
    final r = run(history, timed);
    expect(r.todaySets, const [RestSet(reps: 10, loadG: 22000)]);
  });

  test('seen before: any earlier session, also at another gym', () {
    expect(run(const [], d('t', 7, [(10, 22)])).seenBefore, isFalse);
    final r = run([
      d('c', 1, [(10, 20)], gym: 'other'),
    ], d('t', 7, [(10, 22)]));
    expect(r.seenBefore, isTrue);
  });
}
