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
      'Repeated working sets in the 8-12 range put the focus on '
      'hypertrophy for your chest, with front delts and triceps as support.',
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
);

/// First ever session: every card in its empty state.
final firstEverSummary = SessionSummaryView(
  type: WorkoutType.push,
  startedAt: _tue,
  gymName: 'Condo gym',
  durationS: 31 * 60,
  volumeKg: 2400,
  setCount: 6,
  weeklyStreak: 0,
  weekTypes: {WorkoutType.push},
  verdict: 'A first Push session on the books: a baseline to build on.',
  verdictEmphasis: 'a baseline to build on',
  shares: const [],
  topSetLiftName: 'Bench',
  earlierSameType: 0,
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
  verdict: 'A short Pull session: two sets on your back.',
  verdictEmphasis: 'two sets on your back',
  shares: const [SummaryShare(muscleId: 'lats', name: 'Lats', pct: 100)],
  topSetLiftName: 'Row',
  earlierSameType: 1,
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
  verdict: 'Timed holds for your abs, with obliques as support.',
  verdictEmphasis: 'your abs',
  shares: const [
    SummaryShare(muscleId: 'abs', name: 'Abs', pct: 67),
    SummaryShare(muscleId: 'obliques', name: 'Obliques', pct: 33),
  ],
  rest: const SummaryRest(avgS: 45, count: 5),
  earlierSameType: 4,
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
      'Heavy squats and hinges put the focus on strength for your quads '
      'and glutes.',
  verdictEmphasis: 'strength for your quads and glutes',
  shares: const [
    SummaryShare(muscleId: 'quads', name: 'Quads', pct: 32),
    SummaryShare(muscleId: 'glutes', name: 'Glutes', pct: 24),
    SummaryShare(muscleId: 'hamstrings', name: 'Hamstrings', pct: 18),
    SummaryShare(muscleId: 'calves', name: 'Calves', pct: 12),
    SummaryShare(muscleId: 'lower-back', name: 'Lower back', pct: 8),
    SummaryShare(muscleId: 'other', name: 'Other', pct: 6),
  ],
  otherMuscleIds: const ['abs'],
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
);
