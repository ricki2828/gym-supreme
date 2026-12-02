/// F5: everything the lift page shows for one lift, computed by
/// [StrengthAnalysis.liftDetail] from the analysis it already has (the
/// bests, the verdicts and the lift-days); nothing is re-derived in the UI.
library;

import 'analysis.dart';

/// The rep counts of the ladder.
const List<int> repMaxLadder = [1, 3, 5, 8, 10, 12, 15];

/// One logged set of the lift in a session.
class LiftSessionSet {
  const LiftSessionSet({
    required this.setId,
    required this.reps,
    required this.loadG,
    required this.counted,
  });
  final String setId;
  final int? reps;
  final int? loadG;

  /// Used in the stats; false for warm-ups, first-session guesses, parked
  /// typo flags and the like.
  final bool counted;
}

/// One workout's sets of the lift.
class LiftSession {
  const LiftSession({
    required this.workoutUuid,
    required this.startedAtMs,
    required this.tzOffsetMin,
    required this.gymId,
    required this.sets,
  });
  final String workoutUuid;
  final int startedAtMs;
  final int tzOffsetMin;
  final String gymId;

  /// In set order.
  final List<LiftSessionSet> sets;

  int get leftOut => sets.where((s) => !s.counted).length;
}

/// The lift page's data. Per-gym (stack) lifts are for one [gymId]; merged
/// lifts span every gym.
class LiftDetail {
  const LiftDetail({
    required this.exerciseId,
    required this.gymId,
    required this.best,
    required this.bestSolid,
    required this.points,
    required this.changePct,
    required this.repMaxesG,
    required this.weekVolumeGReps,
    required this.avg4WeekVolumeGReps,
    required this.sessions,
  });

  final String exerciseId;
  final String? gymId;

  /// Best e1RM in the 90-day window (rough sets included), or null when
  /// nothing counted in it.
  final StrengthPoint? best;

  /// Best from sets of 10 reps or fewer; null when only rough sets exist.
  final StrengthPoint? bestSolid;

  /// Every counted workout's top point, ALL time, oldest first (the chart;
  /// the 1M / 3M windows are cut from it).
  final List<StrengthPoint> points;

  /// e1RM change across the 90-day window as a fraction (0.062 = +6.2%):
  /// the window's newest point against its oldest. Null with fewer than two
  /// counted workouts in it.
  final double? changePct;

  /// Heaviest load (grams) lifted for AT LEAST n reps, per [repMaxLadder]
  /// entry; missing = never. Counted sets, plus sets over 12 reps and
  /// first-session sets that pass a plausibility band against typos.
  final Map<int, int> repMaxesG;

  /// This week's volume of the lift (gram-reps) and the average of the four
  /// weeks before it.
  final int weekVolumeGReps;
  final double avg4WeekVolumeGReps;

  /// Every session with the lift, newest first.
  final List<LiftSession> sessions;
}
