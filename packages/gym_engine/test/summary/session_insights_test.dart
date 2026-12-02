import 'dart:io';
import 'dart:math';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

final catalog = Catalog.fromJson(
  File('../../assets/exercises_taxonomy.json').readAsStringSync(),
  File('../../assets/exercises.json').readAsStringSync(),
);

const day = 86400000;
const t0 = 1800000000000;
const bench = 'barbell-bench-press-medium-grip'; // chest + .5 fd, tri
const curl = 'barbell-curl'; // biceps + .5 forearms
const squat = 'barbell-squat';
const rest60 = 60000;

int _n = 0;

SetRecord set_({
  String ex = bench,
  int pos = 0,
  int? loadG = 60000,
  int? reps = 8,
  bool skipped = false,
  SetKind kind = SetKind.reps,
  int? startedAtMs,
  int? endedAtMs,
  int? offsetMs,
}) => SetRecord(
  setId: 's${_n++}',
  exerciseId: ex,
  exerciseName: ex,
  exercisePosition: pos,
  setOrdinal: 1,
  completion: skipped ? null : Completion.tapUnchanged,
  skipped: skipped,
  kind: kind,
  loadG: loadG,
  reps: reps,
  startedAtMs: startedAtMs,
  endedAtMs: endedAtMs,
  offsetMs: offsetMs,
);

/// [n] sets of [ex] at [reps], each 30 s of work after [rest] ms of rest.
List<SetRecord> run(
  int n, {
  String ex = bench,
  int pos = 0,
  int reps = 8,
  int loadG = 60000,
  int rest = rest60,
  int from = 0,
}) {
  final out = <SetRecord>[];
  var t = from;
  for (var i = 0; i < n; i++) {
    final start = t + rest;
    final end = start + 30000;
    out.add(
      set_(
        ex: ex,
        pos: pos,
        reps: reps,
        loadG: loadG,
        startedAtMs: start,
        endedAtMs: end,
        offsetMs: end,
      ),
    );
    t = end;
  }
  return out;
}

WorkoutRecord workout(
  List<SetRecord> sets, {
  String uuid = 'w',
  int at = t0,
  String? typeId = 'push',
  int? editedAtMs,
}) => WorkoutRecord(
  uuid: uuid,
  gymId: 'g',
  typeId: typeId,
  startedAtMs: at,
  tzOffsetMin: 0,
  endedAtMs: at + 3600000,
  sets: sets,
  editedAtMs: editedAtMs,
);

SessionInsights insights(
  WorkoutRecord w, {
  List<WorkoutRecord> earlier = const [],
  int pbs = 0,
}) => sessionInsights(w, earlier, catalog, pbCount: pbs);

void main() {
  group('verdict', () {
    test('no counted sets', () {
      final i = insights(
        workout([set_(skipped: true, loadG: null, reps: null)]),
      );
      expect(i.verdict, 'Nothing logged this session.');
      expect(i.verdictEmphasis, isNull);
      expect(i.shares, isEmpty);
      final empty = insights(workout([]), pbs: 2);
      expect(empty.verdict, 'Nothing logged this session.');
    });

    test('short session, singular and plural, PB suffix', () {
      expect(
        insights(workout(run(1))).verdict,
        'A short session: 1 set for your chest.',
      );
      final two = insights(workout(run(2)), pbs: 1);
      expect(
        two.verdict,
        'A short session: 2 sets for your chest. 1 new best.',
      );
      expect(two.verdictEmphasis, isNull);
      expect(
        insights(workout(run(2)), pbs: 3).verdict,
        endsWith(' 3 new bests.'),
      );
    });

    test('timed only: one or two muscles', () {
      final timed = [
        for (var i = 0; i < 3; i++)
          set_(ex: 'dead-bug', kind: SetKind.timed, loadG: null, reps: null),
      ];
      expect(insights(workout(timed)).verdict, 'Timed work for your abs.');
      final two = [
        ...timed,
        for (var i = 0; i < 2; i++)
          set_(ex: 'crunches', kind: SetKind.timed, loadG: null, reps: null),
      ];
      // abs only (all primary abs) -> still one muscle.
      expect(insights(workout(two)).verdict, 'Timed work for your abs.');
      final mixed = [
        for (var i = 0; i < 3; i++)
          set_(ex: 'dead-bug', kind: SetKind.timed, loadG: null, reps: null),
        for (var i = 0; i < 2; i++)
          set_(
            ex: 'cable-russian-twists',
            kind: SetKind.timed,
            loadG: null,
            reps: null,
          ),
      ];
      // abs 3 + .5*2 = 4, obliques 2.
      expect(
        insights(workout(mixed)).verdict,
        'Timed work for your abs and obliques.',
      );
    });

    test('strength bucket', () {
      final i = insights(workout(run(4, reps: 3)));
      expect(
        i.verdict,
        'Heavy low-rep sets put the focus on strength for your chest, '
        'with front delts and triceps as support.',
      );
      expect(i.verdictEmphasis, 'strength for your chest');
      expect(i.verdict, contains(i.verdictEmphasis!));
    });

    test('hypertrophy bucket, with PBs', () {
      final i = insights(workout(run(4, reps: 8)), pbs: 2);
      expect(
        i.verdict,
        'Repeated working sets in the 6-12 range put the focus on '
        'hypertrophy for your chest, with front delts and triceps as '
        'support. 2 new bests.',
      );
      expect(i.verdictEmphasis, 'hypertrophy for your chest');
    });

    test('endurance bucket', () {
      final i = insights(workout(run(4, reps: 15)));
      expect(
        i.verdict,
        startsWith(
          'High-rep sets put the focus on muscular endurance for your chest',
        ),
      );
      expect(i.verdictEmphasis, 'muscular endurance for your chest');
    });

    test('mixed rep ranges', () {
      final i = insights(
        workout([...run(2, reps: 3), ...run(2, reps: 8), ...run(1, reps: 15)]),
      );
      expect(i.verdict, startsWith('A mix of rep ranges worked your chest'));
      expect(i.verdictEmphasis, 'your chest');
    });

    test('60% threshold is inclusive', () {
      // 3 of 5 hypertrophy = 60%.
      final i = insights(
        workout([...run(3, reps: 8), ...run(2, reps: 3, from: 1000000)]),
      );
      expect(i.verdictEmphasis, 'hypertrophy for your chest');
    });

    test('support: only m2, none', () {
      // Curl: biceps 1, forearms .5 -> one support.
      final one = insights(workout(run(4, ex: curl)));
      expect(
        one.verdict,
        endsWith('for your biceps, with forearms as support.'),
      );
      // Dead bug (timed) + reps crunch: abs only, no support.
      final none = insights(workout(run(4, ex: 'crunches', loadG: 0)));
      expect(none.verdict, endsWith('for your abs.'));
    });

    test('skipped sets do not count', () {
      final i = insights(
        workout([...run(2), set_(skipped: true), set_(skipped: true)]),
      );
      expect(i.verdict, startsWith('A short session: 2 sets'));
    });
  });

  group('shares', () {
    test('three muscles or fewer: no Other row, sums to 100', () {
      final s = muscleShares([workout(run(4, ex: curl))], catalog);
      expect([for (final x in s) x.muscleId], ['biceps', 'forearms']);
      expect([for (final x in s) x.pct], [67, 33]);
      expect(s.fold(0, (a, x) => a + x.pct), 100);
      expect(s.first.name, 'Biceps');
    });

    test('three equal thirds sum to exactly 100', () {
      // chest 1, front-delts .5, triceps .5 would not be equal; use three
      // single-muscle lifts: curl-less examples.
      final w = workout([
        ...run(1, ex: 'cable-crunch', loadG: 10000),
        ...run(1, ex: 'dumbbell-shrug', loadG: 10000),
        ...run(1, ex: 'dumbbell-flyes', loadG: 10000),
      ]);
      final s = muscleShares([w], catalog);
      expect(s.length, 3);
      expect(s.fold(0, (a, x) => a + x.pct), 100);
      expect([for (final x in s) x.pct]..sort(), [33, 33, 34]);
      // Tie order follows the taxonomy: chest, abs, traps -> chest first.
      expect([for (final x in s) x.muscleId], ['chest', 'abs', 'traps']);
    });

    test('seven muscles: top 3 plus Other, sums to 100', () {
      final w = workout([
        ...run(1, ex: 'dumbbell-flyes'), // chest
        ...run(1, ex: 'cable-crunch'), // abs
        ...run(1, ex: 'dumbbell-shrug'), // traps
        ...run(1, ex: 'dumbbell-bicep-curl'), // biceps + forearms .5
        ...run(1, ex: 'cable-rear-delt-fly'), // rear-delts + traps .5
        ...run(1, ex: 'dumbbell-seated-one-leg-calf-raise'), // calves
        ...run(1, ex: 'cable-seated-lateral-raise'), // side-delts
      ]);
      final s = muscleShares([w], catalog);
      expect(s.length, 4);
      expect(s.last.muscleId, 'other');
      expect(s.last.name, 'Other');
      expect(s.fold(0, (a, x) => a + x.pct), 100);
      expect(s.first.muscleId, 'traps'); // 1 + .5
      // Other is never a support muscle.
      expect(insights(w).verdict, isNot(contains('other')));
    });

    test('skipped sets excluded; reusable over several workouts', () {
      final a = workout(run(2, ex: curl), uuid: 'a');
      final b = workout([
        ...run(2, ex: bench),
        set_(ex: squat, skipped: true),
      ], uuid: 'b');
      final s = muscleShares([a, b], catalog);
      expect(s.any((x) => x.muscleId == 'quads'), isFalse);
      expect(s.fold(0, (x, y) => x + y.pct), 100);
      expect(muscleShares(const [], catalog), isEmpty);
    });
  });

  group('rest', () {
    test('timer ran full: avg of the gaps', () {
      final i = insights(workout(run(5, rest: 90000)));
      expect(i.rest!.avgMs, 90000);
      expect(i.rest!.count, 4);
    });

    test('rest skipped (start == previous end) is not a rest', () {
      final sets = run(5, rest: 0);
      expect(insights(workout(sets)).rest, isNull);
    });

    test('Done before the timer ended shortens the rest', () {
      final sets = run(5, rest: 60000);
      // Fourth set became ready 20 s after the third ended.
      final s = sets[3];
      sets[3] = set_(
        startedAtMs: sets[2].endedAtMs! + 20000,
        endedAtMs: s.endedAtMs,
        offsetMs: s.offsetMs,
      );
      final r = insights(workout(sets)).rest!;
      expect(r.count, 4);
      expect(r.avgMs, ((60000 * 3 + 20000) / 4).round());
    });

    test('pause between sets excludes that pair', () {
      final sets = run(5);
      // Pause of 2 min before set 3: wall clock moves, offset does not.
      for (var i = 2; i < 5; i++) {
        final s = sets[i];
        sets[i] = set_(
          startedAtMs: s.startedAtMs! + 120000,
          endedAtMs: s.endedAtMs! + 120000,
          offsetMs: s.offsetMs,
        );
      }
      // Pair (1,2) is paused; rest there would be 180 s but is dropped.
      final r = insights(workout(sets)).rest!;
      expect(r.count, 3);
      expect(r.avgMs, 60000);
    });

    test('pair with missing offsets or timestamps is dropped', () {
      final sets = run(5);
      sets[2] = set_(
        startedAtMs: sets[2].startedAtMs,
        endedAtMs: sets[2].endedAtMs,
      );
      // Pairs (1,2) and (2,3) lost -> 2 left.
      expect(insights(workout(sets)).rest, isNull);
      final noStart = run(4);
      noStart[1] = set_(
        endedAtMs: noStart[1].endedAtMs,
        offsetMs: noStart[1].offsetMs,
      );
      expect(insights(workout(noStart)).rest, isNull);
    });

    test('over 15 minutes is dropped', () {
      final sets = run(5, rest: 16 * 60000);
      expect(insights(workout(sets)).rest, isNull);
    });

    test('a skipped set between two counted sets drops the pair', () {
      final sets = run(4);
      sets.insert(
        3,
        set_(
          skipped: true,
          startedAtMs: sets[2].endedAtMs! + 1000,
          endedAtMs: sets[2].endedAtMs! + 2000,
          offsetMs: sets[2].offsetMs! + 2000,
        ),
      );
      expect(
        insights(workout(sets)).rest,
        isNull,
      ); // (2,skip) and (skip,3) dropped: 2 pairs left
    });

    test('imported-style sets without timestamps give no rest', () {
      final sets = [for (var i = 0; i < 5; i++) set_()];
      expect(insights(workout(sets)).rest, isNull);
    });

    test('fewer than 3 pairs is null, 3 is enough', () {
      expect(insights(workout(run(3))).rest, isNull);
      expect(insights(workout(run(4))).rest!.count, 3);
    });
  });

  group('top set vs usual', () {
    test('no history: null', () {
      expect(insights(workout(run(4))).topSet, isNull);
    });

    test('history older than 90 days only: null', () {
      final old = workout(run(3), uuid: 'o', at: t0 - 91 * day);
      expect(insights(workout(run(4)), earlier: [old]).topSet, isNull);
    });

    test('compares best e1RM with the 90-day best', () {
      final old = workout(
        run(3, reps: 5, loadG: 80000),
        uuid: 'o',
        at: t0 - 89 * day,
      );
      final i = insights(
        workout(run(4, reps: 5, loadG: 88000)),
        earlier: [old],
      );
      final t = i.topSet!;
      expect(t.exerciseId, bench);
      expect(t.e1rmKg, closeTo(88 * (1 + 5 / 30), 1e-9));
      expect(t.usualKg, closeTo(80 * (1 + 5 / 30), 1e-9));
      expect(t.deltaPct, closeTo(10, 1e-9));
    });

    test('picks the lift with the most loaded sets, then volume', () {
      final old = workout(
        [...run(2, ex: bench, loadG: 50000), ...run(2, ex: curl, loadG: 20000)],
        uuid: 'o',
        at: t0 - day,
      );
      final w = workout([
        ...run(2, ex: curl, pos: 1, loadG: 25000),
        ...run(3, ex: bench, pos: 0, loadG: 55000),
      ]);
      expect(insights(w, earlier: [old]).topSet!.exerciseId, bench);
      // Equal count: higher volume wins.
      final tie = workout([
        ...run(2, ex: curl, pos: 1, loadG: 25000),
        ...run(2, ex: bench, pos: 0, loadG: 55000),
      ]);
      expect(insights(tie, earlier: [old]).topSet!.exerciseId, bench);
    });

    test('bodyweight-only sessions have no top set', () {
      final old = workout(
        run(3, ex: 'crunches', loadG: 0),
        uuid: 'o',
        at: t0 - day,
      );
      final w = workout(run(4, ex: 'crunches', loadG: 0));
      expect(insights(w, earlier: [old]).topSet, isNull);
    });

    test('reps over 12 give no e1RM: null', () {
      final old = workout(run(3, reps: 8), uuid: 'o', at: t0 - day);
      expect(
        insights(workout(run(4, reps: 15)), earlier: [old]).topSet,
        isNull,
      );
    });
  });

  group('trend', () {
    List<WorkoutRecord> prior(int n, {int reps = 8, String type = 'push'}) => [
      for (var i = 0; i < n; i++)
        workout(
          run(4, reps: reps),
          uuid: 'p$i',
          at: t0 - (n - i) * 7 * day,
          typeId: type,
        ),
    ];

    test('two earlier sessions: no trend, count still reported', () {
      final i = insights(workout(run(4)), earlier: prior(2));
      expect(i.trend, isNull);
      expect(i.earlierSameType, 2);
    });

    test('three earlier: volume and rest deltas vs the last 3', () {
      // Prior: 4 sets x 8 x 60 kg = 1920 kg, rests 60 s.
      final earlier = prior(4);
      final w = workout(run(4, reps: 10, rest: 90000)); // 2400 kg
      final t = insights(w, earlier: earlier).trend!;
      expect(t.sessions, 3);
      expect(t.volumeDeltaPct, closeTo(25, 1e-9));
      expect(t.restDeltaMs, 30000);
    });

    test('only the last three count; other types ignored', () {
      final earlier = [
        workout(run(4, reps: 1), uuid: 'x', at: t0 - 40 * day),
        ...prior(3),
        workout(run(9), uuid: 'pull', at: t0 - day, typeId: 'pull'),
      ];
      final i = insights(workout(run(4)), earlier: earlier);
      expect(i.earlierSameType, 4);
      expect(i.trend!.volumeDeltaPct, closeTo(0, 1e-9));
    });

    test('rest delta null when this session has no rest or <2 priors do', () {
      final noRest = insights(workout(run(2)), earlier: prior(3));
      expect(noRest.trend!.restDeltaMs, isNull);
      final poor = [
        for (var i = 0; i < 3; i++)
          workout(
            [for (var k = 0; k < 4; k++) set_()],
            uuid: 'n$i',
            at: t0 - (3 - i) * day,
          ),
      ];
      expect(
        insights(workout(run(4)), earlier: poor).trend!.restDeltaMs,
        isNull,
      );
    });

    test('no typeId: no earlier same type, no trend', () {
      final i = insights(workout(run(4), typeId: null), earlier: prior(5));
      expect(i.earlierSameType, 0);
      expect(i.trend, isNull);
    });
  });

  group('insightsOrNull', () {
    late MemoryStore store;
    late GymEngine engine;
    setUp(() {
      store = MemoryStore();
      engine = GymEngine(
        catalog: catalog,
        store: store,
        nowMs: () => t0 + 100 * day,
        tzOffsetMin: () => 0,
        random: Random(1),
      );
    });

    test('unknown and deleted uuids are null', () {
      expect(engine.insightsOrNull('nope'), isNull);
      store.upsertWorkout(workout(run(4)));
      expect(engine.insightsOrNull('w'), isNotNull);
      engine.deleteWorkout('w');
      expect(engine.insightsOrNull('w'), isNull);
    });

    test(
      'computed as of that workout: a later heavier one changes nothing',
      () {
        for (var i = 0; i < 3; i++) {
          store.upsertWorkout(
            workout(
              run(4, reps: 5, loadG: 70000),
              uuid: 'e$i',
              at: t0 + i * 7 * day,
            ),
          );
        }
        store.upsertWorkout(
          workout(
            run(4, reps: 5, loadG: 80000),
            uuid: 'mid',
            at: t0 + 21 * day,
          ),
        );
        final before = engine.insightsOrNull('mid')!;
        store.upsertWorkout(
          workout(
            run(8, reps: 5, loadG: 120000),
            uuid: 'late',
            at: t0 + 28 * day,
          ),
        );
        final after = engine.insightsOrNull('mid')!;
        expect(after.topSet!.usualKg, before.topSet!.usualKg);
        expect(after.topSet!.deltaPct, before.topSet!.deltaPct);
        expect(after.trend!.volumeDeltaPct, before.trend!.volumeDeltaPct);
        expect(after.earlierSameType, 3);
        expect(engine.insightsOrNull('late')!.earlierSameType, 4);
      },
    );

    test('PBs come from the summary source', () {
      store.upsertWorkout(workout(run(3, loadG: 50000), uuid: 'a', at: t0));
      store.upsertWorkout(
        workout(run(3, loadG: 60000), uuid: 'b', at: t0 + day),
      );
      final n = engine.summary('b').pbs.length;
      expect(n, greaterThan(0));
      expect(engine.insightsOrNull('b')!.verdict, contains('$n new best'));
    });
  });

  group('rest after removed sets (real engine paths)', () {
    late MemoryStore store;
    late GymEngine engine;
    setUp(() {
      store = MemoryStore();
      engine = GymEngine(
        catalog: catalog,
        store: store,
        nowMs: () => t0 + 100 * day,
        tzOffsetMin: () => 0,
        random: Random(1),
      );
    });

    // Six sets of one lift, ordinals 1..6, each 60 s rest + 30 s work.
    WorkoutRecord six() {
      final sets = run(6);
      return workout([
        for (var i = 0; i < 6; i++)
          SetRecord(
            setId: 'k$i',
            exerciseId: bench,
            exerciseName: bench,
            exercisePosition: 0,
            setOrdinal: i + 1,
            completion: Completion.tapUnchanged,
            loadG: sets[i].loadG,
            reps: sets[i].reps,
            startedAtMs: sets[i].startedAtMs,
            endedAtMs: sets[i].endedAtMs,
            offsetMs: sets[i].offsetMs,
          ),
      ], uuid: 'six');
    }

    test('a value edit keeps every rest', () {
      store.upsertWorkout(six());
      engine.editWorkout('six', [
        WorkoutEdit.setValues('k2', loadG: 62500, reps: 7),
      ]);
      expect(store.workout('six')!.editedAtMs, isNotNull);
      final r = engine.insightsOrNull('six')!.rest!;
      expect(r.count, 5);
      expect(r.avgMs, 60000);
    });

    test('removing a counted set drops only the pair that spanned it', () {
      store.upsertWorkout(six());
      engine.editWorkout('six', [const WorkoutEdit.removeSet('k2')]);
      // Pairs left: (0,1), (3,4), (4,5); (1,3) spanned the removed set.
      final r = engine.insightsOrNull('six')!.rest!;
      expect(r.count, 3);
      expect(r.avgMs, 60000);
    });

    test('removing the last set drops nothing; the first drops nothing', () {
      store.upsertWorkout(six());
      engine.editWorkout('six', [const WorkoutEdit.removeSet('k5')]);
      expect(engine.insightsOrNull('six')!.rest!.count, 4);
      engine.editWorkout('six', [const WorkoutEdit.removeSet('k0')]);
      expect(engine.insightsOrNull('six')!.rest!.count, 3);
    });

    test('removing a skipped set keeps rest as it was', () {
      final w = six();
      final skipped = SetRecord(
        setId: 'sk',
        exerciseId: bench,
        exerciseName: bench,
        exercisePosition: 1,
        setOrdinal: 1,
        skipped: true,
        endedAtMs: w.sets.last.endedAtMs! + 5000,
      );
      store.upsertWorkout(workout([...w.sets, skipped], uuid: 'six'));
      expect(engine.insightsOrNull('six')!.rest!.count, 5);
      engine.editWorkout('six', [const WorkoutEdit.removeSet('sk')]);
      expect(engine.insightsOrNull('six')!.rest!.count, 5);
    });

    PlannedItem item(int sets) => PlannedItem(
      exerciseId: bench,
      name: bench,
      unit: LoadUnit.ea,
      sets: [
        for (var i = 0; i < sets; i++) const PlannedSet(loadG: 60000, reps: 8),
      ],
      repLo: 8,
      repHi: 12,
      restS: 60,
      reason: '',
      primary: const ['chest'],
    );

    // Sets are done 90 s apart: 60 s rest then 30 s work.
    SessionSnapshot live(int n) {
      var snap = Session.start(
        SessionPlan(
          gymId: 'g',
          typeId: 'push',
          muscles: const ['chest'],
          estimatedMinutes: 30,
          uncovered: const [],
          items: [item(8)],
        ),
        nowMs: t0,
        tzOffsetMin: 0,
        workoutUuid: 'live',
        loadKinds: const {bench: 'barbell'},
      );
      for (var i = 0; i < n; i++) {
        snap = Session.done(snap, 'live:$i', nowMs: t0 + 30000 + i * 90000);
      }
      return snap;
    }

    List<int> liveRests(SessionSnapshot snap) =>
        restsMs(Session.finish(snap, nowMs: t0 + 2000000).toRecord());

    test('live: untouched session has a 60 s rest per pair', () {
      // First set started at t0 (no rest before it), then 60 s gaps.
      expect(liveRests(live(5)), [60000, 60000, 60000, 60000]);
    });

    test('live deleteDoneSet drops the pair that spanned the deleted set', () {
      final snap = Session.deleteDoneSet(live(6), 'live:2', nowMs: t0 + 700000);
      // Pairs: (0,1), (1,3) spans the deleted set, (3,4), (4,5).
      expect(liveRests(snap), [60000, 60000, 60000]);
      expect(snap.removedAtMs, [t0 + 30000 + 2 * 90000]);
    });

    test('live: deleting the latest set, then logging the next, drops it', () {
      var snap = Session.deleteDoneSet(live(4), 'live:3', nowMs: t0 + 400000);
      snap = Session.done(snap, 'live:4', nowMs: t0 + 500000);
      snap = Session.done(snap, 'live:5', nowMs: t0 + 590000);
      // The rest before live:4 includes the deleted set; only (0,1),(1,2),
      // (4,5) remain.
      expect(liveRests(snap), [60000, 60000, 60000]);
    });

    test('removal marks survive the journal codec and a lock-screen Done', () {
      final snap = Session.deleteDoneSet(live(4), 'live:1', nowMs: t0 + 400000);
      final back = SessionSnapshot.decode(snap.encode());
      expect(back.removedAtMs, snap.removedAtMs);
      expect(back.encode(), snap.encode());
      expect(SessionSnapshot.decode(live(3).encode()).removedAtMs, isEmpty);
      expect(live(3).toJson().containsKey('removed_at_ms'), isFalse);
    });

    test('a live skip keeps its end time and still breaks the pair', () {
      var snap = live(3);
      snap = Session.skip(snap, 'live:3', nowMs: t0 + 30000 + 3 * 90000);
      snap = Session.done(snap, 'live:4', nowMs: t0 + 30000 + 4 * 90000);
      snap = Session.done(snap, 'live:5', nowMs: t0 + 30000 + 5 * 90000);
      snap = Session.done(snap, 'live:6', nowMs: t0 + 30000 + 6 * 90000);
      final rec = Session.finish(snap, nowMs: t0 + 2000000).toRecord();
      final skipped = rec.sets.firstWhere((x) => x.skipped);
      expect(skipped.startedAtMs, isNull);
      expect(skipped.offsetMs, isNull);
      expect(skipped.endedAtMs, isNotNull);
      // (0,1), (1,2), then the skip breaks (2,4); (4,5), (5,6).
      expect(restsMs(rec).length, 4);
      expect(restsMs(rec).every((r) => r <= 600000 + 5000), isTrue);
    });

    test('edited before the tracking cutoff: no rest; after it: kept', () {
      final sets = run(5);
      expect(
        insights(workout(sets, editedAtMs: kRestRemovalTrackedSinceMs - 1))
            .rest,
        isNull,
      );
      expect(
        insights(workout(sets, editedAtMs: kRestRemovalTrackedSinceMs)).rest,
        isNotNull,
      );
      expect(insights(workout(sets)).rest, isNotNull);
    });

    test('ten-minute cap: 10 min + 5 s passes, a second more does not', () {
      expect(insights(workout(run(5, rest: 605000))).rest, isNotNull);
      expect(insights(workout(run(5, rest: 606000))).rest, isNull);
    });
  });

  group('review follow-ups', () {
    test('a muscle id missing from the taxonomy sorts after real muscles', () {
      final c = Catalog(
        muscles: catalog.muscles,
        equipment: catalog.equipment,
        presets: catalog.presets,
        exercises: [
          ...catalog.exercises,
          const Exercise(
            id: 'ghost-move',
            name: 'Ghost',
            primary: ['not-a-muscle'],
            secondary: [],
            equipmentSets: [],
            load: 'bodyweight',
            unilateral: false,
            cue: '',
          ),
        ],
      );
      final w = workout([
        ...run(1, ex: 'ghost-move', loadG: 0),
        ...run(1, ex: 'crunches', loadG: 0),
      ]);
      final s = muscleShares([w], c);
      expect([for (final x in s) x.muscleId], ['abs', 'not-a-muscle']);
    });

    test('60% threshold is integer-exact', () {
      // 3 of 5 = 60% -> bucket; 5 of 9 (55.6%) -> mix.
      expect(
        insights(
          workout([...run(3, reps: 8), ...run(2, reps: 3, from: 1000000)]),
        ).verdictEmphasis,
        'hypertrophy for your chest',
      );
      expect(
        insights(
          workout([...run(5, reps: 8), ...run(4, reps: 3, from: 1000000)]),
        ).verdictEmphasis,
        'your chest',
      );
    });

    test('counted reps sets with no reps get a neutral line', () {
      final i = insights(
        workout([for (var k = 0; k < 4; k++) set_(reps: null)]),
        pbs: 1,
      );
      expect(
        i.verdict,
        'Worked your chest, with front delts and triceps as support. '
        '1 new best.',
      );
      expect(i.verdictEmphasis, 'your chest');
    });

    test('mixed timed + reps: buckets use the reps sets only', () {
      final i = insights(
        workout([
          ...run(3, reps: 8),
          set_(ex: 'dead-bug', kind: SetKind.timed, loadG: null, reps: null),
          set_(ex: 'dead-bug', kind: SetKind.timed, loadG: null, reps: null),
        ]),
      );
      expect(i.verdictEmphasis, 'hypertrophy for your chest');
    });

    test(
      'Other that rounds to 0% is left out and the rows still sum to 100',
      () {
        final w = workout([
          ...run(300),
          ...run(1, ex: 'dumbbell-shrug'),
          ...run(1, ex: 'dumbbell-seated-one-leg-calf-raise'),
        ]);
        final s = muscleShares([w], catalog);
        expect(s.any((x) => x.muscleId == 'other'), isFalse);
        expect(s.length, 3);
        expect(s.fold(0, (a, x) => a + x.pct), 100);
      },
    );

    test('top set tie on count and volume: the earlier position wins', () {
      final old = workout(
        [...run(2, ex: bench, pos: 1), ...run(2, ex: curl, pos: 0)],
        uuid: 'o',
        at: t0 - day,
      );
      final w = workout([
        ...run(2, ex: bench, pos: 1),
        ...run(2, ex: curl, pos: 0),
      ]);
      expect(insights(w, earlier: [old]).topSet!.exerciseId, curl);
    });

    test('earlier sessions without counted sets are not a baseline', () {
      final empty = [
        for (var i = 0; i < 3; i++)
          workout([set_(skipped: true)], uuid: 'e$i', at: t0 - (i + 1) * day),
      ];
      final real = [workout(run(4), uuid: 'r', at: t0 - 10 * day), ...empty];
      final i = insights(workout(run(4)), earlier: real);
      expect(i.earlierSameType, 1);
      expect(i.trend, isNull);
    });

    test('zero mean volume gives no trend', () {
      final bw = [
        for (var i = 0; i < 3; i++)
          workout(
            run(3, ex: 'crunches', loadG: 0),
            uuid: 'z$i',
            at: t0 - (i + 1) * day,
          ),
      ];
      final i = insights(
        workout(run(4, ex: 'crunches', loadG: 0)),
        earlier: bw,
      );
      expect(i.earlierSameType, 3);
      expect(i.trend, isNull);
    });

    test('a deleted earlier workout counts for neither usual nor trend', () {
      final store = MemoryStore();
      final engine = GymEngine(
        catalog: catalog,
        store: store,
        nowMs: () => t0 + 100 * day,
        tzOffsetMin: () => 0,
        random: Random(1),
      );
      for (var i = 0; i < 3; i++) {
        store.upsertWorkout(
          workout(run(4, loadG: 50000), uuid: 'e$i', at: t0 + i * day),
        );
      }
      store.upsertWorkout(
        workout(run(4, loadG: 90000), uuid: 'heavy', at: t0 + 3 * day),
      );
      store.upsertWorkout(
        workout(run(4, loadG: 55000), uuid: 'now', at: t0 + 4 * day),
      );
      final before = engine.insightsOrNull('now')!;
      expect(before.earlierSameType, 4);
      engine.deleteWorkout('heavy');
      final after = engine.insightsOrNull('now')!;
      expect(after.earlierSameType, 3);
      expect(after.topSet!.usualKg, closeTo(50 * (1 + 8 / 30), 1e-9));
      expect(after.trend!.volumeDeltaPct, closeTo(10, 1e-9));
    });
  });

  group('why-missing fields', () {
    final old = workout(run(3, reps: 5), uuid: 'o', at: t0 - day);

    test('topSet present: lift set, missing null', () {
      final i = insights(workout(run(4, reps: 5)), earlier: [old]);
      expect(i.topSet, isNotNull);
      expect(i.topSetMissing, isNull);
      expect(i.topSetLiftId, bench);
      expect(i.topSetLiftName, bench);
    });

    test('noLoadedSets: bodyweight or timed only, no lift', () {
      final bw = insights(workout(run(4, ex: 'crunches', loadG: 0)));
      expect(bw.topSetMissing, TopSetMissing.noLoadedSets);
      expect(bw.topSetLiftId, isNull);
      expect(bw.topSetLiftName, isNull);
      final timed = insights(
        workout([
          for (var k = 0; k < 3; k++)
            set_(ex: 'dead-bug', kind: SetKind.timed, loadG: null, reps: null),
        ]),
      );
      expect(timed.topSetMissing, TopSetMissing.noLoadedSets);
      expect(insights(workout([])).topSetMissing, TopSetMissing.noLoadedSets);
    });

    test('noE1rm: every set of the chosen lift is over the rep cap', () {
      final i = insights(workout(run(4, reps: 15)), earlier: [old]);
      expect(i.topSet, isNull);
      expect(i.topSetMissing, TopSetMissing.noE1rm);
      expect(i.topSetLiftId, bench);
      expect(i.topSetLiftName, bench);
    });

    test('noHistory: no earlier sets of the lift within 90 days', () {
      final none = insights(workout(run(4, reps: 5)));
      expect(none.topSetMissing, TopSetMissing.noHistory);
      expect(none.topSetLiftId, bench);
      final stale = workout(run(3, reps: 5), uuid: 's', at: t0 - 91 * day);
      final i = insights(workout(run(4, reps: 5)), earlier: [stale]);
      expect(i.topSetMissing, TopSetMissing.noHistory);
      expect(i.topSetLiftName, bench);
    });

    test('noEarlierE1rm: earlier sets exist but none gives an e1RM', () {
      final highRep = workout(run(3, reps: 15), uuid: 'h', at: t0 - 7 * day);
      final i = insights(workout(run(3, reps: 8)), earlier: [highRep]);
      expect(i.topSet, isNull);
      expect(i.topSetMissing, TopSetMissing.noEarlierE1rm);
      expect(i.topSetLiftId, bench);
    });

    test('trendMissing: untyped, fewSessions, noVolume, and null when set', () {
      List<WorkoutRecord> prior(int n, {int loadG = 60000}) => [
        for (var k = 0; k < n; k++)
          workout(
            run(4, loadG: loadG),
            uuid: 'p$k',
            at: t0 - (n - k) * day,
          ),
      ];
      final untyped = insights(
        workout(run(4), typeId: null),
        earlier: prior(5),
      );
      expect(untyped.trendMissing, TrendMissing.untyped);
      expect(untyped.trend, isNull);
      final few = insights(workout(run(4)), earlier: prior(2));
      expect(few.trendMissing, TrendMissing.fewSessions);
      expect(insights(workout(run(4))).trendMissing, TrendMissing.fewSessions);
      final zero = insights(
        workout(run(4, ex: 'crunches', loadG: 0)),
        earlier: [
          for (var k = 0; k < 3; k++)
            workout(
              run(3, ex: 'crunches', loadG: 0),
              uuid: 'z$k',
              at: t0 - (k + 1) * day,
            ),
        ],
      );
      expect(zero.trendMissing, TrendMissing.noVolume);
      final ok = insights(workout(run(4)), earlier: prior(3));
      expect(ok.trend, isNotNull);
      expect(ok.trendMissing, isNull);
    });

    test(
      'otherMuscleIds: folded muscles in weight order, empty without Other',
      () {
        final w = workout([
          ...run(4, ex: 'dumbbell-flyes'), // chest 4
          ...run(3, ex: 'cable-crunch'), // abs 3
          ...run(2, ex: 'dumbbell-shrug'), // traps 2
          ...run(1, ex: 'dumbbell-seated-one-leg-calf-raise'), // calves 1
          ...run(1, ex: 'cable-seated-lateral-raise'), // side-delts 1, traps .5
        ]);
        final i = insights(w);
        expect(i.shares.last.muscleId, 'other');
        // traps = 2.5 -> third; others: side-delts 1 and calves 1 (taxonomy order).
        expect(i.otherMuscleIds, ['side-delts', 'calves']);
        expect(otherMuscleIds([w], catalog), i.otherMuscleIds);
        expect(insights(workout(run(4, ex: curl))).otherMuscleIds, isEmpty);
        expect(insights(workout([])).otherMuscleIds, isEmpty);
      },
    );

    test('otherMuscleIds is empty when Other rounds to 0% and is left out', () {
      final w = workout([
        ...run(300),
        ...run(1, ex: 'dumbbell-shrug'),
        ...run(1, ex: 'dumbbell-seated-one-leg-calf-raise'),
      ]);
      expect(insights(w).shares.any((x) => x.muscleId == 'other'), isFalse);
      expect(insights(w).otherMuscleIds, isEmpty);
    });
  });
}
