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
}

/// What goes into the session for one lift: the prescription (as suggest
/// would: progression from last time, else starting weight, else none) and
/// the snapshot load kind to record.
class PlannedAdd {
  const PlannedAdd(this.item, this.loadKind);
  final PlannedItem item;
  final String loadKind;
}
