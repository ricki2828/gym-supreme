import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/sibling_signal.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_controller.dart';

import '../screens/flaky_port.dart';

class _Rec implements SiblingSignalTransport {
  final List<Map<String, Object>> sent = [];
  @override
  Future<SiblingResult> send(Map<String, Object> extras) async {
    sent.add(extras);
    return const SiblingResult('ok');
  }

  @override
  Future<SiblingStatus?> status() async => null;

  @override
  Future<void> backfillDone(int stamp) async {}
}

void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late String gymId;
  late _Rec rec;
  late GymDeps deps;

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
    rec = _Rec();
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nowMs: () => now,
      sibling: SiblingSignal(
        transport: rec,
        now: () => DateTime.fromMillisecondsSinceEpoch(now),
      ),
    );
  });

  eng.SessionPlan plan() => engine.suggest(
    gymId: gymId,
    muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
    typeId: 'push',
  );

  Future<void> pump() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<LiveController> started() async {
    final c = deps.liveController();
    addTearDown(c.dispose);
    await c.start(plan());
    await c.load(1);
    await c.done();
    await pump();
    return c;
  }

  int secs(int ms) => ms ~/ 1000;

  test('start emits start; finish emits end with the stored times', () async {
    final c = await started();
    expect(rec.sent.map((e) => e['event']), ['start']);
    expect(rec.sent.single['app'], 'gym');
    expect(rec.sent.single['kind'], 'gym');
    final uuid = c.snapshot!.workoutUuid;
    expect(rec.sent.single['id'], uuid);
    now += 40 * 60 * 1000;
    await c.finish();
    await pump();
    expect(rec.sent.map((e) => e['event']), ['start', 'end']);
    final w = store.workout(uuid)!;
    expect(rec.sent.last['start_ts'], secs(w.startedAtMs));
    expect(rec.sent.last['end_ts'], secs(w.endedAtMs));
  });

  test('discard closes the open session with a delete', () async {
    final c = await started();
    expect(await c.discard(), isTrue);
    await pump();
    expect(rec.sent.map((e) => e['event']), ['start', 'delete']);
  });

  test(
    'edit sends the stored times; delete sends the original times',
    () async {
      final c = await started();
      now += 30 * 60 * 1000;
      final uuid = (await c.finish())!;
      await pump();
      rec.sent.clear();
      final w = store.workout(uuid)!;

      deps.siblingEdited(uuid);
      await pump();
      expect(rec.sent.single['event'], 'edit');
      expect(rec.sent.single['start_ts'], secs(w.startedAtMs));
      expect(rec.sent.single['end_ts'], secs(w.endedAtMs));

      rec.sent.clear();
      deps.siblingDeleted(uuid, (
        startedAtMs: w.startedAtMs,
        endedAtMs: w.endedAtMs,
      ));
      await pump();
      expect(rec.sent.single['event'], 'delete');
      expect(rec.sent.single['start_ts'], secs(w.startedAtMs));
      expect(rec.sent.single['end_ts'], secs(w.endedAtMs));
    },
  );

  test('a sub-second workout is clamped and still emitted', () async {
    final c = await started();
    now += 1;
    final uuid = (await c.finish())!;
    await pump();
    expect(uuid, isNotEmpty);
    expect(rec.sent.map((e) => e['event']), ['start', 'end']);
    expect(
      (rec.sent.last['end_ts'] as int) > (rec.sent.last['start_ts'] as int),
      isTrue,
    );
  });

  for (final mode in ['returns false', 'throws']) {
    test('a transport that $mode never breaks finish', () async {
      final port = FlakyPort();
      deps = GymDeps(
        engine: engine,
        port: port,
        catalog: catalog,
        store: store,
        nowMs: () => now,
        sibling: SiblingSignal(
          transport: mode == 'throws' ? _Throws() : _Refuses(),
        ),
      );
      final c = deps.liveController();
      addTearDown(c.dispose);
      await c.start(plan());
      await c.load(1);
      await c.done();
      now += 60000;
      final uuid = (await c.finish())!;
      await pump();
      expect(store.workout(uuid), isNotNull);
      expect(await port.readPendingJournal(), isNull);
      expect(c.lastError, isNull);
    });
  }

  test('a store that throws on signal reads never breaks finish', () async {
    final port = FlakyPort();
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: catalog,
      store: _ThrowingStore(),
      nowMs: () => now,
      sibling: SiblingSignal(transport: rec),
    );
    final c = deps.liveController();
    addTearDown(c.dispose);
    await c.start(plan());
    await c.load(1);
    await c.done();
    now += 60000;
    final uuid = (await c.finish())!;
    await pump();
    expect(store.workout(uuid), isNotNull);
    expect(await port.readPendingJournal(), isNull);
    expect(c.lastError, isNull);
    expect(rec.sent.map((e) => e['event']), ['start']); // no end, no crash
    deps.siblingEdited(uuid); // a throwing read is swallowed
    expect(deps.siblingTimesOf(uuid), isNull);
  });

  testWidgets('a throwing pre-delete read still deletes the workout', (
    tester,
  ) async {
    final messenger = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      MaterialApp(scaffoldMessengerKey: messenger, home: const Scaffold()),
    );
    late String uuid;
    await tester.runAsync(() async {
      final c = await started();
      now += 60000;
      uuid = (await c.finish())!;
    });
    final d = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: _ThrowingStore(),
      nowMs: () => now,
      sibling: SiblingSignal(transport: rec),
    );
    rec.sent.clear();
    expect(
      deleteWorkoutWithUndo(d, messenger.currentState!, uuid, null),
      isTrue,
    );
    await tester.pump();
    expect(store.workout(uuid), isNull);
    expect(rec.sent, isEmpty);
  });
}

class _Refuses implements SiblingSignalTransport {
  @override
  Future<SiblingResult> send(Map<String, Object> extras) async =>
      const SiblingResult('refused', 'caller');

  @override
  Future<SiblingStatus?> status() async => null;

  @override
  Future<void> backfillDone(int stamp) async {}
}

class _Throws implements SiblingSignalTransport {
  @override
  Future<SiblingResult> send(Map<String, Object> extras) async =>
      throw StateError('binder gone');

  @override
  Future<SiblingStatus?> status() async => null;

  @override
  Future<void> backfillDone(int stamp) async {}
}

class _ThrowingStore extends eng.MemoryStore {
  @override
  eng.WorkoutRecord? workout(String uuid) => throw StateError('read failed');
}
