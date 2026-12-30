/// The on-device rules coach: deterministic proposals from logged sessions,
/// nothing learned, nothing sent anywhere. Pure Dart; the clock and the time
/// zone are passed in.
///
/// Two proposals today:
///  * a short core FINISHER appended at the end of a lifting plan when direct
///    core work is low ([coreFinisherSuggestion]);
///  * a lane balance nudge, one extra set on the next plan of a lane that has
///    run behind the other lanes ([laneBalanceSuggestion]).
///
/// The coach never edits a plan by itself. A proposal becomes an edit only
/// through [CoachState.accept]; the edit is one-shot (the next session) and
/// [CoachState.undo] takes it back before that session.
library;

import 'dart:convert';

import '../api.dart';
import '../catalog.dart';
import '../model.dart';
import '../plan_shape.dart';
import '../program/gaps.dart' show daysBetween, localDayIndex;
import '../program/model.dart' show msPerDay;
import '../store.dart';
import '../strength/analysis.dart' show WeeklyStrength;

/// Setting key holding the coach's own state (device-local, not exported).
const String coachSettingKey = 'coach';

/// CONSTANT: history needed before the coach says anything (3 weeks).
const int coachMinHistoryDays = 21;

/// CONSTANT: the window "lately" means for core work (3 weeks).
const int coreWindowDays = 21;

/// CONSTANT: fewer direct core sets than this in the window is "low" (two
/// sessions of 3 sets).
const int coreLowSets = 6;

/// CONSTANT: the lifting days a finisher goes on.
const Set<String> coachLiftTypes = {'push', 'pull', 'legs'};

/// CONSTANT: the muscles that count as DIRECT core work. Lower back is left
/// out on purpose (deadlifts and rows load it; that is not core work).
const Set<String> coreMuscles = {'abs', 'obliques'};

/// CONSTANT: a lane is "behind" in a week when it has at most this share of
/// the other two lanes' average (in percent)...
const int laneBehindPercent = 70;

/// ...and those two lanes averaged at least this many sets (a thin week
/// proves nothing).
const int lanePeerMinSets = 6;

/// CONSTANT: weeks judged (the newest full weeks with a session), the least
/// needed, and how many of them must be behind.
const int laneJudgedWeeks = 4;
const int laneMinWeeks = 3;
const int laneBehindWeeksNeeded = 3;

/// CONSTANT: an accepted edit nobody used lapses after this many days (an
/// extra set he never got round to is not a standing order).
const int coachEditDays = 14;

/// CONSTANT: the lanes the balance check looks at.
const List<String> balanceLanes = ['Push', 'Pull', 'Legs'];

enum CoachKind { coreFinisher, extraSet }

/// The numbers behind a proposal, for the evidence line and the small chart.
class CoachEvidence {
  const CoachEvidence({
    required this.label,
    required this.values,
    this.usual,
    this.weeksBelow = 0,
  });

  /// "LEG SETS · 4 WEEKS".
  final String label;

  /// The lane's hard sets per judged week, oldest first (empty for core).
  final List<int> values;

  /// The other lanes' average over the same weeks.
  final double? usual;

  /// How many of [values] were behind.
  final int weeksBelow;
}

class CoachSuggestion {
  const CoachSuggestion({
    required this.id,
    required this.kind,
    required this.title,
    required this.why,
    required this.evidence,
    this.typeId,
    this.exerciseId,
    this.addMinutes,
  });

  /// Stable per kind (and lane): dismissing it hides the same proposal.
  final String id;
  final CoachKind kind;

  /// What it would do, one line ("3 x 10 Cable Crunch at the end").
  final String title;

  /// Why now, one line ("No direct core work in 3 weeks").
  final String why;
  final CoachEvidence evidence;

  /// The plan type an extra set belongs to ("legs"); null for a finisher
  /// (any lifting day).
  final String? typeId;

  /// The lift a finisher adds.
  final String? exerciseId;

  /// Minutes the change adds, when the plan was known.
  final int? addMinutes;
}

/// Direct core work as logged lately.
class CoreHistory {
  const CoreHistory({
    required this.historyDays,
    required this.setsInWindow,
    required this.daysSinceLast,
    required this.lastExerciseId,
  });

  /// Local days from the first logged session to now; 0 with no history.
  final int historyDays;

  /// Direct core sets in the last [coreWindowDays] days.
  final int setsInWindow;

  /// Local days since the last direct core set; null = never logged one.
  final int? daysSinceLast;

  /// The direct core lift done most recently; null = none.
  final String? lastExerciseId;

  bool get enough => historyDays >= coachMinHistoryDays;
}

/// Reads the history once. [workouts] must be the live (not deleted)
/// finished sessions. Every counted (not skipped) set of a lift whose primary
/// muscle is abs or obliques counts, timed ones (planks) included.
CoreHistory coreHistory({
  required List<WorkoutRecord> workouts,
  required Catalog catalog,
  required int nowMs,
  required int tzOffsetMin,
}) {
  final tz = tzOffsetMin * 60000;
  int? first;
  int? lastCoreMs;
  String? lastEx;
  var sets = 0;
  final from = nowMs - coreWindowDays * msPerDay;
  for (final w in workouts) {
    if (first == null || w.startedAtMs < first) first = w.startedAtMs;
    var hadCore = false;
    String? exInWorkout;
    for (final s in w.sets) {
      if (!s.counts) continue;
      final e = catalog.exercise(s.exerciseId);
      if (e == null || !e.primary.any(coreMuscles.contains)) continue;
      hadCore = true;
      exInWorkout = s.exerciseId;
      if (w.startedAtMs >= from && w.startedAtMs <= nowMs) sets++;
    }
    if (hadCore && w.startedAtMs <= nowMs) {
      if (lastCoreMs == null || w.startedAtMs > lastCoreMs) {
        lastCoreMs = w.startedAtMs;
        lastEx = exInWorkout;
      }
    }
  }
  return CoreHistory(
    historyDays: first == null ? 0 : daysBetween(first, nowMs, tz),
    setsInWindow: sets,
    daysSinceLast: lastCoreMs == null
        ? null
        : daysBetween(lastCoreMs, nowMs, tz),
    lastExerciseId: lastEx,
  );
}

/// The core finisher for [plan], or null: not enough history, not a lifting
/// day, core is not low, no core lift fits the gym's kit, or the plan
/// already holds one. [build] makes the plan item for a lift (the engine's
/// `plannedAdd`; null for a lift it cannot plan, such as a timed one).
CoachSuggestion? coreFinisherSuggestion({
  required SessionPlan plan,
  required CoreHistory history,
  required Catalog catalog,
  required Set<String> kit,
  required PlannedItem? Function(String exerciseId) build,
}) {
  if (!history.enough) return null;
  if (!coachLiftTypes.contains(plan.typeId)) return null;
  if (history.setsInWindow >= coreLowSets) return null;
  final inPlan = {for (final i in plan.items) i.exerciseId};
  final candidates = [
    for (final e in catalog.plannable)
      if (e.primary.any(coreMuscles.contains) &&
          e.load != 'timed' &&
          e.load != 'distance' &&
          e.availableWith(kit) &&
          !inPlan.contains(e.id))
        e,
  ];
  if (candidates.isEmpty) return null;
  // The core lift he did last, when it fits; else the catalog's order.
  final ordered = [
    ...candidates.where((e) => e.id == history.lastExerciseId),
    ...candidates.where((e) => e.id != history.lastExerciseId),
  ];
  for (final e in ordered) {
    final item = build(e.id);
    if (item == null || item.sets.isEmpty) continue;
    final after = planWithAdded(plan, item);
    if (identical(after, plan)) continue;
    final add = after.estimatedMinutes - plan.estimatedMinutes;
    final why = history.setsInWindow == 0
        ? 'No direct core work in 3 weeks'
        : 'Only ${history.setsInWindow} core '
              '${history.setsInWindow == 1 ? 'set' : 'sets'} in 3 weeks'
              '${history.daysSinceLast == null ? '' : ', last ${_ago(history.daysSinceLast!)}'}';
    return CoachSuggestion(
      id: 'core_finisher',
      kind: CoachKind.coreFinisher,
      title:
          '${item.sets.length} x ${item.sets.first.reps} ${item.name} '
          'at the end, +$add min',
      why: why,
      evidence: const CoachEvidence(label: 'DIRECT CORE · 3 WEEKS', values: []),
      exerciseId: e.id,
      addMinutes: add,
    );
  }
  return null;
}

String _ago(int days) => days == 0
    ? 'today'
    : days == 1
    ? 'yesterday'
    : '$days days ago';

/// The lane that has run behind, or null. [weekly] is
/// `StrengthAnalysis.weekly` (oldest first, the last entry is the week still
/// going and is never judged). A week with no session is neither evidence nor
/// baseline (a holiday is not "legs behind"). [plan], when given, is the
/// lane's next plan, so the title can name the lift and its new set count.
/// [types] limits the lanes offered to those workout type ids (his rotation);
/// null = all three.
CoachSuggestion? laneBalanceSuggestion({
  required List<WeeklyStrength> weekly,
  SessionPlan? Function(String typeId)? planFor,
  Set<String>? types,
}) {
  if (weekly.length < 2) return null;
  final judged = [
    for (final w in weekly.sublist(0, weekly.length - 1))
      if (w.workouts > 0) w,
  ];
  final used = judged.length > laneJudgedWeeks
      ? judged.sublist(judged.length - laneJudgedWeeks)
      : judged;
  if (used.length < laneMinWeeks) return null;

  String? bestLane;
  var bestRatio = double.infinity;
  CoachEvidence? bestEvidence;
  for (final lane in balanceLanes) {
    // Only a lane he can be given a day of (his rotation).
    if (types != null && !types.contains(lane.toLowerCase())) continue;
    final values = <int>[];
    final peers = <double>[];
    var below = 0;
    for (final w in used) {
      final mine = w.hardSetsByLane[lane] ?? 0;
      final others = [
        for (final o in balanceLanes)
          if (o != lane) w.hardSetsByLane[o] ?? 0,
      ];
      final peer = others.fold<int>(0, (a, b) => a + b) / others.length;
      values.add(mine);
      peers.add(peer);
      if (peer >= lanePeerMinSets && mine * 100 <= peer * laneBehindPercent) {
        below++;
      }
    }
    if (below < laneBehindWeeksNeeded) continue;
    final peerAvg = peers.fold<double>(0, (a, b) => a + b) / peers.length;
    final mineAvg = values.fold<int>(0, (a, b) => a + b) / values.length;
    final ratio = peerAvg <= 0 ? 1.0 : mineAvg / peerAvg;
    if (ratio < bestRatio) {
      bestRatio = ratio;
      bestLane = lane;
      bestEvidence = CoachEvidence(
        label: '${lane.toUpperCase()} SETS · ${used.length} WEEKS',
        values: values,
        usual: peerAvg,
        weeksBelow: below,
      );
    }
  }
  if (bestLane == null || bestEvidence == null) return null;
  final typeId = bestLane.toLowerCase();
  final plan = planFor?.call(typeId);
  final target = plan == null ? null : _extraSetTarget(plan);
  final String title;
  if (target == null) {
    title = 'Add a set to your next $bestLane day';
  } else {
    final n = _working(target).length + 1;
    title = 'Add a ${_ordinal(n)} set to ${target.name}';
  }
  return CoachSuggestion(
    id: 'extra_set:$typeId',
    kind: CoachKind.extraSet,
    title: title,
    why:
        '$bestLane ran behind the other lanes in '
        '${bestEvidence.weeksBelow} of ${used.length} weeks',
    evidence: bestEvidence,
    typeId: typeId,
  );
}

String _ordinal(int n) => switch (n) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${n}th',
};

List<PlannedSet> _working(PlannedItem i) => [
  for (final s in i.sets)
    if (!s.warmup) s,
];

/// The lift an extra set goes on: the first with a working set and no timed
/// block (a plan's lead lift).
PlannedItem? _extraSetTarget(SessionPlan plan, [Set<String> skip = const {}]) {
  for (final i in plan.items) {
    if (skip.contains(i.exerciseId)) continue;
    if (i.unit != LoadUnit.timed && _working(i).isNotEmpty) return i;
  }
  return null;
}

/// [plan] without the extra set [planWithExtraSet] added: the last working
/// set of [exerciseId] (default: the lead lift) goes, if that lift keeps at
/// least one. Otherwise the
/// plan is returned as it is (same object).
SessionPlan planWithoutExtraSet(
  SessionPlan plan, {
  String? exerciseId,
  Set<String> skip = const {},
}) {
  final t = exerciseId == null
      ? _extraSetTarget(plan, skip)
      : plan.items.where((i) => i.exerciseId == exerciseId).firstOrNull;
  if (t == null || _working(t).length < 2) return plan;
  final at = plan.items.indexWhere((i) => i.exerciseId == t.exerciseId);
  final drop = t.sets.lastIndexWhere((x) => !x.warmup);
  final shrunk = PlannedItem(
    exerciseId: t.exerciseId,
    name: t.name,
    unit: t.unit,
    sets: [...t.sets]..removeAt(drop),
    repLo: t.repLo,
    repHi: t.repHi,
    restS: t.restS,
    reason: t.reason,
    primary: t.primary,
    loadFromStartingWeight: t.loadFromStartingWeight,
    openReps: t.openReps,
  );
  final items = [...plan.items]..[at] = shrunk;
  return SessionPlan(
    gymId: plan.gymId,
    typeId: plan.typeId,
    muscles: plan.muscles,
    items: items,
    uncovered: plan.uncovered,
    estimatedMinutes: planMinutes(items),
    timeCapped: plan.timeCapped,
  );
}

/// [plan] with one more working set on its lead lift (a copy of that lift's
/// last working set). A plan with no such lift is returned as it is (same
/// object). [skip]: lifts he added himself, which are never the lead lift.
SessionPlan planWithExtraSet(SessionPlan plan, {Set<String> skip = const {}}) {
  final t = _extraSetTarget(plan, skip);
  if (t == null) return plan;
  final at = plan.items.indexWhere((i) => i.exerciseId == t.exerciseId);
  final last = _working(t).last;
  final grown = PlannedItem(
    exerciseId: t.exerciseId,
    name: t.name,
    unit: t.unit,
    sets: [
      ...t.sets,
      PlannedSet(loadG: last.loadG, reps: last.reps),
    ],
    repLo: t.repLo,
    repHi: t.repHi,
    restS: t.restS,
    reason: t.reason,
    primary: t.primary,
    loadFromStartingWeight: t.loadFromStartingWeight,
    openReps: t.openReps,
  );
  final items = [...plan.items]..[at] = grown;
  return SessionPlan(
    gymId: plan.gymId,
    typeId: plan.typeId,
    muscles: plan.muscles,
    items: items,
    uncovered: plan.uncovered,
    estimatedMinutes: planMinutes(items),
    timeCapped: plan.timeCapped,
  );
}

/// One proposal he accepted, waiting for its session.
class CoachEdit {
  const CoachEdit({
    required this.id,
    required this.kind,
    required this.atMs,
    this.typeId,
    this.exerciseId,
  });

  final String id;
  final CoachKind kind;

  /// When he accepted it.
  final int atMs;
  final String? typeId;
  final String? exerciseId;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'at_ms': atMs,
    if (typeId != null) 'type_id': typeId,
    if (exerciseId != null) 'exercise_id': exerciseId,
  };

  static CoachEdit? tryFromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final kind = j['kind'];
    final at = j['at_ms'];
    if (id is! String || kind is! String || at is! int) return null;
    final k = CoachKind.values.where((v) => v.name == kind).firstOrNull;
    if (k == null) return null;
    final t = j['type_id'];
    final x = j['exercise_id'];
    return CoachEdit(
      id: id,
      kind: k,
      atMs: at,
      typeId: t is String ? t : null,
      exerciseId: x is String ? x : null,
    );
  }
}

/// What the coach remembers: accepted edits, and which proposals were put
/// aside today. Immutable; every change returns a new state.
class CoachState {
  const CoachState({
    this.accepted = const [],
    this.dismissedDay = const {},
    this.chipDay,
  });

  static const CoachState empty = CoachState();

  final List<CoachEdit> accepted;

  /// Proposal id -> local day index it was put aside (Skip, Not now, Undo).
  final Map<String, int> dismissedDay;

  /// The local day a proposal was last answered: Today shows at most one
  /// chip a day.
  final int? chipDay;

  /// Put aside today (or taken back today): not shown again until tomorrow.
  bool hiddenToday(String id, int day) => dismissedDay[id] == day;

  /// No new Today chip once one was answered today. One stamp for both
  /// places on purpose: an answer on Progress also counts as the day's one
  /// prompt (the coach speaks once a day, wherever he is).
  bool chipSpentToday(int day) => chipDay == day;

  /// True when [id] is accepted and not yet used.
  bool isAccepted(String id) => accepted.any((e) => e.id == id);

  CoachState accept(
    CoachSuggestion s, {
    required int nowMs,
    required int day,
  }) => CoachState(
    accepted: [
      for (final e in accepted)
        if (e.id != s.id) e,
      CoachEdit(
        id: s.id,
        kind: s.kind,
        atMs: nowMs,
        typeId: s.typeId,
        exerciseId: s.exerciseId,
      ),
    ],
    dismissedDay: dismissedDay,
    chipDay: day,
  );

  /// Takes an accepted edit back. It does not come back today.
  CoachState undo(String id, {required int day}) => CoachState(
    accepted: [
      for (final e in accepted)
        if (e.id != id) e,
    ],
    dismissedDay: {...dismissedDay, id: day},
    chipDay: day,
  );

  CoachState dismiss(String id, {required int day}) => CoachState(
    accepted: accepted,
    dismissedDay: {...dismissedDay, id: day},
    chipDay: day,
  );

  /// Drops edits already used by a session that started after he accepted
  /// them, edits older than [coachEditDays], and dismissals from earlier
  /// days. A finisher is used by a lifting session (push/pull/legs, the types
  /// it is added to) or any session that held its lift; an Engine or mixed
  /// session never got it, so it stays. An extra set is used by a session of
  /// its type.
  CoachState pruned({
    required List<WorkoutRecord> workouts,
    required int day,
    required int nowMs,
  }) {
    bool used(CoachEdit e) => workouts.any((w) {
      if (w.startedAtMs < e.atMs) return false;
      if (e.kind == CoachKind.extraSet) return w.typeId == e.typeId;
      return coachLiftTypes.contains(w.typeId) ||
          w.sets.any((x) => x.exerciseId == e.exerciseId);
    });
    bool lapsed(CoachEdit e) => nowMs - e.atMs > coachEditDays * msPerDay;
    return CoachState(
      accepted: [
        for (final e in accepted)
          if (!used(e) && !lapsed(e)) e,
      ],
      dismissedDay: {
        for (final d in dismissedDay.entries)
          if (d.value == day) d.key: d.value,
      },
      chipDay: chipDay == day ? chipDay : null,
    );
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'accepted': [for (final e in accepted) e.toJson()],
    'dismissed': dismissedDay,
    if (chipDay != null) 'chip_day': chipDay,
  };

  /// An unreadable or missing value is the empty state (the coach forgets;
  /// it never throws on a bad file).
  factory CoachState.fromJson(Object? j) {
    if (j is! Map) return empty;
    final acc = <CoachEdit>[];
    final a = j['accepted'];
    if (a is List) {
      for (final x in a) {
        final e = CoachEdit.tryFromJson(x);
        if (e != null) acc.add(e);
      }
    }
    final dis = <String, int>{};
    final d = j['dismissed'];
    if (d is Map) {
      for (final e in d.entries) {
        if (e.key is String && e.value is int) {
          dis[e.key as String] = e.value as int;
        }
      }
    }
    final c = j['chip_day'];
    return CoachState(
      accepted: acc,
      dismissedDay: dis,
      chipDay: c is int ? c : null,
    );
  }
}

/// The stored coach state, or empty.
CoachState loadCoach(HistoryStore store) {
  final raw = store.setting(coachSettingKey);
  if (raw == null) return CoachState.empty;
  try {
    return CoachState.fromJson(jsonDecode(raw));
  } on FormatException {
    return CoachState.empty;
  }
}

void saveCoach(HistoryStore store, CoachState s) =>
    store.saveSetting(coachSettingKey, jsonEncode(s.toJson()));

/// [plan] with every accepted edit that belongs to it: a finisher goes on a
/// lifting plan (at the end), an extra set on the plan of its type. [build]
/// makes the item for a finisher lift. An edit that cannot apply (lift gone
/// from the catalog, already in the plan) is skipped; the plan is never
/// changed by anything that was not accepted.
SessionPlan applyCoachEdits(
  SessionPlan plan,
  List<CoachEdit> edits, {
  required PlannedItem? Function(String exerciseId) build,
  Set<String> kept = const {},
}) {
  var p = plan;
  for (final e in edits) {
    switch (e.kind) {
      case CoachKind.coreFinisher:
        final lift = e.exerciseId;
        if (lift != null && coachLiftTypes.contains(p.typeId)) {
          final item = build(lift);
          if (item != null) {
            p = planWithAdded(p, item);
          }
        }
      case CoachKind.extraSet:
        if (e.typeId != null && e.typeId == p.typeId) {
          p = planWithExtraSet(p, skip: kept);
        }
    }
  }
  return p;
}

/// The local day index of [nowMs] (for [CoachState] day stamps).
int coachDay(int nowMs, int tzOffsetMin) =>
    localDayIndex(nowMs, tzOffsetMin * 60000);
