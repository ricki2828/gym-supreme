import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/workout_port.dart';
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/engine_adapter.dart';
import 'package:gym_supreme/screens/live_screen.dart';

import 'flaky_port.dart';

/// The controller over the real engine (MemoryStore) and t5t's stub port:
/// transitions in Dart, rev owned by the port, finish order B1.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.GymEngine engine;
  late FlakyPort port;
  late LiveController c;
  late String gymId;

  setUp(() {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    engine = eng.GymEngine(
      catalog: catalog,
      store: eng.MemoryStore(),
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(7),
    );
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', [
      for (var kg = 2; kg <= 24; kg += 2) kg * 1000,
    ]);
    engine.saveGym(g);
    gymId = g.id;
    port = FlakyPort();
    c = LiveController(
      engine: engine,
      port: port,
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
    );
  });
  tearDown(() => c.dispose());

  Future<void> startPush() async {
    final plan = engine.suggest(
      gymId: gymId,
      muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
      typeId: 'push',
    );
    expect(plan.items, isNotEmpty);
    await c.start(plan);
  }

  test('start sends rev 0 and shows the first set as a cold start', () async {
    await startPush();
    expect(port.rev, 0);
    final v = c.view()!;
    expect(v.lift, 1);
    expect(v.set, 1);
    expect(v.rail.first, SetTile.current);
    expect(v.coldStart, isTrue, reason: 'no history: first time here');
    expect(v.loadG, isNull);
  });

  test(
    'cold start: + picks the lightest real weight, then Done logs it',
    () async {
      await startPush();
      await c.load(1);
      final v = c.view()!;
      expect(v.loadG, isNotNull);
      expect(port.rev, 1);
      await c.done();
      expect(port.rev, 2);
      final s = c.snapshot!;
      final logged = s.exercises.first.sets.first;
      expect(logged.state, eng.SetState.done);
      expect(logged.loadG, v.loadG);
      expect(logged.completion, eng.Completion.coldStart);
      expect(c.view()!.restLeftS, greaterThan(0), reason: 'auto rest');
    },
  );

  test('same-snapshot transitions send nothing', () async {
    await startPush();
    await c.skipRest(); // no rest running
    await c.setReps(1);
    final rev = port.rev;
    await c.reps(-1); // already at 1: clamps, nothing to send
    expect(port.rev, rev);
  });

  test('edit the next set while resting: rest keeps running', () async {
    await startPush();
    await c.load(1);
    await c.done();
    final rest = c.snapshot!.rest!;
    final set = c.snapshot!.currentSet!;
    final reps = c.view()!.reps;
    final load = c.view()!.loadG;
    await c.reps(2);
    await c.load(1);
    expect(c.lastError, isNull);
    expect(c.snapshot!.currentSet!.setId, set.setId, reason: 'the next set');
    expect(c.view()!.reps, reps + 2);
    expect(c.view()!.loadG, isNot(load));
    expect(c.view()!.restLeftS, isNotNull, reason: 'still resting');
    expect(
      c.snapshot!.rest!.endsAtWallMs,
      rest.endsAtWallMs,
      reason: 'unmoved',
    );
    // Done then logs what he set for it.
    await c.skipRest();
    await c.done();
    final logged = c.snapshot!.exercises.first.sets[1];
    expect(logged.reps, reps + 2);
    expect(logged.loadG, c.snapshot!.exercises.first.sets[1].loadG);
  });

  test(
    'set screen THEN REST +/-15 changes the planned rest, then Done uses it',
    () async {
      await startPush();
      final before = c.view()!.restS;
      final rev = port.rev;
      await c.restPlanDelta(15);
      expect(c.view()!.restS, before + 15);
      expect(port.rev, rev + 1);
      await c.restPlanDelta(-30);
      expect(c.view()!.restS, before - 15);
      await c.load(1);
      await c.done();
      final r = c.snapshot!.rest!;
      expect(r.durationMs, (before - 15) * 1000);
    },
  );

  test('rest preset sets the planned rest in one rev', () async {
    await startPush();
    final rev = port.rev;
    await c.restPlanSet(120);
    expect(c.view()!.restS, 120);
    expect(port.rev, rev + 1);
    await c.restPlanSet(120);
    expect(port.rev, rev + 1, reason: 'same value: no-op');
  });

  test(
    '+/- on a rest that already ended changes nothing and sends nothing',
    () async {
      await startPush();
      await c.load(1);
      await c.done();
      final rest = c.snapshot!.rest!;
      final rev = port.rev;
      // The rest ended 40 s ago (he was away from the screen).
      now = rest.endsAtWallMs + 40000;
      await c.restDelta(15);
      await c.restDelta(30);
      expect(port.rev, rev, reason: 'no submit, so no fresh alert is armed');
      expect(c.snapshot!.rest!.endsAtWallMs, rest.endsAtWallMs);
      expect(c.lastError, isNull);
      // While it still runs, it moves as before.
      now = rest.endsAtWallMs - 10000;
      await c.restDelta(15);
      expect(c.snapshot!.rest!.endsAtWallMs, rest.endsAtWallMs + 15000);
      expect(port.rev, rev + 1);
    },
  );

  test('rest ±15 and skip', () async {
    await startPush();
    await c.load(1);
    await c.done();
    final left = c.view()!.restLeftS!;
    await c.restDelta(15);
    expect(c.view()!.restLeftS, left + 15);
    await c.skipRest();
    expect(c.view()!.restLeftS, isNull);
  });

  test('rest countdown follows the clock', () async {
    await startPush();
    await c.load(1);
    await c.done();
    final left = c.view()!.restLeftS!;
    now += 10000;
    expect(c.view()!.restLeftS, left - 10);
    now += left * 1000;
    expect(c.view()!.restLeftS, isNull, reason: 'rest over: back to the set');
  });

  test('reorder moves up-next items only', () async {
    await startPush();
    final before = c.view()!.upNext.map((p) => p.exerciseId).toList();
    expect(before.length, greaterThanOrEqualTo(2), reason: 'condo push');
    await c.reorderQueue(1, 2);
    final after = c.view()!.upNext.map((p) => p.exerciseId).toList();
    expect(after, [before[1], before[0], ...before.skip(2)]);
    expect(c.view()!.lift, 1, reason: 'current exercise unchanged');
  });

  test(
    'stale rev resyncs from the journal instead of double-applying',
    () async {
      await startPush();
      await c.load(1);
      // Another writer (cut 2 lock screen) moves the journal on, and its
      // stream event is lost (engine detached): the stale rev catches it.
      port.emitSnapshots = false;
      final head = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      final moved = eng.Session.done(head, head.currentSet!.setId, nowMs: now);
      await port.submitSnapshot(moved.encode(), head.rev);
      await c.done();
      // A lock-screen tap that won the race is not an error (0.3 L1).
      expect(c.lastError, isNull);
      expect(c.snapshot!.rev, moved.rev);
      final done = c.snapshot!.exercises.first.sets
          .where((s) => s.state == eng.SetState.done)
          .length;
      expect(done, 1, reason: 'one Done, not two');
    },
  );

  test(
    'finish: finished snapshot, SQLite upsert, then journal deleted',
    () async {
      await startPush();
      await c.load(1);
      await c.done();
      now += 60000;
      final uuid = await c.finish();
      expect(uuid, isNotNull);
      expect(engine.isStored(uuid!), isTrue);
      expect(await port.readPendingJournal(), isNull);
      expect(c.active, isFalse);
      expect(c.view(), isNull);
      expect(engine.summary(uuid).setCount, 1);
    },
  );

  test('pause stops the clock; resume continues from the journal', () async {
    await startPush();
    now += 30000;
    await c.pause();
    expect(c.view()!.paused, isTrue);
    final at = c.view()!.elapsedS;
    now += 600000;
    expect(c.view()!.elapsedS, at, reason: 'paused time not counted');
    final pending = eng.SessionSnapshot.decode(
      (await port.readPendingJournal())!,
    );
    final c2 = LiveController(
      engine: engine,
      port: port,
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
    );
    await c2.resume(pending);
    expect(c2.view()!.paused, isFalse);
    expect(c2.view()!.elapsedS, at);
    c2.dispose();
  });

  Future<void> logOne() async {
    await c.load(1);
    await c.done();
  }

  test(
    'finish failing at delete keeps the workout stored and retryable',
    () async {
      await startPush();
      await logOne();
      port.failNext['deleteJournal'] = WorkoutPortException('io');
      expect(await c.finish(), isNull);
      expect(c.lastError, isA<WorkoutPortException>());
      final uuid = c.snapshot!.workoutUuid;
      expect(engine.isStored(uuid), isTrue, reason: 'saved before delete');
      expect(await port.readPendingJournal(), isNotNull, reason: 'kept');
      expect(c.view()!.allDone, isTrue, reason: 'Finish can be tapped again');
      expect(await c.finish(), uuid);
      expect(await port.readPendingJournal(), isNull);
      expect(engine.history(), hasLength(1), reason: 'upsert, not a duplicate');
    },
  );

  test(
    'finish failing at the service: nothing stored, nothing deleted',
    () async {
      await startPush();
      await logOne();
      port.failNext['finishSession'] = WorkoutPortException('not_running');
      expect(await c.finish(), isNull);
      expect(engine.history(), isEmpty);
      expect(await port.readPendingJournal(), isNotNull);
      expect(await c.finish(), isNotNull);
      expect(engine.history(), hasLength(1));
    },
  );

  test('a second finish after success does nothing', () async {
    await startPush();
    await logOne();
    final uuid = await c.finish();
    expect(await c.finish(), uuid);
    expect(c.lastError, isNull);
  });

  test('pause: a refused paused snapshot keeps the service running', () async {
    await startPush();
    port.failNext['submitSnapshot'] = WorkoutPortException('io');
    expect(await c.pause(), isFalse);
    expect(port.running, isTrue);
    expect(c.view()!.paused, isFalse);
    expect(await c.pause(), isTrue);
    expect(port.running, isFalse);
  });

  test(
    'pause: a failing pauseSession after the paused snapshot is still safe',
    () async {
      await startPush();
      port.failNext['pauseSession'] = WorkoutPortException('io');
      expect(await c.pause(), isTrue);
      expect(c.lastError, isA<WorkoutPortException>());
    },
  );

  test('stale rev onto a head finished elsewhere completes B1 here', () async {
    await startPush();
    await logOne();
    final head = eng.SessionSnapshot.decode((await port.readPendingJournal())!);
    final fin = eng.Session.finish(head, nowMs: now += 1000);
    await port.submitSnapshot(fin.encode(), head.rev);
    await c.skipRest(); // our base is now stale
    expect(c.finishedUuid, fin.workoutUuid);
    expect(engine.isStored(fin.workoutUuid), isTrue);
    expect(await port.readPendingJournal(), isNull);
  });

  test('stale rev with an unreadable journal keeps the old view', () async {
    await startPush();
    await logOne();
    port.emitSnapshots = false; // the foreign write's event never arrives
    final head = eng.SessionSnapshot.decode((await port.readPendingJournal())!);
    await port.submitSnapshot(
      eng.Session.skipRest(head, nowMs: now).encode(),
      head.rev,
    );
    final before = c.snapshot!;
    port.failNext['readPendingJournal'] = WorkoutPortException('io');
    await c.restDelta(15);
    expect(c.lastError, isA<WorkoutPortException>());
    expect(c.snapshot, same(before), reason: 'tap dropped, view unchanged');
    expect(c.view()!.set, 2);
  });

  test(
    'finish keeps failing: the user can still leave (pause is safe)',
    () async {
      await startPush();
      await logOne();
      port.failNext['deleteJournal'] = WorkoutPortException('io');
      expect(await c.finish(), isNull);
      expect(await c.pause(), isTrue, reason: 'journal already finished');
    },
  );

  test('resync onto a finished head whose save fails shows all done', () async {
    await startPush();
    await logOne();
    final head = eng.SessionSnapshot.decode((await port.readPendingJournal())!);
    final fin = eng.Session.finish(head, nowMs: now += 1000);
    await port.submitSnapshot(fin.encode(), head.rev);
    port.failNext['deleteJournal'] = WorkoutPortException('io');
    await c.skipRest();
    expect(c.finishedUuid, isNull);
    expect(c.view()!.allDone, isTrue, reason: 'not the stale active base');
    final at = c.view()!.elapsedS;
    now += 60000;
    expect(c.view()!.elapsedS, at, reason: 'finished clock stops');
    expect(await c.finish(), fin.workoutUuid);
  });

  test('first weight starts mid-list, either direction (P1-1)', () async {
    await startPush();
    final steps = engine.loadSteps(
      gymId: gymId,
      exerciseId: c.snapshot!.exercises.first.exerciseId,
    );
    // Dumbbells start mid-list, machine stacks a third of the way up (the
    // first push lift may be either, depending on the suggestion).
    final n = steps.loadsG.length;
    final stack = c.snapshot!.exercises.first.loadKind == 'stack';
    final mid = steps.loadsG[stack ? (n - 1) ~/ 3 : (n - 1) ~/ 2];
    await c.load(-1);
    expect(c.view()!.loadG, mid);
    expect(mid, greaterThan(steps.loadsG.first));
  });

  test(
    'typed values log as typed; a first-time set stays cold start',
    () async {
      await startPush();
      await c.setLoad(13250); // not on the list: he logs what he lifted
      expect(c.view()!.loadG, 13250);
      await c.done();
      final first = c.snapshot!.exercises.first.sets.first;
      expect(first.loadG, 13250);
      expect(first.completion, eng.Completion.coldStart);
    },
  );

  test('typed reps on a prefilled set log as typed', () async {
    // A second session: the first one gives this lift a plan load.
    await startPush();
    await c.load(1);
    for (var i = 0; i < 3; i++) {
      await c.done();
      await c.skipRest();
    }
    await c.finish();
    final c2 = LiveController(
      engine: engine,
      port: port,
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
    );
    now += 3 * 86400000;
    final plan = engine.suggest(
      gymId: gymId,
      muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
      typeId: 'push',
    );
    await c2.start(plan);
    final set = c2.snapshot!.currentSet!;
    expect(set.planLoadG, isNotNull, reason: 'prefilled from last time');
    await c2.setReps((set.targetReps ?? 8) + 2);
    await c2.done();
    final logged = c2.snapshot!.exercises.first.sets.first;
    expect(logged.completion, eng.Completion.typed);
    c2.dispose();
  });

  test('held +/- coalesce: many steps, few submits, exact total', () async {
    await startPush();
    await c.load(1); // starts mid-list
    final start = port.rev;
    final r0 = c.view()!.reps;
    final all = [for (var i = 0; i < 6; i++) c.reps(1)];
    await Future.wait(all);
    expect(c.view()!.reps, r0 + 6, reason: 'every tick counted once');
    expect(
      port.rev - start,
      lessThan(6),
      reason: 'coalesced into fewer submits',
    );
  });

  test('typing the value already there sends nothing', () async {
    await startPush();
    await c.load(1);
    final rev = port.rev;
    await c.setLoad(c.view()!.loadG!);
    await c.setReps(c.view()!.reps);
    expect(port.rev, rev);
  });

  test(
    'a typed value lands on the set it was typed for, not the next',
    () async {
      await startPush();
      await c.load(1);
      final first = c.snapshot!.currentSet!.setId;
      await c.done(); // the number pad was open on set 1; set 1 got logged
      await c.skipRest();
      final rev = port.rev;
      await c.setReps(3, setId: first); // set 1 is no longer pending
      expect(port.rev, rev, reason: 'dropped, not moved to set 2');
      final second = c.snapshot!.currentSet!.setId;
      await c.setReps(3, setId: second);
      expect(c.view()!.reps, 3);
    },
  );

  test('a machine stack starts a third of the way up, not mid-list', () async {
    final plan = engine.suggest(gymId: gymId, muscleIds: const ['triceps']);
    final stackItem = plan.items.indexWhere((i) => i.unit == eng.LoadUnit.kg);
    expect(stackItem, greaterThanOrEqualTo(0), reason: 'a cable lift');
    await c.start(plan);
    for (var i = 0; i < stackItem; i++) {
      final ex = c.snapshot!.exercises[i];
      for (final _ in ex.sets) {
        await c.skipSet();
      }
    }
    final steps = engine.loadSteps(
      gymId: gymId,
      exerciseId: c.snapshot!.exercises[stackItem].exerciseId,
    );
    await c.load(1);
    expect(c.view()!.loadG, steps.loadsG[(steps.loadsG.length - 1) ~/ 3]);
  });

  test('reps and kg coalesced into one job: one submit at rev + 1', () async {
    await startPush();
    await c.load(1);
    final r0 = c.view()!.reps;
    final g0 = c.view()!.loadG!;
    final a = c.reps(1); // runs now
    final b = c.reps(1); // queued
    final d = c.load(1); // joins the queued job: reps and kg together
    await Future.wait([a, b, d]);
    expect(c.lastError, isNull, reason: 'the stub enforces rev + 1');
    expect(c.view()!.reps, r0 + 2);
    expect(c.view()!.loadG, greaterThan(g0));
  });

  test('held − stops at 1 rather than dropping the batch', () async {
    await startPush();
    await c.load(1);
    await c.setReps(6);
    await Future.wait([for (var i = 0; i < 9; i++) c.reps(-1)]);
    expect(c.view()!.reps, 1);
  });

  test('steppers recover after a step lands with no current set', () async {
    await startPush();
    await c.load(1);
    // Log every set, so there is no current set, and press + meanwhile.
    final total = c.snapshot!.exercises.fold(0, (n, e) => n + e.sets.length);
    for (var i = 1; i < total; i++) {
      await c.done();
    }
    // + lands behind the last DONE, when no set is current.
    await Future.wait([c.done(), c.reps(1)]);
    expect(c.view()!.allDone, isTrue);
    await c.reps(1); // runs with no current set
    expect(c.stepQueued, isFalse, reason: 'reset even with no set');
  });

  test(
    'undo the last set: back to pending, rest cleared, typed forgotten',
    () async {
      await startPush();
      await c.setLoad(12000);
      await c.done();
      expect(
        c.view()!.undoLabel,
        contains('× 12 kg'),
      ); // ea or not: #42 may lead with a stack
      expect(c.view()!.restLeftS, isNotNull);
      await c.undoLast();
      final first = c.snapshot!.exercises.first.sets.first;
      expect(first.state, eng.SetState.pending);
      expect(c.view()!.restLeftS, isNull);
      expect(c.view()!.undoLabel, isNull);
      expect(c.view()!.set, 1);
    },
  );

  test('undo picks the latest of two sets', () async {
    await startPush();
    await c.load(1);
    await c.done();
    await c.skipRest();
    now += 1000;
    await c.done();
    final second = c.snapshot!.exercises.first.sets[1];
    await c.undoLast();
    expect(c.snapshot!.exercises.first.sets[1].state, eng.SetState.pending);
    expect(c.snapshot!.exercises.first.sets[0].state, eng.SetState.done);
    expect(second.state, eng.SetState.done);
  });

  test('add a set on the current exercise', () async {
    await startPush();
    final n = c.view()!.sets;
    await c.addSet();
    expect(c.view()!.sets, n + 1);
  });

  test('swap before logging; counted; refused once a set is logged', () async {
    await startPush();
    final s0 = c.snapshot!;
    final cur = s0.exercises.first;
    final kit = engine.gym(gymId)!.equipmentIds;
    final options = swapCandidates(catalog, s0, cur.exerciseId, kit);
    expect(options, isNotEmpty);
    expect(options.every((o) => o.availableWith(kit)), isTrue);
    await c.swapCurrent(swapItem(options.first, cur));
    expect(c.snapshot!.exercises.first.exerciseId, options.first.id);
    expect(c.snapshot!.swaps, 1);
    expect(c.view()!.sets, cur.sets.length, reason: 'same set count');
    await c.load(1);
    await c.done();
    expect(c.view()!.canSwap, isFalse);
    final before = c.snapshot!.exercises.first.exerciseId;
    await c.swapCurrent(swapItem(options.last, c.snapshot!.exercises.first));
    expect(c.snapshot!.exercises.first.exerciseId, before);
  });

  group('barbell lifts (B5)', () {
    const bench = 'barbell-bench-press-medium-grip';
    eng.PlannedItem barbell() => const eng.PlannedItem(
      exerciseId: bench,
      name: 'Barbell bench press',
      unit: eng.LoadUnit.kg,
      sets: [eng.PlannedSet(loadG: null, reps: 8)],
      repLo: 6,
      repHi: 10,
      restS: 120,
      reason: '',
      primary: ['chest'],
    );

    String barGym() {
      var g = engine.gymFromPreset('condo', name: 'Bar gym');
      for (final id in ['barbell', 'squat-rack', 'flat-bench']) {
        g = g.toggle(id);
      }
      engine.saveGym(g); // no plates listed: unlimited standard plates
      return g.id;
    }

    test('a new barbell lift starts at the empty bar on the first +', () async {
      final g = barGym();
      await c.start(
        eng.SessionPlan(
          gymId: g,
          muscles: const ['chest'],
          estimatedMinutes: 10,
          uncovered: const [],
          items: [barbell()],
        ),
      );
      expect(c.snapshot!.exercises.single.loadKind, 'barbell');
      await c.load(1);
      final first = engine.loadSteps(gymId: g, exerciseId: bench).loadsG.first;
      expect(c.snapshot!.currentSet!.targetLoadG, first);
      expect(first, 20000);
    });

    test('a swapped-in barbell lift is a barbell too', () async {
      final g = barGym();
      await c.start(
        eng.SessionPlan(
          gymId: g,
          muscles: const ['chest'],
          estimatedMinutes: 10,
          uncovered: const [],
          items: [
            eng.PlannedItem(
              exerciseId: 'dumbbell-bench-press',
              name: 'Dumbbell bench press',
              unit: eng.LoadUnit.ea,
              sets: const [eng.PlannedSet(loadG: null, reps: 8)],
              repLo: 8,
              repHi: 12,
              restS: 90,
              reason: '',
              primary: const ['chest'],
            ),
          ],
        ),
      );
      await c.swapCurrent(barbell());
      expect(c.snapshot!.exercises.single.exerciseId, bench);
      expect(c.snapshot!.exercises.single.loadKind, 'barbell');
    });
  });

  test('undo reaches across exercises and undoes a skip', () async {
    await startPush();
    final first = c.snapshot!.exercises.first;
    for (final _ in first.sets) {
      await c.skipSet();
    }
    expect(c.view()!.lift, 2);
    expect(c.view()!.undoLabel, startsWith('skip: ${first.name} set'));
    await c.undoLast(); // the last skip of exercise 1
    expect(c.view()!.lift, 1);
    expect(c.snapshot!.exercises.first.sets.last.state, eng.SetState.pending);
  });

  test('swap is tied to the exercise it was opened for', () async {
    await startPush();
    final s0 = c.snapshot!;
    final cur = s0.exercises.first;
    final kit = engine.gym(gymId)!.equipmentIds;
    final opt = swapCandidates(catalog, s0, cur.exerciseId, kit).first;
    final r = await c.swapCurrent(
      swapItem(opt, cur),
      replacingId: 'something-else',
    );
    expect(r, SwapResult.moved);
    expect(c.snapshot!.exercises.first.exerciseId, cur.exerciseId);
    expect(
      await c.swapCurrent(swapItem(opt, cur), replacingId: cur.exerciseId),
      SwapResult.swapped,
    );
  });

  test('swapItem snaps the prefilled last load to the gym steps', () async {
    await startPush();
    final s0 = c.snapshot!;
    final cur = s0.exercises.first;
    final kit = engine.gym(gymId)!.equipmentIds;
    final opt = swapCandidates(
      catalog,
      s0,
      cur.exerciseId,
      kit,
    ).firstWhere((o) => o.load == 'dumbbell' || o.load == 'stack');
    final last = eng.LastTime(
      workoutUuid: 'u',
      atMs: 0,
      sets: const [eng.PlannedSet(loadG: 23000, reps: 10)],
    );
    const steps = eng.LoadSteps(eng.LoadUnit.ea, [10000, 20000, 25000]);
    expect(
      swapItem(opt, cur, last: last, steps: steps).sets.first.loadG,
      20000,
      reason: '23 kg is not here: down to 20',
    );
    expect(
      swapItem(opt, cur, last: last).sets.first.loadG,
      23000,
      reason: 'no steps: as before',
    );
    const heavy = eng.LoadSteps(eng.LoadUnit.ea, [30000, 40000]);
    expect(
      swapItem(opt, cur, last: last, steps: heavy).sets.first.loadG,
      30000,
      reason: 'lighter than all: the lightest it has',
    );
  });

  test('swapCurrent says swapped, moved or failed', () async {
    await startPush();
    final s0 = c.snapshot!;
    final cur = s0.exercises.first;
    final kit = engine.gym(gymId)!.equipmentIds;
    final opts = swapCandidates(catalog, s0, cur.exerciseId, kit);
    // failed: the save is refused, the exercise is unchanged, the banner has
    // the reason.
    port.failNext['submitSnapshot'] = WorkoutPortException('io');
    expect(await c.swapCurrent(swapItem(opts.first, cur)), SwapResult.failed);
    expect(c.lastError, isA<WorkoutPortException>());
    expect(c.snapshot!.exercises.first.exerciseId, cur.exerciseId);
    // swapped
    expect(await c.swapCurrent(swapItem(opts.first, cur)), SwapResult.swapped);
    expect(c.lastError, isNull);
    expect(c.snapshot!.exercises.first.exerciseId, opts.first.id);
    // moved: a set is logged now, so the engine refuses; a stale error from
    // an earlier tap does not turn that into "failed".
    await c.load(1);
    await c.done();
    port.failNext['submitSnapshot'] = WorkoutPortException('io');
    await c.reps(1); // leaves lastError set
    expect(c.lastError, isNotNull);
    final r = await c.swapCurrent(
      swapItem(opts.last, c.snapshot!.exercises.first),
    );
    expect(r, SwapResult.moved);
  });

  test('swap candidates exclude timed and distance; from timed uses reps', () {
    final plan = engine.suggest(gymId: gymId, muscleIds: const ['abs']);
    final s = eng.Session.start(plan, nowMs: now, tzOffsetMin: 480);
    final kit = {...engine.gym(gymId)!.equipmentIds, 'rower', 'bike'};
    for (final e in s.exercises) {
      final opts = swapCandidates(catalog, s, e.exerciseId, kit);
      expect(
        opts.where((o) => o.load == 'timed' || o.load == 'distance'),
        isEmpty,
      );
    }
    // A timed entry (as the plank or a timer block arrives): 45 s targets.
    final withTimed = eng.Session.addExercise(
      s,
      const eng.PlannedItem(
        exerciseId: 'plank',
        name: 'Plank',
        unit: eng.LoadUnit.timed,
        sets: [eng.PlannedSet(loadG: null, reps: 45)],
        repLo: 45,
        repHi: 45,
        restS: 60,
        reason: '',
        primary: ['abs'],
      ),
    );
    final timedEx = withTimed.exercises.last;
    expect(timedEx.loadKind, 'timed');
    final opts = swapCandidates(catalog, withTimed, 'plank', kit);
    expect(opts, isNotEmpty);
    final item = swapItem(opts.first, timedEx);
    expect(item.sets.first.reps, 10, reason: 'not 45 seconds as reps');
    expect(item.repLo, 8);
  });

  group('rest-screen planner (F2 slice 1)', () {
    List<String> order() => [
      for (final e in c.snapshot!.exercises) e.exerciseId,
    ];
    String curId() {
      final s = c.snapshot!;
      return s.exercises[s.current!.exercise].exerciseId;
    }

    /// A candidate from the planner that is not in the session yet.
    eng.PlanCandidate fresh({
      eng.PlanNextFilter filter = const eng.PlanNextFilter(
        scope: eng.PlanScope.anyRested,
        limit: 40,
      ),
    }) => c.candidates(filter).first;

    test(
      'candidates: nothing in the session, gym lifts only, no session = none',
      () async {
        expect(c.candidates(), isEmpty);
        expect(c.planEquipment(), isEmpty);
        await startPush();
        final inSession = {for (final x in order()) x};
        final list = c.candidates(
          const eng.PlanNextFilter(scope: eng.PlanScope.anyRested, limit: 40),
        );
        expect(list, isNotEmpty);
        expect(list.length, lessThanOrEqualTo(40));
        for (final x in list) {
          expect(inSession, isNot(contains(x.exerciseId)));
        }
        expect(c.planEquipment().map((e) => e.id), contains('dumbbells'));
      },
    );

    /// Logs every set of the first exercise: the rest after it is the break
    /// BETWEEN exercises (the next one is current, nothing of it logged).
    Future<void> finishFirstLift() async {
      final n = c.snapshot!.exercises.first.sets.length;
      for (var i = 0; i < n; i++) {
        if (c.view()!.loadG == null) await c.load(1);
        await c.done();
      }
    }

    test(
      'mid-exercise, slotNext adds the lift right after the current one',
      () async {
        await startPush();
        await c.load(1);
        await c.done(); // first set of the first lift logged, resting
        final before = c.snapshot!;
        final first = before.exercises.first.exerciseId;
        final cand = fresh();
        final rev = port.rev;
        expect(await c.slotNext(cand.exerciseId), PlanResult.added);
        expect(port.rev, rev + 1);
        final ids = order();
        expect(ids.length, before.exercises.length + 1);
        expect(ids[1], cand.exerciseId);
        expect(curId(), first, reason: 'the lift in progress carries on');
        expect(c.snapshot!.exercises[1].sets.length, 3);
        expect(c.snapshot!.exercises[1].loadKind, isNotEmpty);
        // The same tap again is a no-op: it is already next.
        expect(await c.slotNext(cand.exerciseId), PlanResult.unchanged);
        expect(port.rev, rev + 1);
      },
    );

    test(
      'between exercises, NEXT puts the lift first: it is the next set',
      () async {
        await startPush();
        await finishFirstLift();
        final s0 = c.snapshot!;
        expect(c.view()!.restLeftS, greaterThan(0));
        final b = s0.exercises[s0.current!.exercise];
        expect(b.anyLogged, isFalse);
        final cand = fresh();
        final rev = port.rev;
        expect(await c.slotNext(cand.exerciseId), PlanResult.added);
        expect(port.rev, rev + 1, reason: 'one rev');
        expect(curId(), cand.exerciseId);
        expect(
          c.view()!.exerciseName,
          c.snapshot!.exercises
              .firstWhere((e) => e.exerciseId == cand.exerciseId)
              .name,
        );
        expect(c.view()!.exerciseName, isNot(b.name));
        expect(
          c.view()!.restLeftS,
          greaterThan(0),
          reason: 'rest keeps running',
        );
        // Change set: more reps changes the planner lift's set, not B's.
        final x = c.snapshot!.exercises.firstWhere(
          (e) => e.exerciseId == cand.exerciseId,
        );
        final xReps = x.sets.first.targetReps;
        final bReps = b.sets.first.targetReps;
        await c.reps(1);
        final after = c.snapshot!;
        expect(
          after.exercises
              .firstWhere((e) => e.exerciseId == cand.exerciseId)
              .sets
              .first
              .targetReps,
          xReps! + 1,
        );
        expect(
          after.exercises
              .firstWhere((e) => e.exerciseId == b.exerciseId)
              .sets
              .first
              .targetReps,
          bReps,
        );
      },
    );

    test('at session start (nothing logged) NEXT also goes first: a decision, '
        'so the UI offers NEXT only on the rest screen', () async {
      await startPush();
      expect(c.view()!.restLeftS, isNull, reason: 'the set screen');
      final cand = fresh();
      expect(await c.slotNext(cand.exerciseId), PlanResult.added);
      expect(order().first, cand.exerciseId);
      expect(curId(), cand.exerciseId);
    });

    test('between exercises, a queued lift moves to the front', () async {
      await startPush();
      await finishFirstLift();
      final s0 = c.snapshot!;
      final pend = pendingExercises(s0);
      final b = s0.exercises[pend[0]].exerciseId;
      final z = s0.exercises[pend.last].exerciseId;
      expect(z, isNot(b));
      expect(await c.slotNext(z), PlanResult.moved);
      expect(curId(), z);
      expect(order().where((x) => x == z).length, 1);
      // b was current and is now second.
      final pend2 = pendingExercises(c.snapshot!);
      expect(c.snapshot!.exercises[pend2[1]].exerciseId, b);
    });

    test('queueEnd appends; the journal head has it', () async {
      await startPush();
      final cand = fresh();
      final rev = port.rev;
      expect(await c.queueEnd(cand.exerciseId), PlanResult.added);
      expect(port.rev, rev + 1);
      expect(order().last, cand.exerciseId);
      final saved = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      expect(saved.exercises.last.exerciseId, cand.exerciseId);
      expect(saved.rev, port.rev);
    });

    test('a lift already waiting is moved, not duplicated', () async {
      await startPush();
      await c.load(1);
      await c.done(); // mid-exercise: NEXT means right after the current lift
      final ids = order();
      expect(ids.length, greaterThan(3));
      final last = ids.last;
      expect(await c.slotNext(last), PlanResult.moved);
      expect(order()[1], last);
      expect(order().where((x) => x == last).length, 1);
      expect(await c.queueEnd(last), PlanResult.moved);
      expect(order().last, last);
      // The current exercise never moves.
      expect(await c.slotNext(ids.first), PlanResult.unchanged);
      expect(await c.queueEnd(ids.first), PlanResult.unchanged);
    });

    group('swapIn', () {
      test('swaps a waiting lift for a new one: one rev, same count', () async {
        await startPush();
        final ids = order();
        final cand = fresh();
        final rev = port.rev;
        expect(await c.swapIn(ids.last, cand.exerciseId), PlanResult.added);
        expect(port.rev, rev + 1);
        final after = order();
        expect(after.length, ids.length);
        expect(after, isNot(contains(ids.last)));
        expect(after.last, cand.exerciseId);
      });

      test(
        'Done then swapIn the same lift: unchanged, nothing written',
        () async {
          await startPush();
          final first = order().first;
          await c.load(1);
          await c.done(); // a set of the first lift is logged
          final before = order();
          final rev = port.rev;
          final cand = fresh();
          expect(await c.swapIn(first, cand.exerciseId), PlanResult.unchanged);
          expect(port.rev, rev, reason: 'no write');
          expect(order(), before);
        },
      );

      test('the new lift is already waiting: unchanged', () async {
        await startPush();
        final ids = order();
        final before = [...ids];
        final rev = port.rev;
        expect(await c.swapIn(ids.last, ids[1]), PlanResult.unchanged);
        expect(port.rev, rev);
        expect(order(), before);
      });

      test('a timer block on the current lift: unchanged', () async {
        await startPush();
        await c.addTimer(c2.TimerBlock.emom(rounds: 2));
        final first = c.snapshot!.exercises[c.snapshot!.current!.exercise];
        expect(c.snapshot!.currentSet!.block, isNotNull);
        final before = order();
        final rev = port.rev;
        final cand = fresh();
        expect(
          await c.swapIn(first.exerciseId, cand.exerciseId),
          PlanResult.unchanged,
        );
        expect(port.rev, rev);
        expect(order(), before);
      });
    });

    test('works while resting, and after Do later and What is next', () async {
      await startPush();
      await c.load(1);
      await c.done();
      expect(c.view()!.restLeftS, greaterThan(0));
      final cand = fresh();
      expect(await c.slotNext(cand.exerciseId), PlanResult.added);
      expect(c.view()!.restLeftS, greaterThan(0), reason: 'rest keeps running');
      await c
          .doLater(); // the current one goes after the next: the planner lift
      expect(curId(), cand.exerciseId);
      await c.pickNow(cand.exerciseId); // already current: nothing moves
      expect(curId(), cand.exerciseId);
      // The new current lift has nothing logged: a second planned lift goes
      // in front of it and is the next set.
      final other = c
          .candidates(
            const eng.PlanNextFilter(scope: eng.PlanScope.anyRested, limit: 40),
          )
          .first;
      expect(await c.slotNext(other.exerciseId), PlanResult.added);
      expect(curId(), other.exerciseId);
      expect(order()[order().indexOf(other.exerciseId) + 1], cand.exerciseId);
    });

    test('the planner lift can be logged and survives a resume', () async {
      await startPush();
      final cand = fresh();
      await c.slotNext(cand.exerciseId);
      await c.pickNow(cand.exerciseId);
      expect(curId(), cand.exerciseId);
      await c.load(1);
      await c.done();
      final head = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      final ex = head.exercises.firstWhere(
        (e) => e.exerciseId == cand.exerciseId,
      );
      expect(ex.sets.first.state, eng.SetState.done);
      // Resume from the journal head: same order, the lift is still there.
      final c2 = LiveController(
        engine: engine,
        port: port,
        nowMs: () => now,
        tzOffsetMin: 480,
        tick: const Duration(days: 1),
      );
      addTearDown(c2.dispose);
      await c2.resume(head);
      expect(c2.snapshot!.exercises.map((e) => e.exerciseId), [
        for (final e in head.exercises) e.exerciseId,
      ]);
    });

    test(
      'an unknown or timed lift is unchanged; no session is a no-op',
      () async {
        expect(await c.slotNext('squat'), PlanResult.unchanged);
        await startPush();
        final rev = port.rev;
        expect(await c.slotNext('no-such-lift'), PlanResult.unchanged);
        expect(await c.queueEnd('plank'), PlanResult.unchanged);
        expect(port.rev, rev);
      },
    );

    test('a refused save is reported as failed and changes nothing', () async {
      await startPush();
      final cand = fresh();
      final before = order();
      port.failNext['submitSnapshot'] = WorkoutPortException('io');
      expect(await c.slotNext(cand.exerciseId), PlanResult.failed);
      expect(order(), before);
      expect(c.lastError, isNotNull);
    });
  });

  group('session log edits (F3)', () {
    Future<void> logTwo() async {
      await startPush();
      await c.load(1);
      await c.done();
      await c.skipRest();
      await c.done();
    }

    eng.SnapshotSet firstSet(int i) => c.snapshot!.exercises.first.sets[i];

    test('editDoneSet: one rev, typed, the journal sees it', () async {
      await logTwo();
      final rev = port.rev;
      final id = firstSet(0).setId;
      expect(await c.editDoneSet(id, reps: 7, loadG: 30000), isTrue);
      expect(port.rev, rev + 1);
      expect(firstSet(0).reps, 7);
      expect(firstSet(0).loadG, 30000);
      expect(firstSet(0).entry, eng.SetEntry.typed);
      expect(c.lastError, isNull);
    });

    test('an unchanged, pending or invalid edit sends nothing', () async {
      await logTwo();
      final rev = port.rev;
      final id = firstSet(0).setId;
      expect(await c.editDoneSet(id), isFalse);
      expect(await c.editDoneSet(id, reps: firstSet(0).reps), isFalse);
      expect(await c.editDoneSet(id, reps: 0), isFalse);
      expect(await c.editDoneSet(firstSet(2).setId, reps: 5), isFalse);
      expect(port.rev, rev);
    });

    test('a refused save is reported and nothing changes', () async {
      await logTwo();
      final before = firstSet(0).reps;
      port.failNext['submitSnapshot'] = WorkoutPortException('io');
      expect(await c.editDoneSet(firstSet(0).setId, reps: 3), isFalse);
      expect(firstSet(0).reps, before);
      expect(c.lastError, isNotNull);
    });

    test(
      'deleteDoneSet drops it and renumbers; not a lift\'s only set',
      () async {
        await logTwo();
        final n = c.snapshot!.exercises.first.sets.length;
        expect(await c.deleteDoneSet(firstSet(0).setId), isTrue);
        expect(c.snapshot!.exercises.first.sets.length, n - 1);
        expect(firstSet(0).setOrdinal, 1);
      },
    );

    test('addSetTo adds a pending set to a done or waiting lift', () async {
      await logTwo();
      final id = c.snapshot!.exercises.first.exerciseId;
      final n = c.snapshot!.exercises.first.sets.length;
      final rev = port.rev;
      expect((await c.addSetTo(id)).ok, isTrue);
      expect(port.rev, rev + 1);
      expect(c.snapshot!.exercises.first.sets.length, n + 1);
      expect((await c.addSetTo('no-such-lift')).ok, isFalse);
    });

    test('+ add a set on a FINISHED lift keeps the current lift current', () async {
      await startPush();
      // Finish the first lift, so the second is current and the first is done.
      while (c.snapshot!.current?.exercise == 0) {
        if (c.snapshot!.currentSet!.targetLoadG == null) await c.load(1);
        await c.done();
        await c.skipRest();
      }
      final s0 = c.snapshot!;
      final doneId = s0.exercises[0].exerciseId;
      final curId = s0.exercises[s0.current!.exercise].exerciseId;
      final curName = s0.exercises[s0.current!.exercise].name;
      final rev = port.rev;
      final r = await c.addSetTo(doneId);
      expect(r.ok, isTrue);
      expect(r.after, curName);
      expect(port.rev, rev + 1, reason: 'add + move is one rev');
      final s = c.snapshot!;
      expect(s.exercises[s.current!.exercise].exerciseId, curId);
      expect(s.exercises[s.current!.exercise + 1].exerciseId, doneId);
      expect(
        s.exercises[s.current!.exercise + 1].sets.last.state,
        eng.SetState.pending,
      );
    });

    test('+ add a set on the CURRENT lift just adds', () async {
      await startPush();
      final cur = c.snapshot!;
      final id = cur.exercises[cur.current!.exercise].exerciseId;
      final n = cur.exercises[cur.current!.exercise].sets.length;
      final r = await c.addSetTo(id);
      expect(r.ok, isTrue);
      expect(r.after, isNull);
      expect(c.snapshot!.exercises[cur.current!.exercise].sets.length, n + 1);
    });
  });

  test('a slid load lands after queued taps and is not typed', () async {
    await startPush();
    await c.load(1);
    final id = c.snapshot!.currentSet!.setId;
    final tap = c.load(1);
    await c.loadTo(24000, setId: id);
    await tap;
    expect(c.snapshot!.currentSet!.targetLoadG, 24000);
    expect(c.snapshot!.currentSet!.entry, isNot(eng.SetEntry.typed));
  });

  test('a slid load for a set already logged changes nothing', () async {
    await startPush();
    await c.load(1);
    final id = c.snapshot!.currentSet!.setId;
    await c.done();
    final next = c.snapshot!.currentSet!.targetLoadG;
    await c.loadTo(2000, setId: id);
    expect(c.snapshot!.currentSet!.targetLoadG, next);
  });

  test('logDone says whether the set was logged', () async {
    await startPush();
    await c.load(1);
    port.failNext['submitSnapshot'] = StateError('no');
    expect(await c.logDone(), isFalse);
    expect(await c.logDone(), isTrue);
  });
}
