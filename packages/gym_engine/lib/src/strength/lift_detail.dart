/// F5: everything the lift page shows for one lift, computed by
/// [StrengthAnalysis.liftDetail] from the analysis it already has (the
/// bests, the verdicts and the lift-days); nothing is re-derived in the UI.
library;

import 'analysis.dart';

/// The rep counts of the ladder.
const List<int> repMaxLadder = [1, 3, 5, 8, 10, 12, 15];

/// An opening set under this share of the day's best effort is a warm-up.
const double easyOpenerShare = 0.75;

/// Which of a workout's sets ([sets] in order, of one lift) are easy openers:
/// done before the heaviest set, with an effort (load x (1 + reps / 30)) under
/// [easyOpenerShare] of the day's best. The stats' own warm-up rule looks at
/// the load alone (under 60% of the heaviest), so 8 x 40 before 5 x 60 passed
/// it and then stood as his 8-rep best. A real climbing set (10 x 60 before
/// 5 x 70) and lighter sets after the top one stay.
Set<int> easyOpeners(List<({int? reps, int? loadG})> sets) {
  double effort(({int? reps, int? loadG}) s) =>
      (s.loadG ?? 0) * (1 + (s.reps ?? 0) / 30);
  var top = -1, best = 0.0;
  for (var i = 0; i < sets.length; i++) {
    if ((sets[i].loadG ?? 0) > (top < 0 ? 0 : sets[top].loadG!)) top = i;
    if (effort(sets[i]) > best) best = effort(sets[i]);
  }
  return {
    for (var i = 0; i < top; i++)
      if ((sets[i].loadG ?? 0) > 0 &&
          (sets[i].reps ?? 0) > 0 &&
          effort(sets[i]) < easyOpenerShare * best)
        i,
  };
}

/// One logged set of the lift in a session.
class LiftSessionSet {
  const LiftSessionSet({
    required this.setId,
    required this.reps,
    required this.loadG,
    required this.counted,
    this.warmUp = false,
    this.flagged = false,
  });
  final String setId;
  final int? reps;
  final int? loadG;

  /// Used in the stats; false for warm-ups, first-session guesses, parked
  /// typo flags and the like.
  final bool counted;

  /// A warm-up: in no working best. Left out of the stats as one, or an easy
  /// set on the way up ([easyOpeners]). Never the set the workout summary names
  /// as a best ([liftBestOf]).
  final bool warmUp;

  /// Parked by the typo guard until he says it is right.
  final bool flagged;
}

/// The set behind one rung of the rep ladder.
class RepBest {
  const RepBest({
    required this.loadG,
    required this.reps,
    required this.startedAtMs,
    required this.workoutUuid,
  });
  final int loadG;
  final int reps;
  final int startedAtMs;
  final String workoutUuid;
}

/// The rungs he really lifted at: those whose best set has fewer reps than
/// the next rung. A 5-rep best is also the heaviest "for at least 1 rep", but
/// a single was never tried, so rung 1 is left out.
Map<int, RepBest> testedRepBests(Map<int, RepBest> bests) => {
  for (var i = 0; i < repMaxLadder.length; i++)
    if (bests[repMaxLadder[i]] case final b?
        when i == repMaxLadder.length - 1 || b.reps < repMaxLadder[i + 1])
      repMaxLadder[i]: b,
};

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
    this.repBests = const {},
    this.changeFrom,
    this.changeTo,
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
  /// first-session sets that pass a plausibility band against typos. Easy
  /// sets on the way up are in it, but not those under 60% of the day's
  /// heaviest load (the stats' warm-ups), unless the summary names one.
  final Map<int, int> repMaxesG;

  /// The same from working sets only (no [LiftSessionSet.warmUp]), with the
  /// set behind each entry: at the same load the one with more reps, then the
  /// first time he did it.
  final Map<int, RepBest> repBests;

  /// The two points [changePct] compares; null with it.
  final StrengthPoint? changeFrom;
  final StrengthPoint? changeTo;

  /// This week's volume of the lift (gram-reps) and the average of the four
  /// weeks before it.
  final int weekVolumeGReps;
  final double avg4WeekVolumeGReps;

  /// Every session with the lift, newest first.
  final List<LiftSession> sessions;
}
