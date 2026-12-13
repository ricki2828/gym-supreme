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
  return const CoreHistory(
    historyDays: 0,
    setsInWindow: 0,
    daysSinceLast: null,
    lastExerciseId: null,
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
CoachSuggestion? laneBalanceSuggestion({
  required List<WeeklyStrength> weekly,
  SessionPlan? Function(String typeId)? planFor,
}) {
  return null;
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
PlannedItem? _extraSetTarget(SessionPlan plan) {
  for (final i in plan.items) {
    if (i.unit != LoadUnit.timed && _working(i).isNotEmpty) return i;
  }
  return null;
}

/// [plan] with one more working set on its lead lift (a copy of that lift's
/// last working set). A plan with no such lift is returned as it is (same
/// object).
SessionPlan planWithExtraSet(SessionPlan plan) {
  return plan;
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

  /// No new Today chip once one was answered today.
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
  /// them (a finisher: any session; an extra set: a session of its type),
  /// and dismissals from earlier days.
  CoachState pruned({required List<WorkoutRecord> workouts, required int day}) {
    bool used(CoachEdit e) => workouts.any(
      (w) =>
          w.startedAtMs >= e.atMs && (e.typeId == null || w.typeId == e.typeId),
    );
    return CoachState(
      accepted: [
        for (final e in accepted)
          if (!used(e)) e,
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
        if (e.key is String && e.value is int)
          dis[e.key as String] = e.value as int;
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
}) {
  return plan;
}

/// The local day index of [nowMs] (for [CoachState] day stamps).
int coachDay(int nowMs, int tzOffsetMin) =>
    localDayIndex(nowMs, tzOffsetMin * 60000);
