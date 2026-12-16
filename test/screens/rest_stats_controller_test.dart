import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart';

import 'flaky_port.dart';

/// Counts history reads: stats must not read while resting.
class _CountingStore extends eng.MemoryStore {
  int reads = 0;

  @override
  List<eng.WorkoutRecord> workouts() {
    reads++;
    return super.workouts();
  }
}

/// The rest-screen stats over the real engine and controller.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late _CountingStore store;
  late eng.GymEngine engine;
  late String gymId;
  final made = <LiveController>[];

  setUp(() {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    store = _CountingStore();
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
  });
  tearDown(() {
    for (final c in made) {
      c.dispose();
    }
    made.clear();
  });

  LiveController make({bool on = true, RestStatsSide? side}) {
    final c = LiveController(
      restStatsSide: side,
      engine: engine,
      port: FlakyPort(),
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
      store: store,
      restStatsCatalog: on ? catalog : null,
    );
    made.add(c);
    return c;
  }

  Future<LiveController> start({bool on = true, RestStatsSide? side}) async {
    final c = make(on: on, side: side);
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

  test('off: no stats', () async {
    final c = await start(on: false);
    await logOne(c);
    expect(c.restStats(), isNull);
  });

  test('nothing done yet: no stats', () async {
    final c = await start();
    expect(c.restStats(), isNull);
  });

  test(
    'a done set gives stats for that lift, without a history read',
    () async {
      final c = await start();
      await logOne(c);
      c.view();
      final reads = store.reads;
      final stats = c.restStats()!;
      expect(stats.exerciseId, c.snapshot!.exercises.first.exerciseId);
      expect(stats.todaySets, hasLength(1));
      expect(identical(c.restStats(), stats), isTrue, reason: 'ticks reuse it');
      expect(store.reads, reads);
    },
  );

  test('STATS stays on for this workout and starts off', () async {
    final c = await start();
    expect(c.restStatsOpen, isFalse);
    await logOne(c);
    c.showRestStats(true);
    await c.skipRest();
    await logOne(c);
    expect(c.restStatsOpen, isTrue);
    expect((await start()).restStatsOpen, isFalse);
  });

  test('resuming the same workout keeps STATS', () async {
    final side = RestStatsSide();
    final c = await start(side: side);
    await logOne(c);
    c.showRestStats(true);
    final again = make(side: side);
    await again.resume(c.snapshot!);
    expect(again.restStatsOpen, isTrue);
  });

  test('undo takes the set back out', () async {
    final c = await start();
    await logOne(c);
    expect(c.restStats(), isNotNull);
    await c.undoLast();
    expect(c.restStats(), isNull);
  });

  test('the next session compares against the finished one', () async {
    final first = await start();
    await logOne(first);
    final lift = first.restStats()!.exerciseId;
    await first.finish();
    now += 3 * 86400000;
    final c = await start();
    await logOne(c);
    final stats = c.restStats()!;
    expect(stats.exerciseId, lift);
    expect(stats.lastSets, hasLength(1));
  });
}
