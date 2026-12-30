import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart';

import 'flaky_port.dart';
import 'lift_stats_fixtures.dart';

class _Port extends FlakyPort {
  final sent = <String>[];

  @override
  Future<int> submitSnapshot(String snapshotJson, int baseRev) {
    sent.add(snapshotJson);
    return super.submitSnapshot(snapshotJson, baseRev);
  }
}

class _Store extends eng.MemoryStore {
  int reads = 0;

  @override
  List<eng.WorkoutRecord> workouts() {
    reads++;
    return super.workouts();
  }
}

/// Any lift's stats before its first set: looking never touches the workout.
void main() {
  late int now;
  late _Store store;
  late _Port port;
  late eng.GymEngine engine;
  late String gymId;

  setUp(() {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    store = _Store();
    port = _Port();
    engine = eng.GymEngine(
      catalog: liftCatalog,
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
  });

  Future<LiveController> start({bool on = true}) async {
    final c = LiveController(
      engine: engine,
      port: port,
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
      store: store,
      restStatsCatalog: on ? liftCatalog : null,
    );
    addTearDown(c.dispose);
    await c.start(
      engine.suggest(
        gymId: gymId,
        muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
        typeId: 'push',
      ),
    );
    return c;
  }

  Future<void> logOne(LiveController c) async {
    now += 60000;
    if (c.view()!.loadG == null) await c.load(1);
    await c.done();
  }

  test('off: no stats ahead, and no way in', () async {
    final c = await start(on: false);
    expect(c.canPreviewStats, isFalse);
    expect(c.statsFor(c.snapshot!.exercises.first.exerciseId), isNull);
  });

  test('before the first set, every planned lift has stats', () async {
    final c = await start();
    expect(c.canPreviewStats, isTrue);
    expect(c.restStats(), isNull, reason: 'nothing is done yet');
    expect(c.snapshot!.exercises.length, greaterThan(1));
    for (final e in c.snapshot!.exercises) {
      final s = c.statsFor(e.exerciseId)!;
      expect(s.exerciseId, e.exerciseId);
      expect(s.todaySets, isEmpty);
      expect(s.seenBefore, isFalse);
    }
  });

  test('last time is there before the first set', () async {
    final first = await start();
    await logOne(first);
    final lift = first.snapshot!.exercises.first.exerciseId;
    await first.finish();
    now += 3 * 86400000;
    final c = await start();
    final s = c.statsFor(lift)!;
    expect(s.seenBefore, isTrue);
    expect(s.lastSets, hasLength(1));
    expect(s.todaySets, isEmpty);
    expect(s.newBest, isFalse);
  });

  test('looking changes nothing: rev, journal, sends, reads', () async {
    final c = await start();
    final before = c.snapshot;
    final journal = await port.readPendingJournal();
    final sends = port.sent.length;
    final reads = store.reads;
    final view = c.view()!;
    var told = 0;
    c.addListener(() => told++);
    for (final e in before!.exercises) {
      c.statsFor(e.exerciseId);
    }
    expect(identical(c.snapshot, before), isTrue);
    expect(await port.readPendingJournal(), journal);
    expect(port.sent, hasLength(sends));
    expect(store.reads, reads);
    expect(told, 0);
    expect(c.view()!.setId, view.setId);
    expect(c.view()!.doneSets, 0);
  });

  test(
    'a look ahead never leaks into the card of the lift just done',
    () async {
      final c = await start();
      await logOne(c);
      final done = c.snapshot!.exercises.first.exerciseId;
      final later = c.snapshot!.exercises[1].exerciseId;
      // Before the card is asked for at this rev, and after.
      expect(c.statsFor(later)!.exerciseId, later);
      expect(c.restStats()!.exerciseId, done);
      expect(c.statsFor(later)!.exerciseId, later);
      expect(c.restStats()!.exerciseId, done);
      expect(c.statsFor(done)!.todaySets, hasLength(1));
      expect(identical(c.statsFor(done), c.statsFor(done)), isTrue);
    },
  );
}
