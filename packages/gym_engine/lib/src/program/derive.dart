/// Everything derived from the ledger on read, never stored (plan 1.9).
library;

import 'ledger.dart';
import 'model.dart';

/// The joined `workout` row fields the order key needs (N-W4). Workouts that
/// are soft-deleted or missing must be left out of the map, so their ledger
/// entries are ignored.
class WorkoutKey {
  const WorkoutKey({required this.startedAtMs, this.endedAtMs = 0});
  final int startedAtMs;
  final int endedAtMs;
}

class OrderedEntry {
  const OrderedEntry(this.uuid, this.entry, this.key);
  final String uuid;
  final LedgerEntry entry;
  final WorkoutKey key;
}

/// Entries whose workout is present, oldest first by `started_at_ms`, then
/// `ended_at_ms`, then uuid. Independent of map insertion order.
List<OrderedEntry> orderedEntries(Ledger ledger, Map<String, WorkoutKey> keys) {
  final out = <OrderedEntry>[
    for (final e in ledger.entries.entries)
      if (keys[e.key] case final k?) OrderedEntry(e.key, e.value, k),
  ];
  out.sort((a, b) {
    var c = a.key.startedAtMs.compareTo(b.key.startedAtMs);
    if (c != 0) return c;
    c = a.key.endedAtMs.compareTo(b.key.endedAtMs);
    if (c != 0) return c;
    return a.uuid.compareTo(b.uuid);
  });
  return out;
}

/// Owed variant for [type]: if the last entry was displaced, its
/// `planned_variant`; else the other variant; no entry = Heavy.
Variant owedVariant(DayType type, List<OrderedEntry> ordered) {
  for (var i = ordered.length - 1; i >= 0; i--) {
    final e = ordered[i].entry;
    if (e.type != type) continue;
    return e.displaced ? e.plannedVariant : e.variant.other;
  }
  return Variant.heavy;
}

/// Ledger tag on the FIRST session after a 5-20 day gap (see `planAfterGap`).
/// "Repeat the step" restarts the step he is in, counted from the gap: the
/// tagged session counts normally, and earlier sessions of the same block
/// that were done at the tagged session's step are voided ([countedEntries]).
/// Nothing is stacked on top of sessions already counted: the repeat costs at
/// most the sessions he had done in that step.
const String repeatStepTag = 'repeat_step';

/// Entries that count toward the raw cycle step. A [repeatStepTag] session
/// voids the earlier non-deload sessions of its block that were done at its
/// step. [exposuresOf], [rawCycleStep] and [deloadState] apply it, so every
/// caller is correct.
List<OrderedEntry> countedEntries(List<OrderedEntry> ordered) {
  final out = <OrderedEntry>[];
  for (final o in ordered) {
    final e = o.entry;
    if (!e.isDeload && e.hasTag(repeatStepTag)) {
      out.removeWhere(
        (p) =>
            !p.entry.isDeload &&
            p.entry.blockNo == e.blockNo &&
            p.entry.step == e.step,
      );
    }
    out.add(o);
  }
  return out;
}

/// Non-deload exposures of [type] in [blockNo] (repeat-voided ones excluded).
int exposuresOf(DayType type, List<OrderedEntry> ordered, int blockNo) => [
  for (final o in countedEntries(ordered))
    if (o.entry.type == type && o.entry.blockNo == blockNo && !o.entry.isDeload)
      o,
].length;

/// Raw (uncapped) cycle step: `min over types of floor(exposures / 2) + 1`
/// (plan 1.1, r4 W3). Counts type exposures, not variants.
int rawCycleStep(List<OrderedEntry> ordered, int blockNo) {
  var m = 1 << 30;
  for (final t in DayType.values) {
    final s = exposuresOf(t, ordered, blockNo) ~/ exposuresPerStep + 1;
    if (s < m) m = s;
  }
  return m;
}

/// The step shown and used for targets: `min(raw, 4)`.
int shownCycleStep(int rawStep) =>
    rawStep < accumulationSteps ? rawStep : accumulationSteps;

class DeloadState {
  const DeloadState({
    required this.rawStep,
    required this.shownStep,
    required this.inDeload,
    required this.capReached,
    required this.deloadExposures,
    required this.complete,
  });

  final int rawStep;
  final int shownStep;

  /// Raw step >= 5, or the 9-week calendar cap.
  final bool inDeload;
  final bool capReached;

  /// Deload exposures so far, per type.
  final Map<DayType, int> deloadExposures;

  /// Deload over: each type had one deload exposure, or 8 days since the
  /// first deload session. The next block starts then (one `program` write).
  final bool complete;
}

DeloadState deloadState(
  List<OrderedEntry> ordered, {
  required int blockNo,
  required int blockStartedMs,
  required int nowMs,
}) {
  final raw = rawCycleStep(ordered, blockNo);
  final cap = nowMs - blockStartedMs >= blockCapWeeks * 7 * msPerDay;
  final inDeload = raw > accumulationSteps || cap;
  final counts = {for (final t in DayType.values) t: 0};
  int? firstMs;
  for (final o in ordered) {
    if (o.entry.blockNo != blockNo || !o.entry.isDeload) continue;
    counts[o.entry.type] = counts[o.entry.type]! + 1;
    firstMs ??= o.key.startedAtMs;
  }
  final everyType = counts.values.every((c) => c >= 1);
  final timedOut =
      firstMs != null && nowMs - firstMs >= deloadMaxDays * msPerDay;
  return DeloadState(
    rawStep: raw,
    shownStep: shownCycleStep(raw),
    inDeload: inDeload,
    capReached: cap,
    deloadExposures: counts,
    complete: inDeload && (everyType || timedOut),
  );
}

/// True when Legs H was displaced in each of the last
/// [legsDisplacedCyclesBeforeForce] Legs cycles of the block: the next Legs
/// is Heavy unless a long/hard run is tomorrow (plan 1.1, W5). A Legs cycle
/// is a pair of Legs exposures; a pair is displaced when it holds a displaced
/// planned-Heavy session and no Heavy one.
bool legsHeavyForced(List<OrderedEntry> ordered, int blockNo) {
  final legs = [
    for (final o in ordered)
      if (o.entry.type == DayType.legs &&
          o.entry.blockNo == blockNo &&
          !o.entry.isDeload)
        o.entry,
  ];
  final cycles = <List<LedgerEntry>>[];
  // Only complete pairs count: a trailing single Legs exposure is not a cycle.
  for (var i = 0; i + exposuresPerStep <= legs.length; i += exposuresPerStep) {
    cycles.add(legs.sublist(i, i + exposuresPerStep));
  }
  if (cycles.length < legsDisplacedCyclesBeforeForce) return false;
  for (final c in cycles.sublist(
    cycles.length - legsDisplacedCyclesBeforeForce,
  )) {
    final displacedH = c.any(
      (e) => e.displaced && e.plannedVariant == Variant.heavy,
    );
    final didH = c.any((e) => e.variant == Variant.heavy);
    if (!displacedH || didH) return false;
  }
  return true;
}

class SwapMarker {
  const SwapMarker({
    required this.slotId,
    required this.fromExerciseId,
    required this.toExerciseId,
    required this.atWorkoutUuid,
  });
  final String slotId;
  final String fromExerciseId;
  final String toExerciseId;

  /// The first workout done with the new exercise.
  final String atWorkoutUuid;
}

/// Changes in `slots` between consecutive entries that hold the slot (W6).
List<SwapMarker> swapHistory(List<OrderedEntry> ordered) {
  final last = <String, String>{};
  final out = <SwapMarker>[];
  for (final o in ordered) {
    for (final s in o.entry.slots.entries) {
      final prev = last[s.key];
      if (prev != null && prev != s.value) {
        out.add(
          SwapMarker(
            slotId: s.key,
            fromExerciseId: prev,
            toExerciseId: s.value,
            atWorkoutUuid: o.uuid,
          ),
        );
      }
      last[s.key] = s.value;
    }
  }
  return out;
}
