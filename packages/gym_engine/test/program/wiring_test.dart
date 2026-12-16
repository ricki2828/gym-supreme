// Programs P2: engine wiring (plan gym-supreme-programs.md section 5, P2
// row). Store-backed tests run on both stores.
import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/cut2.dart';
import 'package:gym_engine/gym_engine.dart';
import 'package:gym_engine/sqlite_store.dart';
import 'package:test/test.dart';

import '../delete_edit_test.dart' as d;

const bench = 'dumbbell-bench-press';
const day = 86400000;
const minute = 60000;

/// Mon 30-Nov-2026 08:00 +08:00.
final t0 = DateTime.utc(2026, 11, 30).millisecondsSinceEpoch;

/// The plan 1.3 fixture: dumbbells in 2.5 kg steps from 2.5 to 25 (ceiling).
final dumbbells = [for (var g = 2500; g <= 25000; g += 2500) g];

Program program0({int tm = 30000}) => Program(
  blockNo: 1,
  blockStartedMs: t0 - day,
  squatOrHinge: 'squat',
  slots: {'push-h': ProgramSlot(exerciseId: bench, tmG: tm)},
  baselines: const {
    'push-h': {'chest': 6, 'triceps': 3},
  },
);

class Rig {
  Rig(this.store, {Program? program, bool withProgram = true}) {
    engine = GymEngine(
      catalog: d.catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
    );
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', dumbbells);
    engine.saveGym(g);
    gym = g.id;
    if (withProgram) {
      store.saveSetting(programSettingKey, (program ?? program0()).encode());
    }
  }

  final HistoryStore store;
  late final GymEngine engine;
  late final String gym;
  int now = t0;
  var _n = 0;

  Program get program =>
      ProgramParse.parse(store.setting(programSettingKey)).program!;
  Ledger get ledger =>
      LedgerParse.parse(store.setting(programLedgerSettingKey)).ledger!;

  List<OrderedEntry> ordered() =>
      orderedEntries(ledger, workoutKeys(store.workouts()));

  /// Plans [type] now (program day if any), does every set (top set reps
  /// from [topReps]), finishes 40 min later. Returns the finished snapshot
  /// (not stored).
  SessionSnapshot session(
    String type, {
    int? topReps,
    Variant? variant,
    String? uuid,
    bool skipTop = false,
  }) {
    final dayPlan = engine.programDay(
      gymId: gym,
      typeId: type,
      variant: variant,
    );
    final plan = engine.suggest(
      gymId: gym,
      muscleIds: workoutType(type)!.muscles,
      typeId: type,
      minutes: 60,
      program: dayPlan,
    );
    var s = Session.start(
      plan,
      nowMs: now,
      tzOffsetMin: 480,
      workoutUuid: uuid ?? 'w${_n++}',
    );
    final main = dayPlan?.main;
    final warm = main?.warmups.length ?? 0;
    var t = now;
    for (final ex in s.exercises) {
      for (final set in ex.sets) {
        t += 2 * minute;
        final isTop =
            main != null &&
            ex.exerciseId == main.exerciseId &&
            set.setOrdinal == warm + 1;
        s = isTop && skipTop
            ? Session.skip(s, set.setId, nowMs: t)
            : Session.done(
                s,
                set.setId,
                nowMs: t,
                reps: isTop && topReps != null ? topReps : set.targetReps,
              );
      }
    }
    return Session.finish(s, nowMs: now + 40 * minute);
  }

  /// [session] then [GymApi.finishWorkout] with the program on.
  SessionSnapshot finish(
    String type, {
    int? topReps,
    Variant? variant,
    bool rotation = true,
    String? uuid,
    bool skipTop = false,
  }) {
    final s = session(
      type,
      topReps: topReps,
      variant: variant,
      uuid: uuid,
      skipTop: skipTop,
    );
    engine.finishWorkout(
      s,
      rotation: rotation,
      program: ProgramFinish(variant: variant),
    );
    return s;
  }
}

/// MemoryStore whose program-ledger write throws (the crash between steps).
class _ThrowingLedgerStore extends MemoryStore {
  bool armed = false;
  @override
  void saveSetting(String key, String json) {
    if (armed && key == programLedgerSettingKey) {
      throw StateError('disk full');
    }
    super.saveSetting(key, json);
  }
}

/// MemoryStore whose workouts() read throws while armed (a failure inside
/// the program computation, after the save).
class _ThrowingWorkoutsStore extends MemoryStore {
  bool armed = false;
  @override
  List<WorkoutRecord> workouts() {
    if (armed) throw StateError('program maths bug');
    return super.workouts();
  }
}

void main() {
  for (final (name, make) in <(String, HistoryStore Function())>[
    ('memory store', MemoryStore.new),
    ('sqlite store', SqliteStore.inMemory),
  ]) {
    group(name, () => cases(make));
  }

  group('finishWorkout is one transaction', () {
    test('memory: a throwing ledger write rolls back the workout', () {
      final store = _ThrowingLedgerStore();
      final r = Rig(store);
      final s = r.session('push', topReps: 9);
      final rotationBefore = store.setting(rotationSettingKey);
      final programBefore = store.setting(programSettingKey);
      store.armed = true;
      expect(
        () => r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        throwsStateError,
      );
      expect(store.hasWorkout(s.workoutUuid), isFalse);
      expect(store.setting(rotationSettingKey), rotationBefore);
      expect(store.setting(rotationLastSettingKey), isNull);
      expect(store.setting(programLedgerSettingKey), isNull);
      expect(store.setting(programSettingKey), programBefore);
      // The retry (Finish tapped again) writes everything once.
      store.armed = false;
      expect(
        r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        ProgramWrite.written,
      );
      expect(store.hasWorkout(s.workoutUuid), isTrue);
      expect(r.ledger.has(s.workoutUuid), isTrue);
    });

    test('sqlite: a throwing ledger write rolls back the workout', () {
      final store = SqliteStore.inMemory();
      final r = Rig(store);
      final s = r.session('push', topReps: 9);
      final programBefore = store.setting(programSettingKey);
      for (final when in ['INSERT', 'UPDATE']) {
        store.db.execute(
          'CREATE TRIGGER boom_${when.toLowerCase()} BEFORE $when ON setting '
          "WHEN NEW.key = 'program_ledger' "
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        );
      }
      expect(
        () => r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        throwsA(anything),
      );
      expect(store.hasWorkout(s.workoutUuid), isFalse);
      expect(store.workouts(), isEmpty);
      expect(store.setting(rotationLastSettingKey), isNull);
      expect(store.setting(programLedgerSettingKey), isNull);
      expect(store.setting(programSettingKey), programBefore);
      store.close();
    });
  });

  test('a P1 ledger entry without `main` parses and re-encodes unchanged', () {
    const raw =
        '{"v":1,"entries":{"w1":{"type":"push","variant":"h",'
        '"planned_variant":"h","step":1,"block_no":1,"tags":[],'
        '"slots":{"push-h":"dumbbell-bench-press"},"warmup_set_ids":[],'
        '"top_rir":{},"wrecked":false}}}';
    final p = LedgerParse.parse(raw);
    expect(p.corrupt, isFalse);
    expect(p.ledger!.entries['w1']!.main, isEmpty);
    expect(p.ledger!.encode(), raw);
    expect(
      LedgerParse.parse(
        raw.replaceFirst('"wrecked":false', '"wrecked":false,"main":7'),
      ).corrupt,
      isTrue,
    );
  });

  group('Session.replan (plan 2.2)', () {
    SessionSnapshot started() => Session.start(
      const SessionPlan(
        gymId: 'g',
        typeId: 'push',
        muscles: ['chest'],
        items: [
          PlannedItem(
            exerciseId: bench,
            name: 'DB bench',
            unit: LoadUnit.ea,
            sets: [
              PlannedSet(loadG: 25000, reps: 4),
              PlannedSet(loadG: 22500, reps: 7),
              PlannedSet(loadG: 22500, reps: 7),
              PlannedSet(loadG: 22500, reps: 7),
            ],
            repLo: 4,
            repHi: 7,
            restS: 180,
            reason: '',
            primary: ['chest'],
          ),
        ],
        uncovered: [],
        estimatedMinutes: 20,
      ),
      nowMs: t0,
      tzOffsetMin: 480,
      workoutUuid: 'u',
    );

    test('N pending sets in one rev; Done after it logs tap_unchanged', () {
      var s = Session.done(started(), 'u:0', nowMs: t0 + minute, reps: 6);
      final before = s.rev;
      s = Session.replan(s, {
        'u:1': (loadG: 22500, reps: 8),
        'u:2': (loadG: 22500, reps: 8),
        'u:3': (loadG: 22500, reps: 8),
      });
      expect(s.rev, before + 1);
      for (final x in s.exercises.single.sets.skip(1)) {
        expect(
          [x.planLoadG, x.planReps, x.targetLoadG, x.targetReps],
          [22500, 8, 22500, 8],
        );
      }
      s = Session.done(s, 'u:1', nowMs: t0 + 5 * minute);
      final logged = s.exercises.single.sets[1];
      expect(logged.reps, 8);
      expect(logged.completion, Completion.tapUnchanged);
      // The lock-screen path judges the same way.
      s = Session.done(
        s,
        'u:2',
        nowMs: t0 + 9 * minute,
        source: SetSource.lockscreen,
      );
      expect(s.exercises.single.sets[2].completion, Completion.tapUnchanged);
    });

    test('done sets, typed sets and unknown ids stay; no change = no rev', () {
      var s = Session.done(started(), 'u:0', nowMs: t0 + minute);
      s = Session.retarget(s, 'u:3', reps: 5, typed: true);
      final out = Session.replan(s, {
        'u:0': (loadG: 20000, reps: 9),
        'u:1': (loadG: 20000, reps: 9),
        'u:3': (loadG: 20000, reps: 9),
        'nope': (loadG: 20000, reps: 9),
      });
      expect(out.rev, s.rev + 1);
      final sets = out.exercises.single.sets;
      expect([sets[0].loadG, sets[0].reps], [25000, 4]);
      expect([sets[1].planLoadG, sets[1].targetReps], [20000, 9]);
      expect([sets[2].planLoadG, sets[2].targetReps], [22500, 7]);
      expect([sets[3].targetLoadG, sets[3].targetReps], [22500, 5]);
      expect(sets[3].entry, SetEntry.typed);
      // Same values again: a no-op, same object.
      expect(
        identical(Session.replan(out, {'u:1': (loadG: 20000, reps: 9)}), out),
        isTrue,
      );
      expect(identical(Session.replan(out, {}), out), isTrue);
    });
  });

  group('flag off: suggest unchanged (goldens byte-identical)', () {
    test('program blobs stored, no ProgramDay passed: same plans', () {
      final plain = Rig(MemoryStore(), withProgram: false);
      final withBlobs = Rig(MemoryStore());
      final s = withBlobs.finish('push', topReps: 9);
      final gym = withBlobs.gym;
      plain.store.upsertGym(withBlobs.store.gym(gym)!);
      plain.store.upsertWorkout(withBlobs.store.workout(s.workoutUuid)!);
      expect(withBlobs.store.setting(programLedgerSettingKey), isNotNull);
      String dump(Rig r) => [
        for (final t in workoutTypes.where((t) => t.muscles.isNotEmpty))
          for (final m in [30, 45, 60])
            for (final i
                in r.engine
                    .suggest(
                      gymId: gym,
                      muscleIds: t.muscles,
                      typeId: t.id,
                      minutes: m,
                      seed: 3,
                    )
                    .items)
              '${t.id}$m ${i.exerciseId} ${[for (final x in i.sets) '${x.loadG}x${x.reps}${x.warmup ? 'w' : ''}']} ${i.repLo}-${i.repHi} ${i.restS} ${i.reason}',
      ].join('\n');
      expect(dump(withBlobs), dump(plain));
      expect(dump(plain), contains(bench));
      expect(
        withBlobs.engine
            .lastTime(gymId: gym, exerciseId: bench)
            ?.sets
            .map((x) => x.reps),
        plain.engine
            .lastTime(gymId: gym, exerciseId: bench)
            ?.sets
            .map((x) => x.reps),
      );
    });
  });
}

void cases(HistoryStore Function() make) {
  group('suggest with a ProgramDay', () {
    test(
      'Heavy main first: warm-ups, top set, back-offs (plan 1.3 step 1)',
      () {
        final r = Rig(make());
        final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
        expect(dayPlan.variant, Variant.heavy);
        expect(dayPlan.step, 1);
        final plan = r.engine.suggest(
          gymId: r.gym,
          muscleIds: workoutType('push')!.muscles,
          typeId: 'push',
          minutes: 30,
          program: dayPlan,
        );
        final main = plan.items.first;
        expect(main.exerciseId, bench);
        expect(main.restS, 180);
        expect(
          [
            for (final s in main.sets)
              '${s.loadG}x${s.reps}${s.warmup ? 'w' : ''}',
          ],
          [
            '10000x5w',
            '15000x3w',
            '20000x1w',
            '22500x7',
            '20000x11',
            '20000x11',
            '20000x11',
          ],
        );
        // 30 minutes cuts accessories, never the main lift.
        final tight = r.engine.suggest(
          gymId: r.gym,
          muscleIds: workoutType('push')!.muscles,
          typeId: 'push',
          minutes: 10,
          program: dayPlan,
        );
        expect(tight.items.first.sets.length, 7);
        expect(tight.items.map((i) => i.exerciseId), contains(bench));
      },
    );

    test('step 2 is the plan fixture: 1 x 4 @ 25, 3 x 7 @ 22.5', () {
      final r = Rig(make());
      // Two exposures of each type complete step 1.
      for (final t in ['push', 'pull', 'legs', 'push', 'pull', 'legs']) {
        r.finish(t);
        r.now += day;
      }
      expect(rawCycleStep(r.ordered(), 1), 2);
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      // Push H, V done: push is owed H again at step 2.
      expect(dayPlan.variant, Variant.heavy);
      expect(dayPlan.step, 2);
      final tm = r.program.slots['push-h']!.tmG;
      final rx = prescribeMain(tmG: tm, step: 2, gymLoads: dumbbells);
      expect(dayPlan.main!.rx!.topLoadG, rx.topLoadG);
      expect(tm, 30300); // one on-target exposure: +1%
      expect('${rx.topReps} @ ${rx.topLoadG}', '4 @ 25000');
      expect(
        '${rx.backOffSets} x ${rx.backOffReps} @ ${rx.backOffLoadG}',
        '3 x 7 @ 22500',
      );
    });

    test('Heavy accessories use 6-10; backlog item 1: every picked muscle '
        'gets a primary lift when time allows', () {
      final r = Rig(make());
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      for (final minutes in [45, 60, 75]) {
        final plan = r.engine.suggest(
          gymId: r.gym,
          muscleIds: workoutType('push')!.muscles,
          typeId: 'push',
          minutes: minutes,
          program: dayPlan,
        );
        for (final i in plan.items.skip(1)) {
          expect([i.repLo, i.repHi], [6, 10], reason: i.exerciseId);
        }
        final primaries = {for (final i in plan.items) ...i.primary};
        for (final m in plan.muscles) {
          if (plan.uncovered.contains(m)) continue;
          expect(primaries, contains(m), reason: '$minutes min: $m');
        }
      }
    });

    test('set targets are the plan: no fill past them; deload is lighter', () {
      final r = Rig(make());
      num chestSets(SessionPlan p) {
        num n = 0;
        for (final i in p.items) {
          final ex = d.catalog.exercise(i.exerciseId)!;
          final work = i.sets.where((s) => !s.warmup).length;
          if (ex.primary.contains('chest')) {
            n += work;
          } else if (ex.secondary.contains('chest')) {
            n += work / 2;
          }
        }
        return n;
      }

      SessionPlan plan(ProgramDay? dayPlan) => r.engine.suggest(
        gymId: r.gym,
        muscleIds: workoutType('push')!.muscles,
        typeId: 'push',
        minutes: 75,
        program: dayPlan,
      );
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      expect(dayPlan.setTargets['chest'], 6);
      final heavy = plan(dayPlan);
      // Target 6: the main's 4 working sets plus at most one more chest lift.
      expect(chestSets(heavy), lessThanOrEqualTo(6 + 3));
      expect(chestSets(heavy), lessThan(chestSets(plan(null))));
      final deload = ProgramDay(
        type: DayType.push,
        variant: Variant.heavy,
        plannedVariant: Variant.heavy,
        step: 1,
        blockNo: 1,
        deload: true,
        setTargets: {
          for (final e in dayPlan.setTargets.entries) e.key: e.value * 0.5,
        },
      );
      final light = plan(deload);
      final lightSets = light.items.fold<int>(0, (a, i) => a + i.sets.length);
      final fullSets = heavy.items.fold<int>(0, (a, i) => a + i.sets.length);
      expect(lightSets, lessThan(fullSets));
    });

    test('backlog item 1 on the program path: a tight budget still gives '
        'triceps its own lift', () {
      final r = Rig(make());
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      for (final minutes in [35, 40, 45, 60]) {
        final plan = r.engine.suggest(
          gymId: r.gym,
          muscleIds: const ['chest', 'triceps'],
          typeId: 'push',
          minutes: minutes,
          program: dayPlan,
        );
        expect(
          plan.items.any((i) => i.primary.contains('triceps')),
          isTrue,
          reason: '$minutes min: ${plan.items.map((i) => i.exerciseId)}',
        );
      }
    });

    test('backlog item 1 holds on the plain path too (pinned)', () {
      final r = Rig(make(), withProgram: false);
      for (final t in workoutTypes.where((t) => t.muscles.isNotEmpty)) {
        for (final minutes in [30, 45, 60, 75]) {
          final plan = r.engine.suggest(
            gymId: r.gym,
            muscleIds: t.muscles,
            typeId: t.id,
            minutes: minutes,
          );
          final primaries = {for (final i in plan.items) ...i.primary};
          for (final m in plan.muscles) {
            if (plan.uncovered.contains(m)) continue;
            expect(primaries, contains(m), reason: '${t.id} $minutes: $m');
          }
        }
      }
    });

    test('no program, a corrupt one, or a non-program type: no ProgramDay', () {
      final off = Rig(make(), withProgram: false);
      expect(off.engine.programDay(gymId: off.gym, typeId: 'push'), isNull);
      final r = Rig(make());
      expect(r.engine.programDay(gymId: r.gym, typeId: 'core'), isNull);
      r.store.saveSetting(programSettingKey, '{"v":1');
      expect(r.engine.programDay(gymId: r.gym, typeId: 'push'), isNull);
      expect(r.store.setting(programBakSettingKey), jsonEncode('{"v":1'));
      expect(r.store.setting(programSettingKey), '{"v":1');
    });
  });

  group('finishWorkout', () {
    test('writes the workout, rotation, ledger entry and TM move', () {
      final r = Rig(make());
      final s = r.session('push', topReps: 9); // target 7 at RIR 3: +20
      expect(
        r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        ProgramWrite.written,
      );
      expect(r.store.hasWorkout(s.workoutUuid), isTrue);
      expect(
        r.store.setting(rotationLastSettingKey),
        jsonEncode(s.workoutUuid),
      );
      final e = r.ledger.entries[s.workoutUuid]!;
      expect(
        [e.type, e.variant, e.plannedVariant, e.step, e.blockNo],
        [DayType.push, Variant.heavy, Variant.heavy, 1, 1],
      );
      expect(e.slots, {'push-h': bench});
      expect(e.warmupSetIds, hasLength(3));
      final top = '${s.workoutUuid}:3';
      expect(e.topRir, {top: 30});
      expect(
        e.main['push-h'],
        const MainResult(s10: 20, miss: false, tmMoveG: 750),
      );
      expect(r.program.slots['push-h']!.tmG, 30750);
    });

    test('idempotent: twice, and the recovery order, write once', () {
      final r = Rig(make());
      final s = r.session('push', topReps: 9);
      // Recovery saves first (GymApi.recover), then the call site finishes.
      r.engine.saveFinished(s);
      expect(
        r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        ProgramWrite.written,
      );
      final ledger = r.store.setting(programLedgerSettingKey);
      final program = r.store.setting(programSettingKey);
      final rotation = r.store.setting(rotationSettingKey);
      expect(
        r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        ProgramWrite.already,
      );
      expect(r.store.setting(programLedgerSettingKey), ledger);
      expect(r.store.setting(programSettingKey), program);
      expect(r.store.setting(rotationSettingKey), rotation);
      expect(r.ledger.entries, hasLength(1));
      expect(r.program.slots['push-h']!.tmG, 30750); // moved once
    });

    test('live and recovery paths write the same entry and program', () {
      final live = Rig(make());
      final rec = Rig(make());
      final s = live.session('push', topReps: 6);
      live.engine.finishWorkout(
        s,
        rotation: true,
        program: const ProgramFinish(),
      );
      // Recovery: the journal's snapshot, saved by recover() first; the app
      // finishes later (a different now).
      rec.store.upsertGym(live.store.gym(live.gym)!);
      final recEngine = GymEngine(
        catalog: d.catalog,
        store: rec.store,
        nowMs: () => t0 + 3 * day,
        tzOffsetMin: () => 480,
      );
      expect(
        recEngine.recover('${s.encode()}\n').action,
        RecoveryAction.savedThenDelete,
      );
      recEngine.finishWorkout(
        s,
        rotation: true,
        program: const ProgramFinish(),
      );
      expect(
        rec.store.setting(programLedgerSettingKey),
        live.store.setting(programLedgerSettingKey),
      );
      expect(
        rec.store.setting(programSettingKey),
        live.store.setting(programSettingKey),
      );
    });

    test(
      'a corrupt blob never blocks the save; nothing program is written',
      () {
        final r = Rig(make());
        r.store.saveSetting(programLedgerSettingKey, '[1,2');
        final program = r.store.setting(programSettingKey);
        final s = r.session('push', topReps: 9);
        expect(
          r.engine.finishWorkout(
            s,
            rotation: true,
            program: const ProgramFinish(),
          ),
          ProgramWrite.corrupt,
        );
        expect(r.store.hasWorkout(s.workoutUuid), isTrue);
        expect(r.store.setting(programLedgerSettingKey), '[1,2');
        expect(r.store.setting(programSettingKey), program);
        expect(r.store.setting(programLedgerBakSettingKey), jsonEncode('[1,2'));
        // The bak is copied once: a second corrupt text keeps the first.
        r.store.saveSetting(programLedgerSettingKey, '[3');
        r.engine.finishWorkout(
          r.session('pull'),
          program: const ProgramFinish(),
        );
        expect(r.store.setting(programLedgerBakSettingKey), jsonEncode('[1,2'));
      },
    );

    test('a plain session (not the prescribed top set) moves no TM', () {
      final r = Rig(make());
      // A plain plan with the DB bench (no warm-ups, not the prescription).
      final plan = SessionPlan(
        gymId: r.gym,
        typeId: 'push',
        muscles: const ['chest'],
        items: const [
          PlannedItem(
            exerciseId: bench,
            name: 'DB bench',
            unit: LoadUnit.ea,
            sets: [
              PlannedSet(loadG: 20000, reps: 10),
              PlannedSet(loadG: 20000, reps: 10),
            ],
            repLo: 8,
            repHi: 12,
            restS: 120,
            reason: '',
            primary: ['chest'],
          ),
        ],
        uncovered: const [],
        estimatedMinutes: 10,
      );
      var s = Session.start(
        plan,
        nowMs: r.now,
        tzOffsetMin: 480,
        workoutUuid: 'plain',
      );
      var t = r.now;
      for (final ex in s.exercises) {
        for (final x in ex.sets) {
          t += minute;
          s = Session.done(s, x.setId, nowMs: t, loadG: 20000, reps: 10);
        }
      }
      s = Session.finish(s, nowMs: t + minute);
      expect(
        r.engine.finishWorkout(s, program: const ProgramFinish()),
        ProgramWrite.written,
      );
      expect(s.exercises.single.exerciseId, bench);
      expect(r.ledger.entries['plain']!.main, isEmpty);
      expect(r.program.slots['push-h']!.tmG, 30000);
    });

    test('a failure working out the entry never costs the workout', () {
      final store = _ThrowingWorkoutsStore();
      final r = Rig(store);
      final s = r.session('push', topReps: 9);
      store.armed = true;
      expect(
        r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        ProgramWrite.failed,
      );
      store.armed = false;
      expect(store.hasWorkout(s.workoutUuid), isTrue);
      expect(store.setting(rotationLastSettingKey), jsonEncode(s.workoutUuid));
      expect(store.setting(programLedgerSettingKey), isNull);
      expect(r.program.slots['push-h']!.tmG, 30000);
    });

    test('a stale journal from before the block gets no entry', () {
      final r = Rig(make());
      r.now = t0 - 2 * day; // the block started at t0 - 1 day
      final s = r.session('push', topReps: 9);
      expect(
        r.engine.finishWorkout(s, program: const ProgramFinish()),
        ProgramWrite.inactive,
      );
      expect(r.store.hasWorkout(s.workoutUuid), isTrue);
      expect(r.store.setting(programLedgerSettingKey), isNull);
    });

    test('no program input or a non-program type writes no ledger', () {
      final r = Rig(make());
      expect(r.engine.finishWorkout(r.session('push')), ProgramWrite.none);
      final core = r.session('core');
      expect(
        r.engine.finishWorkout(core, program: const ProgramFinish()),
        ProgramWrite.none,
      );
      expect(r.store.setting(programLedgerSettingKey), isNull);
    });

    test('a deleted workout (stale journal) gets no ledger entry', () {
      final r = Rig(make());
      final s = r.session('push');
      r.engine.saveFinished(s);
      r.engine.deleteWorkout(s.workoutUuid);
      expect(
        r.engine.finishWorkout(
          s,
          rotation: true,
          program: const ProgramFinish(),
        ),
        ProgramWrite.inactive,
      );
      expect(r.store.setting(programLedgerSettingKey), isNull);
      expect(r.store.setting(rotationLastSettingKey), isNull);
    });

    test('displaced session: owed variant comes back (plan 1.9)', () {
      final r = Rig(make());
      r.finish('push', variant: Variant.volume);
      final e = r.ledger.entries.values.single;
      expect([e.variant, e.plannedVariant], [Variant.volume, Variant.heavy]);
      expect(
        r.engine.programDay(gymId: r.gym, typeId: 'push')!.variant,
        Variant.heavy,
      );
    });

    test('ramp_adds written when a step completes (plan 1.6)', () {
      // Every other day: by the sixth session the first push (day 0) has left
      // the 7-day window, so chest is under the weekly cap.
      final r = Rig(make());
      for (final t in ['push', 'pull', 'legs', 'push', 'pull']) {
        r.finish(t);
        r.now += 2 * day;
      }
      expect(r.program.rampAdds, isEmpty);
      r.finish('legs'); // completes step 1
      // Chest is the bench's primary (lead): +1. Triceps is secondary there.
      expect(r.program.rampAdds['push-h']!['chest'], [1, 0, 0, 0]);
      expect(r.program.rampAdds['push-h']!['triceps'], [0, 0, 0, 0]);
      expect(
        r.engine.programDay(gymId: r.gym, typeId: 'push')!.setTargets['chest'],
        7,
      );
    });

    test('ramp: no add while the trailing 7-day total is over 20', () {
      // A non-program chest day (16 sets) inside the window puts chest over
      // the weekly cap; it counts though it has no ledger entry.
      final r = Rig(make());
      r.store.upsertWorkout(
        d.rec('extra', r.gym, null, t0 + 4 * day, [
          for (var i = 0; i < 16; i++) d.done(bench, 20000, 10),
        ]),
      );
      for (final t in ['push', 'pull', 'legs', 'push', 'pull', 'legs']) {
        r.finish(t);
        r.now += day;
      }
      final weekly = trailingWeeklySets(
        [
          for (final w in r.store.workouts())
            MuscleSets(
              w.startedAtMs,
              fractionalSetsOf(
                w,
                d.catalog,
                warmupIds: r.ledger.entries[w.uuid]?.warmupSetIds ?? const [],
              ),
            ),
        ],
        'chest',
        nowMs: r.now - day,
        tzOffsetMs: 480 * 60000,
      );
      expect(weekly, greaterThan(weeklySetCap));
      expect(r.program.rampAdds['push-h']!['chest'], [0, 0, 0, 0]);
    });

    test('a removed first warm-up: the rest are still warm-ups, TM moves', () {
      final r = Rig(make());
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      final plan = r.engine.suggest(
        gymId: r.gym,
        muscleIds: const ['chest'],
        typeId: 'push',
        minutes: 30,
        program: dayPlan,
      );
      var s = Session.start(
        plan,
        nowMs: r.now,
        tzOffsetMin: 480,
        workoutUuid: 'rw',
      );
      s = Session.removeSet(s, 'rw:0'); // the 50% warm-up
      var t = r.now;
      for (final x in s.exercises.first.sets) {
        t += minute;
        s = Session.done(
          s,
          x.setId,
          nowMs: t,
          reps: x.setId == 'rw:3' ? 9 : x.targetReps,
        );
      }
      s = Session.finish(s, nowMs: t + minute);
      expect(
        r.engine.finishWorkout(s, program: ProgramFinish(day: dayPlan)),
        ProgramWrite.written,
      );
      final e = r.ledger.entries['rw']!;
      expect(e.warmupSetIds, ['rw:1', 'rw:2']);
      expect(e.main['push-h']!.s10, 20);
      expect(r.program.slots['push-h']!.tmG, 30750);
    });

    test('a changed top-set load moves no TM', () {
      final r = Rig(make());
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      final plan = r.engine.suggest(
        gymId: r.gym,
        muscleIds: const ['chest'],
        typeId: 'push',
        minutes: 30,
        program: dayPlan,
      );
      var s = Session.start(
        plan,
        nowMs: r.now,
        tzOffsetMin: 480,
        workoutUuid: 'cl',
      );
      var t = r.now;
      for (final x in s.exercises.first.sets) {
        t += minute;
        s = x.setId == 'cl:3'
            ? Session.done(s, x.setId, nowMs: t, loadG: 25000, reps: 7)
            : Session.done(s, x.setId, nowMs: t);
      }
      s = Session.finish(s, nowMs: t + minute);
      r.engine.finishWorkout(s, program: ProgramFinish(day: dayPlan));
      expect(r.ledger.entries['cl']!.main, isEmpty);
      expect(r.program.slots['push-h']!.tmG, 30000);
    });

    test('the started day wins over re-deriving at finish', () {
      final r = Rig(make());
      final derived = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      expect(derived.step, 1);
      final started = ProgramDay(
        type: DayType.push,
        variant: Variant.heavy,
        plannedVariant: Variant.heavy,
        step: 2,
        blockNo: 1,
        main: ProgramMain(
          slotId: 'push-h',
          exerciseId: bench,
          rx: prescribeMain(tmG: 30000, step: 2, gymLoads: dumbbells),
          warmups: warmups(25000, dumbbells),
          tmG: 30000,
          rirTarget10: 20,
        ),
      );
      final s = r.session('push', uuid: 'sd');
      r.engine.finishWorkout(s, program: ProgramFinish(day: started));
      expect(r.ledger.entries['sd']!.step, 2);
      // s was planned from the derived step-1 day: its top set is not the
      // started day's prescription, so nothing moves.
      expect(r.ledger.entries['sd']!.main, isEmpty);
    });

    test('time_capped: a trimmed program plan tags the entry', () {
      final r = Rig(make());
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      final tight = r.engine.suggest(
        gymId: r.gym,
        muscleIds: workoutType('push')!.muscles,
        typeId: 'push',
        minutes: 20,
        program: dayPlan,
      );
      expect(tight.timeCapped, isTrue);
      final plain = r.engine.suggest(
        gymId: r.gym,
        muscleIds: workoutType('push')!.muscles,
        typeId: 'push',
        minutes: 20,
      );
      expect(plain.timeCapped, isFalse);
      final s = r.session('push', uuid: 'tc');
      r.engine.finishWorkout(
        s,
        program: ProgramFinish(day: dayPlan, timeCapped: true),
      );
      expect(r.ledger.entries['tc']!.tags, contains(LedgerTags.timeCapped));
    });

    test('second miss: TM -5%, entry tagged, the slot repeats its step', () {
      final r = Rig(
        make(),
        program: program0().copyWith(
          slots: {
            'push-h': const ProgramSlot(
              exerciseId: bench,
              tmG: 30000,
              misses: 1,
            ),
          },
        ),
      );
      final s = r.session('push', topReps: 4, uuid: 'm2'); // s10 = -30: miss
      r.engine.finishWorkout(s, program: const ProgramFinish());
      final e = r.ledger.entries['m2']!;
      expect(e.tags, contains(repeatSlotTag('push-h')));
      expect(r.program.slots['push-h']!.tmG, 28500);
      expect(r.program.slots['push-h']!.misses, 0);
      // Advance the cycle to step 2 with pull/legs/push(V) entries: push H
      // still prescribes step 1 (the repeated step).
      final keys = {
        for (final (i, u) in ['m2', 'a', 'b', 'c', 'e', 'f'].indexed)
          u: WorkoutKey(startedAtMs: t0 + i * day),
      };
      LedgerEntry other(DayType t, Variant v) => LedgerEntry(
        type: t,
        variant: v,
        plannedVariant: v,
        step: 1,
        blockNo: 1,
      );
      final ledger = Ledger({
        'm2': e,
        'a': other(DayType.pull, Variant.heavy),
        'b': other(DayType.legs, Variant.heavy),
        'c': other(DayType.push, Variant.volume),
        'e': other(DayType.pull, Variant.volume),
        'f': other(DayType.legs, Variant.volume),
      });
      final ordered = orderedEntries(ledger, keys);
      expect(rawCycleStep(ordered, 1), 2);
      final dayPlan = planProgramDay(
        program: r.program,
        ordered: ordered,
        type: DayType.push,
        loadsFor: (_) => dumbbells,
        nowMs: t0 + 6 * day,
        tzOffsetMs: 480 * 60000,
      )!;
      expect(dayPlan.step, 2);
      final step1 = prescribeMain(tmG: 28500, step: 1, gymLoads: dumbbells);
      expect(dayPlan.main!.rx!.topReps, step1.topReps);
      expect(dayPlan.main!.rx!.topK10, step1.topK10);
    });

    test('after a below-range set the slot exposure is a calibration', () {
      final r = Rig(make());
      final e = LedgerEntry(
        type: DayType.push,
        variant: Variant.heavy,
        plannedVariant: Variant.heavy,
        step: 1,
        blockNo: 1,
        slots: const {'push-h': bench},
        tags: const [LedgerTags.belowRange],
      );
      final ordered = orderedEntries(Ledger({'x': e}), {
        'x': WorkoutKey(startedAtMs: t0),
      });
      // Push H again two days later (after a V would be owed; force H).
      final dayPlan = planProgramDay(
        program: r.program,
        ordered: ordered,
        type: DayType.push,
        loadsFor: (_) => dumbbells,
        nowMs: t0 + 2 * day,
        tzOffsetMs: 480 * 60000,
        variant: Variant.heavy,
      )!;
      expect(dayPlan.tags, contains(LedgerTags.calibration));
      // A calibration set SETS the TM by the W7 rule; with only today's
      // exposure: 12 @ 22.5 at RIR 3 -> 33750 x 0.95 = 32063 (half-up).
      final s = r.session('push', topReps: 12, uuid: 'cal');
      r.engine.finishWorkout(s, program: ProgramFinish(day: dayPlan));
      expect(r.program.slots['push-h']!.tmG, 32063);
      expect(r.ledger.entries['cal']!.main['push-h']!.miss, isFalse);

      // A fat-fingered calibration top set (30 reps) is an outlier next to
      // two earlier top sets: the TM comes from those (second-highest).
      final hist = [
        for (final dd in [3, 2])
          TmExposure(
            startedAtMs: t0 - dd * day,
            loadG: 22500,
            reps: 10,
            rirTenths: 30,
          ),
      ];
      expect(hist.first.tmG, 32250);
      // A fresh rig: TM 30000, so its push H plan is dayPlan's prescription.
      final r2 = Rig(make());
      final fat = r2.session('push', topReps: 30, uuid: 'fat');
      final out = programAfterFinish(
        day: dayPlan,
        program: program0(),
        done: fat,
        tmHistory: hist,
      );
      expect(out.program.slots['push-h']!.tmG, 32250);
      // Zero reps: no exposure, the TM is kept (never a failed finish).
      final zero = r2.session('push', topReps: 0, uuid: 'zero');
      expect(
        programAfterFinish(
          day: dayPlan,
          program: program0(),
          done: zero,
        ).program.slots['push-h']!.tmG,
        30000,
      );
    });

    // B-45: the gym's lightest weight is above the target.
    test('below range: one calibration, then normal sessions (B-45)', () {
      final r = Rig(make(), program: program0(tm: 2000));
      ProgramDay heavy() => r.engine.programDay(
        gymId: r.gym,
        typeId: 'push',
        variant: Variant.heavy,
      )!;
      void go(String uuid) {
        r.finish('push', topReps: 1, variant: Variant.heavy, uuid: uuid);
        r.now += 3 * day;
      }

      go('a');
      expect(r.ledger.entries['a']!.hasTag(LedgerTags.belowRange), isTrue);
      expect(heavy().tags, contains(LedgerTags.calibration));
      go('b');
      for (final uuid in ['c', 'd']) {
        final next = heavy();
        expect(next.main!.rx!.mode, PrescribeMode.belowRange);
        expect(next.tags, isNot(contains(LedgerTags.calibration)));
        expect(next.tags, isNot(contains(LedgerTags.belowRange)));
        go(uuid);
      }
    });

    test('below range: the calibration set counts toward the TM (B-45)', () {
      final r = Rig(make(), program: program0(tm: 2000));
      r.finish('push', topReps: 1, variant: Variant.heavy, uuid: 'a');
      r.now += 3 * day;
      r.finish('push', topReps: 1, variant: Variant.heavy, uuid: 'b');
      final byUuid = {for (final w in r.store.workouts()) w.uuid: w};
      final seen = tmExposuresFor(bench, r.ordered(), byUuid);
      expect([for (final e in seen) e.eligible], [false, true]);

      // A calibration saved before this fix carries both tags: it counts too.
      final b = r.ordered().last;
      final old = LedgerEntry(
        type: b.entry.type,
        variant: b.entry.variant,
        plannedVariant: b.entry.plannedVariant,
        step: b.entry.step,
        blockNo: b.entry.blockNo,
        slots: b.entry.slots,
        topRir: b.entry.topRir,
        tags: const [LedgerTags.calibration, LedgerTags.belowRange],
      );
      final legacy = orderedEntries(Ledger({'b': old}), {
        'b': WorkoutKey(startedAtMs: byUuid['b']!.startedAtMs),
      });
      expect(tmExposuresFor(bench, legacy, byUuid).single.eligible, isTrue);
    });

    test('a calibration that never ran is still owed (B-45)', () {
      for (final done in ['zero reps', 'skipped']) {
        final r = Rig(make(), program: program0(tm: 2000));
        r.finish('push', topReps: 1, variant: Variant.heavy, uuid: 'a');
        r.now += 3 * day;
        r.finish(
          'push',
          topReps: 0,
          skipTop: done == 'skipped',
          variant: Variant.heavy,
          uuid: 'b',
        );
        expect(
          r.ledger.entries['b']!.hasTag(LedgerTags.calibration),
          isFalse,
          reason: done,
        );
        r.now += 3 * day;
        expect(
          r.engine
              .programDay(gymId: r.gym, typeId: 'push', variant: Variant.heavy)!
              .tags,
          contains(LedgerTags.calibration),
          reason: done,
        );
      }
    });

    test('a null load on the planned top set moves no TM', () {
      final r = Rig(make());
      final dayPlan = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      final plan = r.engine.suggest(
        gymId: r.gym,
        muscleIds: const ['chest'],
        typeId: 'push',
        minutes: 30,
        program: dayPlan,
      );
      var s = Session.start(
        plan,
        nowMs: r.now,
        tzOffsetMin: 480,
        workoutUuid: 'nl',
      );
      var t = r.now;
      for (final x in s.exercises.first.sets) {
        t += minute;
        s = x.setId == 'nl:3'
            ? Session.done(s, x.setId, nowMs: t, loadG: null, reps: 10)
            : Session.done(s, x.setId, nowMs: t);
      }
      s = Session.finish(s, nowMs: t + minute);
      r.engine.finishWorkout(s, program: ProgramFinish(day: dayPlan));
      expect(r.ledger.entries['nl']!.main, isEmpty);
      expect(r.program.slots['push-h']!.tmG, 30000);
    });

    test('a started day of another type writes nothing', () {
      final r = Rig(make());
      final pushDay = r.engine.programDay(gymId: r.gym, typeId: 'push')!;
      final s = r.session('pull', uuid: 'pt');
      expect(
        r.engine.finishWorkout(s, program: ProgramFinish(day: pushDay)),
        ProgramWrite.inactive,
      );
      expect(r.store.setting(programLedgerSettingKey), isNull);
      expect(r.store.hasWorkout('pt'), isTrue);
    });
  });

  group('delete (plan 1.9)', () {
    test('removes only the ledger entry, in the delete; undo puts it back', () {
      final r = Rig(make());
      final a = r.finish('push');
      r.now += day;
      final b = r.finish('push');
      expect(
        r.ledger.entries.keys,
        unorderedEquals([a.workoutUuid, b.workoutUuid]),
      );
      final program = r.store.setting(programSettingKey);
      // Owed after H (a), V (b): H.
      expect(owedVariant(DayType.push, r.ordered()), Variant.heavy);
      final del = r.engine.deleteWorkout(a.workoutUuid)!;
      expect(r.ledger.has(a.workoutUuid), isFalse);
      expect(r.store.setting(programSettingKey), program); // TMs stay
      // Deleting the older one changes nothing derived: still from b.
      expect(owedVariant(DayType.push, r.ordered()), Variant.heavy);
      expect(
        r.engine.undoDelete(
          a.workoutUuid,
          ledgerEntryBefore: del.ledgerEntryBefore,
        ),
        isTrue,
      );
      expect(r.ledger.has(a.workoutUuid), isTrue);
      // Deleting the latest: owed is derived from a again (V after H).
      r.engine.deleteWorkout(b.workoutUuid);
      expect(owedVariant(DayType.push, r.ordered()), Variant.volume);
      expect(r.store.setting(programSettingKey), program);
    });

    test('undo with a corrupt ledger, or the entry already back', () {
      final r = Rig(make());
      final a = r.finish('push');
      final del = r.engine.deleteWorkout(a.workoutUuid)!;
      expect(del.ledgerEntryBefore, isNotNull);
      r.store.saveSetting(programLedgerSettingKey, '{bad');
      expect(
        r.engine.undoDelete(
          a.workoutUuid,
          ledgerEntryBefore: del.ledgerEntryBefore,
        ),
        isTrue,
      );
      expect(r.store.workout(a.workoutUuid), isNotNull);
      expect(r.store.setting(programLedgerSettingKey), '{bad'); // untouched
      // Entry already present: undo leaves the ledger as it is.
      final r2 = Rig(make());
      final b = r2.finish('push');
      final del2 = r2.engine.deleteWorkout(b.workoutUuid)!;
      final entry = LedgerEntry.fromJson(
        jsonDecode(del2.ledgerEntryBefore!),
        'e',
      );
      r2.store.saveSetting(
        programLedgerSettingKey,
        r2.ledger.withEntry(b.workoutUuid, entry).encode(),
      );
      final before = r2.store.setting(programLedgerSettingKey);
      expect(
        r2.engine.undoDelete(
          b.workoutUuid,
          ledgerEntryBefore: del2.ledgerEntryBefore,
        ),
        isTrue,
      );
      expect(r2.store.setting(programLedgerSettingKey), before);
    });

    test('an unreadable ledger never blocks the delete', () {
      final r = Rig(make());
      final a = r.finish('push');
      r.store.saveSetting(programLedgerSettingKey, 'nope');
      expect(r.engine.deleteWorkout(a.workoutUuid), isNotNull);
      expect(r.store.workout(a.workoutUuid), isNull);
      expect(r.store.setting(programLedgerSettingKey), 'nope');
    });
  });

  group('variant-aware history (plan 1.5)', () {
    test('H and V histories never cross; pre-program = any', () {
      final r = Rig(make());
      // A pre-program push: bench 10 x 20 kg (no ledger entry).
      r.store.upsertWorkout(
        d.rec('pre', r.gym, 'push', t0 - 3 * day, [
          d.done(bench, 20000, 12),
          d.done('triceps-pushdown', 30000, 14),
        ]),
      );
      // Push H, then push V, each logging the pushdown differently.
      r.store.upsertWorkout(
        d.rec('h1', r.gym, 'push', t0 - 2 * day, [
          d.done('triceps-pushdown', 40000, 8),
        ]),
      );
      r.store.upsertWorkout(
        d.rec('v1', r.gym, 'push', t0 - day, [
          d.done('triceps-pushdown', 25000, 15),
        ]),
      );
      r.store.saveSetting(
        programLedgerSettingKey,
        Ledger({
          'h1': const LedgerEntry(
            type: DayType.push,
            variant: Variant.heavy,
            plannedVariant: Variant.heavy,
            step: 1,
            blockNo: 1,
          ),
          'v1': const LedgerEntry(
            type: DayType.push,
            variant: Variant.volume,
            plannedVariant: Variant.volume,
            step: 1,
            blockNo: 1,
          ),
        }).encode(),
      );
      LastTime? last(String id, Variant? v) =>
          r.engine.lastTime(gymId: r.gym, exerciseId: id, variant: v);
      expect(last('triceps-pushdown', Variant.heavy)!.workoutUuid, 'h1');
      expect(last('triceps-pushdown', Variant.volume)!.workoutUuid, 'v1');
      expect(last('triceps-pushdown', null)!.workoutUuid, 'v1');
      // Bench only in the pre-program session: "any", load kept, reps capped
      // at the Heavy range top (10).
      final any = last(bench, Variant.heavy)!;
      expect(any.workoutUuid, 'pre');
      expect([for (final s in any.sets) '${s.loadG}x${s.reps}'], ['20000x10']);
      expect(last(bench, Variant.volume)!.sets.single.reps, 12);

      // Ghosts: same rule.
      final live = Session.start(
        SessionPlan(
          gymId: r.gym,
          typeId: 'push',
          muscles: const ['triceps'],
          items: const [
            PlannedItem(
              exerciseId: 'triceps-pushdown',
              name: 'p',
              unit: LoadUnit.kg,
              sets: [PlannedSet(loadG: 30000, reps: 10)],
              repLo: 6,
              repHi: 10,
              restS: 75,
              reason: '',
              primary: ['triceps'],
            ),
            PlannedItem(
              exerciseId: bench,
              name: 'b',
              unit: LoadUnit.ea,
              sets: [PlannedSet(loadG: 20000, reps: 10)],
              repLo: 6,
              repHi: 10,
              restS: 75,
              reason: '',
              primary: ['chest'],
            ),
          ],
          uncovered: const [],
          estimatedMinutes: 10,
        ),
        nowMs: t0,
        tzOffsetMin: 480,
        workoutUuid: 'live',
      );
      Map<String, ExerciseGhost?> ghosts(Variant v) => variantGhostsForSession(
        live,
        r.store.workouts(),
        ledger: r.ledger,
        variant: v,
      );
      expect(
        ghosts(Variant.heavy)['triceps-pushdown']!.sets.single.loadG,
        40000,
      );
      expect(
        ghosts(Variant.volume)['triceps-pushdown']!.sets.single.loadG,
        25000,
      );
      expect(ghosts(Variant.heavy)[bench]!.sets.single.loadG, 20000);
    });

    test('progress: coarse steps extend the range top by 3 (plan 1.5)', () {
      final r = Rig(make());
      final e = d.catalog.exercise('incline-dumbbell-flyes')!;
      // 10 x 10 at 22.5 (Heavy top 10); next pair 25 is +11%: more reps.
      final last = LastTime(
        workoutUuid: 'x',
        atMs: t0,
        sets: const [PlannedSet(loadG: 22500, reps: 10)],
      );
      final steps = r.engine.loadSteps(gymId: r.gym, exerciseId: e.id);
      final heavy = r.engine.progress(e, last, steps, variant: Variant.heavy);
      expect(
        [heavy.loadG, heavy.reps],
        [
          22500,
          [11],
        ],
      );
      final plain = r.engine.progress(e, last, steps);
      expect(
        [plain.loadG, plain.reps],
        [
          22500,
          [11],
        ],
      ); // 10-15 range
      // At 13 reps the extended top (13) is reached: the load moves.
      final at13 = r.engine.progress(
        e,
        LastTime(
          workoutUuid: 'x',
          atMs: t0,
          sets: const [PlannedSet(loadG: 22500, reps: 13)],
        ),
        steps,
        variant: Variant.heavy,
      );
      expect(
        [at13.loadG, at13.reps],
        [
          25000,
          [6],
        ],
      );
    });
  });

  group('trigger exposures from real sets (P1b carry-over)', () {
    test('misses and TM moves from the ledger; Volume reps down from sets', () {
      final r = Rig(make());
      r.finish('push', topReps: 4); // target 7: s10 = -30, a miss
      r.now += day;
      final ws = {for (final w in r.store.workouts()) w.uuid: w};
      var xs = triggerExposures(r.ordered(), ws);
      expect(xs.single.missedSlots, {'push-h'});
      expect(xs.single.tmMoveG, {'push-h': 0});
      // Two push V sessions, the second with fewer reps at the same loads.
      final v1 = r.session('push', uuid: 'v1');
      r.engine.finishWorkout(v1, program: const ProgramFinish());
      r.now += day;
      final v2 = r.session('push', variant: Variant.volume, uuid: 'v2');
      // Rewrite v2's sets one rep lower than v1's (same loads).
      final lower = WorkoutRecord(
        uuid: 'v2',
        gymId: v2.gymId,
        typeId: 'push',
        muscles: v2.muscles,
        startedAtMs: v2.startedAtMs,
        tzOffsetMin: 480,
        endedAtMs: v2.endedAtMs!,
        appVersion: '',
        sets: [
          for (final s in v1.toRecord().sets)
            SetRecord(
              setId: s.setId.replaceFirst('v1', 'v2'),
              exerciseId: s.exerciseId,
              exerciseName: s.exerciseName,
              exercisePosition: s.exercisePosition,
              setOrdinal: s.setOrdinal,
              loadG: s.loadG,
              reps: (s.reps ?? 1) - 1,
              completion: Completion.adjusted,
            ),
        ],
      );
      r.store.upsertWorkout(lower);
      r.engine.finishWorkout(
        v2,
        program: const ProgramFinish(variant: Variant.volume),
      );
      xs = triggerExposures(r.ordered(), {
        for (final w in r.store.workouts()) w.uuid: w,
      });
      final down = xs.firstWhere((x) => x.uuid == 'v2');
      expect(down.variant, Variant.volume);
      // Every lift of v1 with reps above 1 is one rep down in v2.
      final lifts = {
        for (final x in v1.toRecord().doneSets)
          if ((x.reps ?? 0) > 1) x.exerciseId,
      };
      expect(lifts.length, greaterThanOrEqualTo(3));
      expect(down.volumeLiftsDown, lifts.length);
      expect(xs.firstWhere((x) => x.uuid == 'v1').volumeLiftsDown, 0);
    });
  });

  group('export format 3 + import (W2)', () {
    test(
      'round trip to a fresh install: owed variant and cycle step equal',
      () {
        final src = Rig(make());
        src.finish('push', topReps: 9);
        src.now += day;
        src.finish('pull', variant: Variant.volume); // displaced
        src.now += day;
        final gone = src.finish('legs');
        src.now += day;
        src.finish('legs');
        src.engine.deleteWorkout(gone.workoutUuid);
        final file = src.engine.export(appVersion: 'x').json;
        final j = jsonDecode(file) as Map;
        expect(j['export_format'], 3);
        expect(j['program'], src.store.setting(programSettingKey));
        expect(j['program_ledger'], src.store.setting(programLedgerSettingKey));

        final dstStore = make();
        final dst = GymEngine(
          catalog: d.catalog,
          store: dstStore,
          nowMs: () => src.now,
          tzOffsetMin: () => 480,
        );
        final c = dst.importBundle(file);
        expect(c.programRestored, isTrue);
        expect(
          dstStore.setting(programSettingKey),
          src.store.setting(programSettingKey),
        );
        expect(
          dstStore.setting(programLedgerSettingKey),
          src.store.setting(programLedgerSettingKey),
        );
        List<OrderedEntry> ord(HistoryStore s) => orderedEntries(
          LedgerParse.parse(s.setting(programLedgerSettingKey)).ledger!,
          workoutKeys(s.workouts()),
        );
        for (final t in DayType.values) {
          expect(
            owedVariant(t, ord(dstStore)),
            owedVariant(t, ord(src.store)),
            reason: t.name,
          );
          final a = src.engine.programDay(gymId: src.gym, typeId: t.name);
          final b = dst.programDay(gymId: src.gym, typeId: t.name);
          expect(
            [b?.variant, b?.plannedVariant, b?.step],
            [a?.variant, a?.plannedVariant, a?.step],
          );
        }
        expect(rawCycleStep(ord(dstStore), 1), rawCycleStep(ord(src.store), 1));
        // The deleted workout's entry is not in the ledger; its workout is not
        // imported.
        expect(
          ord(dstStore).map((o) => o.uuid),
          isNot(contains(gone.workoutUuid)),
        );
        expect(owedVariant(DayType.pull, ord(dstStore)), Variant.heavy);
        // Again: idempotent, nothing restored twice.
        final again = dst.importBundle(file);
        expect(again.programRestored, isFalse);
        expect(again.isNoOp, isTrue);
      },
    );

    test('a phone with a program (or a corrupt one) keeps its own', () {
      final src = Rig(make());
      src.finish('push');
      final file = src.engine.export(appVersion: 'x').json;
      final dst = Rig(make(), program: program0(tm: 40000));
      expect(dst.engine.importBundle(file).programRestored, isFalse);
      expect(dst.program.slots['push-h']!.tmG, 40000);
      expect(dst.store.setting(programLedgerSettingKey), isNull);
      final bad = Rig(make(), withProgram: false);
      bad.store.saveSetting(programLedgerSettingKey, '{');
      expect(bad.engine.importBundle(file).programRestored, isFalse);
      expect(bad.store.setting(programSettingKey), isNull);
      expect(bad.store.setting(programLedgerSettingKey), '{');
    });

    test('an unreadable program in the file: the rest imports, no program', () {
      final src = Rig(make());
      src.finish('push');
      final j = jsonDecode(src.engine.export(appVersion: 'x').json) as Map;
      j['program'] = '{"v":1}';
      final dst = GymEngine(catalog: d.catalog, store: make());
      final c = dst.importBundle(jsonEncode(j));
      expect(c.programUnreadable, isTrue);
      expect(c.programRestored, isFalse);
      expect(c.workoutsAdded, 1);
      expect(dst.store.setting(programSettingKey), isNull);
      expect(dst.store.setting(programLedgerSettingKey), isNull);
      j['program'] = 7;
      expect(
        () => dst.previewImport(jsonEncode(j)),
        throwsA(isA<ImportRefused>()),
      );
    });

    test('no program on the phone: export stays format 2, no program keys', () {
      final r = Rig(make(), withProgram: false);
      r.engine.saveFinished(r.session('push'));
      final j = jsonDecode(r.engine.export(appVersion: 'x').json) as Map;
      expect(j['export_format'], 2);
      expect(j.containsKey('program'), isFalse);
      expect(j.containsKey('program_ledger'), isFalse);
    });

    test('a ledger without its program in the file: unreadable, skipped', () {
      final src = Rig(make());
      src.finish('push');
      final j = jsonDecode(src.engine.export(appVersion: 'x').json) as Map;
      j['program'] = null;
      final dst = GymEngine(catalog: d.catalog, store: make());
      final c = dst.importBundle(jsonEncode(j));
      expect(c.programUnreadable, isTrue);
      expect(c.programRestored, isFalse);
      expect(dst.store.setting(programLedgerSettingKey), isNull);
    });

    test('a real format 2 export (0.4) still imports whole', () {
      final file = File('test/fixtures/export_v2_from_0.4.json')
          .readAsStringSync();
      final j = jsonDecode(file) as Map;
      expect(j['export_format'], 2);
      final dst = GymEngine(catalog: d.catalog, store: make());
      final c = dst.importBundle(file);
      expect(c.exportFormat, 2);
      expect(c.workoutsAdded, (j['workouts'] as List).length);
      expect(c.startingWeightsAdded, 1);
      expect(c.programRestored, isFalse);
      expect(dst.store.setting(programSettingKey), isNull);
      expect(dst.store.setting(programLedgerSettingKey), isNull);
    });
  });
}
