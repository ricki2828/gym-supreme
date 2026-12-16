import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/workout_port.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/live_screen.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'live_fixtures.dart';

/// Counts submits and can hold them back, as a slow service does.
class _GatePort extends FlakyPort {
  Completer<void>? gate;
  int submits = 0;

  @override
  Future<int> submitSnapshot(String snapshotJson, int baseRev) async {
    submits++;
    await gate?.future;
    return super.submitSnapshot(snapshotJson, baseRev);
  }
}

/// Taps must act on the set that was on screen when they were made, and
/// nothing may write once the screen is leaving or gone.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late _GatePort port;
  late String gymId;

  setUp(() {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(7),
    );
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', [
      for (var kg = 2; kg <= 24; kg += 2) kg * 1000,
    ]);
    engine.saveGym(g);
    gymId = g.id;
    port = _GatePort();
  });

  Future<LiveController> started({bool autoDispose = true}) async {
    final c = LiveController(
      engine: engine,
      port: port,
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
    );
    if (autoDispose) addTearDown(c.dispose);
    await c.start(
      engine.suggest(
        gymId: gymId,
        muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
        typeId: 'push',
      ),
    );
    await c.load(1);
    return c;
  }

  List<eng.SnapshotSet> sets(LiveController c) => [
    for (final e in c.snapshot!.exercises) ...e.sets,
  ];

  int count(LiveController c, eng.SetState state) =>
      sets(c).where((s) => s.state == state).length;

  group('a second tap made before the first one saved', () {
    test('DONE logs one set', () async {
      final c = await started();
      await Future.wait([c.done(), c.done()]);
      expect(count(c, eng.SetState.done), 1);
    });

    test('the second DONE says it logged nothing (no second tick)', () async {
      final c = await started();
      expect(await Future.wait([c.logDone(), c.logDone()]), [true, false]);
    });

    test('Skip skips one set', () async {
      final c = await started();
      await Future.wait([c.skipSet(), c.skipSet()]);
      expect(count(c, eng.SetState.skipped), 1);
    });

    test('Undo undoes one set', () async {
      final c = await started();
      await c.done();
      await c.done();
      await Future.wait([c.undoLast(), c.undoLast()]);
      expect(count(c, eng.SetState.done), 1);
    });

    test('+ behind DONE does not move to the next set', () async {
      final c = await started();
      final next = sets(c)[1].targetReps;
      await Future.wait([c.done(), c.reps(1)]);
      expect(sets(c)[1].targetReps, next);
    });
  });

  test('DONE behind Pause does not restart the workout', () async {
    final c = await started();
    await Future.wait([c.pause(), c.done()]);
    expect(c.snapshot!.state, eng.SessionState.paused);
    expect(count(c, eng.SetState.done), 0);
    expect(port.running, isFalse);
  });

  test('nothing queued or in flight runs on after dispose', () async {
    final c = await started(autoDispose: false);
    port.submits = 0;
    port.gate = Completer<void>();
    final first = c.done();
    await pumpEventQueue();
    final second = c.skipRest();
    c.dispose();
    port.gate!.complete();
    await first;
    await second;
    expect(port.submits, 1, reason: 'the queued job is dropped');
    expect(c.lastError, isNull, reason: 'no notify after dispose');
  });

  test('a typed 0 kg is refused on a loaded lift', () async {
    final c = await started();
    final before = c.view()!.loadG;
    await c.setLoad(0);
    expect(c.view()!.loadG, before);
  });

  testWidgets('DONE is off while a loaded lift shows 0 kg', (tester) async {
    var done = 0;
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveScreen(
          view: liveView(loadG: 0, targetLoadG: 0),
          onDone: () => done++,
        ),
      ),
    );
    await tester.tap(find.text('DONE'));
    expect(done, 0);
  });

  testWidgets('two DONE taps before the screen redraws log one set', (
    tester,
  ) async {
    // Made inside the test body, so its microtasks run under fake async.
    final c = await started(autoDispose: false);
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveFlow(controller: c, catalog: catalog),
      ),
    );
    await tester.pumpAndSettle();
    final done = find.text('DONE');
    await tester.tap(done);
    // Saved, but no frame yet: the button still belongs to the first set.
    await tester.idle();
    expect(count(c, eng.SetState.done), 1);
    await tester.tap(done);
    await tester.idle();
    final logged = count(c, eng.SetState.done);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    expect(logged, 1);
  });

  group('Resume', () {
    Future<void> pumpPaused(WidgetTester tester) async {
      phone(tester);
      final s = eng.Session.start(
        engine.suggest(gymId: gymId, muscleIds: const ['chest']),
        nowMs: now,
        tzOffsetMin: 480,
      );
      await port.startSession(s.encode());
      final paused = eng.Session.pause(s, nowMs: now);
      await port.submitSnapshot(paused.encode(), 0);
      await tester.pumpWidget(
        MaterialApp(
          home: GymRoot(
            deps: GymDeps(
              engine: engine,
              port: port,
              catalog: catalog,
              appVersion: 'test',
              nowMs: () => now,
              tzOffsetMin: () => 480,
              store: store,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> leave(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    }

    testWidgets('that does not save says so and stays on Today', (
      tester,
    ) async {
      await pumpPaused(tester);
      port.failNext['submitSnapshot'] = WorkoutPortException('io');
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();
      final opened = find.byType(LiveScreen).evaluate().length;
      if (opened > 0) await leave(tester);
      expect(opened, 0);
      expect(find.textContaining('Could not resume'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('tapped twice opens one live screen', (tester) async {
      await pumpPaused(tester);
      // A slow service: the second tap lands while the first is still saving.
      port.gate = Completer<void>();
      await tester.tap(find.text('Resume'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Resume'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
      port.gate!.complete();
      await tester.pumpAndSettle();
      final open = find.byType(LiveFlow, skipOffstage: false).evaluate().length;
      for (var i = 0; i < open; i++) {
        await leave(tester);
      }
      expect(open, 1);
    });
  });
}
