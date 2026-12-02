import 'package:gym_supreme/screens/post_workout_screen.dart' show PbView;
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/screens/view_models.dart';

final _tue = DateTime(2026, 12, 1, 18, 30);

const _pbDb = PbView(
  exercise: 'Dumbbell bench press',
  loadG: 24000,
  reps: 10,
  unit: LoadUnit.kgEach,
  wasLoadG: 22000,
  wasReps: 10,
);

/// The approved mock (mock_summary.png): 45/25/20/10, rest, PB, top set.
final fullSummary = SessionSummaryView(
  type: WorkoutType.push,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 48 * 60 + 12,
  volumeKg: 7220,
  volumeDeltaPct: 6,
  setCount: 16,
  weeklyStreak: 6,
  weekTypes: {WorkoutType.push, WorkoutType.pull},
  verdict:
      'Repeated working sets in the 6-12 range put the focus on '
      'hypertrophy for your chest, with front delts and triceps as support. '
      '1 new best.',
  verdictEmphasis: 'hypertrophy for your chest',
  shares: const [
    SummaryShare(muscleId: 'chest', name: 'Chest', pct: 45),
    SummaryShare(muscleId: 'front-delts', name: 'Front delts', pct: 25),
    SummaryShare(muscleId: 'triceps', name: 'Triceps', pct: 20),
    SummaryShare(muscleId: 'other', name: 'Other', pct: 10),
  ],
  otherMuscleIds: const ['side-delts'],
  rest: const SummaryRest(avgS: 94, count: 14),
  pbs: const [_pbDb],
  topSet: const SummaryTopSet(
    exerciseName: 'Bench',
    e1rmKg: 31.9,
    usualKg: 30.2,
    deltaPct: 6,
  ),
  topSetLiftName: 'Bench',
  earlierSameType: 2,
  topSetMissing: null,
  trendMissing: SummaryTrendMissing.fewSessions,
);

/// First ever Push session: real sets, but no history yet, so only the
/// history-based cards are empty.
final firstEverSummary = SessionSummaryView(
  type: WorkoutType.push,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 31 * 60,
  volumeKg: 2400,
  setCount: 6,
  weeklyStreak: 0,
  weekTypes: {WorkoutType.push},
  verdict:
      'Repeated working sets in the 6-12 range put the focus on '
      'hypertrophy for your chest, with triceps as support.',
  verdictEmphasis: 'hypertrophy for your chest',
  shares: const [
    SummaryShare(muscleId: 'chest', name: 'Chest', pct: 60),
    SummaryShare(muscleId: 'triceps', name: 'Triceps', pct: 40),
  ],
  topSetLiftName: 'Bench',
  earlierSameType: 0,
  topSetMissing: SummaryTopSetMissing.noHistory,
  trendMissing: SummaryTrendMissing.fewSessions,
);

/// A session with no counted sets.
final nothingLoggedSummary = SessionSummaryView(
  type: WorkoutType.push,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 4 * 60,
  volumeKg: 0,
  setCount: 0,
  weeklyStreak: 0,
  verdict: 'Nothing logged this session.',
  earlierSameType: 0,
  topSetMissing: SummaryTopSetMissing.noLoadedSets,
  trendMissing: SummaryTrendMissing.fewSessions,
);

/// Two sets, nothing else.
final shortSummary = SessionSummaryView(
  type: WorkoutType.pull,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 7 * 60 + 5,
  volumeKg: 640,
  setCount: 2,
  weeklyStreak: 2,
  weekTypes: {WorkoutType.pull},
  verdict: 'A short session: 2 sets for your lats.',
  shares: const [SummaryShare(muscleId: 'lats', name: 'Lats', pct: 100)],
  topSetLiftName: 'Row',
  earlierSameType: 1,
  topSetMissing: SummaryTopSetMissing.noHistory,
  trendMissing: SummaryTrendMissing.fewSessions,
);

/// Timed-only (core): no load, so no top set or volume trend.
final timedOnlySummary = SessionSummaryView(
  type: WorkoutType.core,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 14 * 60,
  volumeKg: 0,
  setCount: 6,
  weeklyStreak: 3,
  weekTypes: {WorkoutType.core, WorkoutType.push},
  verdict: 'Timed work for your abs and obliques.',
  shares: const [
    SummaryShare(muscleId: 'abs', name: 'Abs', pct: 67),
    SummaryShare(muscleId: 'obliques', name: 'Obliques', pct: 33),
  ],
  rest: const SummaryRest(avgS: 45, count: 5),
  earlierSameType: 4,
  topSetMissing: SummaryTopSetMissing.noLoadedSets,
  trendMissing: SummaryTrendMissing.noVolume,
);

/// Six muscles with an Other row, PB, and a full trends card.
final sixMuscleSummary = SessionSummaryView(
  type: WorkoutType.legs,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 62 * 60 + 40,
  volumeKg: 14850,
  volumeDeltaPct: -4,
  setCount: 22,
  weeklyStreak: 6,
  weekTypes: {WorkoutType.legs, WorkoutType.push, WorkoutType.pull},
  verdict:
      'Heavy low-rep sets put the focus on strength for your quads, with '
      'glutes and hamstrings as support. 2 new bests.',
  verdictEmphasis: 'strength for your quads',
  shares: const [
    SummaryShare(muscleId: 'quads', name: 'Quads', pct: 32),
    SummaryShare(muscleId: 'glutes', name: 'Glutes', pct: 24),
    SummaryShare(muscleId: 'hamstrings', name: 'Hamstrings', pct: 18),
    SummaryShare(muscleId: 'other', name: 'Other', pct: 26),
  ],
  otherMuscleIds: const ['calves', 'lower-back', 'abs'],
  rest: const SummaryRest(avgS: 132, count: 19),
  pbs: const [
    PbView(
      exercise: 'Back squat',
      loadG: 120000,
      reps: 5,
      unit: LoadUnit.kg,
      wasLoadG: 117500,
      wasReps: 5,
    ),
    _pbDb,
  ],
  topSet: const SummaryTopSet(
    exerciseName: 'Back squat',
    e1rmKg: 140.0,
    usualKg: 135.5,
    deltaPct: 3,
  ),
  trend: const SummaryTrend(volumeDeltaPct: -4, restDeltaS: 12),
  earlierSameType: 5,
  topSetMissing: null,
  trendMissing: null,
);

/// The full session opened from History.
final historySummary = SessionSummaryView(
  type: WorkoutType.push,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 48 * 60 + 12,
  volumeKg: 7220,
  setCount: 16,
  weeklyStreak: 6,
  weekTypes: {WorkoutType.push, WorkoutType.pull},
  verdict: fullSummary.verdict,
  verdictEmphasis: fullSummary.verdictEmphasis,
  shares: fullSummary.shares,
  otherMuscleIds: fullSummary.otherMuscleIds,
  rest: fullSummary.rest,
  pbs: fullSummary.pbs,
  topSet: fullSummary.topSet,
  trend: const SummaryTrend(volumeDeltaPct: 6, restDeltaS: -8),
  earlierSameType: 5,
  mode: SummaryMode.history,
  topSetMissing: null,
  trendMissing: null,
);

/// Top set below the usual (negative delta), PB with no previous best.
final topSetDownSummary = SessionSummaryView(
  type: WorkoutType.push,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 44 * 60,
  volumeKg: 6100,
  volumeDeltaPct: 0,
  setCount: 14,
  weeklyStreak: 4,
  weekTypes: {WorkoutType.push},
  verdict:
      'Repeated working sets in the 6-12 range put the focus on '
      'hypertrophy for your chest, with front delts and triceps as support.',
  verdictEmphasis: 'hypertrophy for your chest',
  shares: fullSummary.shares,
  otherMuscleIds: fullSummary.otherMuscleIds,
  rest: const SummaryRest(avgS: 101, count: 12),
  topSet: const SummaryTopSet(
    exerciseName: 'Dumbbell bench press',
    e1rmKg: 30.0,
    usualKg: 31.4,
    deltaPct: -4.5,
    unit: LoadUnit.kgEach,
  ),
  trend: const SummaryTrend(volumeDeltaPct: 0, restDeltaS: 0),
  earlierSameType: 6,
  topSetMissing: null,
  trendMissing: null,
);

/// Untyped session (no workout type): trends cannot be shown.
final untypedSummary = SessionSummaryView(
  type: null,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 20 * 60,
  volumeKg: 1800,
  setCount: 5,
  weeklyStreak: 0,
  verdict: 'A mix of rep ranges worked your chest.',
  verdictEmphasis: 'your chest',
  shares: const [SummaryShare(muscleId: 'chest', name: 'Chest', pct: 100)],
  topSetLiftName: 'Bench',
  topSetMissing: SummaryTopSetMissing.noE1rm,
  trendMissing: SummaryTrendMissing.untyped,
);
