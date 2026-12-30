import 'dart:convert';

import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;

import '../app/session_strain.dart' show SessionStrain;
import 'body_screen.dart';
import 'diagnostics_panel.dart';
import 'history_screen.dart';
import 'live_controller.dart' show lastDoneSet;
import 'live_screen.dart';
import 'post_workout_screen.dart';
import 'session_summary_view.dart';
import 'workout_detail_screen.dart';
import 'view_models.dart';

/// The one place gym_engine types become UI view models. Screens never
/// import the engine; a contract change touches this file only.

WorkoutType? workoutTypeOf(String? typeId) => switch (typeId) {
  'push' => WorkoutType.push,
  'pull' => WorkoutType.pull,
  'legs' => WorkoutType.legs,
  'engine' => WorkoutType.engine,
  'core' => WorkoutType.core,
  _ => null,
};

/// A workout's gym name for display. The engine gives '' once the gym was
/// deleted (the workout and its sets are kept), so say so rather than leave
/// a hole after the date.
String gymLabel(String name) => name.isEmpty ? 'Deleted gym' : name;

LoadUnit unitOf(eng.LoadUnit u) => switch (u) {
  eng.LoadUnit.kg => LoadUnit.kg,
  eng.LoadUnit.ea => LoadUnit.kgEach,
  eng.LoadUnit.bodyweight => LoadUnit.bodyweight,
  eng.LoadUnit.timed => LoadUnit.timed,
};

/// Snapshot exercises carry a load kind, not the engine unit.
LoadUnit unitOfKind(String loadKind) => switch (loadKind) {
  'dumbbell' => LoadUnit.kgEach,
  'stack' || 'barbell' || 'plates' => LoadUnit.kg,
  'timed' || 'distance' => LoadUnit.timed,
  _ => LoadUnit.bodyweight,
};

Map<String, MuscleDays> muscleDaysOf(Map<String, eng.MuscleStatus> status) => {
  for (final e in status.entries)
    e.key: MuscleDays(
      days: e.value.daysSince,
      resting: e.value.resting,
      uncovered: e.value.uncoveredAtGym,
    ),
};

SessionPlanView planViewOf(
  eng.SessionPlan p, {
  required List<String> muscleNames,
}) => SessionPlanView(
  type: workoutTypeOf(p.typeId),
  minutes: p.estimatedMinutes,
  uncovered: muscleNames,
  items: [
    for (final i in p.items)
      PlanItem(
        exerciseId: i.exerciseId,
        name: i.name,
        sets: i.setCount,
        reps: i.sets.isEmpty ? i.repLo : i.sets.first.reps,
        loadG: i.sets.isEmpty ? null : i.sets.first.loadG,
        unit: unitOf(i.unit),
        reason: i.reason,
        openReps: i.openReps,
      ),
  ],
);

/// "Last time 3 sets · 10 × 22 kg each hand" (sets equal) or "Last time 10, 10, 8 ·
/// 22 kg each hand". The set is in the one notation, so the × always reads reps ×
/// load, as on the ghost line.
String? lastTimeLine(eng.LastTime? t, LoadUnit unit) {
  if (t == null || t.sets.isEmpty) return null;
  final reps = {for (final s in t.sets) s.reps};
  final loads = {for (final s in t.sets) s.loadG};
  if (reps.length == 1) {
    final load = loads.length == 1 ? t.sets.first.loadG : null;
    return 'Last time ${t.sets.length} sets · '
        '${setText(reps.first, load, unit)}';
  }
  final work = t.sets.map((s) => s.reps).join(', ');
  final load = loads.length == 1 ? loadLabel(t.sets.first.loadG, unit) : '';
  return load.isEmpty ? 'Last time $work' : 'Last time $work · $load';
}

/// A workout with no plan behind it (flag `flex`): he adds each lift himself.
bool isOwnWorkout(eng.SessionSnapshot s) =>
    s.typeId == null && s.muscles.isEmpty;

/// Builds the live screen's view from a snapshot. [nowMs] drives the clock
/// and the rest countdown (wall time, as the service re-anchors its own).
LiveView? liveViewOf(
  eng.SessionSnapshot s, {
  required int nowMs,
  eng.LoadSteps? steps,
  eng.LastTime? Function(String exerciseId)? lastTime,
  int? Function(String exerciseId)? startingWeight,
  bool Function(String exerciseId)? doneElsewhere,
  String? Function(String exerciseId, int loadG)? plateLine,
  List<int>? Function(String exerciseId, int loadG)? plates,
}) {
  final type = workoutTypeOf(s.typeId);
  final pausedNow = s.state == eng.SessionState.paused && s.pausedAtMs != null
      ? nowMs - s.pausedAtMs!
      : 0;
  // A finished session's clock stops at its end.
  final endMs = s.finished ? (s.endedAtMs ?? nowMs) : nowMs;
  final elapsedS =
      ((endMs - s.startedAtMs - s.pausedTotalMs - pausedNow) / 1000).floor();
  var doneSets = 0;
  var leftSets = 0;
  var volumeG = 0;
  String? undoLabel;
  String? justDone;
  for (final e in s.exercises) {
    for (final x in e.sets) {
      if (x.state == eng.SetState.done) {
        doneSets++;
        // The engine's volume rule (WorkoutSet.volumeGReps): reps kinds only.
        if (x.kind == eng.SetKind.reps) {
          volumeG += (x.loadG ?? 0) * (x.reps ?? 0);
        }
      }
      if (x.state == eng.SetState.pending) {
        leftSets++;
      }
    }
  }
  final last = lastDoneSet(s);
  if (last != null) {
    final ex = s.exercises.firstWhere((e) => e.sets.contains(last));
    if (last.state == eng.SetState.skipped) {
      undoLabel = 'skip: ${ex.name} set ${ex.sets.indexOf(last) + 1}';
    } else {
      final unit = unitOfKind(ex.loadKind);
      undoLabel = '${ex.name} ${setText(last.reps ?? 0, last.loadG, unit)}';
      justDone =
          '${ex.name} · set ${ex.sets.indexOf(last) + 1} of ${ex.sets.length}';
    }
  }
  final c = s.current;
  final pending = pendingExercises(s);
  // At an exercise boundary: the last logged (or skipped) set finished its
  // exercise and others remain. The new current exercise may itself be part
  // done (it came back after a Do later). Derived from the snapshot alone, so
  // it survives a pick, a kill and a resume.
  var atBoundary = false;
  if (last != null && c != null && pending.length > 1) {
    final lastEx = s.exercises.firstWhere((e) => e.sets.contains(last));
    atBoundary = !lastEx.sets.any((x) => x.state == eng.SetState.pending);
  }
  // Finished (even with sets left unlogged) or nothing left: only Finish.
  if (c == null || s.finished) {
    final last = s.exercises.isEmpty ? null : s.exercises.last;
    return LiveView(
      type: type,
      exerciseName: last?.name ?? '',
      lift: s.exercises.length,
      lifts: s.exercises.length,
      set: last?.sets.length ?? 0,
      sets: last?.sets.length ?? 0,
      rail: const [],
      reps: 0,
      loadG: null,
      unit: LoadUnit.bodyweight,
      targetReps: null,
      targetLoadG: null,
      restS: 0,
      upNext: const [],
      elapsedS: elapsedS < 0 ? 0 : elapsedS,
      allDone: true,
      open: isOwnWorkout(s),
      undoLabel: s.finished ? null : undoLabel,
      doneSets: doneSets,
      volumeKg: volumeG / 1000,
    );
  }
  final ex = s.exercises[c.exercise];
  final set = ex.sets[c.set];
  final unit = unitOfKind(ex.loadKind);
  final rest = s.rest;
  final restLeftMs = rest == null ? null : rest.endsAtWallMs - nowMs;
  final load = set.targetLoadG;
  final easier = eng.easierNextOf(s, steps?.loadsG ?? const []);
  return LiveView(
    type: type,
    exerciseName: ex.name,
    lift: c.exercise + 1,
    lifts: s.exercises.length,
    set: c.set + 1,
    sets: ex.sets.length,
    rail: [
      for (var i = 0; i < ex.sets.length; i++)
        i == c.set
            ? SetTile.current
            : switch (ex.sets[i].state) {
                eng.SetState.done => SetTile.done,
                eng.SetState.skipped => SetTile.skipped,
                eng.SetState.pending => SetTile.pending,
              },
    ],
    reps: set.targetReps ?? ex.repLo ?? 0,
    loadG: load,
    unit: unit,
    targetReps: set.planReps,
    targetLoadG: set.planLoadG,
    lastTime: lastTimeLine(lastTime?.call(ex.exerciseId), unit),
    startingWeightG: startingWeight?.call(ex.exerciseId),
    doneElsewhere:
        set.planLoadG == null && (doneElsewhere?.call(ex.exerciseId) ?? false),
    loadStepsG: steps?.loadsG ?? const [],
    setRows: [
      for (var i = 0; i < ex.sets.length; i++) _setRow(ex.sets[i], i == c.set),
    ],
    easier: easier == null
        ? null
        : EasierChoice(
            afterSet: easier.missedOrdinal,
            plannedReps: easier.plannedReps,
            short: easier.short,
            loadG: easier.loadG,
            reps: easier.reps,
            keepLoadG: easier.keepLoadG,
            keepReps: easier.keepReps,
            using: easier.using,
          ),
    canLoadUp: steps != null && steps.next(load) != null,
    canLoadDown: steps != null && steps.prev(load) != null,
    restS: ex.restS,
    upNext: [for (final i in pending.skip(1)) queueItemOf(s.exercises[i])],
    queue: [for (final i in pending) queueItemOf(s.exercises[i])],
    canDoLater: pending.length > 1 && set.block == null,
    atExerciseEnd: atBoundary,
    restLeftS: restLeftMs == null || restLeftMs <= 0
        ? null
        : (restLeftMs / 1000).ceil(),
    restTotalS: rest == null ? null : (rest.durationMs / 1000).ceil(),
    elapsedS: elapsedS < 0 ? 0 : elapsedS,
    paused: s.state == eng.SessionState.paused,
    // Only a cut-2 timer block carries a block; a plank (timed) does not.
    undoLabel: undoLabel,
    justDone: justDone,
    canSwap: !ex.anyLogged && set.block == null,
    canSwapThen:
        pending.length > 1 &&
        !s.exercises[pending[1]].anyLogged &&
        s.exercises[pending[1]].sets.every((x) => x.block == null),
    doneSets: doneSets,
    leftSets: leftSets,
    open: isOwnWorkout(s),
    timerBlock: set.block != null,
    setId: set.setId,
    blockTitle: c2.TimerSession.blockOf(s, set.setId)?.title,
    plateLine: load == null ? null : plateLine?.call(ex.exerciseId, load),
    platesG: load == null ? null : plates?.call(ex.exerciseId, load),
  );
}

LiveSetRow _setRow(eng.SnapshotSet x, bool current) {
  final done = x.state == eng.SetState.done;
  final reps = done ? x.reps : x.targetReps;
  final plan = x.planReps;
  return LiveSetRow(
    ordinal: x.setOrdinal,
    tile: switch (x.state) {
      eng.SetState.done => SetTile.done,
      eng.SetState.skipped => SetTile.skipped,
      eng.SetState.pending => current ? SetTile.current : SetTile.pending,
    },
    reps: reps,
    loadG: done ? x.loadG : x.targetLoadG,
    short: done && plan != null && reps != null && reps < plan
        ? plan - reps
        : 0,
  );
}

/// Picker group sets, weighted primary 1.0 / secondary 0.5, rounded, largest
/// first, empty groups dropped.
List<(String, int)> setsPerGroupOf(Map<String, double> perMuscle) {
  final out = <(String, int)>[];
  for (final g in MuscleGroup.picker) {
    final n = g.muscleIds.fold<double>(0, (a, m) => a + (perMuscle[m] ?? 0));
    if (n.round() > 0) out.add((g.label, n.round()));
  }
  out.sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}

/// Local wall time of a stored UTC instant plus its offset.
DateTime localOf(int utcMs, int tzOffsetMin) =>
    DateTime.fromMillisecondsSinceEpoch(
      utcMs + tzOffsetMin * 60000,
      isUtc: true,
    );

/// Types trained in the Monday week containing [nowLocal], from history.
Set<WorkoutType> weekTypesOf(List<eng.HistoryRow> rows, DateTime nowLocal) {
  final day = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
  final monday = day.subtract(Duration(days: day.weekday - 1));
  return {
    for (final r in rows)
      if (!localOf(r.startedAtMs, r.tzOffsetMin).isBefore(monday))
        ?workoutTypeOf(r.typeId),
  };
}

PostWorkoutView postWorkoutViewOf(
  eng.WorkoutSummary s, {
  required eng.HistoryRow row,
  required Set<WorkoutType> weekTypes,
  required Map<String, LoadUnit> unitByExercise,
  SessionStrain? strain,
}) => PostWorkoutView(
  type: workoutTypeOf(row.typeId),
  gymName: gymLabel(row.gymName),
  durationS: s.durationMs ~/ 1000,
  volumeKg: s.volumeKg,
  volumeDeltaPct: s.volumeDeltaPct,
  setCount: s.setCount,
  musclesLit: s.musclesLit,
  setsPerGroup: setsPerGroupOf(s.setsPerMuscle),
  weeklyStreak: s.weeklyStreak,
  pbs: [
    for (final p in s.pbs)
      PbView(
        exercise: p.name,
        loadG: p.loadG,
        reps: p.reps,
        unit: unitByExercise[p.exerciseId] ?? LoadUnit.kg,
        wasLoadG: p.wasLoadG,
        wasReps: p.wasReps,
      ),
  ],
  weekTypes: weekTypes,
  strain: strain,
);

/// Types trained in the Monday week that contains [anchorLocal], from stored
/// records (any week, so old sessions get their own week, not today's).
Set<WorkoutType> weekTypesOfRecords(
  Iterable<eng.WorkoutRecord> workouts,
  DateTime anchorLocal,
) {
  final day = DateTime.utc(
    anchorLocal.year,
    anchorLocal.month,
    anchorLocal.day,
  );
  final monday = day.subtract(Duration(days: day.weekday - 1));
  final next = monday.add(const Duration(days: 7));
  return {
    for (final w in workouts)
      if (_inWeek(localOf(w.startedAtMs, w.tzOffsetMin), monday, next))
        ?workoutTypeOf(w.typeId),
  };
}

/// [weekTypesOfRecords] as of [uuid]'s session: only that session and the
/// ones before it in store order ([ordered] is oldest first, as
/// `HistoryStore.workouts()` returns it), so a session opened from History
/// does not show a later session of the same week as trained. An unknown
/// uuid counts everything.
Set<WorkoutType> weekTypesAsOf(
  List<eng.WorkoutRecord> ordered,
  String uuid,
  DateTime anchorLocal,
) {
  final at = ordered.indexWhere((w) => w.uuid == uuid);
  return weekTypesOfRecords(
    at < 0 ? ordered : ordered.sublist(0, at + 1),
    anchorLocal,
  );
}

bool _inWeek(DateTime t, DateTime monday, DateTime next) =>
    !t.isBefore(monday) && t.isBefore(next);

SummaryTopSetMissing summaryTopSetMissingOf(eng.TopSetMissing m) => switch (m) {
  eng.TopSetMissing.noLoadedSets => SummaryTopSetMissing.noLoadedSets,
  eng.TopSetMissing.noE1rm => SummaryTopSetMissing.noE1rm,
  eng.TopSetMissing.noHistory => SummaryTopSetMissing.noHistory,
  eng.TopSetMissing.noEarlierE1rm => SummaryTopSetMissing.noEarlierE1rm,
};

SummaryTrendMissing summaryTrendMissingOf(eng.TrendMissing m) => switch (m) {
  eng.TrendMissing.untyped => SummaryTrendMissing.untyped,
  eng.TrendMissing.fewSessions => SummaryTrendMissing.fewSessions,
  eng.TrendMissing.noVolume => SummaryTrendMissing.noVolume,
};

/// The session summary screen's view of the engine's insights plus its
/// summary. Header data (type, local start, gym) comes from the caller: the
/// history row after a workout, the stored record from History.
SessionSummaryView sessionSummaryViewOf(
  eng.SessionInsights i,
  eng.WorkoutSummary s, {
  required WorkoutType? type,
  required DateTime startedAt,
  required String gymName,
  required Set<WorkoutType> weekTypes,
  required Map<String, LoadUnit> unitByExercise,
  SummaryMode mode = SummaryMode.postWorkout,
  SessionStrain? strain,
}) {
  final top = i.topSet;
  final rest = i.rest;
  final trend = i.trend;
  final topMissing = i.topSetMissing;
  final trendMissing = i.trendMissing;
  return SessionSummaryView(
    type: type,
    startedAt: startedAt,
    gymName: gymLabel(gymName),
    durationS: s.durationMs ~/ 1000,
    volumeKg: s.volumeKg,
    volumeDeltaPct: s.volumeDeltaPct,
    setCount: s.setCount,
    weeklyStreak: s.weeklyStreak,
    weekTypes: weekTypes,
    pbs: [
      for (final p in s.pbs)
        PbView(
          exercise: p.name,
          loadG: p.loadG,
          reps: p.reps,
          unit: unitByExercise[p.exerciseId] ?? LoadUnit.kg,
          wasLoadG: p.wasLoadG,
          wasReps: p.wasReps,
        ),
    ],
    verdict: i.verdict,
    verdictEmphasis: i.verdictEmphasis,
    shares: [
      for (final m in i.shares)
        SummaryShare(muscleId: m.muscleId, name: m.name, pct: m.pct),
    ],
    otherMuscleIds: i.otherMuscleIds,
    rest: rest == null
        ? null
        : SummaryRest(avgS: (rest.avgMs / 1000).round(), count: rest.count),
    topSet: top == null
        ? null
        : SummaryTopSet(
            exerciseName: top.exerciseName,
            e1rmKg: top.e1rmKg,
            usualKg: top.usualKg,
            deltaPct: top.deltaPct,
            unit: unitByExercise[top.exerciseId] ?? LoadUnit.kg,
          ),
    topSetLiftName: i.topSetLiftName,
    topSetMissing: topMissing == null
        ? null
        : summaryTopSetMissingOf(topMissing),
    trend: trend == null
        ? null
        : SummaryTrend(
            volumeDeltaPct: trend.volumeDeltaPct,
            restDeltaS: trend.restDeltaMs == null
                ? null
                : (trend.restDeltaMs! / 1000).round(),
          ),
    trendMissing: trendMissing == null
        ? null
        : summaryTrendMissingOf(trendMissing),
    earlierSameType: i.earlierSameType,
    mode: mode,
    strain: strain,
  );
}

HistoryRowView historyRowOf(eng.HistoryRow r, {SessionStrain? strain}) =>
    HistoryRowView(
      uuid: r.uuid,
      startedAt: localOf(r.startedAtMs, r.tzOffsetMin),
      gymName: gymLabel(r.gymName),
      type: workoutTypeOf(r.typeId),
      durationS: r.durationMs ~/ 1000,
      volumeKg: r.volumeKg,
      setCount: r.setCount,
      strain: strain,
    );

/// The Body tab rows in taxonomy order. [lastTypeOf] names the type of the
/// session that last trained a muscle (null if unknown).
List<BodyMuscle> bodyMusclesOf(
  List<eng.Muscle> muscles,
  Map<String, eng.MuscleStatus> status, {
  WorkoutType? Function(String muscleId)? lastTypeOf,
}) => [
  for (final m in muscles)
    BodyMuscle(
      id: m.id,
      name: m.name,
      days: status[m.id]?.daysSince,
      resting: status[m.id]?.resting ?? false,
      lastType: lastTypeOf?.call(m.id),
    ),
];

/// Day N of the 14-day window from the first session, in local calendar
/// days (the day of the first session is day 1); null before it.
int? dayOfWindow(int? firstSessionAtMs, int nowMs, {int tzOffsetMin = 0}) {
  if (firstSessionAtMs == null) return null;
  DateTime day(int ms) {
    final d = localOf(ms, tzOffsetMin);
    return DateTime.utc(d.year, d.month, d.day);
  }

  return day(nowMs).difference(day(firstSessionAtMs)).inDays + 1;
}

GateView gateViewOf(
  eng.Counters c, {
  required int nowMs,
  int tzOffsetMin = 0,
}) => GateView(
  sessionsTotal: c.sessionsTotal,
  sessionsLast14Days: c.sessionsLast14Days,
  dayOfWindow: dayOfWindow(c.firstSessionAtMs, nowMs, tzOffsetMin: tzOffsetMin),
  doneSets: c.doneSets,
  tapUnchangedSets: c.tapUnchangedSets,
  coldStartSets: c.coldStartSets,
  oneTapRate: c.oneTapRate,
  oneTapRateInclCold: c.oneTapRateInclCold,
  medianSwapsPerSession: c.medianSwapsPerSession,
  appVersions: c.appVersions,
);

/// Exercises that could replace [current] at a gym with [kit]: they train
/// one of its primary muscles, the kit allows them, and they are not in the
/// session already. Best replacement first (`eng.compareSwaps`); at most
/// [limit].
List<eng.Exercise> swapCandidates(
  eng.Catalog catalog,
  eng.SessionSnapshot s,
  String currentId,
  Set<String> kit, {
  int limit = 8,
}) {
  final cur = catalog.exercises.where((e) => e.id == currentId).firstOrNull;
  if (cur == null) return const [];
  final inSession = {for (final e in s.exercises) e.exerciseId};
  final out = [
    for (final e in catalog.plannable)
      if (!inSession.contains(e.id) &&
          e.load != 'timed' &&
          e.load != 'distance' &&
          e.availableWith(kit) &&
          e.primary.any(cur.primary.contains))
        e,
  ];
  out.sort((a, b) => eng.compareSwaps(cur, a, b));
  return out.take(limit).toList();
}

/// The planned item for a swap: same set count, reps and rest as the lift
/// it replaces; load prefilled from last time at this gym, else from his
/// starting weight ([startLoadG], 0.3 S1: only when the lift has no history
/// anywhere), else none. With [steps] (the gym's loads for the new lift) the
/// last load snaps down to one the gym has, as progression does: a weight
/// typed once, or from a since-changed bar or rack, is never prefilled.
/// With [plan] (the engine's own next session of the lift at this gym, from
/// what he logged) its weight, reps and range are used; only the set count
/// and the rest stay those of the lift it replaces. [maxReps] caps the reps
/// at what he has done with [startLoadG].
eng.PlannedItem swapItem(
  eng.Exercise e,
  eng.SnapshotExercise replacing, {
  eng.LastTime? last,
  int? startLoadG,
  eng.LoadSteps? steps,
  eng.PlannedItem? plan,
  int? maxReps,
}) {
  final pending = replacing.sets.where((x) => x.state == eng.SetState.pending);
  // From a timed lift, its targets are seconds: use a rep range instead.
  final fromTimed = unitOfKind(replacing.loadKind) == LoadUnit.timed;
  final reps = fromTimed
      ? 10
      : pending.isEmpty
      ? (replacing.repLo ?? 10)
      : (pending.first.targetReps ?? replacing.repLo ?? 10);
  final lastLoad = last == null || last.sets.isEmpty
      ? startLoadG
      : last.sets.last.loadG;
  final have = steps?.loadsG ?? const <int>[];
  final load = lastLoad == null || have.isEmpty
      ? lastLoad
      : have.lastWhere((l) => l <= lastLoad, orElse: () => have.first);
  final unit = switch (e.load) {
    'dumbbell' => eng.LoadUnit.ea,
    'bodyweight' => eng.LoadUnit.bodyweight,
    'timed' || 'distance' => eng.LoadUnit.timed,
    _ => eng.LoadUnit.kg,
  };
  final n = pending.isEmpty ? replacing.sets.length : pending.length;
  if (plan != null && plan.sets.isNotEmpty) {
    return eng.PlannedItem(
      exerciseId: e.id,
      name: e.name,
      unit: plan.unit,
      sets: [
        for (var i = 0; i < n; i++)
          plan.sets[i < plan.sets.length ? i : plan.sets.length - 1],
      ],
      repLo: plan.repLo,
      repHi: plan.repHi,
      restS: replacing.restS,
      reason: plan.reason,
      primary: e.primary,
      loadFromStartingWeight: plan.loadFromStartingWeight,
    );
  }
  return eng.PlannedItem(
    exerciseId: e.id,
    name: e.name,
    unit: unit,
    sets: [
      for (var i = 0; i < n; i++)
        eng.PlannedSet(
          loadG: unit == eng.LoadUnit.bodyweight ? null : load,
          reps: maxReps == null || reps <= maxReps ? reps : maxReps,
        ),
    ],
    repLo: fromTimed ? 8 : (replacing.repLo ?? reps),
    repHi: fromTimed ? 12 : (replacing.repHi ?? reps),
    restS: replacing.restS,
    reason: 'Swapped in for ${replacing.name}.',
    primary: e.primary,
    // S1: a starting weight is not an engine suggestion (cold start).
    loadFromStartingWeight:
        unit != eng.LoadUnit.bodyweight &&
        (last == null || last.sets.isEmpty) &&
        startLoadG != null,
  );
}

/// Indexes (into `s.exercises`) of the exercises that still have a pending
/// set, in order. The first is the current exercise; logged sets stay inside
/// their exercise, so an exercise moved later keeps them and resumes at its
/// next pending set. Done or skipped exercises are not in the list.
List<int> pendingExercises(eng.SessionSnapshot s) => [
  for (var i = 0; i < s.exercises.length; i++)
    if (s.exercises[i].sets.any((x) => x.state == eng.SetState.pending)) i,
];

/// One pending exercise as a reorder row: its pending sets and next target.
PlanItem queueItemOf(eng.SnapshotExercise e) {
  final next = e.sets.firstWhere(
    (x) => x.state == eng.SetState.pending,
    orElse: () => e.sets.first,
  );
  return PlanItem(
    exerciseId: e.exerciseId,
    name: e.name,
    sets: e.sets.where((x) => x.state == eng.SetState.pending).length,
    reps: e.sets.isEmpty ? (e.repLo ?? 0) : (next.targetReps ?? 0),
    loadG: e.sets.isEmpty ? null : next.targetLoadG,
    unit: unitOfKind(e.loadKind),
  );
}

/// A stored workout for the detail screen: lifts in the order he did them,
/// sets by ordinal. Units from the catalog's load kind.
WorkoutDetailView workoutDetailOf(
  eng.WorkoutRecord w, {
  required String gymName,
  required eng.Catalog catalog,
  SessionStrain? strain,
  bool strainWaiting = false,
}) {
  final byPos = <int, List<eng.SetRecord>>{};
  for (final s in w.sets) {
    byPos.putIfAbsent(s.exercisePosition, () => []).add(s);
  }
  final load = {for (final e in catalog.exercises) e.id: e.load};
  final lifts = [
    for (final pos in byPos.keys.toList()..sort())
      () {
        final sets = byPos[pos]!
          ..sort((a, b) => a.setOrdinal.compareTo(b.setOrdinal));
        final first = sets.first;
        return DetailLift(
          name: first.exerciseName,
          unit: unitOfKind(load[first.exerciseId] ?? 'stack'),
          sets: [
            for (final s in sets)
              DetailSet(
                setId: s.setId,
                loadG: s.loadG,
                // A timer set logs no reps: show the time the block ran.
                reps: s.kind == eng.SetKind.timed
                    ? (s.skipped ? null : (s.reps ?? timedSeconds(s.blockJson)))
                    : s.reps,
                skipped: s.skipped,
                timed: s.kind == eng.SetKind.timed,
              ),
          ],
        );
      }(),
  ];
  // All from the stored record (no history scan; review of #43).
  return WorkoutDetailView(
    uuid: w.uuid,
    edited: w.editedAtMs != null,
    type: workoutTypeOf(w.typeId),
    startedAt: localOf(w.startedAtMs, w.tzOffsetMin),
    gymName: gymLabel(gymName),
    durationS: w.durationMs ~/ 1000,
    volumeKg: w.volumeGReps / 1000,
    lifts: lifts,
    strain: strain,
    strainWaiting: strainWaiting,
  );
}

/// Seconds a stored timer block ran: when he stopped it early, else its full
/// length (lead-in excluded). Null when there is no readable block.
int? timedSeconds(String? blockJson) {
  if (blockJson == null) return null;
  try {
    final j = jsonDecode(blockJson);
    if (j is! Map<String, Object?>) return null;
    final def = c2.TimerBlock.fromJson(j);
    final stopped = j['stopped_at_ms'];
    final ms = stopped is int && stopped >= 0 ? stopped : def.blockMs;
    return ms ~/ 1000;
  } on Object {
    return null;
  }
}

/// The Body tab's streak: consecutive weeks with 2+ sessions, lapsing after a
/// whole week off. The same number as Progress's consistency section (one
/// rule, [eng.consistencyOf]).
int bodyStreakOf(
  List<eng.WorkoutRecord> workouts, {
  required int nowMs,
  required int tzOffsetMin,
}) => eng
    .consistencyOf(workouts, nowMs: nowMs, tzOffsetMin: tzOffsetMin)
    .streakWeeks;

/// The session log (F3): every lift of the running session as a group, done
/// lifts first, the one on screen next, the rest after, each in session order.
SessionLogView sessionLogViewOf(
  eng.SessionSnapshot s, {
  required int elapsedS,
}) {
  final cur = s.current?.exercise;
  var done = 0, total = 0;
  final groups = <LogGroup>[];
  for (var i = 0; i < s.exercises.length; i++) {
    final ex = s.exercises[i];
    final unit = unitOfKind(ex.loadKind);
    final cursor = s.currentSet?.setId;
    final sets = <LogSet>[];
    for (final x in ex.sets) {
      total++;
      if (x.state == eng.SetState.done) done++;
      final tile = switch (x.state) {
        eng.SetState.done => LogSetState.done,
        eng.SetState.skipped => LogSetState.skipped,
        eng.SetState.pending =>
          x.setId == cursor ? LogSetState.current : LogSetState.pending,
      };
      final d = x.state == eng.SetState.done;
      sets.add(
        LogSet(
          setId: x.setId,
          ordinal: x.setOrdinal,
          state: tile,
          reps: d ? x.reps : x.targetReps,
          loadG: d ? x.loadG : x.targetLoadG,
          unit: unit,
          timed: x.kind == eng.SetKind.timed,
        ),
      );
    }
    groups.add(
      LogGroup(
        exerciseId: ex.exerciseId,
        name: ex.name,
        state: i == cur
            ? LogGroupState.now
            : ex.sets.any((x) => x.state == eng.SetState.pending)
            ? LogGroupState.next
            : LogGroupState.done,
        sets: sets,
      ),
    );
  }
  int rank(LogGroupState g) => g.index;
  // Stable: finished lifts, then the one on screen, then what is still to do.
  final order = [for (var i = 0; i < groups.length; i++) i]
    ..sort((a, b) {
      final r = rank(groups[a].state).compareTo(rank(groups[b].state));
      return r != 0 ? r : a.compareTo(b);
    });
  return SessionLogView(
    groups: [for (final i in order) groups[i]],
    doneSets: done,
    totalSets: total,
    minutes: elapsedS ~/ 60,
  );
}
