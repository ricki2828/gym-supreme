import 'dart:math';

import 'model.dart';

/// The one best a workout set for a lift. [kind] is `load` (heaviest load) or
/// `reps` (most reps at a load already lifted). Loads are grams, 0 = none.
typedef LiftBest = ({
  String kind,
  int loadG,
  int reps,
  int wasLoadG,
  int wasReps,
});

/// The best the workout summary names for one lift, or null: [now] is the
/// lift's logged sets in the workout, [before] those of every earlier workout
/// (any gym). A new heaviest load wins; else the heaviest load he had already
/// used and now did for more reps. The first time is no best.
///
/// The lift page asks this too, so the two cannot name different sets.
LiftBest? liftBestOf(Iterable<SetRecord> now, Iterable<SetRecord> before) {
  bool isReps(SetRecord s) => s.counts && s.kind == SetKind.reps;
  int load(SetRecord s) => s.loadG ?? 0;
  int most(Iterable<SetRecord> sets, int loadG) =>
      sets.where((s) => load(s) == loadG).map((s) => s.reps ?? 0).reduce(max);
  final today = now.where(isReps).toList();
  final was = before.where(isReps).toList();
  if (today.isEmpty || was.isEmpty) return null;
  final prevTop = was.map(load).reduce(max);
  final nowTop = today.map(load).reduce(max);
  if (nowTop > prevTop) {
    return (
      kind: 'load',
      loadG: nowTop,
      reps: most(today, nowTop),
      wasLoadG: prevTop,
      wasReps: most(was, prevTop),
    );
  }
  final used = was.map(load).toSet();
  for (final l in today.map(load).toSet().toList()..sort((a, b) => b - a)) {
    if (!used.contains(l)) continue;
    final reps = most(today, l), wasReps = most(was, l);
    if (reps > wasReps) {
      return (
        kind: 'reps',
        loadG: l,
        reps: reps,
        wasLoadG: l,
        wasReps: wasReps,
      );
    }
  }
  return null;
}
