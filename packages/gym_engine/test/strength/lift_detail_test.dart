// F5: StrengthAnalysis.liftDetail, the data behind the lift page.
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

import 'strength_analysis_test.dart' as t;

void main() {
  // The shared helpers read this late field (set in that file's setUpAll).
  t.catalog = Catalog.fromJson(
    File('../../assets/exercises_taxonomy.json').readAsStringSync(),
    File('../../assets/exercises.json').readAsStringSync(),
  );
  const bench = t.bench;
  const day = t.day;

  // Four weeks of Mondays before the week of `t.now`, then this week.
  final ws = [
    t.w('w1', t.monday - 28 * day, [
      t.s(bench, 1, 60, 8),
      t.s(bench, 2, 60, 8),
    ]),
    t.w('w2', t.monday - 14 * day, [
      t.s(bench, 1, 70, 5),
      t.s(bench, 2, 70, 5),
      t.s(bench, 3, 40, 15), // light, 15 reps
    ]),
    t.w('w3', t.monday - 7 * day, [t.s(bench, 1, 75, 3)]),
    t.w('w4', t.monday, [t.s(bench, 1, 80, 3), t.s(bench, 2, 80, 2)]),
  ];
  final a = t.analyse(ws);
  final d = a.liftDetail(bench, tzOffsetMin: 0)!;

  test('sessions: newest first, every set with its counted flag', () {
    expect(d.sessions.map((s) => s.workoutUuid), ['w4', 'w3', 'w2', 'w1']);
    expect(d.sessions.first.sets.map((s) => s.reps), [3, 2]);
    expect(d.sessions[2].sets.length, 3);
  });

  test('points: all time, oldest first, one per workout', () {
    expect(d.points.map((p) => p.workoutUuid), ['w1', 'w2', 'w3', 'w4']);
    expect(d.points.first.startedAtMs < d.points.last.startedAtMs, isTrue);
  });

  test('rep maxes: heaviest load for at least n reps', () {
    expect(d.repMaxesG[1], 80000);
    expect(d.repMaxesG[3], 80000);
    expect(d.repMaxesG[5], 70000);
    expect(d.repMaxesG[8], 60000);
    expect(d.repMaxesG[12], 40000, reason: 'only the 15-rep set reaches 12');
    expect(d.repMaxesG[15], 40000);
    expect(d.repMaxesG.containsKey(10), isTrue);
  });

  test('only the rungs he really lifted at, each with its date', () {
    final tested = testedRepBests(d.repBests);
    // 80 x 3 is also the best single, but no single was tried; 60 x 8 also
    // covers no other rung; 40 x 15 also covers 10 and 12.
    expect(tested.keys, [3, 5, 8, 15]);
    expect(tested[3]!.workoutUuid, 'w4');
    expect(tested[5]!.workoutUuid, 'w2');
    expect(tested[8]!.startedAtMs, t.monday - 28 * day);
    expect(tested[15]!.loadG, 40000);
    // No warm-ups in these weeks: both ladders are the same.
    expect({
      for (final e in d.repBests.entries) e.key: e.value.loadG,
    }, d.repMaxesG);
  });

  test('a best repeated later keeps its first date', () {
    final twice = t
        .analyse([
          t.w('a', t.monday - 7 * day, [t.s(bench, 1, 70, 5)]),
          t.w('b', t.monday, [t.s(bench, 1, 70, 5)]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(twice.repBests[5]!.workoutUuid, 'a');
  });

  test('a warm-up is marked and is in no best', () {
    final warm = t
        .analyse([
          t.w('a', t.monday, [
            t.s(bench, 1, 40, 12),
            t.s(bench, 2, 80, 5),
            t.s(bench, 3, 80, 5),
          ]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    final sets = warm.sessions.single.sets;
    expect(sets.map((s) => s.warmUp), [true, false, false]);
    expect(sets.map((s) => s.flagged), everyElement(isFalse));
    expect(warm.repBests.containsKey(8), isFalse);
    expect(warm.repBests.containsKey(12), isFalse);
  });

  test('an easy set on the way up is a warm-up here, a real one is not', () {
    Set<int> easy(List<(int, int)> sets) =>
        easyOpeners([for (final (r, kg) in sets) (reps: r, loadG: kg * 1000)]);
    expect(easy([(8, 40), (5, 60), (5, 60)]), {0}, reason: '67% of the load');
    expect(easy([(10, 60), (8, 65), (5, 70)]), isEmpty, reason: 'a climb');
    expect(easy([(5, 70), (8, 40)]), isEmpty, reason: 'after the top set');
    expect(easy([(8, 40)]), isEmpty);
    expect(easy([(8, 40), (8, 40)]), isEmpty);
    // Against 1 x 100 (103.3): 10 x 61 is 78.7% of it, 10 x 63 is 81.3%.
    expect(easy([(10, 61), (1, 100)]), {0}, reason: 'just under 80%');
    expect(easy([(10, 63), (1, 100)]), isEmpty, reason: 'just over 80%');

    final ramp = t
        .analyse([
          t.w('a', t.monday, [t.s(bench, 1, 40, 8), t.s(bench, 2, 60, 5)]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(ramp.repBests.keys, [1, 3, 5]);
    expect(ramp.sessions.single.sets.first.warmUp, isTrue);
    expect(ramp.repMaxesG[8], 40000, reason: 'he did lift it for 8');
  });

  test(
    '"heaviest for at least" keeps an easy set over 60% of the top load',
    () {
      // The rest screen's ladder: 10 x 60 is 77% of the day's best effort.
      final first = t
          .analyse([
            t.w('a', t.monday, [
              t.s(bench, 1, 60, 10),
              t.s(bench, 2, 80, 5),
              t.s(bench, 3, 100, 1),
            ]),
          ])
          .liftDetail(bench, tzOffsetMin: 0)!;
      expect(first.repMaxesG[10], 60000);
      expect(first.repBests.containsKey(10), isFalse);
    },
  );

  group('only the best the workout summary names is no warm-up', () {
    List<WorkoutRecord> weeks(List<(int, num)> was, List<(int, num)> now) => [
      for (final (id, at, sets) in [
        ('was', t.monday - 7 * day, was),
        ('now', t.monday, now),
      ])
        t.w(id, at, [
          for (final (i, (reps, kg)) in sets.indexed)
            SetRecord(
              setId: '$id$i',
              exerciseId: bench,
              exerciseName: bench,
              exercisePosition: 0,
              setOrdinal: i + 1,
              loadG: (kg * 1000).round(),
              reps: reps,
              completion: Completion.adjusted,
            ),
        ]),
    ];
    LiftDetail after(List<(int, num)> was, List<(int, num)> now) =>
        t.analyse(weeks(was, now)).liftDetail(bench, tzOffsetMin: 0)!;
    List<bool> warm(LiftDetail d) => [
      for (final s in d.sessions.first.sets) s.warmUp,
    ];

    test('more reps at a load he had used', () {
      final d = after([(8, 60), (1, 100)], [(10, 60), (1, 100)]);
      expect(warm(d), [false, false]);
      expect(d.repBests[10]!.workoutUuid, 'now');
    });

    test('a warm-up done a little heavier stays a warm-up', () {
      final up = after([(8, 40), (5, 60)], [(8, 42.5), (5, 62.5)]);
      expect(warm(up), [true, false]);
      expect(up.repBests.keys, [1, 3, 5], reason: 'no 8-rep working best');
      expect(up.repBests[5]!.loadG, 62500);
      final same = after([(10, 58), (1, 100)], [(10, 60), (1, 100)]);
      expect(warm(same), [true, false]);
      expect(same.repBests.containsKey(10), isFalse);
    });

    test('more reps on the way to a new top weight stays a warm-up', () {
      // The summary names 62.5 kg, not the 10 x 40.
      final d = after([(8, 40), (5, 60)], [(10, 40), (5, 62.5)]);
      expect(warm(d), [true, false]);
      expect(d.repBests.containsKey(10), isFalse);
    });

    test('also under 60% of the top load', () {
      final d = after([(10, 50), (1, 100)], [(12, 50), (1, 100)]);
      expect(warm(d), [false, false]);
      expect((d.repBests[12]!.loadG, d.repMaxesG[12]), (50000, 50000));
      // Not named: out of both rows, the older 60% rule.
      final plain = after([(12, 50), (1, 100)], [(12, 50), (1, 100)]);
      expect(plain.repMaxesG.containsKey(12), isFalse);
    });

    test('the same set as the summary, over every gym', () {
      for (final (was, now) in [
        ([(8, 60), (1, 100)], [(10, 60), (1, 100)]),
        ([(8, 40), (5, 60)], [(8, 42.5), (5, 62.5)]),
        ([(8, 40), (5, 60)], [(10, 40), (5, 62.5)]),
        // Two loads with more reps: only the heavier one is named.
        ([(8, 60), (8, 62), (1, 100)], [(10, 60), (9, 62), (1, 100)]),
        ([(10, 50), (1, 100)], [(12, 50), (1, 100)]),
        ([(10, 60), (1, 100)], [(10, 60), (1, 100)]),
      ]) {
        final ws = weeks(was, now);
        final store = MemoryStore();
        ws.forEach(store.upsertWorkout);
        final named = GymEngine(
          catalog: t.catalog,
          store: store,
          nowMs: () => t.now,
          tzOffsetMin: () => 0,
        ).summary('now').pbs.map((p) => (p.reps, p.loadG)).toSet();
        final sets = t
            .analyse(ws)
            .liftDetail(bench, tzOffsetMin: 0)!
            .sessions
            .first
            .sets;
        // Every set before the last one here is an easy opener.
        expect(
          {
            for (final s in sets.take(sets.length - 1))
              if (!s.warmUp) (s.reps, s.loadG),
          },
          named.difference({(sets.last.reps, sets.last.loadG)}),
          reason: '$was then $now',
        );
      }
    });
  });

  test('a typo over 12 reps does not turn real sets into warm-ups', () {
    final d = t
        .analyse([
          t.w('a', t.monday - 7 * day, [t.s(bench, 1, 22, 10)]),
          t.w('b', t.monday, [
            for (var i = 1; i <= 3; i++) t.s(bench, i, 22, 10),
            t.s(bench, 4, 220, 13),
          ]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(d.sessions.first.sets.map((s) => s.warmUp), everyElement(isFalse));
    expect(d.repBests[10]!.loadG, 22000);
  });

  test('a first session (cold start) fills the ladder', () {
    final cold = t
        .analyse([
          t.w('c', t.monday, [
            t.s(bench, 1, 100, 5, completion: Completion.coldStart),
          ]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(cold.repMaxesG[5], 100000);
    expect(cold.repMaxesG[1], 100000);
    expect(cold.repMaxesG.containsKey(8), isFalse);
    expect(cold.best, isNull, reason: 'still not a counted e1RM');
    expect(cold.sessions.single.sets.single.counted, isFalse);
    expect(cold.sessions.single.leftOut, 1);
  });

  test('a typed over-12 set cannot become every rep max', () {
    // counted: 70 kg x 5; a 15-rep set typed at 225 instead of 22.5.
    final typo = t
        .analyse([
          t.w('a', t.monday - 7 * day, [t.s(bench, 1, 70, 5)]),
          t.w('b', t.monday, [t.s(bench, 1, 225, 15), t.s(bench, 2, 40, 15)]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(typo.repMaxesG[15], 40000, reason: '225 kg is out of the band');
    expect(typo.repMaxesG[1], 70000);
    expect(typo.repMaxesG[5], 70000);
  });

  test('session sets are in set order', () {
    final shuffled = t
        .analyse([
          t.w('z', t.monday, [
            t.s(bench, 3, 60, 8),
            t.s(bench, 1, 60, 10),
            t.s(bench, 2, 60, 9),
          ]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(shuffled.sessions.single.sets.map((s) => s.reps), [10, 9, 8]);
  });

  test('weekly volume: this week and the average of the four before', () {
    // this week: 80*3 + 80*2 = 400 kg
    expect(d.weekVolumeGReps, 400000);
    // previous 4 weeks: w3 75*3=225, w2 70*5*2 + 40*15 = 1300, w1 60*8*2 = 960
    // (the week of monday-21 is empty): (225 + 0 + 1300 + 0)/4... w1 is 4
    // weeks back, so: back1 = w3, back2 = w2, back3 = none, back4 = w1.
    expect(d.avg4WeekVolumeGReps, (225000 + 1300000 + 0 + 960000) / 4);
  });

  test('change over the window: newest e1RM against the oldest in it', () {
    final first = d.points.first.e1rm.grams;
    final last = d.points.last.e1rm.grams;
    expect(d.changePct, closeTo((last - first) / first, 1e-9));
    expect(d.changePct, greaterThan(0));
    expect(d.changeFrom, same(d.points.first));
    expect(d.changeTo, same(d.points.last));
  });

  test('change is null with one point in the window', () {
    final one = t
        .analyse([
          t.w('x', t.monday, [t.s(bench, 1, 70, 5), t.s(bench, 2, 70, 5)]),
        ])
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(one.changePct, isNull);
    expect(one.changeFrom, isNull);
    expect(one.best, isNotNull);
  });

  test('a deleted workout is not a session and adds no volume', () {
    final gone = t
        .analyse(ws, deleted: {'w4'})
        .liftDetail(bench, tzOffsetMin: 0)!;
    expect(gone.sessions.map((s) => s.workoutUuid), ['w3', 'w2', 'w1']);
    expect(gone.weekVolumeGReps, 0);
  });

  test('an unknown lift has no detail', () {
    expect(a.liftDetail('no-such-lift'), isNull);
  });

  test('per-gym lifts stay per gym', () {
    final both = t.analyse([
      t.w('g1a', t.monday - 7 * day, [t.s('leg-press', 1, 100, 10)], gym: 'g1'),
      t.w('g2a', t.monday - 6 * day, [t.s('leg-press', 1, 150, 10)], gym: 'g2'),
    ]);
    final g1 = both.liftDetail('leg-press', gymId: 'g1');
    if (g1 == null) return; // not a stack lift in this catalogue fixture
    expect(g1.sessions.map((s) => s.gymId).toSet(), {'g1'});
  });
}
