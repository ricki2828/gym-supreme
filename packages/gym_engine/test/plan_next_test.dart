// F2 slice 1: the rest-screen planner. Session.insertNext / queueEnd (one rev
// each, resume-safe, order-safe) and GymEngine.planNextCandidates /
// plannedAdd (kit, equipment and muscle filters, last performance).
import 'package:gym_engine/cut2.dart' show ghostFor, ghostInputFromRecord;
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

import 'delete_edit_test.dart' as d;

const t0 = 1795400000000;

PlannedItem item(String id, int sets, {LoadUnit unit = LoadUnit.ea}) =>
    PlannedItem(
      exerciseId: id,
      name: id.toUpperCase(),
      unit: unit,
      sets: [
        for (var i = 0; i < sets; i++) const PlannedSet(loadG: 20000, reps: 10),
      ],
      repLo: 8,
      repHi: 12,
      restS: 90,
      reason: '',
      primary: const ['chest'],
    );

SessionSnapshot start() => Session.start(
  SessionPlan(
    gymId: 'g',
    typeId: 'push',
    muscles: const ['chest'],
    estimatedMinutes: 30,
    uncovered: const [],
    items: [item('a', 3), item('b', 2), item('c', 1)],
  ),
  nowMs: t0,
  tzOffsetMin: 0,
  workoutUuid: 'u',
);

List<String> order(SessionSnapshot s) => [
  for (final e in s.exercises) e.exerciseId,
];

String curId(SessionSnapshot s) => s.exercises[s.current!.exercise].exerciseId;

void main() {
  group('Session.insertNext / queueEnd', () {
    test('insertNext goes right after the current exercise, one rev', () {
      final s0 = Session.done(start(), 'u:0', nowMs: t0 + 60000); // a half done
      final s = Session.insertNext(s0, item('x', 2), loadKind: 'dumbbell');
      expect(s.rev, s0.rev + 1);
      expect(order(s), ['a', 'x', 'b', 'c']);
      expect(curId(s), 'a', reason: 'the current exercise is not displaced');
      expect(s.exercises[1].loadKind, 'dumbbell');
      expect(s.exercises[1].sets.map((e) => e.setId), ['u:6', 'u:7']);
      expect(s.nextSetN, 8);
    });

    test('between exercises x goes in front of the untouched current one', () {
      final s0 = start();
      final s = Session.insertNext(s0, item('x', 1));
      expect(order(s), ['x', 'a', 'b', 'c']);
      expect(curId(s), 'x', reason: 'x IS the next set');
      expect(s.rev, s0.rev + 1);
      // After a is finished, b is the untouched current one: x goes before it.
      var t = start();
      for (final id in ['u:0', 'u:1', 'u:2']) {
        t = Session.done(t, id, nowMs: t0 + 60000);
      }
      final u = Session.insertNext(t, item('x', 1));
      expect(order(u), ['a', 'x', 'b', 'c']);
      expect(curId(u), 'x');
    });

    test('a timer block in progress is never displaced', () {
      final s0 = start();
      final blocked = s0.copyWith(
        exercises: [
          s0.exercises[0].withSets([
            s0.exercises[0].sets[0].copyWith(block: const {'type': 'emom'}),
            ...s0.exercises[0].sets.skip(1),
          ]),
          ...s0.exercises.skip(1),
        ],
      );
      final n = Session.insertNext(blocked, item('x', 1));
      expect(order(n), ['a', 'x', 'b', 'c']);
      expect(curId(n), 'a');
    });

    test('with nothing pending it is appended and current', () {
      var s = start();
      for (var i = 0; i < 6; i++) {
        s = Session.done(s, 'u:$i', nowMs: t0 + 60000 * (i + 1));
      }
      expect(s.current, isNull);
      final n = Session.insertNext(s, item('x', 1));
      expect(order(n), ['a', 'b', 'c', 'x']);
      expect(curId(n), 'x');
      expect(n.rev, s.rev + 1);
    });

    test('queueEnd appends, one rev, current unchanged', () {
      final s0 = start();
      final s = Session.queueEnd(s0, item('x', 2), loadKind: 'stack');
      expect(order(s), ['a', 'b', 'c', 'x']);
      expect(s.rev, s0.rev + 1);
      expect(curId(s), 'a');
      expect(s.exercises.last.loadKind, 'stack');
    });

    test('a lift that still has sets to do is a no-op (same snapshot)', () {
      final s = start();
      expect(identical(Session.insertNext(s, item('b', 2)), s), isTrue);
      expect(identical(Session.queueEnd(s, item('c', 1)), s), isTrue);
    });

    test(
      'a finished lift gets more sets in the SAME block, ordinals continue',
      () {
        var s = start();
        for (final id in ['u:0', 'u:1', 'u:2']) {
          s = Session.done(s, id, nowMs: t0 + 60000);
        }
        expect(curId(s), 'b');
        final n = Session.insertNext(s, item('a', 2));
        expect(n.rev, s.rev + 1, reason: 'one rev');
        expect(order(n), ['a', 'b', 'c'], reason: 'one block, in front of b');
        final a = n.exercises[0];
        expect(a.sets.map((x) => x.setOrdinal), [1, 2, 3, 4, 5]);
        expect(a.sets.map((x) => x.state), [
          SetState.done,
          SetState.done,
          SetState.done,
          SetState.pending,
          SetState.pending,
        ]);
        expect(a.sets.skip(3).map((x) => x.setId), ['u:6', 'u:7']);
        expect(n.nextSetN, 8);
        expect(curId(n), 'a');
        // Mid-exercise (b half done): right after b instead.
        final mid = Session.done(s, 'u:3', nowMs: t0 + 70000);
        final m = Session.insertNext(mid, item('a', 1));
        expect(order(m), ['b', 'a', 'c']);
        expect(curId(m), 'b');
        // At the end instead.
        final q = Session.queueEnd(s, item('a', 1));
        expect(order(q), ['b', 'c', 'a']);
        expect(q.exercises.last.sets.map((x) => x.setOrdinal), [1, 2, 3, 4]);
        expect(q.rev, s.rev + 1);
      },
    );

    test('nothing pending: the extended block becomes current', () {
      var s = start();
      for (var i = 0; i < 6; i++) {
        s = Session.done(s, 'u:$i', nowMs: t0 + 60000 * (i + 1));
      }
      final n = Session.insertNext(s, item('b', 1));
      expect(order(n), ['a', 'c', 'b']);
      expect(curId(n), 'b');
      expect(n.currentSet!.setOrdinal, 3);
      expect(n.rev, s.rev + 1);
    });

    test('a finished session is untouched', () {
      final s = Session.finish(start(), nowMs: t0 + 1000);
      expect(identical(Session.insertNext(s, item('x', 1)), s), isTrue);
      expect(identical(Session.queueEnd(s, item('x', 1)), s), isTrue);
    });

    test('survives the journal: encode, decode, and the next Done', () {
      final s = Session.queueEnd(
        Session.insertNext(start(), item('x', 2), loadKind: 'dumbbell'),
        item('y', 1),
      );
      final back = SessionSnapshot.decode(s.encode());
      expect(back.encode(), s.encode());
      expect(order(back), [
        'x',
        'a',
        'b',
        'c',
        'y',
      ], reason: 'x in front: a untouched');
      final ids = [
        for (final e in back.exercises)
          for (final q in e.sets) q.setId,
      ];
      expect(ids.toSet().length, ids.length, reason: 'set ids never reused');
      // The next added set number is still fresh.
      final more = Session.addSet(back, 0);
      expect(more.exercises[0].sets.last.setId, isNot(isIn(ids)));
    });

    test('works with reorder, doLater-style moves and pick-now', () {
      var s = Session.insertNext(start(), item('x', 1)); // x a b c
      s = Session.queueEnd(s, item('y', 1)); // x a b c y
      s = Session.reorder(s, 4, 1); // x y a b c
      expect(order(s), ['x', 'y', 'a', 'b', 'c']);
      s = Session.reorder(s, 0, 1); // doLater: y x a b c
      expect(curId(s), 'y');
      s = Session.insertNext(s, item('z', 1)); // y untouched: z y x a b c
      expect(order(s), ['z', 'y', 'x', 'a', 'b', 'c']);
      // Once y is under way, the next one goes after it.
      s = Session.done(s, s.exercises[1].sets.first.setId, nowMs: t0 + 9);
      expect(curId(s), 'z');
    });
  });

  group('planner queries', () {
    late d.Rig r;
    setUp(() => r = d.Rig(MemoryStore()));

    SessionSnapshot session({List<String> muscles = const ['chest']}) =>
        Session.start(
          r.engine.suggest(
            gymId: r.g1,
            muscleIds: muscles,
            typeId: 'push',
            minutes: 45,
          ),
          nowMs: r.now,
          tzOffsetMin: 480,
          workoutUuid: 'u',
        );

    Set<String> kit(String gymId) => r.engine.gym(gymId)!.equipmentIds;

    test('only lifts the gym can do, never timed, none already planned', () {
      final s = session();
      final c = r.engine.planNextCandidates(
        gymId: r.g1,
        session: s,
        filter: const PlanNextFilter(scope: PlanScope.anyRested),
      );
      expect(c, isNotEmpty);
      expect(c.length, lessThanOrEqualTo(15));
      final inSession = {for (final e in s.exercises) e.exerciseId};
      for (final x in c) {
        final e = catalog.exercise(x.exerciseId)!;
        expect(e.availableWith(kit(r.g1)), isTrue, reason: x.name);
        expect(e.load, isNot('timed'));
        expect(inSession, isNot(contains(x.exerciseId)));
        expect(x.inPlan || x.done, isFalse);
      }
    });

    test('a bodyweight-only gym offers bodyweight lifts only', () {
      r.engine.saveGym(const Gym(id: 'bare', name: 'Bare', kit: {}));
      final c = r.engine.planNextCandidates(
        gymId: 'bare',
        session: session(muscles: const ['chest', 'abs', 'quads']),
        filter: const PlanNextFilter(scope: PlanScope.anyRested),
      );
      expect(c, isNotEmpty);
      for (final x in c) {
        expect(x.unit, LoadUnit.bodyweight, reason: x.name);
        expect(x.equipment, 'Bodyweight');
      }
      expect(r.engine.planNextEquipment(gymId: 'bare').map((e) => e.id), [
        'bodyweight',
      ]);
    });

    test(
      'todays scope is today muscles; anyRested adds the rest after them',
      () {
        final s = session();
        final todays = r.engine.planNextCandidates(
          gymId: r.g1,
          session: s,
          filter: const PlanNextFilter(limit: 40),
        );
        expect(todays.every((x) => x.todaysMuscle), isTrue);
        expect(todays.every((x) => x.primary.contains('chest')), isTrue);
        final any = r.engine.planNextCandidates(
          gymId: r.g1,
          session: s,
          filter: const PlanNextFilter(scope: PlanScope.anyRested, limit: 60),
        );
        final flags = [for (final x in any) x.todaysMuscle];
        expect(flags.length, greaterThan(todays.length));
        // Today's muscles first, then the rest: never a today lift after one.
        expect(flags.indexOf(false), flags.lastIndexOf(true) + 1);
        expect(flags.sublist(flags.indexOf(false)).every((f) => !f), isTrue);
      },
    );

    test('scope all lists every lift, each with a group and its reason', () {
      final s = session();
      final c = r.engine.planNextCandidates(
        gymId: r.g1,
        session: s,
        filter: const PlanNextFilter(
          scope: PlanScope.all,
          includePlanned: true,
          limit: 1000,
        ),
      );
      final any = r.engine.planNextCandidates(
        gymId: r.g1,
        session: s,
        filter: const PlanNextFilter(
          scope: PlanScope.anyRested,
          includePlanned: true,
          limit: 1000,
        ),
      );
      expect(c.length, greaterThanOrEqualTo(any.length));
      for (final x in c) {
        expect(
          x.group == PlanGroup.inPlan,
          x.inPlan,
          reason: '${x.name}: in plan <=> inPlan group',
        );
        expect(
          x.reason != null,
          x.group == PlanGroup.goodSwap || x.group == PlanGroup.notToday,
          reason: x.name,
        );
        expect(
          x.replacesExerciseId != null,
          x.group == PlanGroup.goodSwap,
          reason: x.name,
        );
      }
      final swaps = c.where((x) => x.group == PlanGroup.goodSwap);
      final inSession = {for (final e in s.exercises) e.exerciseId};
      for (final x in swaps) {
        expect(inSession, contains(x.replacesExerciseId), reason: x.name);
      }
    });

    test('equipment filter', () {
      final c = r.engine.planNextCandidates(
        gymId: r.g1,
        session: session(muscles: const ['chest', 'triceps', 'biceps']),
        filter: const PlanNextFilter(
          equipment: {'cable-stack', 'overhead-cable-bench'},
          scope: PlanScope.anyRested,
          limit: 30,
        ),
      );
      expect(c, isNotEmpty);
      for (final x in c) {
        expect(x.equipment, matches(RegExp('[Cc]able')), reason: x.name);
      }
      final bw = r.engine.planNextCandidates(
        gymId: r.g1,
        session: session(),
        filter: const PlanNextFilter(
          equipment: {'bodyweight'},
          scope: PlanScope.anyRested,
          limit: 30,
        ),
      );
      expect(bw.every((x) => x.unit == LoadUnit.bodyweight), isTrue);
    });

    test('includePlanned flags lifts in the session, with last time', () {
      final s = session();
      final c = r.engine.planNextCandidates(
        gymId: r.g1,
        session: s,
        filter: const PlanNextFilter(includePlanned: true, limit: 40),
      );
      final planned = c.where((x) => x.inPlan).toList();
      expect(planned, isNotEmpty);
      final bench = c.where((x) => x.exerciseId == d.bench).toList();
      if (bench.isNotEmpty) {
        expect(bench.single.last, isNotNull);
        expect(
          bench.single.lastLine,
          matches(RegExp(r'^[\d×, ]+ · .*kg each hand$')),
        );
      }
      // A lift with no history says New (null), not a made-up value.
      final fresh = c.where((x) => x.last == null).toList();
      expect(fresh.every((x) => x.lastLine == null), isTrue);
    });

    test('limit and an unknown gym are safe', () {
      final s = session();
      expect(
        r.engine
            .planNextCandidates(
              gymId: r.g1,
              session: s,
              filter: const PlanNextFilter(
                scope: PlanScope.anyRested,
                limit: 3,
              ),
            )
            .length,
        3,
      );
      expect(
        r.engine
            .planNextCandidates(gymId: 'nope', session: s)
            .every((x) => x.unit == LoadUnit.bodyweight),
        isTrue,
      );
    });

    test('plannedAdd: history progression, starting weight, cold start', () {
      final e = r.engine;
      final withHistory = e.plannedAdd(gymId: r.g1, exerciseId: d.bench)!;
      expect(withHistory.loadKind, 'dumbbell');
      expect(withHistory.item.sets.length, 3);
      expect(withHistory.item.unit, LoadUnit.ea);
      expect(withHistory.item.loadFromStartingWeight, isFalse);
      expect(withHistory.item.sets.first.loadG, isNotNull);

      const fresh = 'incline-dumbbell-press';
      final cold = e.plannedAdd(gymId: r.g1, exerciseId: fresh)!;
      expect(cold.item.sets.every((x) => x.loadG == null), isTrue);
      e.setStartingWeight(fresh, 16000);
      final seeded = e.plannedAdd(gymId: r.g1, exerciseId: fresh)!;
      expect(seeded.item.loadFromStartingWeight, isTrue);
      expect(seeded.item.sets.first.loadG, 16000);

      expect(e.plannedAdd(gymId: r.g1, exerciseId: 'no-such'), isNull);
    });

    test(
      're-adding a done lift: next session last time and ghost are sane',
      () {
        final e = r.engine;
        var s = session();
        final first = s.exercises.first;
        final id = first.exerciseId;
        var t = r.now;
        // Log the lift's sets as 10, 9, 8 ...
        var reps = 10;
        for (final x in first.sets) {
          s = Session.done(s, x.setId, nowMs: t += 60000, reps: reps--);
        }
        final add = e.plannedAdd(gymId: r.g1, exerciseId: id)!;
        s = Session.insertNext(s, add.item, loadKind: add.loadKind);
        expect(s.exercises.where((x) => x.exerciseId == id).length, 1);
        for (final x
            in s.exercises.where((x) => x.exerciseId == id).single.sets) {
          if (x.state == SetState.pending) {
            s = Session.done(s, x.setId, nowMs: t += 60000, reps: reps--);
          }
        }
        final total = s.exercises
            .where((x) => x.exerciseId == id)
            .single
            .sets
            .length;
        expect(total, first.sets.length + add.item.sets.length);
        e.saveFinished(Session.finish(s, nowMs: t + 1000));
        // Saved ordinals are 1..N, once each.
        final saved = e.store.workout('u')!;
        final ords = [
          for (final x in saved.sets)
            if (x.exerciseId == id) x.setOrdinal,
        ];
        expect(ords..sort(), [for (var i = 1; i <= total; i++) i]);
        // Last time: every set, in the order logged.
        final last = e.lastTime(gymId: r.g1, exerciseId: id)!;
        expect(last.sets.length, total);
        expect(last.sets.map((x) => x.reps), [
          for (var i = 0; i < total; i++) 10 - i,
        ]);
        // Ghost of the next session, asked for this lift directly: all the
        // sets, ordinals ascending, in the order logged.
        final ghost = ghostFor(
          gymId: r.g1,
          exerciseId: id,
          beforeMs: r.now + 86400000,
          workouts: [
            for (final w in e.store.workouts()) ghostInputFromRecord(w),
          ],
        );
        expect(ghost, isNotNull);
        expect(ghost!.sets.map((x) => x.setOrdinal), [
          for (var i = 1; i <= total; i++) i,
        ]);
        expect(ghost.sets.map((x) => x.reps), [
          for (var i = 0; i < total; i++) 10 - i,
        ]);
      },
    );

    test('a lift with no primary muscle cannot break the ranking', () {
      const odd = Exercise(
        id: 'odd',
        name: 'Odd',
        primary: [],
        secondary: [],
        equipmentSets: [
          <String>{bodyweight},
        ],
        load: 'bodyweight',
        unilateral: false,
        cue: '',
      );
      final eng2 = GymEngine(
        catalog: Catalog(
          muscles: d.catalog.muscles,
          equipment: d.catalog.equipment,
          presets: d.catalog.presets,
          exercises: [...d.catalog.exercises, odd],
        ),
        store: MemoryStore(),
        nowMs: () => r.now,
        tzOffsetMin: () => 480,
      );
      eng2.saveGym(const Gym(id: 'bare', name: 'Bare', kit: {}));
      final c = eng2.planNextCandidates(
        gymId: 'bare',
        session: session(),
        filter: const PlanNextFilter(scope: PlanScope.anyRested, limit: 100),
      );
      expect(c.map((x) => x.exerciseId), contains('odd'));
    });

    test(
      'inPlan candidates follow exact session workout order and reorders',
      () {
        final s0 = session(muscles: const ['chest', 'triceps', 'front-delts']);
        List<String> plannedIds(SessionSnapshot s) => r.engine
            .planNextCandidates(
              gymId: r.g1,
              session: s,
              filter: const PlanNextFilter(
                scope: PlanScope.all,
                includePlanned: true,
                limit: 1000,
              ),
            )
            .where((x) => x.group == PlanGroup.inPlan)
            .map((x) => x.exerciseId)
            .toList();
        List<String> pendingInSession(SessionSnapshot s) => [
          for (final e in s.exercises)
            if (e.sets.any((q) => q.state == SetState.pending)) e.exerciseId,
        ];

        expect(s0.exercises.length, greaterThanOrEqualTo(3));
        expect(plannedIds(s0), pendingInSession(s0));

        // Reorder the last exercise to the front: inPlan order must follow.
        final s1 = Session.reorder(s0, s0.exercises.length - 1, 0);
        expect(plannedIds(s1), pendingInSession(s1));
        expect(plannedIds(s1).first, s0.exercises.last.exerciseId);

        // Finish the first exercise: remaining inPlan lifts stay in sequence.
        var s2 = s1;
        for (final set in s1.exercises.first.sets) {
          s2 = Session.done(s2, set.setId, nowMs: r.now + 60000);
        }
        expect(plannedIds(s2), pendingInSession(s2));
        expect(plannedIds(s2), isNot(contains(s1.exercises.first.exerciseId)));

        // Good swaps are also ordered by the workout sequence of the planned
        // exercises they replace.
        final allS1 = r.engine.planNextCandidates(
          gymId: r.g1,
          session: s1,
          filter: const PlanNextFilter(
            scope: PlanScope.all,
            includePlanned: true,
            limit: 1000,
          ),
        );
        final orderMap = {
          for (var i = 0; i < pendingInSession(s1).length; i++)
            pendingInSession(s1)[i]: i,
        };
        final swapRanks = [
          for (final c in allS1)
            if (c.group == PlanGroup.goodSwap && c.todaysMuscle)
              orderMap[c.replacesExerciseId]!,
        ];
        expect(swapRanks, isNotEmpty);
        for (var i = 1; i < swapRanks.length; i++) {
          expect(swapRanks[i], greaterThanOrEqualTo(swapRanks[i - 1]));
        }
      },
    );

    test('adding a planner item keeps the Session valid end to end', () {
      final s = session();
      final add = r.engine.plannedAdd(gymId: r.g1, exerciseId: d.bench)!;
      final n = Session.insertNext(s, add.item, loadKind: add.loadKind);
      if (s.exercises.any((e) => e.exerciseId == d.bench)) {
        expect(identical(n, s), isTrue);
      } else {
        expect(n.rev, s.rev + 1);
        expect(SessionSnapshot.decode(n.encode()).encode(), n.encode());
      }
    });
  });
}

final catalog = d.catalog;
