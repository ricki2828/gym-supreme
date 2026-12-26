import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const t0 = 1795400000000;
final dumbbells = [for (var g = 2000; g <= 30000; g += 2000) g];

SessionSnapshot startWith(
  List<PlannedSet> sets, {
  LoadUnit unit = LoadUnit.ea,
  bool startingWeight = false,
}) => Session.start(
  SessionPlan(
    gymId: 'g',
    muscles: const ['chest'],
    estimatedMinutes: 20,
    uncovered: const [],
    items: [
      PlannedItem(
        exerciseId: 'a',
        name: 'A',
        unit: unit,
        sets: sets,
        repLo: 8,
        repHi: 12,
        restS: 90,
        reason: '',
        primary: const ['chest'],
        loadFromStartingWeight: startingWeight,
      ),
    ],
  ),
  nowMs: t0,
  tzOffsetMin: 0,
  workoutUuid: 'u',
);

/// [n] sets of [reps] at [loadG].
SessionSnapshot start({int n = 3, int loadG = 22000, int reps = 10}) =>
    startWith([
      for (var i = 0; i < n; i++) PlannedSet(loadG: loadG, reps: reps),
    ]);

/// Logs the current set with [reps], as a spoken set does.
SessionSnapshot said(SessionSnapshot s, int reps) =>
    Session.done(s, s.currentSet!.setId, nowMs: t0 + 1000, reps: reps);

/// Logs the current set after - on the reps, as the buttons do.
SessionSnapshot stepped(SessionSnapshot s, int reps) {
  final id = s.currentSet!.setId;
  return Session.done(
    Session.retarget(s, id, reps: reps),
    id,
    nowMs: t0 + 1000,
  );
}

(int?, int?) target(SessionSnapshot s, [int i = 0]) {
  final x = s.exercises.first.sets[i];
  return (x.targetLoadG, x.targetReps);
}

void main() {
  for (final (how, log) in [('spoken', said), ('- then Done', stepped)]) {
    test('two reps short ($how): one step lighter, back to the plan', () {
      final s = log(said(start(), 10), 8);
      final e = easierNextOf(s, dumbbells)!;
      expect((e.loadG, e.reps), (20000, 10));
      expect((e.keepLoadG, e.keepReps), (22000, 8));
      expect((e.missedOrdinal, e.plannedReps, e.short), (2, 10, 2));
      expect(e.using, isFalse, reason: 'nothing changes until he taps');
      expect(target(s, 2), (22000, 8));
    });
  }

  test('one rep short is not a miss', () {
    expect(easierNextOf(said(start(), 9), dumbbells), isNull);
    expect(easierNextOf(said(start(), 10), dumbbells), isNull);
    expect(easierNextOf(said(start(), 8), dumbbells), isNotNull);
  });

  test('a big miss aims for what the estimate allows, not the full plan', () {
    final e = easierNextOf(said(start(), 6), dumbbells)!;
    expect(e.loadG, 20000);
    expect(e.reps, 9, reason: '6 at 22 kg is about 9 at 20 kg');
  });

  test('use, then keep: one rev each, later sets follow, both undone', () {
    final s = said(start(n: 4), 8);
    final used = applyEasierNext(s, dumbbells, use: true);
    expect(used.rev, s.rev + 1);
    expect(
      [target(used, 1), target(used, 2), target(used, 3)],
      [(20000, 10), (20000, 10), (20000, 10)],
    );
    expect(easierNextOf(used, dumbbells)!.using, isTrue);
    expect(applyEasierNext(used, dumbbells, use: true), same(used));
    final kept = applyEasierNext(used, dumbbells, use: false);
    expect(kept.rev, used.rev + 1);
    expect([target(kept, 1), target(kept, 3)], [(22000, 8), (22000, 8)]);
    expect(applyEasierNext(kept, dumbbells, use: false), same(kept));
  });

  test('undo of the missed set takes the lighter weight back too', () {
    final s = said(start(n: 4), 8);
    final used = applyEasierNext(s, dumbbells, use: true);
    // Without the step back the lighter weight would outlive its reason.
    expect(target(Session.undo(used, 'u:0'), 1), (20000, 10));
    final back = Session.undo(
      withoutEasierNext(used, dumbbells, missedSetId: 'u:0'),
      'u:0',
    );
    expect(back.rev, used.rev + 1);
    for (var i = 0; i < 4; i++) {
      expect(target(back, i), (22000, 10));
    }
    expect(withoutEasierNext(used, dumbbells, missedSetId: 'u:9'), same(used));
  });

  test('undo keeps a lighter set he then changed himself', () {
    final used = applyEasierNext(said(start(), 8), dumbbells, use: true);
    final id = used.currentSet!.setId;
    for (final (own, want) in [
      (Session.retarget(used, id, reps: 11), (20000, 11)),
      (Session.retarget(used, id, loadG: 18000), (18000, 10)),
    ]) {
      expect(easierNextOf(own, dumbbells), isNull, reason: 'no choice left');
      final back = Session.undo(
        withoutEasierNext(own, dumbbells, missedSetId: 'u:0'),
        'u:0',
      );
      expect(target(back, 1), want, reason: 'his own numbers win');
    }
  });

  group('planned reps that fall from set to set (11, 9, 8)', () {
    SessionSnapshot falling() => startWith(const [
      PlannedSet(loadG: 22000, reps: 11),
      PlannedSet(loadG: 22000, reps: 9),
      PlannedSet(loadG: 22000, reps: 8),
    ]);

    test('a miss is offered the next set\'s own reps, never more', () {
      final s = said(falling(), 8);
      final e = easierNextOf(s, dumbbells)!;
      expect((e.plannedReps, e.short), (11, 3));
      expect((e.loadG, e.reps), (20000, 9), reason: 'its plan, not 11');
      expect((e.keepLoadG, e.keepReps), (22000, 9));
      final used = applyEasierNext(s, dumbbells, use: true);
      expect([target(used, 1), target(used, 2)], [(20000, 9), (20000, 8)]);
      expect(easierNextOf(used, dumbbells)!.using, isTrue);
      final kept = applyEasierNext(used, dumbbells, use: false);
      expect([target(kept, 1), target(kept, 2)], [(22000, 9), (22000, 8)]);
    });

    test('silent when the lighter weight gives no more than he just got', () {
      // 8 of 11 is offered 9 at the lighter weight, a rep more than he got.
      expect(easierNextOf(said(falling(), 8), dumbbells)!.reps, 9);
      // 9 of 11: also two short, but the next set only asks for 9.
      expect(easierNextOf(said(falling(), 9), dumbbells), isNull);
    });
  });

  test('undo finds the missed set after "Do this lift later"', () {
    SessionSnapshot two() => Session.start(
      SessionPlan(
        gymId: 'g',
        muscles: const ['chest'],
        estimatedMinutes: 20,
        uncovered: const [],
        items: [
          for (final id in ['a', 'b'])
            PlannedItem(
              exerciseId: id,
              name: id,
              unit: LoadUnit.ea,
              sets: const [
                PlannedSet(loadG: 22000, reps: 10),
                PlannedSet(loadG: 22000, reps: 10),
              ],
              repLo: 8,
              repHi: 12,
              restS: 90,
              reason: '',
              primary: const ['chest'],
            ),
        ],
      ),
      nowMs: t0,
      tzOffsetMin: 0,
      workoutUuid: 'u',
    );
    final s = said(two(), 8);
    final missed = s.exercises.first.sets.first.setId;
    final used = applyEasierNext(s, dumbbells, use: true);
    final later = Session.reorder(used, 0, 1);
    expect(later.exercises[later.current!.exercise].exerciseId, 'b');
    final back = withoutEasierNext(later, dumbbells, missedSetId: missed);
    final lift = back.exercises.firstWhere((e) => e.exerciseId == 'a');
    expect((lift.sets.last.targetLoadG, lift.sets.last.targetReps), (22000, 8));
    expect(back.rev, later.rev);
  });

  test('says nothing when he changed the next set himself', () {
    final s = said(start(), 8);
    final id = s.currentSet!.setId;
    for (final own in [
      Session.retarget(s, id, loadG: 24000),
      Session.retarget(s, id, reps: 7),
      Session.retarget(s, id, loadG: 21000, typed: true),
    ]) {
      expect(easierNextOf(own, dumbbells), isNull);
    }
  });

  test('says nothing for a set planned differently (pyramid, warm-up)', () {
    final s = startWith(const [
      PlannedSet(loadG: 20000, reps: 10),
      PlannedSet(loadG: 24000, reps: 8),
    ]);
    expect(easierNextOf(said(s, 7), dumbbells), isNull);
  });

  test('says nothing after a miss at more weight than planned', () {
    var s = start();
    s = Session.retarget(s, 'u:0', loadG: 24000);
    expect(easierNextOf(said(s, 7), dumbbells), isNull);
  });

  test('says nothing with no plan weight: bodyweight and first time', () {
    final body = startWith(const [
      PlannedSet(loadG: null, reps: 12),
      PlannedSet(loadG: null, reps: 12),
    ], unit: LoadUnit.bodyweight);
    expect(easierNextOf(said(body, 8), dumbbells), isNull);
    final first = startWith(const [
      PlannedSet(loadG: 22000, reps: 10),
      PlannedSet(loadG: 22000, reps: 10),
    ], startingWeight: true);
    expect(easierNextOf(said(first, 7), dumbbells), isNull);
  });

  test('says nothing with no lighter step near enough', () {
    // 10 kg: the next one down is 8 kg, a fifth less.
    expect(easierNextOf(said(start(loadG: 10000), 8), dumbbells), isNull);
    expect(easierNextOf(said(start(), 8), const []), isNull);
    expect(easierNextOf(said(start(), 8), const [22000, 24000]), isNull);
  });

  test('says nothing when the lighter weight would not give more reps', () {
    // 100 kg to 97.5 kg: the estimate is the same 8 reps.
    final bar = [for (var g = 20000; g <= 200000; g += 2500) g];
    expect(easierNextOf(said(start(loadG: 100000), 8), bar), isNull);
  });

  test('says nothing after a skipped set, or before the first', () {
    expect(easierNextOf(start(), dumbbells), isNull);
    final s = Session.skip(said(start(), 8), 'u:1', nowMs: t0 + 2000);
    expect(easierNextOf(s, dumbbells), isNull);
  });

  test('missing again: one more step, or nothing when the step is large', () {
    final heavy = said(start(loadG: 26000), 8);
    final used = applyEasierNext(heavy, dumbbells, use: true);
    final e = easierNextOf(said(used, 7), dumbbells)!;
    expect((e.loadG, e.keepLoadG), (22000, 24000));
    // 20 to 18 kg is a tenth less: no closer to 5% than staying.
    final light = applyEasierNext(said(start(), 8), dumbbells, use: true);
    expect(target(light, 1), (20000, 10));
    expect(easierNextOf(said(light, 7), dumbbells), isNull);
  });
}
