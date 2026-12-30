/// Numbers for one lift shown between sets (card b_ac1e814f60d2). Pure: the
/// caller reads the history once per workout, outside the rest screen.
library;

import '../catalog.dart';
import '../model.dart';
import 'analysis.dart';
import 'reps_progress.dart';

/// The rep counts of the "heaviest for at least" ladder.
const List<int> restRepMaxLadder = [5, 8, 10, 12];

/// Sessions drawn on the trend, today's included.
const int restChartPoints = 8;

/// One session's top est. 1RM.
class RestPoint {
  const RestPoint({
    required this.atMs,
    required this.tzOffsetMin,
    required this.e1rmG,
    this.today = false,
  });
  final int atMs;
  final int tzOffsetMin;
  final double e1rmG;
  final bool today;
}

/// One done set (reps, load).
class RestSet {
  const RestSet({this.reps, this.loadG, this.no});

  /// The set's number in the exercise; not part of equality.
  final int? no;
  final int? reps;
  final int? loadG;

  @override
  bool operator ==(Object other) =>
      other is RestSet && other.reps == reps && other.loadG == loadG;

  @override
  int get hashCode => Object.hash(reps, loadG);

  @override
  String toString() => 'RestSet($reps x $loadG)';
}

class RestStats {
  const RestStats({
    required this.exerciseId,
    this.points = const [],
    this.newBest = false,
    this.bestG,
    this.previousBestG,
    this.changePct,
    this.repMaxesG = const {},
    this.todaySets = const [],
    this.lastSets = const [],
    this.lastAtMs,
    this.lastTzOffsetMin = 0,
    this.seenBefore = false,
    this.bestReps,
  });

  final String exerciseId;

  /// Oldest first, at most [restChartPoints]; today's (if any) is last.
  final List<RestPoint> points;

  /// A set today beats every earlier non-rough est. 1RM (the Progress PB
  /// rule). Never on the first session of a lift.
  final bool newBest;

  /// With [newBest]: today's value and the one it beat, grams.
  final double? bestG, previousBestG;

  /// Latest point against the first one drawn, as a fraction.
  final double? changePct;

  /// Rep count -> heaviest load lifted for at least that many reps.
  final Map<int, int> repMaxesG;

  /// Done sets today and in the last session at this gym, in set order.
  final List<RestSet> todaySets, lastSets;
  final int? lastAtMs;
  final int lastTzOffsetMin;

  /// An earlier session, at any gym, holds this lift.
  final bool seenBefore;

  /// Most reps in one set without added weight, today counted; bodyweight
  /// lifts only.
  final int? bestReps;

  /// No earlier session has an est. 1RM to draw a trend from.
  bool get firstTrend => !points.any((p) => !p.today);
}

/// [workouts] cut down to the sets of [exerciseId] (every analysis rule is
/// per lift, so nothing else is needed).
List<WorkoutRecord> liftHistory(
  Iterable<WorkoutRecord> workouts,
  String exerciseId,
) => [
  for (final w in workouts)
    if (w.sets.any((s) => s.exerciseId == exerciseId))
      WorkoutRecord(
        uuid: w.uuid,
        gymId: w.gymId,
        startedAtMs: w.startedAtMs,
        tzOffsetMin: w.tzOffsetMin,
        endedAtMs: w.endedAtMs,
        sets: [
          for (final s in w.sets)
            if (s.exerciseId == exerciseId) s,
        ],
      ),
];

/// Stats for [exerciseId] with [today] (the running session, not yet stored)
/// counted exactly as it will be once finished.
RestStats restStats({
  required String exerciseId,
  required List<WorkoutRecord> history,
  required WorkoutRecord today,
  required Catalog catalog,
  Set<String> confirmedSetIds = const {},
}) {
  final earlier = [
    for (final w in liftHistory(history, exerciseId))
      if (w.uuid != today.uuid) w,
  ]..sort((a, b) => a.startedAtMs.compareTo(b.startedAtMs));
  final now = liftHistory([today], exerciseId);
  final analysis = StrengthAnalysis(
    workouts: [...earlier, ...now],
    catalog: catalog,
    nowMs: today.endedAtMs,
    confirmedSetIds: confirmedSetIds,
  );
  // Stack lifts are per gym; the others merge every gym (as Progress does).
  final gymId = catalog.exercise(exerciseId)?.load == 'stack'
      ? today.gymId
      : null;
  final detail = analysis.liftDetail(exerciseId, gymId: gymId);
  final offsets = {
    for (final w in [...earlier, today]) w.uuid: w.tzOffsetMin,
  };
  List<RestSet> done(WorkoutRecord w) {
    final sets =
        [
          for (final s in w.sets)
            if (s.exerciseId == exerciseId && s.kind == SetKind.reps) s,
        ]..sort((a, b) {
          final at = a.exercisePosition.compareTo(b.exercisePosition);
          return at != 0 ? at : a.setOrdinal.compareTo(b.setOrdinal);
        });
    // A lift entered twice in one workout numbers on from its first entry.
    final out = <RestSet>[];
    int? position;
    var before = 0;
    var highest = 0;
    for (final s in sets) {
      if (s.exercisePosition != position) {
        position = s.exercisePosition;
        before = highest;
      }
      final no = before + s.setOrdinal;
      if (no > highest) highest = no;
      if (s.skipped) continue;
      out.add(RestSet(reps: s.reps, loadG: s.loadG, no: no));
    }
    return out;
  }

  // "Last time" is this gym's (the live screen's own last-time line).
  final last = earlier.reversed
      .where((w) => w.gymId == today.gymId && done(w).isNotEmpty)
      .firstOrNull;
  // The analysis can only call a set a warm-up once a heavier one follows it.
  // Until then, today's sets all under that share of last time's heaviest load
  // are not drawn.
  int heaviest(List<RestSet> sets) =>
      sets.fold(0, (m, s) => (s.loadG ?? 0) > m ? s.loadG! : m);
  final warmingUp =
      last != null &&
      heaviest(done(today)) < warmUpShare * heaviest(done(last));
  final all = [
    for (final p in detail?.points ?? const <StrengthPoint>[])
      if (!(warmingUp && p.workoutUuid == today.uuid))
        RestPoint(
          atMs: p.startedAtMs,
          tzOffsetMin: offsets[p.workoutUuid] ?? today.tzOffsetMin,
          e1rmG: p.e1rm.grams,
          today: p.workoutUuid == today.uuid,
        ),
  ];
  final points = all.length > restChartPoints
      ? all.sublist(all.length - restChartPoints)
      : all;
  final pb = analysis
      .pbHistory(exerciseId, gymId: gymId)
      .where((e) => e.point.workoutUuid == today.uuid)
      .firstOrNull;
  final newBest = pb?.previousG != null;

  return RestStats(
    exerciseId: exerciseId,
    points: points,
    newBest: newBest,
    bestG: newBest ? pb!.point.e1rm.grams : null,
    previousBestG: newBest ? pb!.previousG : null,
    changePct: points.length < 2
        ? null
        : points.last.e1rmG / points.first.e1rmG - 1,
    repMaxesG: {for (final n in restRepMaxLadder) n: ?detail?.repMaxesG[n]},
    todaySets: done(today),
    lastSets: last == null ? const [] : done(last),
    lastAtMs: last?.startedAtMs,
    lastTzOffsetMin: last?.tzOffsetMin ?? 0,
    seenBefore: earlier.isNotEmpty,
    bestReps: catalog.exercise(exerciseId)?.load != bodyweight
        ? null
        : repsProgress([...earlier, ...now], exerciseId).fold<int?>(
            null,
            (b, p) => b == null || p.best > b ? p.best : b,
          ),
  );
}
