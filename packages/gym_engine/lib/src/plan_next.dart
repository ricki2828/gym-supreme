/// Rest-screen planner (F2/F8): which lifts could go in next, and the item
/// to put in the session. Types only; the logic is GymEngine.planNextCandidates
/// and GymEngine.plannedAdd.
library;

import 'api.dart';

/// Which muscles the planner may offer.
enum PlanScope {
  /// The session's own muscles ([SessionSnapshot.muscles]).
  todays,

  /// Today's muscles first, then any lift whose primary muscles are not
  /// resting (trained 48 h or more ago, or never).
  anyRested,

  /// Everything the gym can do, resting muscles included. The rest screen
  /// uses it so a lift that is "not today" is still listed, with its reason.
  all,
}

/// Where the rest screen files a lift (U1/U2). Pure rules in
/// [classifyPlanCandidate].
enum PlanGroup {
  /// Still has sets to do in the session.
  inPlan,

  /// Not in the plan, kit free, shares a primary muscle with a lift still
  /// to do, and that muscle is fine to train.
  goodSwap,

  /// A primary muscle is resting, or already did its share today.
  notToday,

  /// Everything else (collapsed in the UI).
  more,
}

/// Hard sets of one muscle in one session after which the planner calls it
/// done for today. The engine had no per-session cap before (the only
/// number is [hardSetThreshold], the bar for "trained hard"), so this is
/// new and tunable.
const int muscleSessionSetCap = 6;

/// A lift still to do in the session with nothing logged: the only kind a
/// swap can replace (Session.swap).
class PlanRemaining {
  const PlanRemaining(this.exerciseId, this.name, this.primary);
  final String exerciseId;
  final String name;
  final List<String> primary;
}

/// The planner's verdict on one lift.
class PlanClass {
  const PlanClass(
    this.group, {
    this.reason,
    this.replacesExerciseId,
    this.replacesName,
  });
  final PlanGroup group;

  /// The subline: why it is a swap or why it is not today. Null otherwise.
  final String? reason;

  /// For [PlanGroup.goodSwap], the lift it would replace.
  final String? replacesExerciseId;

  /// Its name, for the confirmation line.
  final String? replacesName;
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _cap1(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Pure rules, in this order:
/// 1. in the plan (sets still to do) -> [PlanGroup.inPlan];
/// 2. a primary muscle is resting ([restingLastMs]: muscle id -> end of the
///    workout that trained it, resting muscles only), or already did
///    [cap] hard sets today ([hardSetsToday]) -> [PlanGroup.notToday], with
///    the reason; resting is checked first, muscles in [primary] order;
/// 3. shares a primary muscle with a [remaining] lift -> [PlanGroup.goodSwap]
///    replacing the one it shares most with (first on a tie);
/// 4. else [PlanGroup.more].
PlanClass classifyPlanCandidate({
  required bool inPlan,
  required List<String> primary,
  required Map<String, String> muscleNames,
  required Map<String, int> restingLastMs,
  required Map<String, int> hardSetsToday,
  required List<PlanRemaining> remaining,
  required int tzOffsetMin,
  int restingMs = 48 * 3600 * 1000,
  int cap = muscleSessionSetCap,
}) {
  if (inPlan) return const PlanClass(PlanGroup.inPlan);
  String name(String m) => _cap1(muscleNames[m] ?? m);
  String day(int ms) =>
      _days[DateTime.fromMillisecondsSinceEpoch(
            ms + tzOffsetMin * 60000,
            isUtc: true,
          ).weekday -
          1];
  for (final m in primary) {
    final last = restingLastMs[m];
    if (last == null) continue;
    final at = DateTime.fromMillisecondsSinceEpoch(
      last + tzOffsetMin * 60000,
      isUtc: true,
    );
    final hhmm =
        '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
    return PlanClass(
      PlanGroup.notToday,
      reason:
          '${name(m)} trained ${day(last)} $hhmm, '
          'resting until ${day(last + restingMs)}',
    );
  }
  for (final m in primary) {
    final n = hardSetsToday[m] ?? 0;
    if (n >= cap) {
      return PlanClass(
        PlanGroup.notToday,
        reason: '${name(m)} already did $n hard sets today',
      );
    }
  }
  PlanRemaining? best;
  var bestShared = 0;
  for (final r in remaining) {
    final shared = r.primary.where(primary.contains).length;
    if (shared > bestShared) {
      best = r;
      bestShared = shared;
    }
  }
  if (best == null) return const PlanClass(PlanGroup.more);
  final shared = [
    for (final m in primary)
      if (best.primary.contains(m)) name(m),
  ];
  return PlanClass(
    PlanGroup.goodSwap,
    reason: '${shared.join(' · ')} · instead of ${best.name}',
    replacesExerciseId: best.exerciseId,
    replacesName: best.name,
  );
}

class PlanNextFilter {
  const PlanNextFilter({
    this.equipment = const {},
    this.scope = PlanScope.todays,
    this.includePlanned = false,
    this.limit = 15,
  });

  /// Taxonomy equipment ids, any of: a lift passes when one of its usable
  /// equipment sets includes one of them (`bodyweight` also matches plain
  /// bodyweight lifts). Empty = no equipment filter.
  final Set<String> equipment;
  final PlanScope scope;

  /// Also list lifts already in the session (flagged), done or still to do.
  final bool includePlanned;

  /// At most this many (the sheet shows 8-15).
  final int limit;
}

/// One lift the planner offers.
class PlanCandidate {
  const PlanCandidate({
    required this.exerciseId,
    required this.name,
    required this.primary,
    required this.unit,
    required this.equipment,
    required this.todaysMuscle,
    required this.inPlan,
    required this.done,
    this.last,
    this.lastLine,
    this.group = PlanGroup.more,
    this.reason,
    this.replacesExerciseId,
    this.replacesName,
  });

  final String exerciseId;
  final String name;
  final List<String> primary;
  final LoadUnit unit;

  /// Names of the kit this lift uses at the gym ("Dumbbells + Flat bench").
  final String equipment;

  /// Trains one of the session's muscles.
  final bool todaysMuscle;

  /// Still has sets to do in the session.
  final bool inPlan;

  /// Has sets logged in the session and none left.
  final bool done;

  /// Last time at this gym; null = never ("New").
  final LastTime? last;

  /// Plain "3 × 10 · 18 kg each hand", null when [last] is null.
  final String? lastLine;

  /// Which rest-screen group it belongs to (see [classifyPlanCandidate]).
  final PlanGroup group;

  /// Subline for good swaps and not-today lifts; null otherwise.
  final String? reason;

  /// For a good swap, the in-plan lift it would replace.
  final String? replacesExerciseId;

  /// Its name, for the confirmation line.
  final String? replacesName;
}

/// What goes into the session for one lift: the prescription (as suggest
/// would: progression from last time, else starting weight, else none) and
/// the snapshot load kind to record.
class PlannedAdd {
  const PlannedAdd(this.item, this.loadKind);
  final PlannedItem item;
  final String loadKind;
}
