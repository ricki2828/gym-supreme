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
import 'tm.dart';

// ------------------------------------------------------------ setting keys

const String programSettingKey = 'program';
const String programLedgerSettingKey = 'program_ledger';

/// Where a corrupt blob's raw text is copied, once (plan 1.9, W1).
const String programBakSettingKey = 'program_bak';
const String programLedgerBakSettingKey = 'program_ledger_bak';

/// Rest after a main top set or back-off (plan 1.3): 3 min.
const int mainRestS = 180;

/// Ledger tag: the slot's second miss in the block (plan 1.3): TM -5% and
/// the slot's next exposure repeats this entry's step.
String repeatSlotTag(String slotId) => 'repeat_slot:$slotId';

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
  // One calibration per lift per block: after it, a target still below the
  // gym's lightest weight is a normal session (not tagged below_range).
  var calibrated = false;
  final slot = program.slots[key];
  if (slot != null) {
    final loads = loadsFor(slot.exerciseId);
    if (v == Variant.heavy && loads.isNotEmpty) {
      // The slot's last exposure in this block decides two things: after a
      // second miss it repeats that step (plan 1.3), and after a below-range
      // set today is a calibration set (plan 1.3 rule 6; TM frozen), once.
      LedgerEntry? lastOfSlot;
      for (final o in ordered.reversed) {
        if (o.entry.blockNo == program.blockNo &&
            o.entry.slots.containsKey(key)) {
          lastOfSlot = o.entry;
          break;
        }
      }
      calibrated = ordered.any(
        (o) =>
            o.entry.blockNo == program.blockNo &&
            o.entry.slots.containsKey(key) &&
            o.entry.hasTag(LedgerTags.calibration) &&
            o.entry.main.containsKey(key),
      );
      var slotStep = step;
      if (lastOfSlot != null && lastOfSlot.hasTag(repeatSlotTag(key))) {
        final s = lastOfSlot.step.clamp(1, accumulationSteps);
        if (s < slotStep) slotStep = s;
      }
      if (!calibrated &&
          lastOfSlot != null &&
          lastOfSlot.hasTag(LedgerTags.belowRange)) {
        tags.add(LedgerTags.calibration);
      }
      final tm = reentry ? gap.reentryTmG(slot.tmG) : slot.tmG;
      final rx = prescribeMain(
        tmG: tm,
        step: slotStep,
        gymLoads: loads,
        deload: deload,
      );
      final normal = calibrated || tags.contains(LedgerTags.calibration);
      tags.addAll(
        rx
            .tags(key)
            .where(
              (t) =>
                  !tags.contains(t) && !(normal && t == LedgerTags.belowRange),
            ),
      );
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
    this.day,
    this.timeCapped = false,
  });

  final Map<String, int> topRir10;
  final bool wrecked;
  final Variant? variant;

  /// The day the session was STARTED with (the plan he saw). Preferred over
  /// re-deriving at finish, which can differ across midnight, a gap band or
  /// a kit edit. Null (the recovery path) = re-derive as of the start.
  final ProgramDay? day;

  /// `SessionPlan.timeCapped` of the plan he started: tags `time_capped`.
  final bool timeCapped;
}

/// Set ids of [ex]'s warm-ups: sets before the top set whose plan matches
/// the ramp, matched in order but allowing gaps (a removed first warm-up
/// leaves the others recognised).
List<String> warmupSetIdsOf(
  SnapshotExercise ex,
  List<WarmupSet> ramp, {
  String? beforeSetId,
}) {
  final sets = [...ex.sets]
    ..sort((a, b) => a.setOrdinal.compareTo(b.setOrdinal));
  final out = <String>[];
  var j = 0;
  for (final s in sets) {
    if (s.setId == beforeSetId || j >= ramp.length) break;
    for (var k = j; k < ramp.length; k++) {
      if (s.planLoadG == ramp[k].loadG && s.planReps == ramp[k].reps) {
        out.add(s.setId);
        j = k + 1;
        break;
      }
    }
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
  List<TmExposure> tmHistory = const [],
}) {
  var next = program;
  final warmupIds = <String>[];
  final topRir = <String, int>{};
  final results = <String, MainResult>{};
  final slots = <String, String>{};
  final repeat = <String>[];
  // A calibration only happened if its top set was done for 1+ reps.
  var calibrationRan = false;
  final main = day.main;
  if (main != null) {
    slots[main.slotId] = main.exerciseId;
    final rx = main.rx;
    final ex = done.exercises
        .where((e) => e.exerciseId == main.exerciseId)
        .firstOrNull;
    if (rx != null && ex != null) {
      // The top set is the set PLANNED as the prescription's top set. Only
      // it, done at that load, moves the TM: a plain session, a changed
      // load, a null load or a plan that differs from the prescription
      // writes the entry with no main result.
      final ordered = [...ex.sets]
        ..sort((a, b) => a.setOrdinal.compareTo(b.setOrdinal));
      final top = ordered
          .where(
            (s) =>
                s.kind == SetKind.reps &&
                s.planLoadG == rx.topLoadG &&
                s.planReps == rx.topReps,
          )
          .firstOrNull;
      warmupIds.addAll(
        warmupSetIdsOf(ex, main.warmups, beforeSetId: top?.setId),
      );
      final slot = program.slots[main.slotId];
      if (top != null &&
          top.state == SetState.done &&
          top.reps != null &&
          top.loadG != null &&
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
        if (r.repeatStep) repeat.add(repeatSlotTag(main.slotId));
        // A calibration set SETS the TM by the outlier-safe rule (plan 1.3,
        // W7) over this lift's earlier top sets plus today's; auto-reg moves
        // none. No usable exposure keeps the TM.
        var tm = r.tmG;
        if (day.tags.contains(LedgerTags.calibration) && top.reps! >= 1) {
          calibrationRan = true;
          tm =
              tmFromExposures([
                ...tmHistory,
                TmExposure(
                  startedAtMs: done.startedAtMs,
                  loadG: top.loadG!,
                  reps: top.reps!,
                  rirTenths: chip10,
                ),
              ], nowMs: done.startedAtMs) ??
              slot.tmG;
        }
        results[main.slotId] = MainResult(
          s10: r.s10,
          miss: r.miss,
          tmMoveG: tm - slot.tmG,
        );
        next = next.copyWith(
          slots: {
            ...next.slots,
            main.slotId: slot.copyWith(tmG: tm, misses: r.misses),
          },
        );
      }
    }
  }
  // One that did not run is still owed: the entry reads as below range.
  final owed = day.tags.contains(LedgerTags.calibration) && !calibrationRan;
  final entry = LedgerEntry(
    type: day.type,
    variant: day.variant,
    plannedVariant: day.plannedVariant,
    step: day.step,
    blockNo: day.blockNo,
    tags: [
      for (final t in day.tags)
        if (!owed || t != LedgerTags.calibration) t,
      if (owed && !day.tags.contains(LedgerTags.belowRange))
        LedgerTags.belowRange,
      if (input.timeCapped && !day.tags.contains(LedgerTags.timeCapped))
        LedgerTags.timeCapped,
      ...repeat,
    ],
    slots: slots,
    warmupSetIds: warmupIds,
    topRir: topRir,
    wrecked: input.wrecked,
    main: results,
  );
  return (entry: entry, program: next);
}

/// Earlier top sets of [exerciseId] for the TM set rule (plan 1.3, W7):
/// each ledger entry's recorded top set (its `top_rir` id) that was done
/// with a load and at least one rep, at its stored RIR; `below_range`
/// entries are marked so the rule skips them, except calibrations (they
/// count, including ones saved with both tags).
List<TmExposure> tmExposuresFor(
  String exerciseId,
  List<OrderedEntry> ordered,
  Map<String, WorkoutRecord> workouts,
) {
  final out = <TmExposure>[];
  for (final o in ordered) {
    final w = workouts[o.uuid];
    if (w == null) continue;
    for (final t in o.entry.topRir.entries) {
      final set = w.doneSets.where((x) => x.setId == t.key).firstOrNull;
      if (set == null ||
          set.exerciseId != exerciseId ||
          set.loadG == null ||
          set.loadG! <= 0 ||
          (set.reps ?? 0) < 1) {
        continue;
      }
      out.add(
        TmExposure(
          startedAtMs: w.startedAtMs,
          loadG: set.loadG!,
          reps: set.reps!,
          rirTenths: t.value < 0 ? 0 : t.value,
          belowRange:
              o.entry.hasTag(LedgerTags.belowRange) &&
              !o.entry.hasTag(LedgerTags.calibration),
        ),
      );
    }
  }
  return out;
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
  bool Function(String exerciseId)? gymScoped,
}) {
  final all = history.toList();
  final split = historyForVariant(all, ledger, variant);
  final same = ghostsForSession(live, split.same);
  final any = ghostsForSession(live, split.any);
  final full = ghostsForSession(
    live,
    all,
    startingWeights: startingWeights,
    gymScoped: gymScoped,
  );
  return {
    for (final e in live.exercises)
      e.exerciseId:
          same[e.exerciseId] ??
          any[e.exerciseId] ??
          ((full[e.exerciseId]?.baseline ?? false) ? full[e.exerciseId] : null),
  };
}
