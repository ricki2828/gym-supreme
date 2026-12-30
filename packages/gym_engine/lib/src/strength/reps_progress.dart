/// Progress of a lift that is logged in reps only (pull-ups, push-ups): the
/// best set and every rep of a session. The strength analysis has nothing to
/// say about these (an e1RM needs a weight).
library;

import '../model.dart';

/// One session of a reps-only lift.
class RepsPoint {
  const RepsPoint({
    required this.workoutUuid,
    required this.atMs,
    required this.tzOffsetMin,
    required this.reps,
  });
  final String workoutUuid;
  final int atMs;
  final int tzOffsetMin;

  /// Each done set, in order.
  final List<int> reps;

  int get best => reps.reduce((a, b) => a > b ? a : b);
  int get total => reps.fold(0, (a, b) => a + b);
}

/// The sessions of [exerciseId] with a set done without added weight, oldest
/// first. Same sets as the desk deck's pull-up figure (`BestSync`): done reps
/// sets with no load.
List<RepsPoint> repsProgress(
  Iterable<WorkoutRecord> workouts,
  String exerciseId,
) {
  final out = <RepsPoint>[];
  for (final w in workouts) {
    final sets =
        [
          for (final s in w.doneSets)
            if (s.exerciseId == exerciseId &&
                s.kind == SetKind.reps &&
                (s.loadG ?? 0) == 0 &&
                (s.reps ?? 0) > 0)
              s,
        ]..sort((a, b) {
          final at = a.exercisePosition.compareTo(b.exercisePosition);
          return at != 0 ? at : a.setOrdinal.compareTo(b.setOrdinal);
        });
    if (sets.isEmpty) continue;
    out.add(
      RepsPoint(
        workoutUuid: w.uuid,
        atMs: w.startedAtMs,
        tzOffsetMin: w.tzOffsetMin,
        reps: [for (final s in sets) s.reps!],
      ),
    );
  }
  return out..sort((a, b) => a.atMs.compareTo(b.atMs));
}
