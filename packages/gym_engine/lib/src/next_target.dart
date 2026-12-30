/// Why a lift's next target is what it is: the plan the engine already makes
/// (double progression, `GymEngine.progress`) read against the last session.
/// It never works out a weight of its own, so the lift page and the workout
/// cannot disagree.
library;

import 'dart:math';

import 'api.dart';

enum NextStep {
  /// Every top set reached the top of the range: the next weight up.
  addWeight,

  /// Same weight until every top set reaches the top of the range.
  holdWeight,

  /// The last weight is not one this gym has: the nearest one it does.
  nearestWeight,

  /// No heavier weight to go to (top of the rack, or bodyweight).
  moreReps,
}

class NextTarget {
  const NextTarget({
    required this.step,
    required this.loadG,
    required this.reps,
    required this.lastLoadG,
    required this.lastReps,
    required this.repHi,
    required this.lastAtMs,
  });
  final NextStep step;

  /// Null = bodyweight.
  final int? loadG;

  /// One per planned set.
  final List<int> reps;

  /// The last session's heaviest load, and the reps of its sets there.
  final int? lastLoadG;
  final List<int> lastReps;
  final int repHi;
  final int lastAtMs;
}

/// The step from [last] to [item] (the engine's plan for the same lift and
/// gym). Null when there is nothing to stand on: no last session, or sets
/// without reps.
NextTarget? nextTargetOf(PlannedItem item, LastTime? last) {
  if (last == null || last.sets.isEmpty || item.sets.isEmpty) return null;
  final bodyweight = last.sets.every((s) => (s.loadG ?? 0) == 0);
  final top = last.sets.map((s) => s.loadG ?? 0).reduce(max);
  final lastReps = [
    for (final s in last.sets)
      if ((s.loadG ?? 0) == top) s.reps,
  ];
  if (lastReps.any((r) => r <= 0)) return null;
  final next = item.sets.first.loadG;
  // A loaded lift without a planned load is no target.
  if (!bodyweight && (next == null || next <= 0)) return null;
  final done = lastReps.every((r) => r >= item.repHi);
  final NextStep step;
  if (bodyweight || (done && next == top)) {
    step = done ? NextStep.moreReps : NextStep.holdWeight;
  } else if (next == top) {
    step = NextStep.holdWeight;
  } else if (done && next! > top) {
    step = NextStep.addWeight;
  } else {
    step = NextStep.nearestWeight;
  }
  return NextTarget(
    step: step,
    loadG: bodyweight ? null : next,
    reps: [for (final s in item.sets) s.reps],
    lastLoadG: bodyweight ? null : top,
    lastReps: lastReps,
    repHi: item.repHi,
    lastAtMs: last.atMs,
  );
}
