// The on-device coach: synthetic fixtures only (no real workout data).
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const day = 86400000;

/// 2026-12-14 is a Monday; fixtures sit at UTC.
final monday = DateTime.utc(2026, 12, 14, 9).millisecondsSinceEpoch;
final now = monday + 2 * day; // Wednesday.

final catalog = Catalog.fromJson(
  File('../../assets/exercises_taxonomy.json').readAsStringSync(),
  File('../../assets/exercises.json').readAsStringSync(),
);

int _n = 0;

SetRecord done(
  String ex, {
  int reps = 10,
  SetKind kind = SetKind.reps,
  bool skipped = false,
}) => SetRecord(
  setId: 'set${_n++}',
  exerciseId: ex,
  exerciseName: ex,
  exercisePosition: 0,
  setOrdinal: 1,
  completion: skipped ? null : Completion.adjusted,
  skipped: skipped,
  kind: kind,
  loadG: kind == SetKind.reps ? 20000 : null,
  reps: kind == SetKind.reps ? reps : null,
);

WorkoutRecord workout(int startMs, List<SetRecord> sets, {String? type}) =>
    WorkoutRecord(
      uuid: 'w${_n++}',
      gymId: 'g1',
      startedAtMs: startMs,
      tzOffsetMin: 0,
      endedAtMs: startMs + 3600000,
      sets: sets,
      typeId: type,
    );

PlannedItem item(
  String id, {
  int sets = 3,
  int reps = 8,
  LoadUnit unit = LoadUnit.kg,
  int? loadG = 40000,
}) => PlannedItem(
  exerciseId: id,
  name: id,
  unit: unit,
  sets: [for (var i = 0; i < sets; i++) PlannedSet(loadG: loadG, reps: reps)],
  repLo: reps,
  repHi: reps,
  restS: 90,
  reason: '',
  primary: const [],
);

SessionPlan plan(String type, List<PlannedItem> items) => SessionPlan(
  gymId: 'g1',
  typeId: type,
  muscles: const [],
  items: items,
  uncovered: const [],
  estimatedMinutes: planMinutes(items),
);

PlannedItem? build(String id) => item(id, reps: 10, loadG: null);

/// Four weeks of lifting with no core, then a week still going.
List<WorkoutRecord> noCoreHistory({int weeks = 4}) => [
  for (var w = weeks; w >= 1; w--)
    workout(monday - w * 7 * day, [done('barbell-squat')], type: 'legs'),
];

WeeklyStrength week(
  int i, {
  int workouts = 3,
  int push = 12,
  int pull = 12,
  int legs = 12,
}) => WeeklyStrength(
  weekStart: DateTime.utc(2026, 11, 2).add(Duration(days: 7 * i)),
  workouts: workouts,
  volumeGReps: 0,
  hardSetsByMuscle: const {},
  hardSetsByLane: {'Push': push, 'Pull': pull, 'Legs': legs},
);

void main() {
  const kit = {'cable-stack', 'dumbbells'};

  group('coreHistory', () {
    test('a plank-only block (timed sets) counts as core work', () {
      final h = coreHistory(
        workouts: [
          workout(now - 2 * day, [
            done('plank', kind: SetKind.timed),
            done('plank', kind: SetKind.timed),
          ]),
        ],
        catalog: catalog,
        nowMs: now,
        tzOffsetMin: 0,
      );
      expect(h.setsInWindow, 2);
      expect(h.daysSinceLast, 2);
      expect(h.lastExerciseId, 'plank');
    });

    test('skipped sets and lifts outside abs/obliques do not count', () {
      final h = coreHistory(
        workouts: [
          workout(now - day, [
            done('crunches', skipped: true),
            done('barbell-squat'),
          ]),
        ],
        catalog: catalog,
        nowMs: now,
        tzOffsetMin: 0,
      );
      expect(h.setsInWindow, 0);
      expect(h.daysSinceLast, isNull);
    });

    test('sets older than 3 weeks are outside the window', () {
      final h = coreHistory(
        workouts: [
          workout(now - 30 * day, [done('crunches')]),
        ],
        catalog: catalog,
        nowMs: now,
        tzOffsetMin: 0,
      );
      expect(h.setsInWindow, 0);
      expect(h.daysSinceLast, 30);
      expect(h.historyDays, 30);
    });
  });

  group('coreFinisherSuggestion', () {
    CoreHistory hist(List<WorkoutRecord> ws) =>
        coreHistory(workouts: ws, catalog: catalog, nowMs: now, tzOffsetMin: 0);
    final push = plan('push', [item('barbell-bench-press-medium-grip')]);

    CoachSuggestion? suggest(
      List<WorkoutRecord> ws, {
      SessionPlan? p,
      Set<String> k = kit,
    }) => coreFinisherSuggestion(
      plan: p ?? push,
      history: hist(ws),
      catalog: catalog,
      kit: k,
      build: build,
    );

    test('under 3 weeks of history: no proposal', () {
      final s = suggest([
        workout(now - 10 * day, [done('barbell-squat')]),
      ]);
      expect(s, isNull);
    });

    test('no core in 3 weeks: proposes a finisher at the end', () {
      final s = suggest(noCoreHistory())!;
      expect(s.kind, CoachKind.coreFinisher);
      expect(s.id, 'core_finisher');
      expect(s.why, 'No direct core work in 3 weeks');
      expect(s.exerciseId, 'cable-crunch');
      expect(s.addMinutes, greaterThan(0));
      expect(s.title, contains('at the end'));
      expect(s.title, contains('+${s.addMinutes} min'));
    });

    test('the minutes are the plan delta, not a constant', () {
      final s = suggest(noCoreHistory())!;
      final after = planWithAdded(push, build(s.exerciseId!)!);
      expect(s.addMinutes, after.estimatedMinutes - push.estimatedMinutes);
    });

    test('enough core lately: no proposal', () {
      final ws = [
        ...noCoreHistory(),
        workout(now - 3 * day, [for (var i = 0; i < 6; i++) done('crunches')]),
      ];
      expect(suggest(ws), isNull);
    });

    test('a few core sets: proposes and says how many and how long ago', () {
      final ws = [
        ...noCoreHistory(),
        workout(now - 9 * day, [done('crunches'), done('crunches')]),
      ];
      final s = suggest(ws)!;
      expect(s.why, 'Only 2 core sets in 3 weeks, last 9 days ago');
      // The core lift he did last is preferred when it fits the kit.
      expect(s.exerciseId, 'crunches');
    });

    test('a core day or an engine day gets none', () {
      expect(
        suggest(noCoreHistory(), p: plan('core', [item('crunches')])),
        isNull,
      );
      expect(suggest(noCoreHistory(), p: plan('engine', [item('x')])), isNull);
    });

    test('a lift already in the plan is skipped for the next one', () {
      final s = suggest(
        noCoreHistory(),
        p: plan('push', [
          item('barbell-bench-press-medium-grip'),
          item('cable-crunch'),
        ]),
      )!;
      expect(s.exerciseId, isNot('cable-crunch'));
    });

    test('a kit with no cable offers a bodyweight core lift', () {
      final s = suggest(noCoreHistory(), k: const {'dumbbells'})!;
      final e = catalog.exercise(s.exerciseId!)!;
      expect(e.availableWith(const {'dumbbells'}), isTrue);
      expect(e.load, isNot('timed'));
    });

    test('timed lifts are never offered (plannedAdd cannot plan them)', () {
      for (final k in [
        kit,
        const {'dumbbells'},
        const <String>{},
      ]) {
        final s = suggest(noCoreHistory(), k: k);
        if (s == null) continue;
        expect(catalog.exercise(s.exerciseId!)!.load, isNot('timed'));
      }
    });

    test('the builder returning null for every lift: no proposal', () {
      final s = coreFinisherSuggestion(
        plan: push,
        history: hist(noCoreHistory()),
        catalog: catalog,
        kit: kit,
        build: (_) => null,
      );
      expect(s, isNull);
    });
  });

  group('laneBalanceSuggestion', () {
    List<WeeklyStrength> weeks(List<int> legs, {int workouts = 3}) => [
      for (var i = 0; i < legs.length; i++)
        week(i, legs: legs[i], workouts: workouts),
    ];

    test('a lane outside his rotation is not offered', () {
      final w = weeks([4, 5, 6, 12, 12]);
      expect(laneBalanceSuggestion(weekly: w, types: {'push', 'pull'}), isNull);
      expect(
        laneBalanceSuggestion(weekly: w, types: {'legs', 'push'})?.id,
        'extra_set:legs',
      );
    });

    test('legs behind in 3 of 4 full weeks: proposes a leg set', () {
      // 4 full weeks + the week still going (never judged).
      final s = laneBalanceSuggestion(weekly: weeks([4, 5, 6, 12, 12]))!;
      expect(s.kind, CoachKind.extraSet);
      expect(s.id, 'extra_set:legs');
      expect(s.typeId, 'legs');
      expect(s.evidence.values, [4, 5, 6, 12]);
      expect(s.evidence.weeksBelow, 3);
      expect(s.evidence.usual, 12);
    });

    test('the week still going is not judged', () {
      // Only the last (current) week is low: no proposal.
      expect(laneBalanceSuggestion(weekly: weeks([12, 12, 12, 12, 0])), isNull);
    });

    test('a week with no sessions is neither evidence nor baseline', () {
      final w = [
        week(0, legs: 4),
        week(1, legs: 0, push: 0, pull: 0, workouts: 0),
        week(2, legs: 5),
        week(3, legs: 4),
        week(4),
      ];
      // 3 judged weeks, all behind: proposed from them alone.
      final s = laneBalanceSuggestion(weekly: w)!;
      expect(s.evidence.values, [4, 5, 4]);
    });

    test('a holiday does not make "legs behind"', () {
      final w = [
        week(0, legs: 0, push: 0, pull: 0, workouts: 0),
        week(1, legs: 0, push: 0, pull: 0, workouts: 0),
        week(2, legs: 0, push: 0, pull: 0, workouts: 0),
        week(3),
      ];
      expect(laneBalanceSuggestion(weekly: w), isNull);
    });

    test('under 3 usable weeks: no proposal', () {
      expect(laneBalanceSuggestion(weekly: weeks([4, 4, 12])), isNull);
    });

    test('balanced lanes: no proposal', () {
      expect(
        laneBalanceSuggestion(weekly: weeks([10, 11, 12, 12, 12])),
        isNull,
      );
    });

    test('thin weeks prove nothing (peers under the floor)', () {
      final w = [
        for (var i = 0; i < 5; i++) week(i, push: 4, pull: 4, legs: 1),
      ];
      expect(laneBalanceSuggestion(weekly: w), isNull);
    });

    test('with the next plan the title names the lift and the new count', () {
      final legs = plan('legs', [item('barbell-squat'), item('x')]);
      final s = laneBalanceSuggestion(
        weekly: weeks([4, 5, 6, 12, 12]),
        planFor: (t) => t == 'legs' ? legs : null,
      )!;
      expect(s.title, 'Add a 4th set to barbell-squat');
    });

    test('exactly 70 percent of its peers counts as behind', () {
      final w = [
        for (var i = 0; i < 4; i++) week(i, push: 10, pull: 10, legs: 7),
        week(4),
      ];
      expect(laneBalanceSuggestion(weekly: w), isNotNull);
      final just = [
        for (var i = 0; i < 4; i++) week(i, push: 10, pull: 10, legs: 8),
        week(4),
      ];
      expect(laneBalanceSuggestion(weekly: just), isNull);
    });
  });

  group('planWithExtraSet', () {
    test('adds one working set to the lead lift and recomputes minutes', () {
      final p = plan('legs', [item('barbell-squat'), item('x')]);
      final q = planWithExtraSet(p);
      expect(q.items.first.sets.length, 4);
      expect(q.items.last.sets.length, 3);
      expect(q.estimatedMinutes, greaterThan(p.estimatedMinutes));
      expect(q.typeId, 'legs');
      expect(p.items.first.sets.length, 3, reason: 'the old plan is untouched');
    });

    test('planWithoutExtraSet takes exactly that set back', () {
      final p = plan('legs', [item('barbell-squat'), item('x')]);
      final back = planWithoutExtraSet(planWithExtraSet(p));
      expect(back.items.first.sets.length, 3);
      expect(back.estimatedMinutes, p.estimatedMinutes);
      // A lead lift with one working set keeps it.
      final one = plan('legs', [item('barbell-squat', sets: 1)]);
      expect(identical(planWithoutExtraSet(one), one), isTrue);
    });

    test('planWithoutExtraSet(exerciseId) never touches another lift', () {
      final p = plan('legs', [item('barbell-squat'), item('x')]);
      final grown = planWithExtraSet(p);
      // Squat is gone (he removed it); x is the lead now and has 3 sets.
      final moved = planWithout(grown, 'barbell-squat');
      final back = planWithoutExtraSet(moved, exerciseId: 'barbell-squat');
      expect(identical(back, moved), isTrue);
      expect(back.items.single.sets.length, 3);
    });

    test('a timed lead lift is skipped', () {
      final p = plan('legs', [
        item('plank', unit: LoadUnit.timed, loadG: null),
        item('barbell-squat'),
      ]);
      final q = planWithExtraSet(p);
      expect(q.items.first.sets.length, 3);
      expect(q.items.last.sets.length, 4);
    });

    test('no lift to grow: the same plan', () {
      final p = plan('legs', [
        item('plank', unit: LoadUnit.timed, loadG: null),
      ]);
      expect(identical(planWithExtraSet(p), p), isTrue);
    });
  });

  group('CoachState', () {
    const finisher = CoachSuggestion(
      id: 'core_finisher',
      kind: CoachKind.coreFinisher,
      title: 't',
      why: 'w',
      evidence: CoachEvidence(label: 'l', values: []),
      exerciseId: 'cable-crunch',
    );
    const legsSet = CoachSuggestion(
      id: 'extra_set:legs',
      kind: CoachKind.extraSet,
      title: 't',
      why: 'w',
      evidence: CoachEvidence(label: 'l', values: []),
      typeId: 'legs',
    );

    test('round trip through the store', () {
      final store = MemoryStore();
      expect(loadCoach(store).accepted, isEmpty);
      final s = CoachState.empty
          .accept(finisher, nowMs: now, day: 5)
          .dismiss('extra_set:legs', day: 5);
      saveCoach(store, s);
      final back = loadCoach(store);
      expect(back.accepted.single.exerciseId, 'cable-crunch');
      expect(back.accepted.single.atMs, now);
      expect(back.hiddenToday('extra_set:legs', 5), isTrue);
      expect(back.chipDay, 5);
    });

    test('unreadable or odd stored values are the empty state', () {
      final store = MemoryStore();
      store.saveSetting(coachSettingKey, '{not json');
      expect(loadCoach(store).accepted, isEmpty);
      store.saveSetting(coachSettingKey, '[1,2]');
      expect(loadCoach(store).accepted, isEmpty);
      store.saveSetting(
        coachSettingKey,
        '{"accepted":[{"id":"x"},5,{"id":"a","kind":"nope","at_ms":1}],"dismissed":{"a":"x"}}',
      );
      final s = loadCoach(store);
      expect(s.accepted, isEmpty);
      expect(s.dismissedDay, isEmpty);
    });

    test(
      'accepting twice keeps one edit; undo removes it and hides it today',
      () {
        var s = CoachState.empty.accept(legsSet, nowMs: now, day: 5);
        s = s.accept(legsSet, nowMs: now + 1, day: 5);
        expect(s.accepted.length, 1);
        s = s.undo('extra_set:legs', day: 5);
        expect(s.accepted, isEmpty);
        expect(s.hiddenToday('extra_set:legs', 5), isTrue);
        expect(s.hiddenToday('extra_set:legs', 6), isFalse);
      },
    );

    test('a dismissed proposal stays hidden all day and returns next day', () {
      final tz = 12 * 60;
      final morning = DateTime.utc(2026, 12, 16, 0, 30).millisecondsSinceEpoch;
      final dayA = coachDay(morning, tz);
      final s = CoachState.empty.dismiss('core_finisher', day: dayA);
      expect(
        s.hiddenToday('core_finisher', coachDay(morning + 3600000, tz)),
        isTrue,
      );
      expect(s.chipSpentToday(dayA), isTrue);
      // 12 h later is past local midnight.
      final dayB = coachDay(morning + 12 * 3600000, tz);
      expect(dayB, dayA + 1);
      expect(s.hiddenToday('core_finisher', dayB), isFalse);
      expect(s.chipSpentToday(dayB), isFalse);
      final pruned = s.pruned(workouts: const [], day: dayB, nowMs: now);
      expect(pruned.dismissedDay, isEmpty);
      expect(pruned.chipDay, isNull);
    });

    test(
      'a finisher is used by any later session; an extra set by its type',
      () {
        final s = CoachState.empty
            .accept(finisher, nowMs: now, day: 5)
            .accept(legsSet, nowMs: now, day: 5);
        final before = workout(now - day, [
          done('barbell-squat'),
        ], type: 'legs');
        expect(
          s.pruned(workouts: [before], day: 5, nowMs: now).accepted.length,
          2,
        );
        final push = workout(now + day, [done('barbell-squat')], type: 'push');
        final afterPush = s.pruned(workouts: [push], day: 5, nowMs: now);
        expect(afterPush.accepted.map((e) => e.id), ['extra_set:legs']);
        final legs = workout(now + day, [done('barbell-squat')], type: 'legs');
        expect(
          s.pruned(workouts: [legs], day: 5, nowMs: now).accepted,
          isEmpty,
        );
      },
    );

    test('an Engine or mixed session never got the finisher: it stays', () {
      final s = CoachState.empty.accept(finisher, nowMs: now, day: 5);
      final engine = workout(now + day, [
        done('barbell-squat'),
      ], type: 'engine');
      final mixed = workout(now + day, [done('barbell-squat')]);
      expect(
        s
            .pruned(workouts: [engine, mixed], day: 5, nowMs: now + 2 * day)
            .accepted
            .map((e) => e.id),
        ['core_finisher'],
      );
      // ...but a session that did hold its lift used it, whatever its type.
      final held = workout(now + day, [done('cable-crunch')], type: 'engine');
      expect(
        s.pruned(workouts: [held], day: 5, nowMs: now + 2 * day).accepted,
        isEmpty,
      );
    });

    test('an unused edit lapses after $coachEditDays days, not before', () {
      final s = CoachState.empty
          .accept(finisher, nowMs: now, day: 5)
          .accept(legsSet, nowMs: now, day: 5);
      expect(
        s
            .pruned(workouts: const [], day: 5, nowMs: now + 14 * day)
            .accepted
            .length,
        2,
      );
      expect(
        s
            .pruned(workouts: const [], day: 5, nowMs: now + 14 * day + 1)
            .accepted,
        isEmpty,
      );
    });
  });

  group('applyCoachEdits', () {
    final edits = [
      const CoachEdit(
        id: 'core_finisher',
        kind: CoachKind.coreFinisher,
        atMs: 0,
        exerciseId: 'cable-crunch',
      ),
      const CoachEdit(
        id: 'extra_set:legs',
        kind: CoachKind.extraSet,
        atMs: 0,
        typeId: 'legs',
      ),
    ];

    test('nothing accepted: the same plan object', () {
      final p = plan('push', [item('a')]);
      expect(identical(applyCoachEdits(p, const [], build: build), p), isTrue);
    });

    test(
      'a finisher goes last on a lifting plan; the extra set only on legs',
      () {
        final push = applyCoachEdits(
          plan('push', [item('a'), item('b')]),
          edits,
          build: build,
        );
        expect(push.items.map((i) => i.exerciseId), ['a', 'b', 'cable-crunch']);
        expect(push.items.first.sets.length, 3);
        final legs = applyCoachEdits(
          plan('legs', [item('a')]),
          edits,
          build: build,
        );
        expect(legs.items.map((i) => i.exerciseId), ['a', 'cable-crunch']);
        expect(legs.items.first.sets.length, 4);
      },
    );

    test('a core day gets neither a finisher nor a leg set', () {
      final p = plan('core', [item('a')]);
      expect(identical(applyCoachEdits(p, edits, build: build), p), isTrue);
    });

    test(
      'a finisher already in the plan, or an unbuildable one, is skipped',
      () {
        final p = plan('push', [item('cable-crunch')]);
        expect(
          identical(applyCoachEdits(p, [edits.first], build: build), p),
          isTrue,
        );
        final q = plan('push', [item('a')]);
        expect(
          identical(applyCoachEdits(q, [edits.first], build: (_) => null), q),
          isTrue,
        );
      },
    );
  });
}
