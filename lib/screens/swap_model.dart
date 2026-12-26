import 'package:gym_engine/gym_engine.dart' as eng;

import 'engine_adapter.dart';
import 'progress_model.dart' show dateLabel, liftTargetOf, todayIso;
import 'view_models.dart';

/// Where an offered weight comes from. There is no conversion from one lift
/// to another: nothing in the app says what 18 kg dumbbells are worth on a
/// machine, so a lift he has never logged gets no weight.
enum SwapBasis {
  /// His last session of the lift at this gym, by the engine's own plan.
  here,

  /// His last session of it at another gym (dumbbells and bars only).
  elsewhere,

  /// The starting weight he typed for it.
  typed,

  /// Bodyweight: no weight to give.
  bodyweight,

  /// No logged set and no typed weight.
  none,
}

/// One lift he can swap to, with the sets he would get.
class SwapOffer {
  const SwapOffer({
    required this.item,
    required this.kit,
    required this.covers,
    required this.skips,
    required this.basis,
    required this.note,
  });
  final eng.PlannedItem item;

  /// "Dumbbells, Flat bench"; "No equipment".
  final String kit;

  /// Muscle names of the lift being replaced: worked by this one, and not.
  final List<String> covers;
  final List<String> skips;
  final SwapBasis basis;

  /// Why this weight, or why none.
  final String note;

  /// The weight is a guess for this gym, not a next step from sets done here.
  bool get estimate =>
      item.sets.first.loadG != null &&
      (basis == SwapBasis.elsewhere || basis == SwapBasis.typed);

  /// "3 × 10", "3 × 9-10".
  String get work => _work([for (final s in item.sets) s.reps]);

  /// "18 kg each hand"; null without a weight.
  String? get load => item.sets.first.loadG == null
      ? null
      : loadLabel(item.sets.first.loadG, unitOf(item.unit));
}

String _work(List<int> reps) {
  final lo = reps.reduce((a, b) => a < b ? a : b);
  final hi = reps.reduce((a, b) => a > b ? a : b);
  return '${reps.length} × ${lo == hi ? '$hi' : '$lo-$hi'}';
}

/// The swap screen for one lift.
class SwapView {
  const SwapView({
    required this.type,
    required this.gymName,
    required this.replacing,
    required this.targets,
    required this.offers,
  });
  final WorkoutType? type;
  final String gymName;
  final PlanItem replacing;
  final List<String> targets;

  /// Best first.
  final List<SwapOffer> offers;
}

/// What can replace exercise [index] of [s], with a weight for each where he
/// has one of his own.
SwapView swapViewOf({
  required eng.GymApi engine,
  required eng.Catalog catalog,
  required eng.SessionSnapshot s,
  required int index,
  required int nowMs,
  required int tzOffsetMin,
}) {
  final ex = s.exercises[index];
  final cur = catalog.exercise(ex.exerciseId);
  final gym = engine.gym(s.gymId);
  final kit = gym?.equipmentIds ?? const <String>{};
  final names = {for (final m in catalog.muscles) m.id: m.name};
  String muscle(String id) => names[id] ?? id;
  return SwapView(
    type: workoutTypeOf(s.typeId),
    gymName: gym?.name ?? '',
    replacing: queueItemOf(ex),
    targets: [
      if (cur != null)
        for (final m in eng.musclesOf(cur)) muscle(m),
    ],
    offers: [
      if (cur != null)
        for (final e in swapCandidates(catalog, s, ex.exerciseId, kit))
          () {
            final skips = eng.skippedMuscles(cur, e);
            final (item, basis, note) = _planned(
              engine,
              e,
              ex,
              s.gymId,
              nowMs,
              tzOffsetMin,
            );
            return SwapOffer(
              item: item,
              basis: basis,
              note: note,
              kit: _kitLabel(catalog, e, kit),
              covers: [
                for (final m in eng.musclesOf(cur))
                  if (!skips.contains(m)) muscle(m),
              ],
              skips: [for (final m in skips) muscle(m)],
            );
          }(),
    ],
  );
}

/// The sets [newId] gets in the place of [replaceId]: the same as on the swap
/// screen, for the planner's "Swap in". Null for a lift that is not there.
eng.PlannedItem? swapPlanOf({
  required eng.GymApi engine,
  required eng.Catalog catalog,
  required eng.SessionSnapshot s,
  required String replaceId,
  required String newId,
  required int nowMs,
  required int tzOffsetMin,
}) {
  final e = catalog.exercise(newId);
  final i = s.exercises.indexWhere(
    (x) => x.exerciseId == replaceId && !x.anyLogged,
  );
  if (e == null || i < 0) return null;
  return _planned(engine, e, s.exercises[i], s.gymId, nowMs, tzOffsetMin).$1;
}

String _kitLabel(eng.Catalog catalog, eng.Exercise e, Set<String> kit) {
  final have = {...kit, eng.bodyweight};
  final used = e.equipmentSets.where(have.containsAll).firstOrNull ?? const {};
  final names = [
    for (final id in used)
      if (id != eng.bodyweight) catalog.equipmentById(id)?.name ?? id,
  ];
  return names.isEmpty ? 'No equipment' : names.join(', ');
}

(eng.PlannedItem, SwapBasis, String) _planned(
  eng.GymApi engine,
  eng.Exercise e,
  eng.SnapshotExercise replacing,
  String gymId,
  int nowMs,
  int tzOffsetMin,
) {
  String day(int ms) =>
      dateLabel(todayIso(ms, tzOffsetMin), today: todayIso(nowMs, tzOffsetMin));
  final bodyweight = eng.setUnitOfKind(e.load) == eng.SetUnit.bodyweight;

  // 1. Logged here: what the engine would plan next for it.
  final last = engine.lastTime(gymId: gymId, exerciseId: e.id);
  final plan = last == null || last.sets.isEmpty
      ? null
      : engine.plannedAdd(gymId: gymId, exerciseId: e.id);
  final target = liftTargetOf(
    plan: plan,
    last: last,
    nowMs: nowMs,
    tzOffsetMin: tzOffsetMin,
  );
  if (plan != null && target != null) {
    return (
      swapItem(e, replacing, plan: plan.item),
      SwapBasis.here,
      target.reason,
    );
  }
  if (bodyweight) {
    return (
      swapItem(e, replacing),
      SwapBasis.bodyweight,
      'You have no logged set of it here.',
    );
  }

  final steps = engine.loadSteps(gymId: gymId, exerciseId: e.id);
  // 2. Logged at another gym. A machine's stack means nothing elsewhere.
  if (e.load != 'stack') {
    (eng.LastTime, String)? best;
    for (final g in engine.gyms()) {
      if (g.id == gymId) continue;
      final t = engine.lastTime(gymId: g.id, exerciseId: e.id);
      if (t == null || t.sets.isEmpty) continue;
      if (best == null || t.atMs > best.$1.atMs) best = (t, g.name);
    }
    final set = best?.$1.sets.last;
    final did = set?.loadG;
    if (best != null && set != null && did != null && did > 0 && set.reps > 0) {
      final fits = [
        for (final l in steps.loadsG)
          if (l <= did) l,
      ];
      // Nothing this light here: no guess above what he has done.
      if (fits.isNotEmpty) {
        final use = fits.last;
        final unit = eng.setUnitOfKind(e.load);
        return (
          swapItem(e, replacing, startLoadG: use, maxReps: set.reps),
          SwapBasis.elsewhere,
          'You did ${eng.formatSet(reps: set.reps, loadG: did, unit: unit)} at '
              '${best.$2} on ${day(best.$1.atMs)}.'
              '${use == did ? '' : ' The nearest weight here is ${eng.formatSet(loadG: use, unit: eng.SetUnit.kg)}.'}',
        );
      }
    }
  }

  // 3. A starting weight he typed.
  final typed = engine.startingLoad(gymId: gymId, exerciseId: e.id);
  if (typed != null) {
    return (
      swapItem(e, replacing, startLoadG: typed, steps: steps),
      SwapBasis.typed,
      'From the starting weight you set for it.',
    );
  }
  return (
    swapItem(e, replacing),
    SwapBasis.none,
    'No weight yet: you have not logged it here. Pick one you can lift with '
        'clean reps.',
  );
}
