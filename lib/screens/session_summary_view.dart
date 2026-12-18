import '../app/session_strain.dart' show SessionStrain;
import 'view_models.dart';
import 'post_workout_screen.dart' show PbView;

/// Where the summary is opened from: right after a workout, or later from
/// History (title carries the date, button says Back).
enum SummaryMode { postWorkout, history }

/// Why the trends card has nothing to compare.
enum SummaryTrendMissing { untyped, fewSessions, noVolume }

/// Why the top-set card has no comparison.
enum SummaryTopSetMissing { noLoadedSets, noE1rm, noHistory, noEarlierE1rm }

/// One muscle's share of the session's hard sets (the breakdown rows).
class SummaryShare {
  const SummaryShare({
    required this.muscleId,
    required this.name,
    required this.pct,
  });

  /// Taxonomy slug, or `other` for the folded-together remainder.
  final String muscleId;
  final String name;

  /// Whole percent of hard sets.
  final int pct;

  bool get isOther => muscleId == 'other';
}

class SummaryRest {
  const SummaryRest({required this.avgS, required this.count});
  final int avgS;
  final int count;
}

/// The session's best set against the lift's usual (90-day best e1RM).
class SummaryTopSet {
  const SummaryTopSet({
    required this.exerciseName,
    required this.e1rmKg,
    required this.usualKg,
    required this.deltaPct,
    this.unit = LoadUnit.kg,
  });
  final String exerciseName;
  final double e1rmKg;
  final double usualKg;
  final double deltaPct;
  final LoadUnit unit;
}

/// Against the last 3 sessions of the same type.
class SummaryTrend {
  const SummaryTrend({required this.volumeDeltaPct, this.restDeltaS});
  final double volumeDeltaPct;

  /// Seconds of average rest against the earlier sessions; null when untimed.
  final int? restDeltaS;
}

/// Plain-Dart view model for the session summary screen (no engine import;
/// an adapter maps the engine's insights onto it).
class SessionSummaryView {
  const SessionSummaryView({
    required this.type,
    required this.startedAt,
    required this.gymName,
    required this.durationS,
    required this.volumeKg,
    required this.setCount,
    required this.weeklyStreak,
    required this.verdict,
    this.verdictEmphasis,
    this.volumeDeltaPct,
    this.pbs = const [],
    this.weekTypes = const {},
    this.shares = const [],
    this.otherMuscleIds = const [],
    this.rest,
    this.topSet,
    this.topSetLiftName,
    required this.topSetMissing,
    required this.trendMissing,
    this.trend,
    this.earlierSameType = 0,
    this.mode = SummaryMode.postWorkout,
    this.strain,
  }) : assert(
         (topSet == null) == (topSetMissing != null),
         'topSetMissing is set exactly when topSet is null',
       ),
       assert(
         (trend == null) == (trendMissing != null),
         'trendMissing is set exactly when trend is null',
       );
  final WorkoutType? type;

  /// Local time.
  final DateTime startedAt;
  final String gymName;
  final int durationS;
  final double volumeKg;
  final int setCount;
  final int weeklyStreak;
  final double? volumeDeltaPct;
  final List<PbView> pbs;
  final Set<WorkoutType> weekTypes;

  /// Band-scored strain from Health Supreme; null hides it.
  final SessionStrain? strain;

  /// One sentence on what the session did; [verdictEmphasis] is the part
  /// shown bold (must be a substring of [verdict]).
  final String verdict;
  final String? verdictEmphasis;

  /// Largest first; an `other` row (if any) last.
  final List<SummaryShare> shares;

  /// Muscles folded into `other`, drawn with the lowest tint.
  final List<String> otherMuscleIds;
  final SummaryRest? rest;
  final SummaryTopSet? topSet;

  /// The lift the top-set card would have compared, for the empty state.
  final String? topSetLiftName;

  /// Why [topSet] is null (null exactly when it is set).
  final SummaryTopSetMissing? topSetMissing;
  final SummaryTrend? trend;

  /// Why [trend] is null (null exactly when it is set).
  final SummaryTrendMissing? trendMissing;

  /// Earlier sessions of this type (trends need 3).
  final int earlierSameType;
  final SummaryMode mode;
}
