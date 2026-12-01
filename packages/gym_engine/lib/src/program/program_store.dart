/// Program wiring (P2, plan `gym-supreme-programs.md` 1.5, 1.6, 1.9): the
/// stored `program` / `program_ledger` settings, the plan for today's
/// session ([ProgramDay]), what a finished session writes, variant-aware
/// history, and the early-deload trigger inputs built from real sets.
///
/// Pure functions over store reads; the engine runs the writes inside one
/// `store.transaction` (`GymEngine.finishWorkout`).
library;

import 'dart:convert';

import '../catalog.dart';
import '../cut2/ghost.dart';
import '../cut2/ghost_store.dart';
import '../model.dart';
import '../snapshot.dart';
import '../store.dart';
import 'autoreg.dart';
import 'deload.dart';
import 'derive.dart';
import 'gaps.dart';
import 'ledger.dart';
import 'model.dart';
import 'prescribe.dart';
import 'ramp.dart';

// ------------------------------------------------------------ setting keys

const String programSettingKey = 'program';
const String programLedgerSettingKey = 'program_ledger';

/// Where a corrupt blob's raw text is copied, once (plan 1.9, W1).
const String programBakSettingKey = 'program_bak';
const String programLedgerBakSettingKey = 'program_ledger_bak';

/// Rest after a main top set or back-off (plan 1.3): 3 min.
const int mainRestS = 180;

/// Slot id of a day's main (Heavy) or lead (Volume) lift: `push-h`.
String variantKey(DayType type, Variant variant) =>
    '${type.name}-${variant.code}';

/// The program blobs as stored. Missing = empty (valid); unparseable =
/// corrupt, and then nothing program-related is written (W1).
class ProgramState {
  const ProgramState(this.program, this.ledger);

  factory ProgramState.read(HistoryStore store) => ProgramState(
    ProgramParse.parse(store.setting(programSettingKey)),
    LedgerParse.parse(store.setting(programLedgerSettingKey)),
  );

  final ProgramParse program;
  final LedgerParse ledger;

  bool get corrupt => program.corrupt || ledger.corrupt;

  /// The program when it is on: stored and both blobs parse.
  Program? get active => corrupt ? null : program.program;

  /// The ledger, or empty when corrupt (every workout then reads as "any").
  Ledger get ledgerOrEmpty => ledger.ledger ?? Ledger.empty;
}

/// Copies each corrupt blob's raw text to its `_bak` key, once: a `_bak`
/// already there is kept. The blobs themselves are never written over.
void backUpCorruptBlobs(HistoryStore store, ProgramState st) {
  void bak(String key, String? raw) {
    if (raw == null || store.setting(key) != null) return;
    store.saveSetting(key, jsonEncode(raw));
  }

  if (st.program.corrupt) bak(programBakSettingKey, st.program.rawForBackup);
  if (st.ledger.corrupt) {
    bak(programLedgerBakSettingKey, st.ledger.rawForBackup);
  }
}

/// Order keys for the ledger (N-W4) from the stored (not deleted) workouts.
/// With [beforeMs], only workouts started before it: the state as it was
/// when that session started.
Map<String, WorkoutKey> workoutKeys(
  Iterable<WorkoutRecord> workouts, {
  int? beforeMs,
}) => {
  for (final w in workouts)
    if (beforeMs == null || w.startedAtMs < beforeMs)
      w.uuid: WorkoutKey(startedAtMs: w.startedAtMs, endedAtMs: w.endedAtMs),
};

// ------------------------------------------------------------ today's plan

/// The day's main lift (Heavy: TM-driven top set + back-offs) or lead lift
/// (Volume: double progression, [rx] null).
class ProgramMain {
  const ProgramMain({
    required this.slotId,
    required this.exerciseId,
    this.rx,
    this.warmups = const [],
    this.tmG,
    this.rirTarget10,
  });

  final String slotId;
  final String exerciseId;
  final MainPrescription? rx;
  final List<WarmupSet> warmups;

  /// TM used for today's numbers (re-entry: -5% for the day only).
  final int? tmG;

  /// RIR target of the top set in tenths (chip default; re-entry +1).
  final int? rirTarget10;
}

/// What the program wants today for one type (plan 1.1, 1.9): passed to
/// `GymApi.suggest`. Null from `GymApi.programDay` means "plain suggestion".
class ProgramDay {
  const ProgramDay({
    required this.type,
    required this.variant,
    required this.plannedVariant,
    required this.step,
    required this.blockNo,
    this.deload = false,
    this.tags = const [],
    this.main,
    this.setTargets = const {},
    this.gapCopy,
  });

  final DayType type;

  /// What today is; differs from [plannedVariant] when displaced (run swap).
  final Variant variant;
  final Variant plannedVariant;

  /// Shown cycle step 1-4.
  final int step;
  final int blockNo;
  final bool deload;

  /// Ledger tags today's session will carry.
  final List<String> tags;
  final ProgramMain? main;

  /// Fractional sets per muscle for this session (ramp, plan 1.6).
  final Map<String, num> setTargets;

  /// "Back after 12 days..." or null.
  final String? gapCopy;

  String get key => variantKey(type, variant);
}

/// Today's plan for [type] (plan 1.1, 1.3, 1.6, 1.7, 1.9). [loadsFor] gives
/// this gym's loads for an exercise (ascending grams; empty = unloaded).
/// [variant] overrides the owed variant (a run swap; the entry is then
/// displaced). Null when the block has ended or a 21+ day gap starts a new
/// one: block transitions are explicit (P3/P5), so until then the session is
/// a plain suggestion.
ProgramDay? planProgramDay({
  required Program program,
  required List<OrderedEntry> ordered,
  required DayType type,
  required List<int> Function(String exerciseId) loadsFor,
  required int nowMs,
  required int tzOffsetMs,
  Variant? variant,
}) {
  final phase = blockPhase(
    ordered,
    blockNo: program.blockNo,
    blockStartedMs: program.blockStartedMs,
    nowMs: nowMs,
    deloadAcceptedAtMs: program.deloadAcceptedAtMs,
  );
  if (phase.kind == BlockPhaseKind.startNextBlock) return null;
  final deload = phase.kind == BlockPhaseKind.deload;
  final gap = planAfterGap(
    ordered,
    blockNo: program.blockNo,
    shownStep: phase.shownStep,
    nowMs: nowMs,
    tzOffsetMs: tzOffsetMs,
  );
  if (gap.newBlock) return null;
  // Gaps are not deloads; during a deload the gap only adds its copy.
  final repeat = !deload && gap.tagRepeat;
  final reentry = !deload && gap.tagReentry;
  var planned = owedVariant(type, ordered);
  if (type == DayType.legs &&
      planned == Variant.volume &&
      legsHeavyForced(ordered, program.blockNo)) {
    planned = Variant.heavy;
  }
  final v = variant ?? planned;
  final step = gap.step;
  final key = variantKey(type, v);
  final tags = <String>[
    if (deload) LedgerTags.deload,
    if (reentry) LedgerTags.reentry,
    if (repeat) repeatStepTag,
  ];
  ProgramMain? main;
  final slot = program.slots[key];
  if (slot != null) {
    final loads = loadsFor(slot.exerciseId);
    if (v == Variant.heavy && loads.isNotEmpty) {
      final tm = reentry ? gap.reentryTmG(slot.tmG) : slot.tmG;
      final rx = prescribeMain(
        tmG: tm,
        step: step,
        gymLoads: loads,
        deload: deload,
      );
      tags.addAll(rx.tags(key).where((t) => !tags.contains(t)));
      main = ProgramMain(
        slotId: key,
        exerciseId: slot.exerciseId,
        rx: rx,
        warmups: warmups(rx.topLoadG, loads),
        tmG: tm,
        rirTarget10: rx.topK10 + (reentry ? gap.rirPlus10 : 0),
      );
    } else {
      main = ProgramMain(slotId: key, exerciseId: slot.exerciseId);
    }
  }
  final base = program.baselines[key] ?? const <String, num>{};
  final adds = program.rampAdds[key] ?? const <String, List<int>>{};
  return ProgramDay(
    type: type,
    variant: v,
    plannedVariant: planned,
    step: step,
    blockNo: program.blockNo,
    deload: deload,
    tags: tags,
    main: main,
    setTargets: {
      for (final e in base.entries)
        e.key: deload
            ? deloadTarget(rampTarget(e.value, adds[e.key], step))
            : rampTarget(e.value, adds[e.key], step),
    },
    gapCopy: gap.copy,
  );
}

// ------------------------------------------------------- finishing a day

/// What only the session itself knows (P4 fills it): the "reps left?" taps
/// in tenths by top set id, "How do you feel?" = Wrecked, and the variant
/// actually done when it differs from the owed one (run swap). The rest is
/// re-derived from the finished snapshot and the stored state as of its
/// start, so the live and the recovery paths write the same entry.
class ProgramFinish {
  const ProgramFinish({
    this.topRir10 = const {},
    this.wrecked = false,
    this.variant,
  });

  final Map<String, int> topRir10;
  final bool wrecked;
  final Variant? variant;
}

/// Set ids of [ex]'s warm-ups: its leading sets whose plan matches the
/// day's warm-up ramp, in order (a removed or re-planned set ends the run).
List<String> warmupSetIdsOf(SnapshotExercise ex, List<WarmupSet> ramp) {
  final sets = [...ex.sets]
    ..sort((a, b) => a.setOrdinal.compareTo(b.setOrdinal));
  final out = <String>[];
  for (var i = 0; i < ramp.length && i < sets.length; i++) {
    final s = sets[i];
    if (s.planLoadG != ramp[i].loadG || s.planReps != ramp[i].reps) break;
    out.add(s.setId);
  }
  return out;
}

/// The ledger entry and the program after one finished session (plan 1.3
/// auto-reg, 1.9). Pure. The main top set is the first non-warm-up set of
/// the main lift; when it was not done (skipped, never reached) nothing
/// moves.
({LedgerEntry entry, Program program}) programAfterFinish({
  required ProgramDay day,
  required Program program,
  required SessionSnapshot done,
  ProgramFinish input = const ProgramFinish(),
}) {
  var next = program;
  final warmupIds = <String>[];
  final topRir = <String, int>{};
  final results = <String, MainResult>{};
  final slots = <String, String>{};
  final main = day.main;
  if (main != null) {
    slots[main.slotId] = main.exerciseId;
    final rx = main.rx;
    final ex = done.exercises
        .where((e) => e.exerciseId == main.exerciseId)
        .firstOrNull;
    if (rx != null && ex != null) {
      warmupIds.addAll(warmupSetIdsOf(ex, main.warmups));
      final working = [
        for (final s in ex.sets)
          if (!warmupIds.contains(s.setId) && s.kind == SetKind.reps) s,
      ]..sort((a, b) => a.setOrdinal.compareTo(b.setOrdinal));
      final top = working.firstOrNull;
      final slot = program.slots[main.slotId];
      // Only the prescribed top set, lifted at its load, moves the TM (a
      // plain session, a changed load or a plan that differs from today's
      // derivation writes the entry with no main result).
      if (top != null &&
          top.state == SetState.done &&
          top.reps != null &&
          top.planLoadG == rx.topLoadG &&
          top.planReps == rx.topReps &&
          top.loadG == rx.topLoadG &&
          slot != null) {
        final target10 = main.rirTarget10 ?? rx.topK10;
        final chip10 = input.topRir10[top.setId] ?? target10;
        topRir[top.setId] = chip10;
        final r = autoreg(
          tmG: slot.tmG,
          misses: slot.misses,
          reps: top.reps!,
          targetReps: rx.topReps,
          rirTarget10: target10,
          chip10Override: chip10,
          tags: day.tags,
        );
        results[main.slotId] = MainResult(
          s10: r.s10,
          miss: r.miss,
          tmMoveG: r.tmG - slot.tmG,
        );
        next = next.copyWith(
          slots: {
            ...next.slots,
            main.slotId: slot.copyWith(tmG: r.tmG, misses: r.misses),
          },
        );
      }
    }
  }
  final entry = LedgerEntry(
    type: day.type,
    variant: day.variant,
    plannedVariant: day.plannedVariant,
    step: day.step,
    blockNo: day.blockNo,
    tags: day.tags,
    slots: slots,
    warmupSetIds: warmupIds,
    topRir: topRir,
    wrecked: input.wrecked,
    main: results,
  );
  return (entry: entry, program: next);
}

// ------------------------------------------------- sets, reps, recovery

/// Fractional working sets by muscle (primary 1, secondary 0.5; plan 1.6),
/// done reps and timed sets alike, leaving out [warmupIds].
Map<String, num> fractionalSetsOf(
  WorkoutRecord w,
  Catalog catalog, {
  Iterable<String> warmupIds = const [],
}) {
  final skip = warmupIds.toSet();
  final out = <String, num>{};
  for (final s in w.doneSets) {
    if (skip.contains(s.setId)) continue;
    final ex = catalog.exercise(s.exerciseId);
    if (ex == null) continue;
    for (final m in ex.primary) {
      out[m] = (out[m] ?? 0) + 1;
    }
    for (final m in ex.secondary) {
      if (ex.primary.contains(m)) continue;
      out[m] = (out[m] ?? 0) + 0.5;
    }
  }
  return out;
}

/// Lifts whose reps fell from [earlier] to [later] at the same load (plan
/// 1.6 "reps held", 1.7 trigger 2): for each exercise in both, any load
/// lifted both times with fewer best reps now. Warm-ups left out.
int liftsWithRepsDown(
  WorkoutRecord later,
  WorkoutRecord earlier, {
  Iterable<String> warmupIds = const [],
}) {
  final skip = warmupIds.toSet();
  Map<String, Map<int, int>> best(WorkoutRecord w) {
    final out = <String, Map<int, int>>{};
    for (final s in w.doneSets) {
      if (s.kind != SetKind.reps || skip.contains(s.setId)) continue;
      final load = s.loadG ?? 0;
      final at = out.putIfAbsent(s.exerciseId, () => {});
      final r = s.reps ?? 0;
      if (r > (at[load] ?? -1)) at[load] = r;
    }
    return out;
  }

  final a = best(later), b = best(earlier);
  var n = 0;
  for (final e in a.entries) {
    final prev = b[e.key];
    if (prev == null) continue;
    if (e.value.entries.any(
      (x) => prev[x.key] != null && x.value < prev[x.key]!,
    )) {
      n++;
    }
  }
  return n;
}

/// Lead muscles per variant key: the primary muscles of the slot's lift.
/// Every muscle in `baselines` is classified (no slot = secondary), so
/// `startNextBlock` can never throw on a drifted map (P1b carry-over 2).
Map<String, Map<String, bool>> muscleIsLeadFor(
  Program program,
  Catalog catalog,
) => {
  for (final v in program.baselines.entries)
    v.key: () {
      final id = program.slots[v.key]?.exerciseId;
      final lead = id == null
          ? const <String>[]
          : (catalog.exercise(id)?.primary ?? const <String>[]);
      return {for (final m in v.value.keys) m: lead.contains(m)};
    }(),
};

/// Writes `ramp_adds` when this session completes a cycle step (plan 1.6:
/// "written in the finishWorkout transaction when a step completes"). For
/// every variant with baselines: +1 for each lead or priority muscle that
/// recovered (no Wrecked on that type's last session, same-variant reps held
/// at the same load), under the session cap, while the trailing 7-day total
/// is not above the weekly cap. [before] / [after] are the ordered ledger
/// without and with this session. Unchanged when no step completed.
Program rampOnStepComplete({
  required Program program,
  required List<OrderedEntry> before,
  required List<OrderedEntry> after,
  required Map<String, WorkoutRecord> workouts,
  required Catalog catalog,
  required int nowMs,
  required int tzOffsetMs,
}) {
  final rawBefore = rawCycleStep(before, program.blockNo);
  final rawAfter = rawCycleStep(after, program.blockNo);
  if (rawAfter <= rawBefore || rawBefore > accumulationSteps) return program;
  final completed = rawBefore;
  final lead = muscleIsLeadFor(program, catalog);
  // Every stored session counts toward the weekly total (mixed picks and
  // pre-program sessions too); ledger warm-ups are left out.
  final warm = {for (final o in after) o.uuid: o.entry.warmupSetIds};
  final sessions = [
    for (final w in workouts.values)
      MuscleSets(
        w.startedAtMs,
        fractionalSetsOf(w, catalog, warmupIds: warm[w.uuid] ?? const []),
      ),
  ];
  var next = program;
  for (final v in program.baselines.entries) {
    final parts = v.key.split('-');
    final type = DayType.tryParse(parts.first);
    final variant = parts.length == 2 ? Variant.tryParse(parts.last) : null;
    if (type == null || variant == null) continue;
    final ofType = [
      for (final o in after)
        if (o.entry.type == type && o.entry.blockNo == program.blockNo) o,
    ];
    final wrecked = ofType.isNotEmpty && ofType.last.entry.wrecked;
    final same = [
      for (final o in ofType)
        if (o.entry.variant == variant && workouts.containsKey(o.uuid)) o,
    ];
    var held = true;
    if (same.length >= 2) {
      final a = same[same.length - 1], b = same[same.length - 2];
      held =
          liftsWithRepsDown(
            workouts[a.uuid]!,
            workouts[b.uuid]!,
            warmupIds: [...a.entry.warmupSetIds, ...b.entry.warmupSetIds],
          ) ==
          0;
    }
    final adds = <String, int>{};
    for (final m in v.value.entries) {
      adds[m.key] = rampAdd(
        lead: lead[v.key]?[m.key] ?? false,
        priority: program.priority.contains(m.key),
        recovered: recoveredFor(wreckedLastSession: wrecked, repsHeld: held),
        currentTarget: rampTarget(
          m.value,
          program.rampAdds[v.key]?[m.key],
          completed,
        ),
        trailingWeekly: trailingWeeklySets(
          sessions,
          m.key,
          nowMs: nowMs,
          tzOffsetMs: tzOffsetMs,
        ),
      );
    }
    next = withRampAdds(next, v.key, completed, adds);
  }
  return next;
}

// ------------------------------------------------------ early triggers

/// One [TriggerExposure] per live ledger entry, from the stored main results
/// (misses, TM moves) and the real sets (Volume reps down vs the last
/// same-type Volume session, warm-ups left out). Closes the P1b carry-over.
List<TriggerExposure> triggerExposures(
  List<OrderedEntry> ordered,
  Map<String, WorkoutRecord> workouts,
) {
  final out = <TriggerExposure>[];
  final lastVolume = <DayType, OrderedEntry>{};
  for (final o in ordered) {
    final e = o.entry;
    var down = 0;
    if (e.variant == Variant.volume) {
      final prev = lastVolume[e.type];
      final w = workouts[o.uuid];
      final pw = prev == null ? null : workouts[prev.uuid];
      if (w != null && pw != null) {
        down = liftsWithRepsDown(
          w,
          pw,
          warmupIds: [...e.warmupSetIds, ...prev!.entry.warmupSetIds],
        );
      }
      lastVolume[e.type] = o;
    }
    out.add(
      TriggerExposure(
        uuid: o.uuid,
        type: e.type,
        variant: e.variant,
        startedAtMs: o.key.startedAtMs,
        blockNo: e.blockNo,
        tags: e.tags,
        wrecked: e.wrecked,
        missedSlots: {
          for (final r in e.main.entries)
            if (r.value.miss) r.key,
        },
        tmMoveG: {for (final r in e.main.entries) r.key: r.value.tmMoveG},
        volumeLiftsDown: down,
      ),
    );
  }
  return out;
}

// --------------------------------------------------- variant-aware history

/// History split for one variant (plan 1.5): [same] = workouts whose ledger
/// variant matches, [any] = pre-program workouts (no ledger entry). Workouts
/// of the other variant are in neither, so H and V never cross. Order kept.
({List<WorkoutRecord> same, List<WorkoutRecord> any}) historyForVariant(
  Iterable<WorkoutRecord> history,
  Ledger ledger,
  Variant variant,
) {
  final same = <WorkoutRecord>[], any = <WorkoutRecord>[];
  for (final w in history) {
    final e = ledger.entries[w.uuid];
    if (e == null) {
      any.add(w);
    } else if (e.variant == variant) {
      same.add(w);
    }
  }
  return (same: same, any: any);
}

/// Variant-aware ghosts (plan 1.5, P2): per exercise, last time in a
/// same-variant session; with none, a pre-program ("any") session; never a
/// session of the other variant. A starting weight still seeds a lift with
/// no logged history at all.
Map<String, ExerciseGhost?> variantGhostsForSession(
  SessionSnapshot live,
  Iterable<WorkoutRecord> history, {
  required Ledger ledger,
  required Variant variant,
  Map<String, int> startingWeights = const {},
}) {
  final all = history.toList();
  final split = historyForVariant(all, ledger, variant);
  final same = ghostsForSession(live, split.same);
  final any = ghostsForSession(live, split.any);
  final full = ghostsForSession(live, all, startingWeights: startingWeights);
  return {
    for (final e in live.exercises)
      e.exerciseId:
          same[e.exerciseId] ??
          any[e.exerciseId] ??
          ((full[e.exerciseId]?.baseline ?? false) ? full[e.exerciseId] : null),
  };
}
