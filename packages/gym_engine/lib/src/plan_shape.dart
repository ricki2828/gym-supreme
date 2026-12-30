/// Shaping a plan before Start (F9): swap, remove or add a lift on a
/// [SessionPlan] as pure functions. The plan stays an ordinary plan, so
/// `Session.start` starts exactly what was shaped. The minutes estimate is
/// recomputed with the same arithmetic suggest uses (work + rest per set).
library;

import 'api.dart';
import 'engine.dart' show workSecondsPerSet, warmupSecondsPerSet;

/// Minutes for [items], rounded up, as suggest estimates them.
int planMinutes(List<PlannedItem> items) {
  var t = 0;
  for (final i in items) {
    for (final s in i.sets) {
      t += s.warmup ? warmupSecondsPerSet : workSecondsPerSet + i.restS;
    }
  }
  return (t / 60).ceil();
}

SessionPlan _with(SessionPlan p, List<PlannedItem> items) => SessionPlan(
  gymId: p.gymId,
  typeId: p.typeId,
  muscles: p.muscles,
  items: items,
  uncovered: p.uncovered,
  estimatedMinutes: planMinutes(items),
  timeCapped: p.timeCapped,
);

/// [plan] with [items] in place of its lifts.
SessionPlan planWithItems(SessionPlan plan, List<PlannedItem> items) =>
    _with(plan, items);

/// [plan] without [exerciseId]. The last lift stays (a plan needs one); an
/// unknown id leaves the plan as it is (same object).
SessionPlan planWithout(SessionPlan plan, String exerciseId) {
  if (plan.items.length <= 1) return plan;
  final i = plan.items.indexWhere((x) => x.exerciseId == exerciseId);
  if (i < 0) return plan;
  return _with(plan, [...plan.items]..removeAt(i));
}

/// [plan] with [exerciseId] replaced by [add] in the same place. The new
/// lift keeps the replaced lift's set count and rest (its own reps, load and
/// rep range come from [add]); a lift already in the plan, or an unknown id,
/// leaves the plan as it is.
SessionPlan planWithSwap(SessionPlan plan, String exerciseId, PlannedItem add) {
  final i = plan.items.indexWhere((x) => x.exerciseId == exerciseId);
  if (i < 0 || plan.items.any((x) => x.exerciseId == add.exerciseId)) {
    return plan;
  }
  final old = plan.items[i];
  final n = old.sets.where((s) => !s.warmup).length;
  final base = add.sets.where((s) => !s.warmup).toList();
  final sets = [
    for (var k = 0; k < (n == 0 ? base.length : n); k++)
      base.isEmpty
          ? const PlannedSet(loadG: null, reps: 10)
          : base[k < base.length ? k : base.length - 1],
  ];
  final swapped = PlannedItem(
    exerciseId: add.exerciseId,
    name: add.name,
    unit: add.unit,
    sets: sets,
    repLo: add.repLo,
    repHi: add.repHi,
    restS: old.restS,
    reason: 'Swapped in for ${old.name}.',
    primary: add.primary,
    loadFromStartingWeight: add.loadFromStartingWeight,
    openReps: add.openReps,
  );
  return _with(plan, [...plan.items]..[i] = swapped);
}

/// [plan] with [add] at the end. A lift already in the plan leaves it as it
/// is (same object).
SessionPlan planWithAdded(SessionPlan plan, PlannedItem add) =>
    plan.items.any((x) => x.exerciseId == add.exerciseId)
    ? plan
    : _with(plan, [...plan.items, add]);

/// [plan] with item [from] moved to final index [to]. Out-of-range or equal
/// indexes leave the plan as it is (same object).
SessionPlan planWithReorder(SessionPlan plan, int from, int to) {
  final n = plan.items.length;
  if (from < 0 || from >= n || to < 0 || to >= n || from == to) return plan;
  final items = [...plan.items];
  items.insert(to, items.removeAt(from));
  return _with(plan, items);
}
