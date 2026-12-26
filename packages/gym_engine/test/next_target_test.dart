import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

/// The step shown beside a lift's next target.
void main() {
  PlannedItem item(int? loadG, List<int> reps) => PlannedItem(
    exerciseId: 'x',
    name: 'X',
    unit: loadG == null ? LoadUnit.bodyweight : LoadUnit.kg,
    sets: [for (final r in reps) PlannedSet(loadG: loadG, reps: r)],
    repLo: 8,
    repHi: 12,
    restS: 90,
    primary: const ['chest'],
    reason: '',
  );
  LastTime last(List<(int?, int)> sets) => LastTime(
    workoutUuid: 'w',
    atMs: 5,
    sets: [for (final (l, r) in sets) PlannedSet(loadG: l, reps: r)],
  );

  test('every top set at the top of the range: add weight', () {
    final t = nextTargetOf(
      item(62500, [8, 8, 8]),
      last([(40000, 12), (60000, 12), (60000, 12)]),
    )!;
    expect(t.step, NextStep.addWeight);
    expect(t.lastLoadG, 60000);
    expect(t.lastReps, [12, 12], reason: 'the lighter opening set is not used');
    expect(t.lastAtMs, 5);
  });

  test('one top set short of the range: hold', () {
    final t = nextTargetOf(
      item(60000, [12, 11, 11]),
      last([(60000, 12), (60000, 10)]),
    )!;
    expect(t.step, NextStep.holdWeight);
    expect(t.reps, [12, 11, 11]);
  });

  test('a weight this gym lacks is never called added or held', () {
    expect(
      nextTargetOf(item(60000, [11]), last([(61000, 10)]))!.step,
      NextStep.nearestWeight,
    );
    expect(
      nextTargetOf(item(62500, [11]), last([(61000, 10)]))!.step,
      NextStep.nearestWeight,
      reason: 'heavier only because the rack starts there',
    );
    expect(
      nextTargetOf(item(60000, [8]), last([(61000, 12)]))!.step,
      NextStep.nearestWeight,
    );
  });

  test('top of the rack and bodyweight: more reps', () {
    expect(
      nextTargetOf(item(60000, [13]), last([(60000, 12)]))!.step,
      NextStep.moreReps,
    );
    final bw = nextTargetOf(item(null, [13]), last([(null, 12)]))!;
    expect(bw.step, NextStep.moreReps);
    expect(bw.loadG, isNull);
    expect(
      nextTargetOf(item(null, [10]), last([(null, 9)]))!.step,
      NextStep.holdWeight,
    );
  });

  test('nothing to stand on: no target', () {
    expect(nextTargetOf(item(60000, [10]), null), isNull);
    expect(nextTargetOf(item(60000, [10]), last([])), isNull);
    expect(nextTargetOf(item(60000, [10]), last([(60000, 0)])), isNull);
    expect(nextTargetOf(item(null, [10]), last([(60000, 9)])), isNull);
  });
}
