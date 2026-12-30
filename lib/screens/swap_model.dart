import 'package:gym_engine/gym_engine.dart' as eng;

import '../widgets/exercise_demo/exercise_demo_catalog.dart';
import '../widgets/exercise_demo/exercise_demo_repository.dart';
import 'engine_adapter.dart';
import 'progress_model.dart'
    show
        TypoHold,
        dateLabel,
        flagsInForce,
        liftTargetOf,
        loadConfirmed,
        loadIgnored,
        todayIso,
        typoHoldsOf;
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

  /// The session it would come from holds a likely typo: no weight.
  held,
}

/// The typo guard's answer per lift and workout, the same one the lift page
/// uses. Reads the history once, and only the lifts it is asked about.
class TypoGuard {
  TypoGuard({required this.store, required this.catalog, required this.nowMs});
  final eng.HistoryStore? store;
  final eng.Catalog catalog;
  final int nowMs;

  late final List<eng.WorkoutRecord> _all = store?.workouts() ?? const [];
  late final Set<String> _confirmed = flagsInForce(loadConfirmed(store), _all);
  late final Set<String> _ignored = flagsInForce(loadIgnored(store), _all);
  final _holds = <String, Map<String, TypoHold>>{};

  TypoHold of(String exerciseId, String workoutUuid) =>
      _holds.putIfAbsent(
        exerciseId,
        () => typoHoldsOf(
          eng.StrengthAnalysis(
            workouts: eng.liftHistory(_all, exerciseId),
            catalog: catalog,
            nowMs: nowMs,
            confirmedSetIds: _confirmed,
          ).rejectedSets(exerciseId: exerciseId),
          _ignored,
        ),
      )[workoutUuid] ??
      TypoHold.none;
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
    this.demo,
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

  /// Optional lazy-loadable form demo & muscle metadata from the live catalog.
  final ExerciseDemoInfo? demo;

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

  /// How "X swapped in for Y" ends: ": 14 kg each hand, an estimate.", or why
  /// there is no weight.
  String get said => load != null
      ? ': $load${estimate ? ', an estimate' : ''}.'
      : item.unit == eng.LoadUnit.bodyweight
      ? '.'
      : basis == SwapBasis.held
      ? '. $note'
      : ': no weight yet.';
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
    this.replacingDemo,
  });
  final WorkoutType? type;
  final String gymName;
  final PlanItem replacing;
  final List<String> targets;

  /// Best first.
  final List<SwapOffer> offers;

  /// Optional form demo metadata for the exercise being replaced.
  final ExerciseDemoInfo? replacingDemo;
}

/// What can replace exercise [index] of [s], with a weight for each where he
/// has one of his own.
SwapView swapViewOf({
  required eng.GymApi engine,
  required eng.Catalog catalog,
  required eng.SessionSnapshot s,
  required int index,
  required TypoGuard guard,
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
    replacingDemo: cur == null ? null : exerciseDemoInfoOf(catalog, cur),
    targets: [
      if (cur != null)
        for (final m in eng.musclesOf(cur)) muscle(m),
    ],
    offers: [
      if (cur != null)
        for (final e in swapCandidates(catalog, s, ex.exerciseId, kit))
          _offer(engine, catalog, s, ex, e, guard, nowMs, tzOffsetMin),
    ],
  );
}

/// What can replace exercise [index] of [plan] before a workout starts, using
/// the exact same rules, weight basis and form demos as the live swap sheet.
SwapView swapViewForPlan({
  required eng.GymApi engine,
  required eng.Catalog catalog,
  required eng.SessionPlan plan,
  required int index,
  required TypoGuard guard,
  required int nowMs,
  required int tzOffsetMin,
}) {
  final loadKinds = <String, String>{
    for (final i in plan.items)
      if (i.unit == eng.LoadUnit.kg &&
          engine.barSetup(gymId: plan.gymId, exerciseId: i.exerciseId) != null)
        i.exerciseId: 'barbell',
  };
  final transient = eng.Session.start(
    plan,
    loadKinds: loadKinds,
    nowMs: nowMs,
    tzOffsetMin: tzOffsetMin,
  );
  return swapViewOf(
    engine: engine,
    catalog: catalog,
    s: transient,
    index: index,
    guard: guard,
    nowMs: nowMs,
    tzOffsetMin: tzOffsetMin,
  );
}

/// What [newId] gets in the place of [replaceId]: the same offer as on the
/// swap screen, for the planner's "Swap in". Null for a lift that is not
/// there.
SwapOffer? swapOfferOf({
  required eng.GymApi engine,
  required eng.Catalog catalog,
  required eng.SessionSnapshot s,
  required String replaceId,
  required String newId,
  required TypoGuard guard,
  required int nowMs,
  required int tzOffsetMin,
}) {
  final e = catalog.exercise(newId);
  final ex = s.exercises
      .where((x) => x.exerciseId == replaceId && !x.anyLogged)
      .firstOrNull;
  if (e == null || ex == null) return null;
  return _offer(engine, catalog, s, ex, e, guard, nowMs, tzOffsetMin);
}

SwapOffer _offer(
  eng.GymApi engine,
  eng.Catalog catalog,
  eng.SessionSnapshot s,
  eng.SnapshotExercise ex,
  eng.Exercise e,
  TypoGuard guard,
  int nowMs,
  int tzOffsetMin,
) {
  final names = {for (final m in catalog.muscles) m.id: m.name};
  String muscle(String id) => names[id] ?? id;
  final cur = catalog.exercise(ex.exerciseId);
  final skips = cur == null ? const <String>[] : eng.skippedMuscles(cur, e);
  final (item, basis, note) = _planned(
    engine,
    e,
    ex,
    s.gymId,
    guard,
    nowMs,
    tzOffsetMin,
  );
  return SwapOffer(
    item: item,
    basis: basis,
    note: note,
    demo: exerciseDemoInfoOf(catalog, e),
    kit: _kitLabel(
      catalog,
      e,
      engine.gym(s.gymId)?.equipmentIds ?? const <String>{},
    ),
    covers: [
      if (cur != null)
        for (final m in eng.musclesOf(cur))
          if (!skips.contains(m)) muscle(m),
    ],
    skips: [for (final m in skips) muscle(m)],
  );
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
  TypoGuard guard,
  int nowMs,
  int tzOffsetMin,
) {
  String day(int ms) =>
      dateLabel(todayIso(ms, tzOffsetMin), today: todayIso(nowMs, tzOffsetMin));
  final bodyweight = eng.setUnitOfKind(e.load) == eng.SetUnit.bodyweight;

  // A session with a likely typo in it gives no weight, and nothing else
  // steps in for it: the lift page holds the same session back.
  (eng.PlannedItem, SwapBasis, String)? held(eng.LastTime t, [String? where]) {
    final hold = guard.of(e.id, t.workoutUuid);
    if (hold == TypoHold.none) return null;
    final from = '${where == null ? '' : 'at $where '}on ${day(t.atMs)}';
    return (
      swapItem(e, replacing),
      SwapBasis.held,
      hold == TypoHold.toCheck
          ? 'No weight: a set $from is left out as a likely typo. Check it on '
                'Progress.'
          : 'No weight: you chose Ignore for a set $from, so that session is '
                'not used.',
    );
  }

  // 1. Logged here: what the engine would plan next for it.
  final last = engine.lastTime(gymId: gymId, exerciseId: e.id);
  if (last != null && last.sets.isNotEmpty) {
    if (held(last) case final h?) return h;
  }
  final plan = last == null || last.sets.isEmpty
      ? null
      : engine.plannedAdd(gymId: gymId, exerciseId: e.id);
  final target = liftTargetOf(
    plan: plan,
    last: last,
    hold: TypoHold.none, // held back above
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
    if (best != null) {
      if (held(best.$1, best.$2) case final h?) return h;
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
