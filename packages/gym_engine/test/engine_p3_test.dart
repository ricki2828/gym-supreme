// Engine P3 batch (Neon review): B45, B46, B76.
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

import 'delete_edit_test.dart' as d;

void main() {
  late d.Rig r;
  setUp(
    () => r = d.Rig(MemoryStore(), skip: ['w1', 'w2', 'w3', 'w4', 'w5', 'w6']),
  );

  void put(String uuid, String gym, int at, List<d.S> sets) =>
      r.store.upsertWorkout(
        d.rec(uuid, gym, 'push', at, sets),
        snapshotJson: '{}',
        hr: const [],
      );

  test('B45 musclesLit uses the same hard-set bar as the body map', () {
    put('a', r.g1, d.monday, [
      d.done(d.bench, 20000, 10),
      d.done(d.bench, 20000, 10),
    ]);
    final lit = r.engine.summary('a').musclesLit;
    expect(lit, contains('chest'));
    // A secondary muscle at 0.5 per set (1.0 here) is not lit.
    expect(lit, isNot(contains('triceps')));
    final body = r.engine.muscleStatus(gymId: r.g1);
    for (final m in lit) {
      expect(body[m]!.lit, isTrue, reason: m);
    }
  });

  test('B46 bodyweight to weighted PB has no previous load', () {
    put('a', r.g1, d.monday, [d.done('pushups', null, 10)]);
    put('b', r.g1, d.monday + d.day, [d.done('pushups', 10000, 8)]);
    final pb = r.engine.summary('b').pbs.single;
    expect([pb.kind, pb.loadG, pb.wasLoadG], ['load', 10000, null]);
  });

  test(
    'B76 history at another gym keeps a stack lift on its starting weight',
    () {
      const pushdown = 'triceps-pushdown';
      const incline = 'incline-dumbbell-press';
      r.engine.setStartingWeight(pushdown, 30000);
      r.engine.setStartingWeight(incline, 20000);
      put('h', r.g2, d.monday, [
        d.done(pushdown, 40000, 10),
        d.done(incline, 22000, 10),
      ]);
      // Stack: only history at the same gym retires it.
      expect(
        r.engine.startingLoad(gymId: r.g1, exerciseId: pushdown),
        isNotNull,
      );
      expect(r.engine.startingLoad(gymId: r.g2, exerciseId: pushdown), isNull);
      // Dumbbells weigh the same anywhere: history anywhere retires it.
      expect(r.engine.startingLoad(gymId: r.g1, exerciseId: incline), isNull);
      final row = r.engine
          .startingWeightLifts(gymId: r.g1)
          .firstWhere((x) => x.exerciseId == pushdown);
      expect(row.hasHistory, isFalse);
    },
  );
}
