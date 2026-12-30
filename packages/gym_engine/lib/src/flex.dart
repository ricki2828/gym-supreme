/// His own workout setup (flag `flex`): lifts he keeps in his workouts, his
/// own exercises, and workouts he saved to repeat.
///
/// Three raw setting rows, each `{"v":1,"items":[...]}` with one entry per id.
/// Nothing is ever deleted from them: an entry he takes off stays with
/// `"off": true`, so an import cannot bring it back and logged sets of an own
/// exercise keep their exercise. An unreadable row reads as empty.
library;

import 'dart:convert';

import 'api.dart';
import 'catalog.dart';
import 'model.dart' show SetKind, workoutType;
import 'plan_shape.dart';
import 'store.dart';

const String flexKeptSettingKey = 'flex_kept';
const String flexCustomSettingKey = 'flex_custom';
const String flexSavedSettingKey = 'flex_saved';

/// Today-only plan edits (reorders, swaps, removals before Start) so "Just
/// today" survives closing and reopening the app until workout finish or
/// midnight. Transient per-day state; intentionally not in [flexSettingKeys]
/// export.
const String flexTodayShapeKey = 'flex_today_shape';

const List<String> flexSettingKeys = [
  flexKeptSettingKey,
  flexCustomSettingKey,
  flexSavedSettingKey,
];

/// Ids of his own exercises start with this; catalog slugs never do.
const String customExercisePrefix = 'custom-';

/// Most sets an added lift can have.
const int flexMaxSets = 10;

List<Map<String, Object?>> _items(String? raw) {
  if (raw == null) return const [];
  try {
    final j = jsonDecode(raw);
    if (j is! Map || j['items'] is! List) return const [];
    return [
      for (final x in j['items'] as List)
        if (x is Map<String, Object?> && x['id'] is String) x,
    ];
  } on FormatException {
    return const [];
  }
}

String _encode(Iterable<Map<String, Object?>> items) =>
    jsonEncode({'v': 1, 'items': items.toList()});

/// Import: entries of [file] whose id is not in [own] are added; his own win.
/// Null when nothing would change.
String? mergeFlexSetting(String? own, String file) {
  final mine = _items(own);
  final have = {for (final x in mine) x['id']};
  final extra = [
    for (final x in _items(file))
      if (have.add(x['id'])) x,
  ];
  return extra.isEmpty ? null : _encode([...mine, ...extra]);
}

List<String> _strings(Object? v) => [
  if (v is List)
    for (final x in v)
      if (x is String) x,
];

// ------------------------------------------------------------- kept lifts

enum KeptScope {
  /// One local day, one workout type.
  today,

  /// Every day of one type.
  type,

  /// Every planned workout.
  all,
}

/// A lift he added that stays in his planned workouts.
class KeptLift {
  const KeptLift({
    required this.exerciseId,
    required this.scope,
    this.typeId,
    this.day,
    this.atStart = true,
    this.sets = 3,
    this.gymIds = const {},
    this.off = false,
  });

  final String exerciseId;
  final KeptScope scope;

  /// Null for [KeptScope.all]. For [KeptScope.today], the type of the plan it
  /// was added to (null = a pick with no type).
  final String? typeId;

  /// Local day index, [KeptScope.today] only.
  final int? day;
  final bool atStart;
  final int sets;

  /// Gyms he added it at. There it stays even when the kit it needs is not
  /// ticked (he said so himself); at any other gym the kit decides.
  final Set<String> gymIds;
  final bool off;

  String get id => switch (scope) {
    KeptScope.all => '$exerciseId|all',
    KeptScope.type => '$exerciseId|type|$typeId',
    KeptScope.today => '$exerciseId|today|$typeId|$day',
  };

  bool appliesTo(String? planTypeId, int today) =>
      !off &&
      switch (scope) {
        KeptScope.all => true,
        KeptScope.type => typeId == planTypeId,
        KeptScope.today => typeId == planTypeId && day == today,
      };

  KeptLift turnedOff() => KeptLift(
    exerciseId: exerciseId,
    scope: scope,
    typeId: typeId,
    day: day,
    atStart: atStart,
    sets: sets,
    gymIds: gymIds,
    off: true,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'exercise_id': exerciseId,
    'scope': scope.name,
    'type_id': typeId,
    'day': day,
    'at_start': atStart,
    'sets': sets,
    'gym_ids': gymIds.toList()..sort(),
    if (off) 'off': true,
  };

  static KeptLift? tryParse(Map<String, Object?> j) {
    final scope = KeptScope.values.asNameMap()[j['scope']];
    final ex = j['exercise_id'];
    final type = j['type_id'], day = j['day'], sets = j['sets'];
    if (scope == null || ex is! String) return null;
    if (scope == KeptScope.type && type is! String) return null;
    if (scope == KeptScope.today && day is! int) return null;
    return KeptLift(
      exerciseId: ex,
      scope: scope,
      typeId: type is String ? type : null,
      day: day is int ? day : null,
      atStart: j['at_start'] != false,
      sets: sets is int ? sets.clamp(1, flexMaxSets) : 3,
      gymIds: _strings(j['gym_ids']).toSet(),
      off: j['off'] == true,
    );
  }
}

List<KeptLift> loadKeptLifts(HistoryStore store) => [
  for (final x in _items(store.setting(flexKeptSettingKey)))
    ?KeptLift.tryParse(x),
];

/// Stores [lift]. It replaces what he chose before for the same exercise in
/// the same place; "every Push day" also replaces today's choice for Push, and
/// "every workout" replaces them all. The gyms he said it can be done at stay.
/// Entries for past days are dropped.
void keepLift(HistoryStore store, KeptLift lift, {required int today}) {
  final out = <KeptLift>[];
  final gyms = {...lift.gymIds};
  bool replaced(KeptLift k) =>
      k.exerciseId == lift.exerciseId &&
      !k.off &&
      switch (lift.scope) {
        KeptScope.all => true,
        KeptScope.type => k.scope == KeptScope.today && k.typeId == lift.typeId,
        KeptScope.today => false,
      };
  for (final k in loadKeptLifts(store)) {
    if (k.exerciseId == lift.exerciseId && !k.off) gyms.addAll(k.gymIds);
    if (k.id == lift.id) continue;
    if (k.scope == KeptScope.today && (k.day ?? 0) < today) continue;
    out.add(replaced(k) ? k.turnedOff() : k);
  }
  _saveKept(store, [
    ...out,
    KeptLift(
      exerciseId: lift.exerciseId,
      scope: lift.scope,
      typeId: lift.typeId,
      day: lift.day,
      atStart: lift.atStart,
      sets: lift.sets,
      gymIds: gyms,
      off: lift.off,
    ),
  ]);
}

/// Takes the lift with [id] off again.
void stopKeeping(HistoryStore store, String id) => _saveKept(store, [
  for (final k in loadKeptLifts(store)) k.id == id ? k.turnedOff() : k,
]);

/// The widest standing choice that puts [exerciseId] in plans of [typeId]: what
/// [stopKeepingIn] ends, so what he is asked about. Null: at most "just today".
KeptLift? widestKept(List<KeptLift> all, String exerciseId, String? typeId) {
  KeptLift? out;
  for (final k in all) {
    if (k.exerciseId != exerciseId || k.scope == KeptScope.today) continue;
    if (!k.appliesTo(typeId, 0)) continue;
    if (out == null || k.scope.index > out.scope.index) out = k;
  }
  return out;
}

/// Takes [exerciseId] out of plans of [typeId] for good: every choice that puts
/// it there, so a wider one does not bring it back.
void stopKeepingIn(
  HistoryStore store,
  String exerciseId,
  String? typeId, {
  required int today,
}) => _saveKept(store, [
  for (final k in loadKeptLifts(store))
    k.exerciseId == exerciseId && k.appliesTo(typeId, today)
        ? k.turnedOff()
        : k,
]);

/// A workout of [typeId] is done: its "just today" lifts and today's shaped
/// plan edits are gone.
void endTodaysKept(HistoryStore store, String? typeId) {
  clearTodayShape(store, typeId);
  final all = loadKeptLifts(store);
  bool ends(KeptLift k) =>
      k.scope == KeptScope.today && k.typeId == typeId && !k.off;
  if (!all.any(ends)) return;
  _saveKept(store, [for (final k in all) ends(k) ? k.turnedOff() : k]);
}

/// Today-only edits (order, swaps, removals) saved for one planned day so
/// restarting the app before Start keeps them. Drops at midnight, on workout
/// finish, or when the gym, time budget or underlying suggested lifts change.
class TodayPlanShape {
  const TodayPlanShape({
    required this.day,
    required this.gymId,
    required this.typeId,
    required this.minutes,
    required this.baseIds,
    required this.items,
  });

  final int day;
  final String gymId;
  final String typeId;
  final int minutes;

  /// Exercise ids of the suggested base plan (before kept lifts); if the
  /// engine suggests a different base (new history, kit change), the shape no
  /// longer applies.
  final List<String> baseIds;

  /// Shaped lifts in exact order.
  final List<({String exerciseId, int sets, bool openReps})> items;

  String get key => '$gymId|$typeId';

  Map<String, Object?> toJson() => {
    'id': key,
    'day': day,
    'gym_id': gymId,
    'type_id': typeId,
    'minutes': minutes,
    'base_ids': baseIds,
    'items': [
      for (final i in items)
        {'exercise_id': i.exerciseId, 'sets': i.sets, 'open_reps': i.openReps},
    ],
  };

  static TodayPlanShape? tryParse(Map<String, Object?> j) {
    final day = j['day'], gymId = j['gym_id'], typeId = j['type_id'];
    final minutes = j['minutes'], rawItems = j['items'];
    if (day is! int ||
        gymId is! String ||
        typeId is! String ||
        minutes is! int ||
        rawItems is! List) {
      return null;
    }
    final items = <({String exerciseId, int sets, bool openReps})>[
      for (final x in rawItems)
        if (x is Map && x['exercise_id'] is String && x['sets'] is int)
          (
            exerciseId: x['exercise_id'] as String,
            sets: (x['sets'] as int).clamp(1, flexMaxSets),
            openReps: x['open_reps'] == true,
          ),
    ];
    if (items.isEmpty) return null;
    return TodayPlanShape(
      day: day,
      gymId: gymId,
      typeId: typeId,
      minutes: minutes,
      baseIds: _strings(j['base_ids']),
      items: items,
    );
  }
}

List<TodayPlanShape> _loadTodayShapes(HistoryStore store) => [
  for (final x in _items(store.setting(flexTodayShapeKey)))
    ?TodayPlanShape.tryParse(x),
];

void _saveTodayShapes(HistoryStore store, List<TodayPlanShape> shapes) =>
    store.saveSetting(
      flexTodayShapeKey,
      _encode([for (final s in shapes) s.toJson()]),
    );

/// Saves today's shaped plan for `(gymId, typeId)` on [shape.day], pruning
/// entries from earlier days.
void saveTodayShape(HistoryStore store, TodayPlanShape shape) {
  final keep = [
    for (final s in _loadTodayShapes(store))
      if (s.day >= shape.day && s.key != shape.key) s,
    shape,
  ];
  _saveTodayShapes(store, keep);
}

/// Loads today's shaped plan when day, gym, type, minutes and suggested base
/// all match; null otherwise.
TodayPlanShape? loadTodayShape(
  HistoryStore store, {
  required int today,
  required String gymId,
  required String typeId,
  required int minutes,
  required List<String> baseIds,
}) {
  for (final s in _loadTodayShapes(store)) {
    if (s.day == today &&
        s.gymId == gymId &&
        s.typeId == typeId &&
        s.minutes == minutes &&
        s.baseIds.length == baseIds.length) {
      var same = true;
      for (var i = 0; i < baseIds.length; i++) {
        if (s.baseIds[i] != baseIds[i]) {
          same = false;
          break;
        }
      }
      if (same) return s;
    }
  }
  return null;
}

/// Clears today's shaped plan for [typeId] (e.g. after finishing that workout).
/// When [typeId] is null, nothing is cleared.
void clearTodayShape(HistoryStore store, String? typeId) {
  if (typeId == null) return;
  final all = _loadTodayShapes(store);
  final next = [
    for (final s in all)
      if (s.typeId != typeId) s,
  ];
  if (next.length == all.length) return;
  _saveTodayShapes(store, next);
}

/// Rebuilds [base] in [shape]'s order and lifts, reusing [base]'s planned items
/// where present and calling [build] for swapped-in or added lifts. Returns
/// null when nothing buildable remains.
SessionPlan? applyTodayShape(
  SessionPlan base,
  TodayPlanShape shape, {
  required PlannedItem? Function(String exerciseId, int sets, bool openReps)
  build,
}) {
  final byId = {for (final i in base.items) i.exerciseId: i};
  final seen = <String>{};
  final items = <PlannedItem>[];
  for (final s in shape.items) {
    if (!seen.add(s.exerciseId)) continue;
    final existing = byId[s.exerciseId];
    if (existing != null && existing.sets.length == s.sets) {
      items.add(existing);
    } else if (build(s.exerciseId, s.sets, s.openReps) case final built?) {
      items.add(built);
    }
  }
  return items.isEmpty ? null : planWithItems(base, items);
}

void _saveKept(HistoryStore store, List<KeptLift> all) => store.saveSetting(
  flexKeptSettingKey,
  _encode([for (final k in all) k.toJson()]),
);

/// The lifts that belong in a plan of [typeId] on [today], in the order he
/// added them; one per exercise, the most exact choice winning (today, then
/// this type, then every workout).
List<KeptLift> keptFor(List<KeptLift> all, String? typeId, int today) {
  final best = <String, KeptLift>{};
  for (final k in all) {
    if (!k.appliesTo(typeId, today)) continue;
    final b = best[k.exerciseId];
    if (b == null || k.scope.index < b.scope.index) best[k.exerciseId] = k;
  }
  return [
    for (final k in all)
      if (identical(best[k.exerciseId], k)) k,
  ];
}

/// [plan] with [lift] at the start or the end. A lift the plan already has
/// moves there and takes the new sets, so it is never in the plan twice.
SessionPlan planWithPlaced(
  SessionPlan plan,
  PlannedItem lift, {
  required bool atStart,
}) {
  final rest = [
    for (final i in plan.items)
      if (i.exerciseId != lift.exerciseId) i,
  ];
  return planWithItems(plan, atStart ? [lift, ...rest] : [...rest, lift]);
}

/// A plan with his kept lifts in it, and the ones this gym cannot do.
class KeptPlan {
  const KeptPlan(this.plan, this.placed, this.missing);
  final SessionPlan plan;

  /// By exercise id.
  final Map<String, KeptLift> placed;

  /// Kept lifts left out: the kit is not at this gym.
  final List<KeptLift> missing;
}

/// Puts [kept] into [plan]. Run on the finished suggestion, so the time budget
/// never cuts a lift he asked for.
KeptPlan planWithKept(
  SessionPlan plan,
  List<KeptLift> kept, {
  required Catalog catalog,
  required Set<String> kit,
  required PlannedItem? Function(KeptLift lift) build,
}) {
  final placed = <String, KeptLift>{};
  final missing = <KeptLift>[];
  final start = <PlannedItem>[], end = <PlannedItem>[];
  for (final k in kept) {
    final ex = catalog.exercise(k.exerciseId);
    if (ex == null || catalog.isHidden(ex.id)) continue;
    final item = ex.availableWith(kit) || k.gymIds.contains(plan.gymId)
        ? build(k)
        : null;
    if (item == null) {
      missing.add(k);
      continue;
    }
    placed[k.exerciseId] = k;
    // The newest goes in front, as it did when he added it.
    k.atStart ? start.insert(0, item) : end.add(item);
  }
  if (placed.isEmpty) return KeptPlan(plan, placed, missing);
  return KeptPlan(
    planWithItems(plan, [
      ...start,
      for (final i in plan.items)
        if (!placed.containsKey(i.exerciseId)) i,
      ...end,
    ]),
    placed,
    missing,
  );
}

/// The muscles a finished workout was about: its type's and the ones it was
/// planned for. Empty for a workout he put together himself. A lift with none
/// of these as a main muscle was an extra, and extras do not change what the
/// app suggests next (his choice, 30-Dec-2026).
Set<String> plannedMuscles(String? typeId, List<String> muscles) => {
  ...muscles,
  ...?workoutType(typeId ?? '')?.muscles,
};

// ---------------------------------------------------------- own exercises

/// What he logs for an own exercise.
enum CustomLog { weight, eachHand, reps }

class CustomExercise {
  const CustomExercise({
    required this.id,
    required this.name,
    required this.log,
    required this.primary,
    this.secondary = const [],
    this.appMayPlan = false,
    this.off = false,
  });
  final String id;
  final String name;
  final CustomLog log;
  final List<String> primary;
  final List<String> secondary;

  /// Off at first: it is only in a workout when he adds it.
  final bool appMayPlan;

  /// Taken off the list. Its logged sets keep their exercise.
  final bool off;

  CustomExercise copyWith({bool? appMayPlan, bool? off}) => CustomExercise(
    id: id,
    name: name,
    log: log,
    primary: primary,
    secondary: secondary,
    appMayPlan: appMayPlan ?? this.appMayPlan,
    off: off ?? this.off,
  );

  Exercise toExercise() => Exercise(
    id: id,
    name: name,
    primary: primary,
    secondary: secondary,
    // No kit: the app does not know what it needs, so it fits every gym.
    equipmentSets: const [
      {bodyweight},
    ],
    load: switch (log) {
      CustomLog.weight => customWeightLoad,
      CustomLog.eachHand => 'dumbbell',
      CustomLog.reps => bodyweight,
    },
    unilateral: false,
    cue: '',
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'log': log.name,
    'primary': primary,
    'secondary': secondary,
    'app_may_plan': appMayPlan,
    if (off) 'off': true,
  };

  static CustomExercise? tryParse(Map<String, Object?> j, Catalog catalog) {
    final id = j['id'], name = j['name'];
    final log = CustomLog.values.asNameMap()[j['log']];
    final known = {for (final m in catalog.muscles) m.id};
    final primary = _strings(j['primary']).where(known.contains).toList();
    if (id is! String ||
        !id.startsWith(customExercisePrefix) ||
        name is! String ||
        name.trim().isEmpty ||
        log == null ||
        primary.isEmpty) {
      return null;
    }
    return CustomExercise(
      id: id,
      name: name,
      log: log,
      primary: primary,
      secondary: _strings(j['secondary']).where(known.contains).toList(),
      appMayPlan: j['app_may_plan'] == true,
      off: j['off'] == true,
    );
  }
}

List<CustomExercise> loadCustomExercises(HistoryStore store, Catalog catalog) =>
    [
      for (final x in _items(store.setting(flexCustomSettingKey)))
        ?CustomExercise.tryParse(x, catalog),
    ];

/// Adds [exercise], or replaces the one with its id, and puts the list in the
/// [catalog] every screen reads.
void saveCustomExercise(
  HistoryStore store,
  Catalog catalog,
  CustomExercise exercise,
) {
  final all = loadCustomExercises(store, catalog);
  final at = all.indexWhere((x) => x.id == exercise.id);
  at < 0 ? all.add(exercise) : all[at] = exercise;
  store.saveSetting(
    flexCustomSettingKey,
    _encode([for (final x in all) x.toJson()]),
  );
  syncCustomExercises(store, catalog);
}

/// Loads his exercises into [catalog].
/// [mayPlan] false (flag `flex` off): known by name for his history, but
/// never planned.
void syncCustomExercises(
  HistoryStore store,
  Catalog catalog, {
  bool mayPlan = true,
}) {
  final all = loadCustomExercises(store, catalog);
  catalog.setCustom(
    [for (final x in all) x.toExercise()],
    plannable: {
      for (final x in all)
        if (mayPlan && x.appMayPlan && !x.off) x.id,
    },
    hidden: {
      for (final x in all)
        if (x.off) x.id,
    },
  );
}

// ---------------------------------------------------------- saved workouts

/// A workout he built and saved to repeat.
class SavedWorkout {
  const SavedWorkout({
    required this.id,
    required this.name,
    this.items = const [],
    this.open = false,
    this.off = false,
  });

  /// The uuid of the workout it was made from.
  final String id;
  final String name;
  final List<({String exerciseId, int sets})> items;

  /// Its workout was not finished yet when this was written: [items] come
  /// from the stored workout ([settleSavedWorkouts]).
  final bool open;
  final bool off;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'items': [
      for (final i in items) {'exercise_id': i.exerciseId, 'sets': i.sets},
    ],
    if (open) 'open': true,
    if (off) 'off': true,
  };

  static SavedWorkout? tryParse(Map<String, Object?> j) {
    final id = j['id'], name = j['name'], items = j['items'];
    if (id is! String || name is! String) return null;
    return SavedWorkout(
      id: id,
      name: name,
      items: [
        if (items is List)
          for (final x in items)
            if (x is Map && x['exercise_id'] is String && x['sets'] is int)
              (
                exerciseId: x['exercise_id'] as String,
                sets: (x['sets'] as int).clamp(1, flexMaxSets),
              ),
      ],
      open: j['open'] == true,
      off: j['off'] == true,
    );
  }
}

List<SavedWorkout> _loadSaved(HistoryStore store) => [
  for (final x in _items(store.setting(flexSavedSettingKey)))
    ?SavedWorkout.tryParse(x),
];

void _writeSaved(HistoryStore store, List<SavedWorkout> all) =>
    store.saveSetting(
      flexSavedSettingKey,
      _encode([for (final x in all) x.toJson()]),
    );

/// The saved workouts he can start, newest first.
List<SavedWorkout> loadSavedWorkouts(HistoryStore store) => [
  for (final x in _loadSaved(store).reversed)
    if (!x.off && !x.open && x.items.isNotEmpty) x,
];

/// The name the running workout [uuid] will be saved under; null = not saved.
String? savedNameOf(HistoryStore store, String uuid) =>
    _loadSaved(store).where((x) => x.id == uuid && !x.off).firstOrNull?.name;

/// "Save to repeat" in the running workout [uuid]; null [name] = switched off.
void setSaveToRepeat(HistoryStore store, String uuid, String? name) {
  final all = _loadSaved(store)..removeWhere((x) => x.id == uuid);
  if (name != null) all.add(SavedWorkout(id: uuid, name: name, open: true));
  _writeSaved(store, all);
}

void removeSavedWorkout(HistoryStore store, String id) => _writeSaved(store, [
  for (final x in _loadSaved(store))
    x.id == id
        ? SavedWorkout(id: x.id, name: x.name, items: x.items, off: true)
        : x,
]);

/// Replaces the exercise list of saved workout [id] (after Edit exercises).
void updateSavedWorkout(
  HistoryStore store,
  String id,
  List<({String exerciseId, int sets})> items,
) => _writeSaved(store, [
  for (final x in _loadSaved(store))
    x.id == id
        ? SavedWorkout(
            id: x.id,
            name: x.name,
            items: [
              for (final i in items)
                (exerciseId: i.exerciseId, sets: i.sets.clamp(1, flexMaxSets)),
            ],
            open: x.open,
            off: x.off,
          )
        : x,
]);

/// Fills in the saved workouts whose workout is stored by now, however it was
/// finished (in the app, on the lock screen, after a restart): its lifts in
/// the order he did them, with the sets he did.
void settleSavedWorkouts(HistoryStore store) {
  final all = _loadSaved(store);
  var changed = false;
  final out = <SavedWorkout>[];
  for (final x in all) {
    final w = x.open && !x.off ? store.workout(x.id) : null;
    if (w == null) {
      out.add(x);
      continue;
    }
    changed = true;
    final sets = <String, int>{};
    for (final s in w.doneSets) {
      if (s.kind != SetKind.reps) continue;
      sets[s.exerciseId] = (sets[s.exerciseId] ?? 0) + 1;
    }
    out.add(
      SavedWorkout(
        id: x.id,
        name: x.name,
        items: [
          for (final e in sets.entries)
            (exerciseId: e.key, sets: e.value.clamp(1, flexMaxSets)),
        ],
      ),
    );
  }
  if (changed) _writeSaved(store, out);
}

/// A workout with no plan: no type, so finishing it leaves the rotation where
/// it is.
SessionPlan emptyWorkout(String gymId) => SessionPlan(
  gymId: gymId,
  muscles: const [],
  items: const [],
  uncovered: const [],
  estimatedMinutes: 0,
);

/// [saved] as a plan at [gymId]; lifts [build] cannot plan are left out.
SessionPlan savedWorkoutPlan(
  SavedWorkout saved,
  String gymId, {
  required PlannedItem? Function(String exerciseId, int sets) build,
}) => planWithItems(emptyWorkout(gymId), [
  for (final i in saved.items) ?build(i.exerciseId, i.sets),
]);
