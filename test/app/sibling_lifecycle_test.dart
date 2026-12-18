import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/sibling_signal.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_controller.dart';

import '../screens/flaky_port.dart';

class _Rec implements SiblingSignalTransport {
  final List<Map<String, Object>> sent = [];
  @override
  Future<bool> send(Map<String, Object> extras) async {
    sent.add(extras);
    return true;
  }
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

  test('a transport that cannot deliver never breaks the flow', () async {
    final c = await started();
    now += 1; // sub-second workout: clamped, still emitted
    final uuid = (await c.finish())!;
    await pump();
    expect(uuid, isNotEmpty);
    expect(rec.sent.map((e) => e['event']), ['start', 'end']);
    expect(
      (rec.sent.last['end_ts'] as int) > (rec.sent.last['start_ts'] as int),
      isTrue,
    );
  });
}
