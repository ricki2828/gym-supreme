/// [GymEngine]: the [GymApi] implementation over a [HistoryStore].
///
/// Everything derived (days-since, suggestions, PBs, streak, counters) is
/// computed from the stored workouts on each call. A year of training is a
/// few hundred workouts, so this is cheap; cache later if a profile says so.
library;

import 'dart:convert';
import 'dart:math';

import 'api.dart';
import 'catalog.dart';
import 'cut2/plates.dart';
import 'cut2/rotation.dart';
import 'cut2/rotation_store.dart';
import 'import.dart';
import 'lift_best.dart';
import 'flex.dart';
import 'model.dart';
import 'per_hand_fix.dart' show perHandDismissedKey;
import 'plan_next.dart';
import 'session.dart';
import 'program/derive.dart';
import 'program/ledger.dart';
import 'program/model.dart';
import 'program/prescribe.dart';
import 'program/program_store.dart';
import 'snapshot.dart';
import 'starting_weights.dart';
import 'store.dart';
import 'swap_fit.dart';
import 'summary/session_insights.dart';

/// Weighted sets a muscle needs in one workout to count as "trained hard"
/// (primary 1.0, secondary 0.5). Tunable; covered by tests.
const double hardSetThreshold = 2.0;

/// Reps shown on the first ever set of a lift done "as many as you can".
const int openRepsFirst = 5;

/// Weights offered for an own exercise with a weight: 2.5 kg steps to 200 kg.
final List<int> customWeightsG = [for (var g = 2500; g <= 200000; g += 2500) g];

/// Under this, a muscle shows as resting (plan 5.2: under 2 days).
const int restingMs = 48 * 3600 * 1000;

/// Work time assumed per set when fitting the time budget.
const int workSecondsPerSet = 45;

/// Most lifts a suggestion holds, however long the budget.
const int maxSuggestedLifts = 9;

/// CONSTANT (programs plan 1.5): a load step above this percent is coarse,
/// and the range top then extends by [coarseExtraReps] before the load moves.
const int coarseStepPct = 10;
const int coarseExtraReps = 3;

/// Stable 32-bit FNV-1a of `seed:id` for tie-breaks (same on every
/// platform, unlike String.hashCode).
int tieHash(int seed, String id) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode('$seed:$id')) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Movement pattern (P1-4): compounds group by their primary muscles, with
/// an incline (or, for legs, one-sided) version as a distinct variant; at most two
/// compounds per group and never the same variant twice (so one overhead
/// press, not Arnold + seated + standing). Isolations group by primary
/// muscles, load kind and variant (a cable and a dumbbell raise may pair;
/// two dumbbell wrist curls may not).
String movementVariant(Exercise e) {
  // The bench angle changes nothing for a straight-arm lat sweep: it is the
  // same movement as the standing straight-arm pulldown (one per session).
  if (e.id == 'cable-incline-pushdown') return 'base';
  if (e.id.contains('incline')) return 'incline';
  // One-sided is a different movement for legs (squat vs lunge), not for a
  // press, a row or an isolation (same machine, one arm).
  final legs = e.primary.any(_legMuscles.contains);
  return e.isCompound && legs && e.unilateral ? 'one-side' : 'base';
}

bool _samePrimary(Exercise a, Exercise b) =>
    a.primary.length == b.primary.length && a.primary.every(b.primary.contains);

const Set<String> _coreMuscles = {'abs', 'obliques'};

const Set<String> _legMuscles = {'quads', 'hamstrings', 'glutes', 'calves'};

String movementGroup(Exercise e) {
  final p = ([...e.primary]..sort()).join('+');
  return e.isCompound ? 'c:$p' : 'i:$p:${e.load}';
}

/// Whether [e] adds a new movement next to [chosen].
bool isFreshPattern(Exercise e, Iterable<Exercise> chosen) {
  final g = movementGroup(e);
  final same = chosen.where((x) => movementGroup(x) == g).toList();
  if (same.isEmpty) return true;
  if (!e.isCompound) {
    return same.every((x) => movementVariant(x) != movementVariant(e));
  }
  return same.length < 2 &&
      same.every((x) => movementVariant(x) != movementVariant(e));
}

/// Export bundle format version. 2 (0.2.1): deleted workouts left out,
/// `deleted_workout_uuids`, per-workout `edited_at_ms`,
/// `counters.workouts_deleted`. 3 (programs P2, W2): additive `program` and
/// `program_ledger` (the raw stored text, null when absent).
const int exportFormat = 3;

/// The format written when the phone has no program (keys absent).
const int exportFormatNoProgram = 2;

/// Seconds a program warm-up set costs in the time budget: work plus the
/// rest it really gets (warm-ups sit in the main lift, which rests 3 min).
const int warmupSecondsPerSet = workSecondsPerSet + mainRestS;

class GymEngine implements GymApi {
  GymEngine({
    required this.catalog,
    required this.store,
    int Function()? nowMs,
    int Function()? tzOffsetMin,
    Random? random,
    this.extrasLeavePlan = false,
  }) : _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _tz = tzOffsetMin ?? (() => DateTime.now().timeZoneOffset.inMinutes),
       _random = random ?? Random.secure() {
    syncCustomExercises(store, catalog, mayPlan: extrasLeavePlan);
  }

  final Catalog catalog;
  final HistoryStore store;

  /// Flag `flex`: lifts he added himself do not change what is suggested.
  final bool extrasLeavePlan;
  final int Function() _now;
  final int Function() _tz;
  final Random _random;

  // ---------------------------------------------------------------- gyms

  @override
  List<Gym> gyms() => store.gyms();

  @override
  Gym? gym(String id) => store.gym(id);

  @override
  Gym gymFromPreset(String presetId, {String? name}) {
    final p = catalog.preset(presetId);
    return Gym(
      id: _uuid(),
      name: name ?? p.name,
      presetId: p.id,
      createdAtMs: _now(),
      kit: {
        for (final e in p.equipment)
          e: KitItem(
            equipmentId: e,
            source: KitSource.preset,
            confirmed: false,
          ),
      },
    );
  }

  @override
  void saveGym(Gym gym) => store.upsertGym(gym);

  @override
  void deleteGym(String id) => store.deleteGym(id);

  @override
  Settings settings() => store.settings();

  @override
  void saveSettings(Settings settings) => store.saveSettings(settings);

  // ------------------------------------------------------------ days-since

  @override
  Map<String, MuscleStatus> muscleStatus({
    required String gymId,
    bool forPlan = false,
  }) {
    final g = store.gym(gymId);
    final kit = g?.equipmentIds ?? const <String>{};
    final last = _lastTrained(
      store.workouts(),
      forPlan: forPlan && extrasLeavePlan,
    );
    final now = _now();
    final tz = _tz();
    return {
      for (final m in catalog.muscles)
        m.id: MuscleStatus(
          muscleId: m.id,
          lastTrainedAtMs: last[m.id],
          daysSince: last[m.id] == null
              ? null
              : max(0, _dayDiff(last[m.id]!, now, tz)),
          resting:
              last[m.id] != null &&
              now - last[m.id]! >= 0 &&
              now - last[m.id]! < restingMs,
          // Same pool as suggest (timed moves are not suggested).
          uncoveredAtGym: !catalog.plannable.any(
            (e) =>
                e.primary.contains(m.id) &&
                e.load != 'timed' &&
                e.availableWith(kit),
          ),
        ),
    };
  }

  /// Muscle id → end time of the last workout that trained it hard.
  Map<String, int> _lastTrained(
    List<WorkoutRecord> workouts, {
    bool forPlan = false,
  }) {
    final out = <String, int>{};
    for (final w in workouts) {
      final load = _weightedSets(w, forPlan: forPlan);
      for (final e in load.entries) {
        if (e.value >= hardSetThreshold) {
          final prev = out[e.key];
          if (prev == null || w.endedAtMs > prev) out[e.key] = w.endedAtMs;
        }
      }
    }
    return out;
  }

  /// The lifts of [w] that count as history when the app picks lifts. With
  /// [extrasLeavePlan], not the extras he added ([plannedMuscles]).
  Set<String> _pickHistory(WorkoutRecord w) {
    final about = extrasLeavePlan
        ? plannedMuscles(w.typeId, w.muscles)
        : const <String>{};
    return {
      for (final s in w.doneSets)
        if (about.isEmpty ||
            (catalog.exercise(s.exerciseId)?.primary.any(about.contains) ??
                true))
          s.exerciseId,
    };
  }

  /// Weighted done sets per muscle (timed blocks still light muscles, R4).
  /// [forPlan] leaves out the extras he added ([plannedMuscles]).
  Map<String, double> _weightedSets(WorkoutRecord w, {bool forPlan = false}) {
    final about = forPlan ? plannedMuscles(w.typeId, w.muscles) : <String>{};
    final out = <String, double>{};
    for (final s in w.doneSets) {
      final ex = catalog.exercise(s.exerciseId);
      if (ex == null) continue;
      if (about.isNotEmpty && !ex.primary.any(about.contains)) continue;
      for (final m in ex.primary) {
        out[m] = (out[m] ?? 0) + 1.0;
      }
      for (final m in ex.secondary) {
        if (ex.primary.contains(m)) continue;
        out[m] = (out[m] ?? 0) + 0.5;
      }
    }
    return out;
  }

  // ------------------------------------------------------------- suggest

  @override
  SessionPlan suggest({
    required String gymId,
    required List<String> muscleIds,
    int? minutes,
    String? typeId,
    int seed = 0,
    ProgramDay? program,
  }) {
    final g = store.gym(gymId);
    final kit = g?.equipmentIds ?? const <String>{};
    final settings = store.settings();
    // Programs (P2): null = today's suggestion, unchanged.
    final prog = program;
    final variant = prog?.variant;
    final ledger = prog == null
        ? Ledger.empty
        : ProgramState.read(store).ledgerOrEmpty;
    final budgetS = (minutes ?? settings.defaultMinutes) * 60;
    final picked = [
      for (final m in {...muscleIds})
        if (catalog.muscles.any((x) => x.id == m)) m,
    ];
    final status = muscleStatus(gymId: gymId, forPlan: true);
    final workouts = store.workouts();
    final starts = startingWeights(); // S1, read once for every item
    final historyCount = <String, int>{};
    for (final w in workouts.where((w) => w.gymId == gymId)) {
      for (final id in _pickHistory(w)) {
        historyCount[id] = (historyCount[id] ?? 0) + 1;
      }
    }

    final available = [
      for (final e in catalog.plannable)
        if (e.availableWith(kit) && e.load != 'timed') e,
    ];
    final uncovered = [
      for (final m in picked)
        if (!available.any((e) => e.primary.contains(m))) m,
    ];

    // An exercise may only hit resting muscles he picked (plan 5 property).
    bool allowed(Exercise e) => e.primary.every(
      (m) => picked.contains(m) || !(status[m]?.resting ?? false),
    );

    // Ties break on a hash of (seed, id), never on the alphabet (P1-4).
    // Order: loaded before bodyweight (P1-4; also over 0.1 history, which
    // led legs with a bodyweight squat), then lifts he has history on (plan
    // 5.5), then compounds before isolation (plan 5.3).
    int rank(Exercise a, Exercise b) {
      final la = a.load != bodyweight, lb = b.load != bodyweight;
      if (la != lb) return la ? -1 : 1;
      final h = (historyCount[b.id] ?? 0).compareTo(historyCount[a.id] ?? 0);
      if (h != 0) return h;
      if (a.isCompound != b.isCompound) return a.isCompound ? -1 : 1;
      final t = tieHash(seed, a.id).compareTo(tieHash(seed, b.id));
      return t != 0 ? t : a.id.compareTo(b.id);
    }

    List<Exercise> poolFor(String m) =>
        available.where((e) => e.primary.contains(m) && allowed(e)).toList()
          ..sort(rank);

    // Set targets (plan 5.3). Secondary work counts for at most half of a
    // muscle's target, so every picked muscle gets a direct lift (P1-4:
    // presses no longer use up the triceps).
    final target = <String, double>{
      for (var i = 0; i < picked.length; i++)
        picked[i]:
            prog?.setTargets[picked[i]]?.toDouble() ??
            // No frozen baseline for this muscle: the plain target, halved
            // on a deload.
            (i == 0 ? 9 : 6) * ((prog?.deload ?? false) ? 0.5 : 1),
    };
    final need = {...target};
    final secondaryGot = <String, double>{};
    final chosen = <Exercise>[];
    final setsOf = <String, int>{};

    void credit(Exercise e, int sets) {
      for (final p in e.primary) {
        if (need.containsKey(p)) need[p] = need[p]! - sets;
      }
      for (final s in e.secondary) {
        if (!need.containsKey(s) || e.primary.contains(s)) continue;
        final room = target[s]! / 2 - (secondaryGot[s] ?? 0);
        final c = min(sets / 2, max(0.0, room));
        secondaryGot[s] = (secondaryGot[s] ?? 0) + c;
        need[s] = need[s]! - c;
      }
    }

    void add(Exercise e) {
      chosen.add(e);
      setsOf[e.id] = 3;
      credit(e, 3);
    }

    Exercise? rotatedOut; // the seed rotation's lift stays out, fill too
    bool fresh(Exercise e) => e != rotatedOut && isFreshPattern(e, chosen);

    // The program's main (Heavy) or lead (Volume) lift goes first with its
    // own sets; nothing below trims, rotates or adds to it (plan 1.6: never
    // the main lift).
    final mainSpec = prog?.main;
    final mainEx = mainSpec == null
        ? null
        : catalog.exercise(mainSpec.exerciseId);
    final mainRx = mainEx != null && mainEx.availableWith(kit)
        ? mainSpec!.rx
        : null;
    final main = mainEx != null && mainEx.availableWith(kit) ? mainEx : null;
    final warmupCount = main == null ? 0 : mainSpec!.warmups.length;
    if (main != null) {
      chosen.add(main);
      final n = mainRx == null ? 3 : 1 + mainRx.backOffSets;
      setsOf[main.id] = n;
      credit(main, n);
    }

    for (final m in picked) {
      while ((need[m] ?? 0) > 0) {
        final cands = [
          for (final e in poolFor(m))
            if (!chosen.contains(e)) e,
        ];
        final f = cands.where(fresh);
        if (f.isNotEmpty) {
          add(f.first);
          continue;
        }
        // No new movement left: a 4th set on a lift he already has; never a
        // near-duplicate lift (he gets less than the target instead).
        final bump = chosen
            .where((e) => e.primary.contains(m) && setsOf[e.id]! < 4)
            .firstOrNull;
        if (bump != null) {
          setsOf[bump.id] = setsOf[bump.id]! + 1;
          credit(bump, 1);
          continue;
        }
        break;
      }
    }

    // Rotate one accessory per session for variety (plan 5.5). Only an
    // isolation slot rotates, so the main lifts keep their history,
    // progression and ghost.
    final iso = [
      for (var i = 0; i < chosen.length; i++)
        if (!chosen[i].isCompound && chosen[i] != main) i,
    ];
    if (iso.isNotEmpty && seed != 0) {
      final slot = iso[seed.abs() % iso.length];
      final out = chosen[slot];
      final rest = [...chosen]..removeAt(slot);
      final lead = out.primary.firstWhere(
        picked.contains,
        orElse: () => out.primary.first,
      );
      final alt = [
        for (final e in poolFor(lead))
          if (!chosen.contains(e) && !e.isCompound && isFreshPattern(e, rest))
            e,
      ];
      if (alt.isNotEmpty) {
        rotatedOut = out;
        chosen[slot] = alt.first;
        setsOf[alt.first.id] = setsOf.remove(out.id)!;
      }
    }

    // Compounds first, then isolation, keeping pick order inside each.
    List<Exercise> ordered() => [
      ?main,
      ...chosen.where((e) => e.isCompound && e != main),
      ...chosen.where((e) => !e.isCompound && e != main),
    ];

    int restOf(Exercise e) => e == main && mainRx != null
        ? mainRestS
        : e.isCompound
        ? settings.restCompoundS
        : settings.restIsolationS;
    int setCost(Exercise e) => workSecondsPerSet + restOf(e);
    int estimate() {
      var t = warmupCount * warmupSecondsPerSet;
      for (final e in chosen) {
        t += setsOf[e.id]! * setCost(e);
      }
      return t;
    }

    // Fit the time, cheapest loss first: 4th sets; then a second lift for
    // a muscle other than the lead; then sets down to 2 (isolation first);
    // then any second lift; then from the end. Every picked muscle keeps a
    // direct lift as long as possible.
    bool covered(Exercise e) => e.primary
        .where(picked.contains)
        .every((p) => chosen.any((x) => x != e && x.primary.contains(p)));
    final lead = picked.isEmpty ? null : picked.first;
    bool trimTo(int floor) {
      for (final e in ordered().reversed) {
        if (e != main && setsOf[e.id]! > floor) {
          setsOf[e.id] = setsOf[e.id]! - 1;
          return true;
        }
      }
      return false;
    }

    bool drop(bool Function(Exercise) which) {
      for (final e in ordered().reversed) {
        if (e != main && which(e)) {
          chosen.remove(e);
          setsOf.remove(e.id);
          return true;
        }
      }
      return false;
    }

    var trimmed = false;
    while (chosen.any((e) => e != main) && estimate() > budgetS) {
      trimmed = true;
      if (trimTo(3)) continue;
      if (drop((e) => covered(e) && !e.primary.contains(lead))) continue;
      if (trimTo(2)) continue;
      if (drop(covered)) continue;
      drop((_) => true);
    }

    // Fill the time (P1-4: 60 minutes is more than 45). The muscle furthest
    // below its target gets the next new movement that fits; when none
    // fits, a 4th set on a main lift; then 4th sets on the rest; core
    // muscles may then take a third move.
    double share(String m) {
      var v = 0.0;
      for (final e in chosen) {
        if (e.primary.contains(m)) {
          v += setsOf[e.id]!;
        } else if (e.secondary.contains(m)) {
          v += setsOf[e.id]! / 2;
        }
      }
      return v / target[m]!;
    }

    while (chosen.length < maxSuggestedLifts) {
      final room = budgetS - estimate();
      final byNeed = [
        for (final m in picked)
          if (!uncovered.contains(m)) m,
      ];
      final shares = {for (final m in byNeed) m: share(m)};
      byNeed.sort((a, b) => shares[a]!.compareTo(shares[b]!));
      // Program path: the session's set targets (ramp, deload halving) are
      // the plan, not a floor. Fill only a muscle still under its target;
      // never 4th sets or extra core moves. Backlog item 1 (a primary lift
      // per picked muscle when time allows) already holds through the
      // secondary-credit cap in the first pass (P1-4); tests pin it.
      if (prog != null) {
        byNeed.removeWhere((m) => shares[m]! >= 1);
      }
      Exercise? next;
      for (final m in byNeed) {
        for (final e in poolFor(m)) {
          if (!chosen.contains(e) && fresh(e) && 3 * setCost(e) <= room) {
            next = e;
            break;
          }
        }
        if (next != null) break;
      }
      if (next != null) {
        add(next);
        continue;
      }
      if (prog != null) break;
      final more = ordered()
          .where(
            (e) =>
                e != main &&
                e.isCompound &&
                setsOf[e.id]! < 4 &&
                setCost(e) <= room,
          )
          .firstOrNull;
      if (more != null) {
        setsOf[more.id] = setsOf[more.id]! + 1;
        continue;
      }
      // Then 4th sets on the rest.
      final iso4 = ordered()
          .where((e) => e != main && setsOf[e.id]! < 4 && setCost(e) <= room)
          .firstOrNull;
      if (iso4 != null) {
        setsOf[iso4.id] = setsOf[iso4.id]! + 1;
        continue;
      }
      // Core moves are short variants of each other: up to three per muscle
      // (cable crunch, dead bug, reverse crunch) so a long core day fills.
      Exercise? core;
      for (final m in byNeed.where(_coreMuscles.contains)) {
        for (final e in poolFor(m)) {
          if (!chosen.contains(e) &&
              e != rotatedOut &&
              3 * setCost(e) <= room &&
              chosen.where((x) => _samePrimary(x, e)).length < 3) {
            core = e;
            break;
          }
        }
        if (core != null) break;
      }
      if (core == null) break;
      add(core);
    }

    final items = [
      for (final e in ordered())
        if (e == main && mainRx != null)
          _mainItem(e, mainSpec!, mainRx, prog!, gymId: gymId)
        else
          _plannedItem(
            e,
            gymId: gymId,
            sets: setsOf[e.id]!,
            restS: restOf(e),
            status: status,
            picked: picked,
            starts: starts,
            workouts: workouts,
            variant: variant,
            ledger: ledger,
          ),
    ];
    return SessionPlan(
      gymId: gymId,
      typeId: typeId,
      muscles: picked,
      items: items,
      uncovered: uncovered,
      estimatedMinutes: (estimate() / 60).ceil(),
      timeCapped: prog != null && trimmed,
    );
  }

  /// The Heavy main (plan 1.3): warm-ups, the top set, the back-offs.
  PlannedItem _mainItem(
    Exercise e,
    ProgramMain m,
    MainPrescription rx,
    ProgramDay day, {
    required String gymId,
  }) {
    final unit = unitFor(e);
    final top = rx.topReps, back = rx.backOffReps;
    final what = day.deload ? 'deload' : 'step ${day.step} of 4';
    final backLine = rx.backOffSets == 0
        ? ''
        : ', then ${rx.backOffSets} x $back @ ${_kg(rx.backOffLoadG, unit)}';
    return PlannedItem(
      exerciseId: e.id,
      name: e.name,
      unit: unit,
      sets: [
        for (final w in m.warmups)
          PlannedSet(loadG: w.loadG, reps: w.reps, warmup: true),
        PlannedSet(loadG: rx.topLoadG, reps: top),
        for (var i = 0; i < rx.backOffSets; i++)
          PlannedSet(loadG: rx.backOffLoadG, reps: back),
      ],
      repLo: min(top, back),
      repHi: max(top, back),
      restS: mainRestS,
      primary: e.primary,
      reason:
          '${_title(day.type.name)} · Heavy · $what: 1 x $top @ '
          '${_kg(rx.topLoadG, unit)}$backLine.',
    );
  }

  PlannedItem _plannedItem(
    Exercise e, {
    required String gymId,
    required int sets,
    required int restS,
    required Map<String, MuscleStatus> status,
    required List<String> picked,
    required Map<String, int> starts,
    required List<WorkoutRecord> workouts,
    Variant? variant,
    Ledger ledger = Ledger.empty,
  }) {
    final (lo, hi) = repRange(e, variant: variant);
    final unit = unitFor(e);
    final steps = loadSteps(gymId: gymId, exerciseId: e.id);
    final last = variant == null
        ? lastTime(gymId: gymId, exerciseId: e.id)
        : _lastTimeFor(gymId, e, variant, ledger, workouts);
    final lead = e.primary.firstWhere(
      picked.contains,
      orElse: () => e.primary.first,
    );
    final rested = status[lead]?.daysSince;
    final restLine = rested == null
        ? '${_muscleName(lead)}: no history yet.'
        : '${_muscleName(lead)} is $rested ${rested == 1 ? 'day' : 'days'} '
              'rested.';

    if (last == null || last.sets.isEmpty) {
      // S1: a starting weight he typed seeds the first session of a lift
      // with no logged history anywhere.
      final start = _startingLoad(gymId, e.id, starts, workouts);
      if (start != null) {
        final typed = starts[e.id]!;
        final snapped = typed == start
            ? ''
            : ' Nearest weight here is ${_kg(start, unit)}.';
        return PlannedItem(
          exerciseId: e.id,
          name: e.name,
          unit: unit,
          sets: [
            for (var i = 0; i < sets; i++)
              PlannedSet(loadG: start, reps: lo + 2),
          ],
          repLo: lo,
          repHi: hi,
          restS: restS,
          primary: e.primary,
          reason:
              '$restLine Starting weight you set: ${_kg(typed, unit)}.'
              '$snapped',
          loadFromStartingWeight: true,
        );
      }
      return PlannedItem(
        exerciseId: e.id,
        name: e.name,
        unit: unit,
        sets: [
          for (var i = 0; i < sets; i++) PlannedSet(loadG: null, reps: lo + 2),
        ],
        repLo: lo,
        repHi: hi,
        restS: restS,
        primary: e.primary,
        reason: unit == LoadUnit.bodyweight
            ? '$restLine First time here.'
            : '$restLine First time here: pick a weight you can do '
                  '${lo + 2} clean reps with.',
      );
    }

    final p = progress(e, last, steps, variant: variant);
    final lastLine = 'You did ${_describe(last.sets, unit)} last time.';
    return PlannedItem(
      exerciseId: e.id,
      name: e.name,
      unit: unit,
      sets: [
        for (var i = 0; i < sets; i++)
          PlannedSet(
            loadG: p.loadG,
            reps: i < p.reps.length ? p.reps[i] : p.reps.last,
          ),
      ],
      repLo: lo,
      repHi: hi,
      restS: restS,
      primary: e.primary,
      reason: '$restLine $lastLine${p.note.isEmpty ? '' : ' ${p.note}'}',
    );
  }

  /// Double progression (plan 5.6): all sets at the top of the range → the
  /// next load this gym has; else one more rep. At the gym's top weight: more
  /// reps, and a pointer to a harder variant if there is one (B7).
  ///
  /// With [variant] (program on): the variant's rep range, and where the
  /// next load is a coarse step (more than 10% up) the range top extends by
  /// 3 reps before the load moves (plan 1.5).
  ({int? loadG, List<int> reps, String note}) progress(
    Exercise e,
    LastTime last,
    LoadSteps steps, {
    Variant? variant,
  }) {
    var (_, hi) = repRange(e, variant: variant);
    final loads = [for (final s in last.sets) s.loadG ?? 0];
    final top = loads.reduce(max);
    final topSets = [
      for (final s in last.sets)
        if ((s.loadG ?? 0) == top) s,
    ];
    final logged = top == 0 && last.sets.every((s) => s.loadG == null)
        ? null
        : top;
    // The suggested load must exist at this gym: snap a typed or since-
    // removed weight down to the nearest one the gym has.
    final lastLoad = logged == null || steps.loadsG.isEmpty
        ? logged
        : steps.loadsG.lastWhere(
            (l) => l <= logged,
            orElse: () => steps.loadsG.first,
          );
    if (variant != null && lastLoad != null && lastLoad > 0) {
      final up = steps.next(lastLoad);
      if (up != null && (up - lastLoad) * 100 > coarseStepPct * lastLoad) {
        hi += coarseExtraReps;
      }
    }
    final allAtTop = topSets.every((s) => s.reps >= hi);
    final harder = catalog.exercises.where((x) => x.harderThan == e.id);
    final harderNote = harder.isEmpty ? '' : ', or try ${harder.first.name}';
    if (allAtTop) {
      final up = lastLoad == null ? null : steps.next(lastLoad);
      if (up != null) {
        return (
          loadG: up,
          reps: [for (final _ in topSets) _lo(e, variant)],
          note: 'Up to ${_kg(up, unitFor(e))}.',
        );
      }
      // Top weight here, or bodyweight at the top of the range (B7).
      return (
        loadG: lastLoad,
        reps: [for (final s in topSets) s.reps + 1],
        note: lastLoad == null
            ? 'Top of the range: one more rep$harderNote.'
            : 'Top weight here: more reps$harderNote.',
      );
    }
    return (
      loadG: lastLoad,
      reps: [for (final s in topSets) s.reps >= hi ? hi : s.reps + 1],
      note: lastLoad != logged
          ? 'Nearest weight here is ${_kg(lastLoad!, unitFor(e))}.'
          : 'Aim for one more rep.',
    );
  }

  int _lo(Exercise e, [Variant? variant]) => repRange(e, variant: variant).$1;

  /// Rep range per exercise: compounds 8-12, isolation 10-15. With
  /// [variant] (program on, plan 1.5): Heavy accessories 6-10; Volume
  /// compounds 8-12, isolations 10-15.
  (int, int) repRange(Exercise e, {Variant? variant}) => switch (variant) {
    Variant.heavy => (6, 10),
    _ => e.isCompound ? (8, 12) : (10, 15),
  };

  LoadUnit unitFor(Exercise e) => switch (e.load) {
    'dumbbell' => LoadUnit.ea,
    'bodyweight' => LoadUnit.bodyweight,
    'timed' || 'distance' => LoadUnit.timed,
    _ => LoadUnit.kg,
  };

  // ------------------------------------------------------- live helpers

  @override
  LoadSteps loadSteps({required String gymId, required String exerciseId}) {
    final e = catalog.exercise(exerciseId);
    if (e == null) return const LoadSteps(LoadUnit.kg, []);
    final unit = unitFor(e);
    if (unit == LoadUnit.bodyweight || unit == LoadUnit.timed) {
      return LoadSteps(unit, const []);
    }
    final g = store.gym(gymId);
    final set = _equipmentSetAt(e, g);
    final loads = <int>{};
    for (final id in set) {
      final eq = catalog.equipmentById(id);
      if (eq == null) continue;
      final item = g?.kit[id];
      if (eq.load == 'barbell') {
        final bar = _barSetupOf(g, id);
        loads.addAll(_barbellLoads(bar));
      } else if (eq.load == e.load) {
        final w = item?.weightsG ?? const <int>[];
        loads.addAll(w.isNotEmpty ? w : defaultWeightsFor(id, eq.load));
      }
    }
    if (loads.isEmpty && e.load == customWeightLoad) {
      loads.addAll(customWeightsG);
    }
    // An own exercise names no kit: the dumbbells this gym has, if listed.
    if (loads.isEmpty && e.load == 'dumbbell') {
      loads.addAll(g?.kit['dumbbells']?.weightsG ?? const []);
    }
    if (loads.isEmpty) loads.addAll(defaultWeightsG[e.load] ?? const []);
    return LoadSteps(unit, loads.toList()..sort());
  }

  /// The equipment set this gym can load the exercise with (the first it has
  /// all of, else the first listed).
  Set<String> _equipmentSetAt(Exercise e, Gym? g) {
    final have = {...?g?.equipmentIds, bodyweight};
    return e.equipmentSets.firstWhere(
      have.containsAll,
      orElse: () => e.equipmentSets.first,
    );
  }

  /// The bar item [barId] (`barbell`, `ez-bar`, `trap-bar`) with this gym's
  /// plates. Bar weight: the item's first weight, else the standard 20 kg
  /// bar. Plate pairs: the multiplicity of each size in the `plates` item;
  /// null (unlimited standard plates) when none are listed.
  BarSetup _barSetupOf(Gym? g, String barId) {
    final w = g?.kit[barId]?.weightsG ?? const <int>[];
    final plates = g?.kit['plates']?.weightsG ?? const <int>[];
    Map<int, int>? pairs;
    if (plates.isNotEmpty) {
      pairs = {};
      for (final p in plates) {
        if (p > 0) pairs[p] = (pairs[p] ?? 0) + 1;
      }
    }
    return BarSetup(
      barG: w.isNotEmpty && w.first > 0 ? w.first : standardBarG,
      pairs: pairs,
    );
  }

  /// Every total the bar makes from its plates, ascending. Without a plate
  /// list: the bar up to 300 kg in 2.5 kg steps (a pair of 1.25s).
  List<int> _barbellLoads(BarSetup bar) {
    final pairs = bar.pairs;
    if (pairs == null) {
      return [for (var g = bar.barG; g <= 300000; g += 2500) g];
    }
    return barSteps(barG: bar.barG, pairs: pairs);
  }

  @override
  BarSetup? barSetup({required String gymId, required String exerciseId}) {
    final e = catalog.exercise(exerciseId);
    if (e == null || e.load != 'barbell') return null;
    final g = store.gym(gymId);
    for (final id in _equipmentSetAt(e, g)) {
      if (catalog.equipmentById(id)?.load == 'barbell') {
        return _barSetupOf(g, id);
      }
    }
    return null;
  }

  @override
  LastTime? lastTime({
    required String gymId,
    required String exerciseId,
    Variant? variant,
  }) {
    if (variant != null) {
      final e = catalog.exercise(exerciseId);
      if (e != null) {
        return _lastTimeFor(
          gymId,
          e,
          variant,
          ProgramState.read(store).ledgerOrEmpty,
          store.workouts(),
        );
      }
    }
    return _lastTimeIn(store.workouts(), gymId, exerciseId);
  }

  /// Variant-aware last time (plan 1.5): same-variant sessions first; with
  /// none, a pre-program ("any") session with its load kept and its reps
  /// capped at the variant's range top (Epley at a kept load keeps the reps,
  /// so only the range moves them); never the other variant.
  LastTime? _lastTimeFor(
    String gymId,
    Exercise e,
    Variant variant,
    Ledger ledger,
    List<WorkoutRecord> workouts,
  ) {
    final split = historyForVariant(workouts, ledger, variant);
    final same = _lastTimeIn(split.same, gymId, e.id);
    if (same != null) return same;
    final any = _lastTimeIn(split.any, gymId, e.id);
    if (any == null) return null;
    final (_, hi) = repRange(e, variant: variant);
    return LastTime(
      workoutUuid: any.workoutUuid,
      atMs: any.atMs,
      sets: [
        for (final s in any.sets)
          PlannedSet(loadG: s.loadG, reps: min(s.reps, hi)),
      ],
    );
  }

  LastTime? _lastTimeIn(
    List<WorkoutRecord> ws,
    String gymId,
    String exerciseId,
  ) {
    for (final w in ws.reversed) {
      if (w.gymId != gymId) continue;
      final sets = w.doneSets.where((s) => s.exerciseId == exerciseId).toList()
        ..sort((a, b) => a.setOrdinal.compareTo(b.setOrdinal));
      if (sets.isEmpty) continue;
      return LastTime(
        workoutUuid: w.uuid,
        atMs: w.startedAtMs,
        sets: [
          for (final s in sets) PlannedSet(loadG: s.loadG, reps: s.reps ?? 0),
        ],
      );
    }
    return null;
  }

  // ---------------------------------------------------- starting weights

  @override
  Map<String, int> startingWeights() => loadStartingWeights(store);

  @override
  void setStartingWeight(String exerciseId, int? loadG) {
    final e = catalog.exercise(exerciseId);
    if (e == null) throw ArgumentError('unknown exercise $exerciseId');
    final unit = unitFor(e);
    if (unit != LoadUnit.kg && unit != LoadUnit.ea) {
      throw ArgumentError('$exerciseId takes no weight');
    }
    if (loadG != null && !validStartingWeight(loadG)) {
      throw ArgumentError('starting weight out of range: $loadG g');
    }
    final all = {...startingWeights()};
    if (loadG == null) {
      if (all.remove(exerciseId) == null) return;
    } else {
      all[exerciseId] = loadG;
    }
    saveStartingWeights(store, all);
  }

  @override
  int? startingLoad({required String gymId, required String exerciseId}) =>
      _startingLoad(gymId, exerciseId, startingWeights(), store.workouts());

  // ------------------------------------------------- rest-screen planner

  /// The equipment ids [e] needs here: its first usable set minus bodyweight.
  List<String> _usedKit(Exercise e, Set<String> kit) {
    final have = {...kit, bodyweight};
    for (final set in e.equipmentSets) {
      if (have.containsAll(set)) return [for (final i in set) i];
    }
    return const [];
  }

  bool _plannable(Exercise e, Set<String> kit) =>
      e.load != 'timed' && e.load != 'distance' && e.availableWith(kit);

  @override
  List<Equipment> planNextEquipment({required String gymId}) {
    final kit = store.gym(gymId)?.equipmentIds ?? const <String>{};
    final have = {...kit, bodyweight};
    final unlocked = <String>{};
    for (final e in catalog.plannable) {
      if (!_plannable(e, kit)) continue;
      for (final set in e.equipmentSets) {
        if (have.containsAll(set)) unlocked.addAll(set);
      }
    }
    return [
      for (final q in catalog.equipment)
        if (unlocked.contains(q.id)) q,
    ];
  }

  @override
  List<PlanCandidate> planNextCandidates({
    required String gymId,
    required SessionSnapshot session,
    PlanNextFilter filter = const PlanNextFilter(),
  }) {
    final kit = store.gym(gymId)?.equipmentIds ?? const <String>{};
    final status = muscleStatus(gymId: gymId, forPlan: true);
    final workouts = store.workouts();
    final today = session.muscles.toSet();
    final pending = <String>{};
    final pendingOrder = <String, int>{};
    final logged = <String>{};
    for (final x in session.exercises) {
      if (x.sets.any((q) => q.state == SetState.pending)) {
        pending.add(x.exerciseId);
        pendingOrder.putIfAbsent(x.exerciseId, () => pendingOrder.length);
      }
      if (x.anyLogged) logged.add(x.exerciseId);
    }
    final have = {...kit, bodyweight};
    bool equipmentOk(Exercise e) {
      if (filter.equipment.isEmpty) return true;
      if (filter.equipment.contains(bodyweight) && e.load == bodyweight) {
        return true;
      }
      return e.equipmentSets.any(
        (set) => have.containsAll(set) && set.any(filter.equipment.contains),
      );
    }

    final rows = <(Exercise, bool)>[];
    for (final e in catalog.plannable) {
      if (!_plannable(e, kit) || !equipmentOk(e)) continue;
      final inSession = pending.contains(e.id) || logged.contains(e.id);
      if (inSession && !filter.includePlanned) continue;
      final todays = e.primary.any(today.contains);
      final rested = e.primary.every((m) => !(status[m]?.resting ?? false));
      if (!(todays ||
          filter.scope == PlanScope.all ||
          (filter.scope == PlanScope.anyRested && rested))) {
        continue;
      }
      rows.add((e, todays));
    }
    final historyCount = <String, int>{};
    for (final w in workouts.where((w) => w.gymId == gymId)) {
      for (final id in _pickHistory(w)) {
        historyCount[id] = (historyCount[id] ?? 0) + 1;
      }
    }
    // fold, not reduce: a catalogue entry with no primary muscle is safe.
    int days(Exercise e) => e.primary
        .map((m) => status[m]?.daysSince ?? 1 << 20)
        .fold(1 << 20, min);
    // Planned lifts still to do come first, in the exact order they will be
    // done in the workout; then today's muscles, then rested ones (longest
    // rested first); in each: lifts he has history on, compounds before
    // isolation, then by name.
    rows.sort((a, b) {
      final pa = pendingOrder[a.$1.id];
      final pb = pendingOrder[b.$1.id];
      if (pa != null || pb != null) {
        if (pa == null) return 1;
        if (pb == null) return -1;
        return pa.compareTo(pb);
      }
      if (a.$2 != b.$2) return a.$2 ? -1 : 1;
      if (!a.$2) {
        final d = days(b.$1).compareTo(days(a.$1));
        if (d != 0) return d;
      }
      final ha = (historyCount[a.$1.id] ?? 0) > 0;
      final hb = (historyCount[b.$1.id] ?? 0) > 0;
      if (ha != hb) return ha ? -1 : 1;
      if (a.$1.isCompound != b.$1.isCompound) return a.$1.isCompound ? -1 : 1;
      return a.$1.name.compareTo(b.$1.name);
    });
    // U1/U2 grouping inputs: what is resting, what already did its share
    // today (done sets, primary muscle), and what a swap could replace.
    final muscleNames = {for (final m in catalog.muscles) m.id: m.name};
    final restingLast = <String, int>{
      for (final st in status.values)
        if (st.resting && st.lastTrainedAtMs != null)
          st.muscleId: st.lastTrainedAtMs!,
    };
    final hardToday = <String, int>{};
    final remaining = <PlanRemaining>[];
    for (final x in session.exercises) {
      final ex = catalog.exercise(x.exerciseId);
      if (ex == null) continue;
      final doneN = x.sets.where((q) => q.state == SetState.done).length;
      for (final m in ex.primary) {
        hardToday[m] = (hardToday[m] ?? 0) + doneN;
      }
      if (pending.contains(x.exerciseId) && !x.anyLogged) {
        remaining.add(PlanRemaining(x.exerciseId, ex.name, ex.primary));
      }
    }
    final out = <PlanCandidate>[];
    for (final (e, todays) in rows.take(max(0, filter.limit))) {
      final unit = unitFor(e);
      final last = _lastTimeIn(workouts, gymId, e.id);
      final kitNames = [
        for (final id in _usedKit(e, kit))
          if (id != bodyweight) catalog.equipmentById(id)?.name ?? id,
      ];
      final cls = classifyPlanCandidate(
        inPlan: pending.contains(e.id),
        primary: e.primary,
        muscleNames: muscleNames,
        restingLastMs: restingLast,
        hardSetsToday: hardToday,
        remaining: remaining,
        tzOffsetMin: _tz(),
      );
      out.add(
        PlanCandidate(
          exerciseId: e.id,
          name: e.name,
          primary: e.primary,
          unit: unit,
          equipment: kitNames.isEmpty ? 'Bodyweight' : kitNames.join(' + '),
          todaysMuscle: todays,
          inPlan: pending.contains(e.id),
          done: logged.contains(e.id) && !pending.contains(e.id),
          last: last,
          lastLine: last == null ? null : _lastLine(last.sets, unit),
          group: cls.group,
          reason: cls.reason,
          replacesExerciseId: cls.replacesExerciseId,
          replacesName: cls.replacesName,
        ),
      );
    }
    // Keep good swaps ordered to match the workout sequence of the planned
    // exercises they replace (preserving tie-breaking order within each target
    // and keeping todaysMuscle ordering intact).
    final swapTargets = <int, int>{};
    for (var i = 0; i < out.length; i++) {
      final c = out[i];
      if (c.group == PlanGroup.goodSwap && c.replacesExerciseId != null) {
        final rank = pendingOrder[c.replacesExerciseId!];
        if (rank != null) swapTargets[i] = rank;
      }
    }
    if (swapTargets.length > 1) {
      for (final todaysFlag in const [true, false]) {
        final idxs = [
          for (var i = 0; i < out.length; i++)
            if (out[i].group == PlanGroup.goodSwap &&
                out[i].todaysMuscle == todaysFlag)
              i,
        ];
        if (idxs.length <= 1) continue;
        final ordered = [for (final i in idxs) (i, out[i])]
          ..sort((a, b) {
            final ra = swapTargets[a.$1] ?? 1 << 20;
            final rb = swapTargets[b.$1] ?? 1 << 20;
            final cmp = ra.compareTo(rb);
            return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
          });
        for (var k = 0; k < idxs.length; k++) {
          out[idxs[k]] = ordered[k].$2;
        }
      }
    }
    return out;
  }

  /// The plan as a throwaway snapshot, so the rest planner's query can rank
  /// against it. Nothing is stored.
  SessionSnapshot _preview(SessionPlan plan) => Session.start(
    plan,
    nowMs: _now(),
    tzOffsetMin: _tz(),
    workoutUuid: 'plan-preview',
  );

  @override
  List<PlanCandidate> planSwapOptions({
    required SessionPlan plan,
    required String exerciseId,
    int limit = 8,
  }) {
    final cur = catalog.exercise(exerciseId);
    if (cur == null) return const [];
    final all = planNextCandidates(
      gymId: plan.gymId,
      session: _preview(plan),
      filter: const PlanNextFilter(scope: PlanScope.anyRested, limit: 1000),
    );
    final out =
        [
          for (final c in all)
            if (c.primary.any(cur.primary.contains)) c,
        ]..sort((a, b) {
          final x = catalog.exercise(a.exerciseId);
          final y = catalog.exercise(b.exerciseId);
          return x == null || y == null
              ? a.name.compareTo(b.name)
              : compareSwaps(cur, x, y);
        });
    return out.take(limit).toList();
  }

  @override
  List<PlanCandidate> planAddOptions({
    required SessionPlan plan,
    int limit = 12,
  }) => planNextCandidates(
    gymId: plan.gymId,
    session: _preview(plan),
    filter: PlanNextFilter(limit: limit),
  );

  // TODO(#85): build this with the shared formatSet once #85 is on main.
  /// "3 × 10 · 18 kg each hand", "10, 10, 8 · 22 kg", "3 × 8" (bodyweight).
  String _lastLine(List<PlannedSet> sets, LoadUnit unit) {
    final reps = sets.map((s) => s.reps).toSet();
    final work = reps.length == 1
        ? '${sets.length} \u00d7 ${reps.first}'
        : sets.map((s) => s.reps).join(', ');
    final loads = [for (final s in sets) s.loadG].whereType<int>();
    if (loads.isEmpty || unit == LoadUnit.bodyweight) return work;
    final top = loads.reduce(max);
    final same = loads.toSet().length == 1 && loads.length == sets.length;
    return '$work \u00b7 ${same ? '' : 'up to '}${_kg(top, unit)}';
  }

  @override
  PlannedAdd? plannedAdd({
    required String gymId,
    required String exerciseId,
    List<String> muscles = const [],
    int sets = 3,
    bool openReps = false,
  }) {
    final e = catalog.exercise(exerciseId);
    if (e == null || e.load == 'timed' || e.load == 'distance') return null;
    final settings = store.settings();
    var item = _plannedItem(
      e,
      gymId: gymId,
      sets: sets,
      restS: e.isCompound ? settings.restCompoundS : settings.restIsolationS,
      status: muscleStatus(gymId: gymId),
      picked: muscles,
      starts: startingWeights(),
      workouts: store.workouts(),
    );
    if (openReps && item.unit == LoadUnit.bodyweight) {
      item = _openReps(item, gymId);
    }
    // A session knows no own weights: a kg lift is a `stack` there.
    return PlannedAdd(item, e.load == customWeightLoad ? 'stack' : e.load);
  }

  /// [item] as "as many as you can": no target to reach, so each set starts on
  /// the reps of the same set last time (at any gym: a bodyweight set is the
  /// same everywhere). It still holds a number, because the lock screen can
  /// only log a set that has one.
  PlannedItem _openReps(PlannedItem item, String gymId) {
    List<int> last = const [];
    for (final w in store.workouts().reversed) {
      last = [
        for (final s in w.doneSets)
          if (s.exerciseId == item.exerciseId &&
              s.kind == SetKind.reps &&
              (s.loadG ?? 0) == 0 &&
              (s.reps ?? 0) > 0)
            s.reps!,
      ];
      if (last.isNotEmpty) break;
    }
    return PlannedItem(
      exerciseId: item.exerciseId,
      name: item.name,
      unit: item.unit,
      sets: [
        for (var i = 0; i < item.sets.length; i++)
          PlannedSet(
            loadG: null,
            reps: last.isEmpty ? openRepsFirst : last[min(i, last.length - 1)],
          ),
      ],
      repLo: item.repLo,
      repHi: item.repHi,
      restS: item.restS,
      reason: last.isEmpty
          ? 'You added this. As many as you can.'
          : 'You added this. As many as you can; last time '
                '${last.join(', ')}.',
      primary: item.primary,
      openReps: true,
    );
  }

  @override
  List<FlexOption> flexOptions({
    required String gymId,
    List<String> muscles = const [],
  }) {
    final kit = store.gym(gymId)?.equipmentIds ?? const <String>{};
    final last = <String, WorkoutRecord>{};
    final bestReps = <String, int>{};
    for (final w in store.workouts()) {
      for (final s in w.doneSets) {
        if (s.kind != SetKind.reps) continue;
        last[s.exerciseId] = w;
        if ((s.loadG ?? 0) == 0 && (s.reps ?? 0) > 0) {
          bestReps[s.exerciseId] = max(
            bestReps[s.exerciseId] ?? 0,
            s.reps ?? 0,
          );
        }
      }
    }
    final out = [
      for (final e in catalog.exercises)
        if (e.load != 'timed' &&
            e.load != 'distance' &&
            !catalog.isHidden(e.id))
          FlexOption(
            exerciseId: e.id,
            name: e.name,
            primary: e.primary,
            unit: unitFor(e),
            equipment: [
              for (final id
                  in e.availableWith(kit)
                      ? _usedKit(e, kit)
                      : e.equipmentSets.first)
                if (id != bodyweight) catalog.equipmentById(id)?.name ?? id,
            ].join(' + '),
            kitHere: e.availableWith(kit),
            todays: e.primary.any(muscles.contains),
            custom: catalog.isCustom(e.id),
            lastLine: last[e.id] == null
                ? null
                : _lastLine([
                    for (final s in last[e.id]!.doneSets)
                      if (s.exerciseId == e.id && s.kind == SetKind.reps)
                        PlannedSet(loadG: s.loadG, reps: s.reps ?? 0),
                  ], unitFor(e)),
            bestReps: unitFor(e) == LoadUnit.bodyweight ? bestReps[e.id] : null,
          ),
    ];
    // What this gym can do first, then what he has done before, then by name.
    out.sort((a, b) {
      if (a.kitHere != b.kitHere) return a.kitHere ? -1 : 1;
      final ha = a.lastLine != null, hb = b.lastLine != null;
      if (ha != hb) return ha ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  @override
  bool startingWeightGymScoped(String exerciseId) {
    final e = catalog.exercise(exerciseId);
    return e != null && _gymScopedLoad(e);
  }

  /// A stack (machine) weight means nothing at another gym's machine, so only
  /// history at this gym retires its starting weight (B76). Dumbbells and
  /// bars weigh the same anywhere.
  bool _gymScopedLoad(Exercise e) => e.load == 'stack';

  /// [startingLoad] with the stored weights and history read once by the
  /// caller (suggest builds every item from one read).
  int? _startingLoad(
    String gymId,
    String exerciseId,
    Map<String, int> starts,
    List<WorkoutRecord> workouts,
  ) {
    final typed = starts[exerciseId];
    if (typed == null) return null;
    // An import can carry an id this build treats as unloaded: never give
    // a bodyweight or timed lift a load.
    final e = catalog.exercise(exerciseId);
    if (e == null) return null;
    final unit = unitFor(e);
    if (unit != LoadUnit.kg && unit != LoadUnit.ea) return null;
    if (hasLoggedHistory(
      exerciseId,
      workouts,
      gymId: _gymScopedLoad(e) ? gymId : null,
    )) {
      return null;
    }
    final steps = loadSteps(gymId: gymId, exerciseId: exerciseId);
    if (steps.loadsG.isEmpty) return typed;
    // Same rule as progression: the load must exist at this gym, so snap
    // down to the nearest one it has (the lightest if all are heavier).
    return steps.loadsG.lastWhere(
      (l) => l <= typed,
      orElse: () => steps.loadsG.first,
    );
  }

  @override
  List<StartingWeightLift> startingWeightLifts({required String gymId}) {
    final stored = startingWeights();
    final workouts = store.workouts();
    final order = loadRotation(store).order;
    final types = [
      for (final id in order.isEmpty ? defaultRotationOrder : order)
        if (workoutType(id) case final t? when t.muscles.isNotEmpty) t,
    ];
    final out = <StartingWeightLift>[];
    final seen = <String>{};
    StartingWeightLift row(Exercise e, String? typeId) => StartingWeightLift(
      exerciseId: e.id,
      name: e.name,
      unit: unitFor(e),
      typeId: typeId,
      loadG: stored[e.id],
      hasHistory: hasLoggedHistory(
        e.id,
        workouts,
        gymId: _gymScopedLoad(e) ? gymId : null,
      ),
    );
    // First the lifts his next session of each type would plan (the
    // picker's seed: stored sessions + 1), then every other loaded lift this
    // gym has, so a lift a later seed rotates in is never missing.
    final seed = counters().sessionsTotal + 1;
    for (final t in types) {
      final plan = suggest(
        gymId: gymId,
        muscleIds: t.muscles,
        typeId: t.id,
        minutes: 60,
        seed: seed,
      );
      for (final item in plan.items) {
        if (item.unit != LoadUnit.kg && item.unit != LoadUnit.ea) continue;
        final e = catalog.exercise(item.exerciseId);
        if (e != null && seen.add(e.id)) out.add(row(e, t.id));
      }
    }
    final kit = store.gym(gymId)?.equipmentIds ?? const <String>{};
    final rest = [
      for (final e in catalog.exercises)
        if (!seen.contains(e.id) &&
            !catalog.isHidden(e.id) &&
            (extrasLeavePlan || !catalog.isCustom(e.id)) &&
            (stored.containsKey(e.id) ||
                (e.availableWith(kit) &&
                    (unitFor(e) == LoadUnit.kg || unitFor(e) == LoadUnit.ea))))
          e,
    ]..sort((a, b) => a.name.compareTo(b.name));
    for (final e in rest) {
      out.add(row(e, null));
    }
    return out;
  }

  // ----------------------------------------------------- finish, resume

  /// Stores a finished workout once. A uuid already stored (deleted ones
  /// included) is left alone: a Finish retry after a failed journal delete
  /// must not overwrite sets edited in history or resurrect a delete.
  @override
  void saveFinished(SessionSnapshot snapshot, {List<HrSample> hr = const []}) {
    if (!snapshot.finished) {
      throw ArgumentError('saveFinished needs a finished snapshot');
    }
    if (store.hasWorkout(snapshot.workoutUuid)) return;
    void save() => store.upsertWorkout(
      snapshot.toRecord(),
      snapshotJson: snapshot.encode(),
      hr: hr,
    );
    if (!extrasLeavePlan) return save();
    // Together: a retry stops at the stored workout and would skip the rest.
    store.transaction(() {
      save();
      settleSavedWorkouts(store);
      endTodaysKept(store, snapshot.typeId);
    });
  }

  @override
  ProgramWrite finishWorkout(
    SessionSnapshot snapshot, {
    List<HrSample> hr = const [],
    bool rotation = false,
    ProgramFinish? program,
  }) {
    if (!snapshot.finished) {
      throw ArgumentError('finishWorkout needs a finished snapshot');
    }
    return store.transaction(() {
      saveFinished(snapshot, hr: hr);
      if (rotation) {
        rotationAfterFinish(
          store,
          snapshot.typeId,
          workoutUuid: snapshot.workoutUuid,
        );
      }
      if (program == null) return ProgramWrite.none;
      return _programFinish(snapshot, program);
    });
  }

  /// The ledger + program part of [finishWorkout], inside its transaction.
  /// Re-derives the day from the stored state as of the session's start, so
  /// the live and the recovery paths write the same entry.
  ProgramWrite _programFinish(SessionSnapshot s, ProgramFinish input) {
    final type = DayType.tryParse(s.typeId);
    if (type == null) return ProgramWrite.none;
    final st = ProgramState.read(store);
    if (st.corrupt) {
      try {
        backUpCorruptBlobs(store, st);
      } on Object {
        // Best effort: a failed backup never costs him the workout.
      }
      return ProgramWrite.corrupt;
    }
    final prog = st.program.program;
    final ledger = st.ledger.ledger!;
    if (prog == null) return ProgramWrite.inactive;
    if (ledger.has(s.workoutUuid)) return ProgramWrite.already;
    // A workout he deleted (a stale journal recovered) moves nothing.
    if (store.workout(s.workoutUuid) == null) return ProgramWrite.inactive;
    // A stale journal of a session from before this block: no entry.
    if (s.startedAtMs < prog.blockStartedMs) return ProgramWrite.inactive;
    // Working out the entry must never cost him the workout: a bug in the
    // program maths skips the program part (the session then counts as
    // "any"). Only the writes below roll the finish back.
    final Ledger nextLedger;
    final Program next;
    try {
      (nextLedger, next) = _programAfter(s, input, prog, ledger, type);
    } on _NoDay {
      return ProgramWrite.inactive;
    } on Object {
      return ProgramWrite.failed;
    }
    store.saveSetting(
      programLedgerSettingKey,
      st.ledger.encodeForWrite(nextLedger),
    );
    store.saveSetting(programSettingKey, st.program.encodeForWrite(next));
    return ProgramWrite.written;
  }

  (Ledger, Program) _programAfter(
    SessionSnapshot s,
    ProgramFinish input,
    Program prog,
    Ledger ledger,
    DayType type,
  ) {
    final all = store.workouts();
    final before = orderedEntries(
      ledger,
      workoutKeys(all, beforeMs: s.startedAtMs),
    );
    final day =
        input.day ??
        planProgramDay(
          program: prog,
          ordered: before,
          type: type,
          loadsFor: (id) => loadSteps(gymId: s.gymId, exerciseId: id).loadsG,
          nowMs: s.startedAtMs,
          tzOffsetMs: s.tzOffsetMin * 60000,
          variant: input.variant,
        );
    // A started day of another type (a caller bug) never writes.
    if (day == null || day.type != type) throw const _NoDay();
    final byUuid = {for (final w in all) w.uuid: w};
    final mainId = day.main?.exerciseId;
    final out = programAfterFinish(
      day: day,
      program: prog,
      done: s,
      input: input,
      tmHistory: mainId == null || !day.tags.contains(LedgerTags.calibration)
          ? const []
          : tmExposuresFor(mainId, before, byUuid),
    );
    final nextLedger = ledger.withEntry(s.workoutUuid, out.entry);
    final keys = workoutKeys(all);
    final next = rampOnStepComplete(
      program: out.program,
      before: orderedEntries(ledger, keys),
      after: orderedEntries(nextLedger, keys),
      workouts: {for (final w in all) w.uuid: w},
      catalog: catalog,
      nowMs: s.endedAtMs ?? s.startedAtMs,
      tzOffsetMs: s.tzOffsetMin * 60000,
    );
    return (nextLedger, next);
  }

  @override
  ProgramDay? programDay({
    required String gymId,
    required String typeId,
    Variant? variant,
  }) {
    final type = DayType.tryParse(typeId);
    if (type == null) return null;
    final st = ProgramState.read(store);
    if (st.corrupt) {
      try {
        backUpCorruptBlobs(store, st);
      } on Object {
        // The backup is best effort; the session runs without the program.
      }
      return null;
    }
    final prog = st.program.program;
    if (prog == null) return null;
    return planProgramDay(
      program: prog,
      ordered: orderedEntries(st.ledger.ledger!, workoutKeys(store.workouts())),
      type: type,
      loadsFor: (id) => loadSteps(gymId: gymId, exerciseId: id).loadsG,
      nowMs: _now(),
      tzOffsetMs: _tz() * 60000,
      variant: variant,
    );
  }

  @override
  bool isStored(String workoutUuid) => store.hasWorkout(workoutUuid);

  @override
  ({RecoveryAction action, SessionSnapshot? snapshot}) recover(
    String? journalText, {
    String? hrText,
  }) {
    final last = journalText == null ? null : readJournal(journalText).last;
    if (last == null) return (action: RecoveryAction.none, snapshot: null);
    if (store.hasWorkout(last.workoutUuid)) {
      return (action: RecoveryAction.deleteJournal, snapshot: last);
    }
    if (last.finished) {
      saveFinished(last, hr: hrText == null ? const [] : readHrJsonl(hrText));
      return (action: RecoveryAction.savedThenDelete, snapshot: last);
    }
    return (action: RecoveryAction.offerResume, snapshot: last);
  }

  // ------------------------------------------------- summary, history

  @override
  WorkoutSummary? summaryOrNull(String workoutUuid) =>
      store.workout(workoutUuid) == null ? null : summary(workoutUuid);

  @override
  SessionInsights? insightsOrNull(String workoutUuid) {
    final all = store.workouts();
    final i = all.indexWhere((w) => w.uuid == workoutUuid);
    if (i < 0) return null;
    final earlier = all.sublist(0, i);
    return sessionInsights(
      all[i],
      earlier,
      catalog,
      pbCount: _pbs(all[i], earlier).length,
    );
  }

  @override
  WorkoutSummary summary(String workoutUuid) {
    final all = store.workouts();
    final i = all.indexWhere((w) => w.uuid == workoutUuid);
    if (i < 0) throw ArgumentError('unknown workout $workoutUuid');
    final w = all[i];
    final earlier = all.sublist(0, i);
    WorkoutRecord? prevSameType;
    if (w.typeId != null) {
      for (final p in earlier.reversed) {
        if (p.typeId == w.typeId) {
          prevSameType = p;
          break;
        }
      }
    }
    final vol = w.volumeGReps / 1000.0;
    final prevVol = prevSameType == null
        ? null
        : prevSameType.volumeGReps / 1000.0;
    final weighted = _weightedSets(w);
    return WorkoutSummary(
      uuid: w.uuid,
      volumeKg: vol,
      volumeDeltaPct: prevVol == null || prevVol == 0
          ? null
          : (vol - prevVol) / prevVol * 100,
      setCount: w.doneSets.length,
      setsPerMuscle: weighted,
      musclesLit: [
        for (final m in catalog.muscles)
          // Same bar as the Body tab's lit/resting (hardSetThreshold), so the
          // headline count never exceeds what the body map shows.
          if ((weighted[m.id] ?? 0) >= hardSetThreshold) m.id,
      ],
      pbs: _pbs(w, earlier),
      weeklyStreak: weeklyStreak([
        for (final x in all.sublist(0, i + 1))
          if (x.doneSets.isNotEmpty) x,
      ]),
      durationMs: w.durationMs,
    );
  }

  /// One best per lift at most ([liftBestOf]), in the workout's order.
  List<Pb> _pbs(WorkoutRecord w, List<WorkoutRecord> earlier) {
    final now = <String, List<SetRecord>>{};
    for (final s in w.doneSets) {
      if (s.kind == SetKind.reps) (now[s.exerciseId] ??= []).add(s);
    }
    final out = <Pb>[];
    for (final MapEntry(key: id, value: sets) in now.entries) {
      final b = liftBestOf(sets, [
        for (final p in earlier)
          for (final s in p.doneSets)
            if (s.exerciseId == id) s,
      ]);
      if (b == null) continue;
      out.add(
        Pb(
          exerciseId: id,
          name: sets.first.exerciseName,
          kind: b.kind,
          loadG: b.loadG == 0 ? null : b.loadG,
          reps: b.reps,
          // Bodyweight (0) to weighted: there was no earlier load.
          wasLoadG: b.wasLoadG == 0 ? null : b.wasLoadG,
          wasReps: b.wasReps,
        ),
      );
    }
    return out;
  }

  /// Consecutive local weeks (Monday start) with 2+ sessions, ending at the
  /// week of the latest workout given. A current week still under 2 does not
  /// break the streak; it just is not counted yet.
  int weeklyStreak(List<WorkoutRecord> workouts) {
    if (workouts.isEmpty) return 0;
    final perWeek = <int, int>{};
    for (final w in workouts) {
      final k = _weekKey(w.startedAtMs, w.tzOffsetMin);
      perWeek[k] = (perWeek[k] ?? 0) + 1;
    }
    var week = _weekKey(workouts.last.startedAtMs, workouts.last.tzOffsetMin);
    if ((perWeek[week] ?? 0) < 2) week -= 1;
    var n = 0;
    while ((perWeek[week] ?? 0) >= 2) {
      n++;
      week -= 1;
    }
    return n;
  }

  @override
  List<HistoryRow> history({int limit = 100, int offset = 0}) =>
      historySearch(const HistoryQuery(), limit: limit, offset: offset);

  @override
  List<HistoryRow> historySearch(
    HistoryQuery query, {
    int limit = 100,
    int offset = 0,
  }) {
    final gyms = {for (final g in store.gyms()) g.id: g.name};
    final words = [
      for (final w
          in query.text
              .toLowerCase()
              .replaceAll('-', ' ')
              .split(RegExp(r'\s+')))
        if (w.isNotEmpty) w,
    ];
    bool matches(WorkoutRecord w) {
      if (query.mixedOnly) {
        if (w.typeId != null) return false;
      } else if (query.typeId != null && w.typeId != query.typeId) {
        return false;
      }
      if (query.gymId != null && w.gymId != query.gymId) return false;
      final since = query.sinceMs;
      if (since != null && w.startedAtMs < since) return false;
      if (words.isEmpty) return true;
      for (final s in w.doneSets) {
        final name = s.exerciseName.toLowerCase().replaceAll('-', ' ');
        if (words.every(name.contains)) return true;
      }
      return false;
    }

    final all = store
        .workouts()
        .reversed
        .where(matches)
        .skip(offset)
        .take(limit);
    return [
      for (final w in all)
        HistoryRow(
          uuid: w.uuid,
          startedAtMs: w.startedAtMs,
          tzOffsetMin: w.tzOffsetMin,
          gymId: w.gymId,
          gymName: gyms[w.gymId] ?? '',
          typeId: w.typeId,
          durationMs: w.durationMs,
          volumeKg: w.volumeGReps / 1000.0,
          setCount: w.doneSets.length,
        ),
    ];
  }

  @override
  Counters counters() {
    // A start-then-finish with nothing done is not a session (gate).
    final all = store.workouts().where((w) => w.doneSets.isNotEmpty).toList();
    final now = _now();
    var done = 0;
    var tap = 0;
    var cold = 0;
    final versions = <String, int>{};
    for (final w in all) {
      versions[w.appVersion] = (versions[w.appVersion] ?? 0) + 1;
      for (final s in w.doneSets) {
        if (s.kind != SetKind.reps) continue; // R4: timed blocks left out
        done++;
        if (s.completion == Completion.tapUnchanged) tap++;
        if (s.completion == Completion.coldStart) cold++;
      }
    }
    return Counters(
      sessionsTotal: all.length,
      sessionsLast14Days: all
          .where((w) => now - w.startedAtMs < 14 * 24 * 3600 * 1000)
          .length,
      firstSessionAtMs: all.isEmpty ? null : all.first.startedAtMs,
      doneSets: done,
      tapUnchangedSets: tap,
      coldStartSets: cold,
      appVersions: versions,
      medianSwapsPerSession: _median([for (final w in all) w.swaps]),
      workoutsDeleted: store.deletedWorkoutUuids().length,
    );
  }

  // ------------------------------------------------ delete and edit

  @override
  DeletedWorkout? deleteWorkout(String uuid, {bool rotation = false}) {
    final w = store.workout(uuid);
    if (w == null) return null;
    final at = _now();
    // The soft delete and the program ledger entry's removal are one
    // transaction (plan 1.9, B5). An unreadable ledger never blocks the
    // delete: it is left alone. Nothing else rewinds (TMs stay).
    final String? entryBefore;
    try {
      entryBefore = store.transaction(() {
        if (!store.deleteWorkout(uuid, at)) throw const _NotDeleted();
        final lp = LedgerParse.parse(store.setting(programLedgerSettingKey));
        final l = lp.ledger;
        final e = l?.entries[uuid];
        if (l == null || e == null) return null;
        store.saveSetting(
          programLedgerSettingKey,
          lp.encodeForWrite(l.without(uuid)),
        );
        return jsonEncode(e.toJson());
      });
    } on _NotDeleted {
      return null;
    }
    // The rotation stays a separate, cosmetic write: a failure (he can tap
    // the right row) never undoes the delete.
    Rotation? before;
    if (rotation) {
      try {
        before = rotationAfterDelete(store, uuid, w.typeId);
      } on Object {
        before = null;
      }
    }
    return DeletedWorkout(
      uuid: uuid,
      deletedAtMs: at,
      rotationBefore: before,
      ledgerEntryBefore: entryBefore,
    );
  }

  @override
  bool undoDelete(
    String uuid, {
    Rotation? rotationBefore,
    String? ledgerEntryBefore,
  }) {
    final ok = store.transaction(() {
      if (!store.restoreWorkout(uuid)) return false;
      if (ledgerEntryBefore != null) {
        final lp = LedgerParse.parse(store.setting(programLedgerSettingKey));
        final l = lp.ledger;
        if (l != null && !l.has(uuid)) {
          final e = LedgerEntry.fromJson(
            Json.decode(ledgerEntryBefore, 'ledger entry'),
            'ledger entry',
          );
          store.saveSetting(
            programLedgerSettingKey,
            lp.encodeForWrite(l.withEntry(uuid, e)),
          );
        }
      }
      return true;
    });
    if (!ok) return false;
    if (rotationBefore == null) return true;
    try {
      // Put the rotation back only if it is still what the delete left
      // (pointer on this type). Anything he changed since is kept.
      final type = store.workout(uuid)?.typeId;
      if (type != null &&
          rotationBefore.order.contains(type) &&
          loadRotation(store) == rotationBefore.pointAt(type)) {
        saveRotation(store, rotationBefore);
      }
    } on Object {
      // Cosmetic: the workout is back; the pointer stays where it is.
    }
    return true;
  }

  @override
  WorkoutRecord editWorkout(String uuid, List<WorkoutEdit> edits) {
    final w = store.workout(uuid);
    if (w == null) throw ArgumentError('unknown or deleted workout $uuid');
    if (edits.isEmpty) return w;
    var sets = [...w.sets];
    for (final e in edits) {
      final i = sets.indexWhere((s) => s.setId == e.setId);
      if (i < 0) throw ArgumentError('unknown set ${e.setId}');
      final s = sets[i];
      switch (e) {
        case SetValuesEdit(:final loadG, :final reps):
          if (s.kind == SetKind.timed) {
            throw ArgumentError('timed set ${s.setId}: remove only');
          }
          if (s.skipped) {
            throw ArgumentError('skipped set ${s.setId}: remove only');
          }
          if (reps < 1) throw ArgumentError('reps must be >= 1, got $reps');
          if (loadG != null && loadG < 0) {
            throw ArgumentError('load must be >= 0, got $loadG');
          }
          // No load is the same hole as 0; a set already stored either way
          // can still have its reps edited.
          if ((loadG == null && s.loadG != null ||
                  loadG == 0 && s.loadG != 0) &&
              const {
                'dumbbell',
                'stack',
                'barbell',
                customWeightLoad,
              }.contains(catalog.exercise(s.exerciseId)?.load)) {
            throw ArgumentError('a loaded lift needs a load > 0, got $loadG');
          }
          sets[i] = _setWith(s, loadG: loadG, reps: reps);
        case RemoveSetEdit():
          sets.removeAt(i);
          // A counted set's time must not read as rest for the next one.
          final gone = s.endedAtMs;
          if (s.counts && gone != null) {
            sets = forgetStartAfterRemoval(sets, gone);
          }
          // Renumber that exercise 1..n by position (session.dart rule);
          // skipped sets hold a number too.
          final same = [
            for (final x in sets)
              if (x.exerciseId == s.exerciseId &&
                  x.exercisePosition == s.exercisePosition)
                x,
          ]..sort((a, b) => a.setOrdinal.compareTo(b.setOrdinal));
          final ordinal = {
            for (var k = 0; k < same.length; k++) same[k].setId: k + 1,
          };
          sets = [
            for (final x in sets)
              ordinal.containsKey(x.setId)
                  ? _setWith(
                      x,
                      loadG: x.loadG,
                      reps: x.reps,
                      setOrdinal: ordinal[x.setId],
                    )
                  : x,
          ];
      }
    }
    final edited = WorkoutRecord(
      uuid: w.uuid,
      gymId: w.gymId,
      typeId: w.typeId,
      muscles: w.muscles,
      startedAtMs: w.startedAtMs,
      tzOffsetMin: w.tzOffsetMin,
      endedAtMs: w.endedAtMs,
      pausedMs: w.pausedMs,
      appVersion: w.appVersion,
      swaps: w.swaps,
      sets: sets,
      editedAtMs: _now(),
    );
    // snapshotJson null keeps the as-finished copy; HR is only ever added.
    store.upsertWorkout(edited);
    return store.workout(uuid)!;
  }

  static SetRecord _setWith(
    SetRecord s, {
    required int? loadG,
    required int? reps,
    int? setOrdinal,
  }) => SetRecord(
    setId: s.setId,
    exerciseId: s.exerciseId,
    exerciseName: s.exerciseName,
    exercisePosition: s.exercisePosition,
    setOrdinal: setOrdinal ?? s.setOrdinal,
    completion: s.completion,
    skipped: s.skipped,
    kind: s.kind,
    loadG: loadG,
    reps: reps,
    startedAtMs: s.startedAtMs,
    endedAtMs: s.endedAtMs,
    offsetMs: s.offsetMs,
    source: s.source,
    blockJson: s.blockJson,
  );

  // ---------------------------------------------------------- export

  @override
  ExportFiles export({
    required String appVersion,
    Map<String, int> native = const {},
  }) {
    final c = counters();
    final gyms = store.gyms();
    final workouts = store.workouts();
    // Format 3 only when there is a program to carry: without one the file
    // stays format 2, so a 0.4 phone can still import it (flag off).
    final rawProgram = store.setting(programSettingKey);
    final rawLedger = store.setting(programLedgerSettingKey);
    final withProgram = rawProgram != null || rawLedger != null;
    final appSettings = <String, String>{
      for (final k in exportedSettingKeys)
        if (store.setting(k) != null) k: store.setting(k)!,
    };
    final bundle = {
      'export_format': withProgram ? exportFormat : exportFormatNoProgram,
      'schema_version': store.schemaVersion,
      'snapshot_schema': snapshotSchema,
      'app_version': appVersion,
      'exported_at_ms': _now(),
      'counters': {
        'sessions_total': c.sessionsTotal,
        'sessions_last_14_days': c.sessionsLast14Days,
        'first_session_at_ms': c.firstSessionAtMs,
        'done_sets': c.doneSets,
        'tap_unchanged_sets': c.tapUnchangedSets,
        'cold_start_sets': c.coldStartSets,
        'median_swaps_per_session': c.medianSwapsPerSession,
        'one_tap_rate': c.oneTapRate,
        'one_tap_rate_incl_cold': c.oneTapRateInclCold,
        'app_versions': c.appVersions,
        'workouts_deleted': c.workoutsDeleted,
        'native': native,
      },
      'settings': store.settings().toJson(),
      'gyms': [
        for (final g in gyms)
          {
            'id': g.id,
            'name': g.name,
            'preset_id': g.presetId,
            'created_at_ms': g.createdAtMs,
            'kit': [for (final k in g.kit.values) k.toJson()],
          },
      ],
      'workouts': [for (final w in workouts) _workoutJson(w)],
      'deleted_workout_uuids': store.deletedWorkoutUuids(),
      // 0.3 S1, additive in format 2 (0.2.x imports ignore the key).
      'starting_weights': [
        for (final e
            in (startingWeights().entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key))))
          {'exercise_id': e.key, 'load_g': e.value},
      ],
      // Format 3 (W2): the program blobs as stored (raw text, so a corrupt
      // one travels untouched); null when absent.
      if (appSettings.isNotEmpty) 'app_settings': appSettings,
      if (withProgram) 'program': rawProgram,
      if (withProgram) 'program_ledger': rawLedger,
    };
    final json = const JsonEncoder.withIndent(' ').convert(bundle);
    return ExportFiles(json: json, csv: _csv(gyms, workouts));
  }

  Map<String, Object?> _workoutJson(WorkoutRecord w) => {
    'uuid': w.uuid,
    'gym_id': w.gymId,
    'type_id': w.typeId,
    'muscles': w.muscles,
    'started_at_ms': w.startedAtMs,
    'tz_offset_min': w.tzOffsetMin,
    'ended_at_ms': w.endedAtMs,
    'paused_ms': w.pausedMs,
    'app_version': w.appVersion,
    'swaps': w.swaps,
    'edited_at_ms': w.editedAtMs,
    'sets': [
      for (final s in w.sets)
        {
          'set_id': s.setId,
          'exercise_id': s.exerciseId,
          'exercise_name': s.exerciseName,
          'exercise_position': s.exercisePosition,
          'set_ordinal': s.setOrdinal,
          'kind': s.kind.name,
          'load_g': s.loadG,
          'reps': s.reps,
          'completion': s.completion?.wire,
          'skipped': s.skipped,
          'source': s.source.name,
          'started_at_ms': s.startedAtMs,
          'ended_at_ms': s.endedAtMs,
          'offset_ms': s.offsetMs,
          'block': _decodeBlock(s.blockJson),
        },
    ],
  };

  static const csvHeader = [
    'workout_uuid', 'workout_start_utc', 'tz_offset_min', 'gym_name', //
    'type', 'exercise_position', 'exercise_id', 'exercise_name', //
    'set_ordinal', 'kind', 'load_kg', 'reps', 'completion', 'skipped', //
    'source', 'set_start_utc', 'set_end_utc', 'offset_ms',
  ];

  String _csv(List<Gym> gyms, List<WorkoutRecord> workouts) {
    final names = {for (final g in gyms) g.id: g.name};
    final b = StringBuffer()..write('${csvHeader.join(',')}\r\n');
    String iso(int? ms) => ms == null
        ? ''
        : DateTime.fromMillisecondsSinceEpoch(
            ms,
            isUtc: true,
          ).toIso8601String();
    for (final w in workouts) {
      for (final s in w.sets) {
        final row = [
          w.uuid,
          iso(w.startedAtMs),
          '${w.tzOffsetMin}',
          names[w.gymId] ?? '',
          w.typeId ?? '',
          '${s.exercisePosition}',
          s.exerciseId,
          s.exerciseName,
          '${s.setOrdinal}',
          s.kind.name,
          s.loadG == null ? '' : _num(s.loadG! / 1000),
          s.reps?.toString() ?? '',
          s.completion?.wire ?? '',
          s.skipped ? '1' : '0',
          s.source.name,
          iso(s.startedAtMs),
          iso(s.endedAtMs),
          s.offsetMs?.toString() ?? '',
        ];
        b.write('${row.map(csvField).join(',')}\r\n');
      }
    }
    return b.toString();
  }

  // ---------------------------------------------------------- import

  @override
  ImportCounts previewImport(String text) =>
      _import(parseImportBundle(text), write: false);

  @override
  ImportCounts importBundle(String text) {
    final bundle = parseImportBundle(text);
    try {
      return store.transaction(() => _import(bundle, write: true));
    } on ImportRefused {
      rethrow;
    } on Object catch (e) {
      // e.g. a set id that clashes with a set already stored: the
      // transaction rolled back, so nothing was written.
      throw ImportRefused('Import failed and nothing was written ($e).');
    }
  }

  /// Counts (and with [write], applies) [b] against the store. Workouts:
  /// insert unknown uuids; skip stored ones, deleted ones included, so a
  /// tombstone is never resurrected and an edited workout never reverts.
  /// Gyms: insert unknown ids with their kit; never touch a gym already
  /// here. Settings: applied only while this phone still has the defaults
  /// (a fresh install), so his own choices are never replaced. Rotation and
  /// the file's `deleted_workout_uuids` are not imported.
  ImportCounts _import(ImportBundle b, {required bool write}) {
    final deleted = store.deletedWorkoutUuids().toSet();
    var added = 0, existing = 0, wasDeleted = 0, hr = 0, clamped = 0;
    for (final w in b.workouts) {
      final uuid = w.record.uuid;
      if (deleted.contains(uuid)) {
        wasDeleted++;
      } else if (store.hasWorkout(uuid)) {
        existing++;
      } else {
        added++;
        hr += w.hr.length;
        if (w.endClamped) clamped++;
        if (write) store.upsertWorkout(w.record, hr: w.hr);
      }
    }
    var gymsAdded = 0, gymsKept = 0;
    for (final g in b.gyms) {
      if (store.gym(g.id) != null) {
        gymsKept++;
      } else {
        gymsAdded++;
        if (write) store.upsertGym(g);
      }
    }
    final defaults = jsonEncode(const Settings().toJson());
    final fileSettings = b.settings;
    final restore =
        fileSettings != null &&
        jsonEncode(store.settings().toJson()) == defaults &&
        jsonEncode(fileSettings.toJson()) != defaults;
    if (write && restore) store.saveSettings(fileSettings);
    // Starting weights: added for lifts without one here; his own kept.
    final mine = startingWeights();
    var startAdded = 0, startKept = 0;
    final merged = {...mine};
    for (final e in b.startingWeights.entries) {
      if (mine.containsKey(e.key)) {
        startKept++;
      } else {
        startAdded++;
        merged[e.key] = e.value;
      }
    }
    if (write && startAdded > 0) saveStartingWeights(store, merged);
    // Program (format 3, W2): both keys restored, or neither, and only
    // while this phone has neither (a corrupt blob counts as present).
    // The file's blobs were strictly parsed already (parseImportBundle).
    final programRestored =
        b.program != null &&
        store.setting(programSettingKey) == null &&
        store.setting(programLedgerSettingKey) == null;
    if (write && programRestored) {
      store.saveSetting(programSettingKey, b.program!);
      store.saveSetting(programLedgerSettingKey, b.programLedger!);
    }
    // App settings (B70). profile and rotation: the file's only where this
    // phone has none (a differing own value is kept and counted). Confirmed
    // strength flags merge by set id, the phone's entries winning.
    // rotation_last_uuid follows rotation: only restored with it.
    var appRestored = 0, appKept = 0;
    var rotationRestored = false;
    for (final e in b.appSettings.entries) {
      final own = store.setting(e.key);
      switch (e.key) {
        case 'strength_confirmed':
        case 'strength_ignored':
          final merged = _mergeConfirmed(own, e.value);
          if (merged != null) {
            appRestored++;
            if (write) store.saveSetting(e.key, merged);
          }
        case perHandDismissedKey:
          // Union with his own list, even when he has one: an answered or
          // halved workout stays answered after a restore.
          final merged = _mergeDismissed(own, e.value);
          if (merged != null) {
            appRestored++;
            if (write) store.saveSetting(e.key, merged);
          }
        case flexKeptSettingKey:
        case flexCustomSettingKey:
        case flexSavedSettingKey:
          final merged = mergeFlexSetting(own, e.value);
          if (merged != null) {
            appRestored++;
            if (write) store.saveSetting(e.key, merged);
          }
        case rotationLastSettingKey:
          break; // below, after rotation
        default:
          if (own == null) {
            appRestored++;
            if (e.key == rotationSettingKey) rotationRestored = true;
            if (write) store.saveSetting(e.key, e.value);
          } else if (own != e.value) {
            appKept++;
          }
      }
    }
    final lastUuid = b.appSettings[rotationLastSettingKey];
    if (rotationRestored &&
        lastUuid != null &&
        !_hasSetting(rotationLastSettingKey)) {
      if (write) store.saveSetting(rotationLastSettingKey, lastUuid);
    }
    if (write) {
      syncCustomExercises(store, catalog, mayPlan: extrasLeavePlan);
    }
    return ImportCounts(
      appSettingsRestored: appRestored,
      appSettingsKept: appKept,
      exportFormat: b.exportFormat,
      workoutsInFile: b.workouts.length,
      workoutsAdded: added,
      skippedExisting: existing,
      skippedDeleted: wasDeleted,
      gymsAdded: gymsAdded,
      gymsKept: gymsKept,
      hrSamplesAdded: hr,
      settingsRestored: restore,
      deletedInFile: b.deletedInFile,
      endsClamped: clamped,
      startingWeightsAdded: startAdded,
      startingWeightsKept: startKept,
      programRestored: programRestored,
      programUnreadable: b.programUnreadable,
    );
  }

  // ---------------------------------------------------------- helpers

  bool _hasSetting(String key) => store.setting(key) != null;

  /// The phone's `strength_confirmed` list plus the file's entries for set
  /// ids it lacks, as JSON text; null when the file adds nothing (or either
  /// side is not a list: the phone's text is never replaced by a guess).
  String? _mergeDismissed(String? own, String file) {
    try {
      final theirs = jsonDecode(file);
      if (theirs is! List) return null;
      // A corrupt own value reads as an empty list (never throws).
      Object? mine = <Object?>[];
      if (own != null) {
        try {
          mine = jsonDecode(own);
        } on FormatException {
          mine = <Object?>[];
        }
      }
      if (mine is! List) mine = <Object?>[];
      final have = {
        for (final x in mine)
          if (x is String) x,
      };
      final before = have.length;
      for (final x in theirs) {
        if (x is String) have.add(x);
      }
      // Rewrite when the file adds ids, or when own was unreadable.
      final ownOk = own != null && _isStringList(own);
      if (have.length == before && ownOk) return null;
      if (have.isEmpty) return null;
      return jsonEncode([...have]..sort());
    } on FormatException {
      return null;
    }
  }

  bool _isStringList(String raw) {
    try {
      return jsonDecode(raw) is List;
    } on FormatException {
      return false;
    }
  }

  String? _mergeConfirmed(String? own, String file) {
    try {
      final theirs = jsonDecode(file);
      if (theirs is! List) return null;
      final mine = own == null ? <Object?>[] : jsonDecode(own);
      if (mine is! List) return null;
      final have = {
        for (final x in mine)
          if (x is Map && x['id'] is String) x['id'],
      };
      final add = [
        for (final x in theirs)
          if (x is Map && x['id'] is String && have.add(x['id'])) x,
      ];
      return add.isEmpty ? null : jsonEncode([...mine, ...add]);
    } on FormatException {
      return null;
    }
  }

  String _uuid() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  String _title(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  String _muscleName(String id) => catalog.muscles
      .firstWhere((m) => m.id == id, orElse: () => Muscle(id, id))
      .name;

  String _describe(List<PlannedSet> sets, LoadUnit unit) {
    final reps = sets.map((s) => s.reps).toSet();
    final loads = sets.map((s) => s.loadG).toSet();
    final repText = reps.length == 1
        ? '${sets.length} x ${reps.first}'
        : sets.map((s) => s.reps).join(', ');
    if (loads.length == 1 && loads.first != null) {
      return '$repText at ${_kg(loads.first!, unit)}';
    }
    if (loads.every((l) => l == null)) return '$repText reps';
    return '$repText at up to ${_kg(loads.whereType<int>().reduce(max), unit)}';
  }

  String _kg(int g, LoadUnit unit) {
    final s = '${_num(g / 1000)} kg';
    return switch (unit) {
      LoadUnit.ea => '$s each hand',
      LoadUnit.bodyweight => '+$s',
      _ => s,
    };
  }
}

class _NotDeleted implements Exception {
  const _NotDeleted();
}

class _NoDay implements Exception {
  const _NoDay();
}

/// Parses the service's `hr.jsonl` (R2): `{"t_ms":wall,"e_ms":..,"bpm":n}`
/// per line. A torn or bad line is skipped.
List<HrSample> readHrJsonl(String text) {
  final out = <HrSample>[];
  for (final line in const LineSplitter().convert(text)) {
    try {
      final j = jsonDecode(line);
      if (j is Map && j['t_ms'] is int && j['bpm'] is int) {
        out.add(HrSample(j['t_ms'] as int, j['bpm'] as int));
      }
    } on FormatException {
      // torn tail
    }
  }
  return out;
}

double _median(List<int> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m].toDouble() : (s[m - 1] + s[m]) / 2;
}

/// 22.5 → "22.5", 22.0 → "22".
String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// RFC 4180 quoting, plus a leading `'` on values starting with = + - @ (and
/// tab/CR) so a spreadsheet does not run them as formulas. Phase-2 import
/// must strip that `'` again (round-trip test owed then).
String csvField(String v) {
  var out = v;
  if (out.isNotEmpty &&
      '=+-@\t\r'.contains(out[0]) &&
      double.tryParse(out) == null) {
    out = "'$out";
  }
  if (out.contains(RegExp('[",\r\n]'))) {
    out = '"${out.replaceAll('"', '""')}"';
  }
  return out;
}

/// Local calendar-day difference, both read in [tzOffsetMin].
int _dayDiff(int fromMs, int toMs, int tzOffsetMin) {
  int day(int ms) => ((ms + tzOffsetMin * 60000) / 86400000).floor();
  return day(toMs) - day(fromMs);
}

/// Monday-start week number in local time.
int _weekKey(int ms, int tzOffsetMin) {
  // 1970-01-01 was a Thursday: shift by 3 days so weeks start Monday.
  final day = ((ms + tzOffsetMin * 60000) / 86400000).floor();
  return ((day + 3) / 7).floor();
}

/// A stored block that no longer parses (or is not an object) exports as null rather than failing
/// the whole backup.
Object? _decodeBlock(String? json) {
  if (json == null) return null;
  try {
    final v = jsonDecode(json);
    return v is Map ? v : null;
  } on FormatException {
    return null;
  }
}
