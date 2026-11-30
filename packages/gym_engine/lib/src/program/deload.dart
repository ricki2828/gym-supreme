/// Block phase, scheduled and early deloads, snooze (plan 1.7, D4). Pure;
/// time passed in. Builds on [deloadState] in derive.dart.
library;

import 'derive.dart';
import 'model.dart';
import 'ramp.dart';

// ---------------------------------------------------------------- constants

/// CONSTANT (plan 1.7): misses on this many distinct main slots...
const int earlyMissSlots = 2;

/// CONSTANT (plan 1.7): ...within the last this many qualifying exposures.
const int earlyMissWindow = 4;

/// CONSTANT (plan 1.7): Volume reps down on this many lifts.
const int earlyVolumeLifts = 3;

/// CONSTANT (plan 1.7): "Wrecked" this many times within the 7-day window.
const int earlyWreckedCount = 2;

/// CONSTANT (plan 1.7): TM held or cut on this many consecutive exposures...
const int earlyTmStallRun = 2;

/// CONSTANT (plan 1.7): ...for this many main slots.
const int earlyTmStallSlots = 2;

/// CONSTANT (plan 1.7, W9): "Not yet" hides the proposal for this many
/// sessions.
const int snoozeSessions = 3;

/// CONSTANT (plan 1.7, W9): snoozes per block before proposals stop.
const int maxSnoozesPerBlock = 2;

// ------------------------------------------------------------- block phase

enum BlockPhaseKind {
  /// Steps 1-4 (or the capped step).
  accumulating,

  /// Deload cycle running (scheduled, 9-week cap, or an early one in flight).
  deload,

  /// Deload done: block N+1 starts now ([startNextBlock]).
  startNextBlock,
}

class BlockPhase {
  const BlockPhase({
    required this.kind,
    required this.rawStep,
    required this.shownStep,
    required this.deloadExposures,
    required this.scheduled,
    required this.capReached,
  });

  final BlockPhaseKind kind;
  final int rawStep;
  final int shownStep;
  final Map<DayType, int> deloadExposures;

  /// The deload came from the schedule (raw step >= 5 or the 9-week cap);
  /// false for an early deload that began with a deload-tagged session.
  final bool scheduled;
  final bool capReached;

  /// The next session is a deload session (tag it `deload`).
  bool get tagNextAsDeload => kind == BlockPhaseKind.deload;

  /// Types with no deload exposure yet.
  List<DayType> get typesStillOwed => [
    for (final t in DayType.values)
      if ((deloadExposures[t] ?? 0) == 0) t,
  ];
}

/// Phase of [blockNo]. Scheduled: raw step >= 5 or the 9-week cap. An early
/// deload has no stored flag: the first deload-tagged session of the block
/// starts it. It ends when each type has had one deload exposure or 8 days
/// after the first, whichever is first.
BlockPhase blockPhase(
  List<OrderedEntry> ordered, {
  required int blockNo,
  required int blockStartedMs,
  required int nowMs,
}) {
  final s = deloadState(
    ordered,
    blockNo: blockNo,
    blockStartedMs: blockStartedMs,
    nowMs: nowMs,
  );
  int? firstMs;
  for (final o in ordered) {
    if (o.entry.blockNo == blockNo && o.entry.isDeload) {
      firstMs ??= o.key.startedAtMs;
    }
  }
  final active = s.inDeload || firstMs != null;
  var kind = BlockPhaseKind.accumulating;
  if (active) {
    final everyType = s.deloadExposures.values.every((c) => c >= 1);
    final timedOut =
        firstMs != null && nowMs - firstMs >= deloadMaxDays * msPerDay;
    kind = (everyType || timedOut)
        ? BlockPhaseKind.startNextBlock
        : BlockPhaseKind.deload;
  }
  return BlockPhase(
    kind: kind,
    rawStep: s.rawStep,
    shownStep: s.shownStep,
    deloadExposures: s.deloadExposures,
    scheduled: s.inDeload,
    capReached: s.capReached,
  );
}

/// The one `program` write that starts block N+1: block number up, new start
/// time, baselines frozen from [nextBlockBaselines], fresh ramp adds, snooze
/// state cleared. Slots (TMs from plan 1.3) are the caller's to re-set; they
/// are carried over unchanged here.
Program startNextBlock(
  Program prev, {
  required int rawStepAtEnd,
  required int nowMs,
}) => prev.copyWith(
  blockNo: prev.blockNo + 1,
  blockStartedMs: nowMs,
  baselines: nextBlockBaselines(prev, rawStepAtEnd: rawStepAtEnd),
  rampAdds: const {},
  deloadSnoozeUntil: 0,
  snoozes: 0,
);

// ----------------------------------------------------------- early triggers

enum DeloadTriggerKind { mainMisses, volumeRepsDown, wreckedTwice, tmStalled }

/// What the trigger rules need from one finished session. The caller builds
/// it from the ledger entry plus that session's auto-reg and rep comparisons.
class TriggerExposure {
  const TriggerExposure({
    required this.uuid,
    required this.type,
    required this.variant,
    required this.startedAtMs,
    required this.blockNo,
    this.tags = const [],
    this.wrecked = false,
    this.missedSlots = const {},
    this.tmMoveG = const {},
    this.volumeLiftsDown = 0,
  });

  final String uuid;
  final DayType type;
  final Variant variant;
  final int startedAtMs;
  final int blockNo;
  final List<String> tags;
  final bool wrecked;

  /// Main slots whose top set missed this session.
  final Set<String> missedSlots;

  /// Main slot -> TM change in grams from this session (<= 0 = held or cut).
  /// Only slots whose main lift was done appear. Sessions tagged
  /// `calibration` or `below_range` never move a TM, so the stalled-TM
  /// trigger skips them (see [movesTm]).
  final Map<String, int> tmMoveG;

  /// Volume lifts whose reps fell vs the last same-variant session at the
  /// same load.
  final int volumeLiftsDown;

  /// Whole session excluded from triggers (W9). `capped:<slot>` excludes
  /// only that slot, see [slotCapped].
  bool get excluded =>
      tags.contains(LedgerTags.deload) ||
      tags.contains(LedgerTags.reentry) ||
      tags.contains(LedgerTags.timeCapped);

  /// False for sessions whose TM is frozen (P1a `tmFrozenFor`): calibration
  /// and below-range. Deload and re-entry are already [excluded].
  bool get movesTm =>
      !tags.contains(LedgerTags.calibration) &&
      !tags.contains(LedgerTags.belowRange);

  bool slotCapped(String slot) => tags.contains(LedgerTags.cappedFor(slot));
}

class DeloadTriggerHit {
  const DeloadTriggerHit({
    required this.kind,
    required this.exposureUuids,
    this.slotIds = const [],
    required this.detail,
  });
  final DeloadTriggerKind kind;
  final List<String> exposureUuids;
  final List<String> slotIds;
  final String detail;
}

/// Early-deload triggers that hold now, with their evidence. Only sessions of
/// [blockNo] that are not tagged `deload`, `reentry` or `time_capped` count;
/// `capped:<slot>` drops that slot's data from the slot triggers.
List<DeloadTriggerHit> earlyTriggers(
  List<TriggerExposure> exposures, {
  required int blockNo,
  required int nowMs,
  required int tzOffsetMs,
}) {
  final q =
      [
        for (final e in exposures)
          if (e.blockNo == blockNo && !e.excluded) e,
      ]..sort((a, b) {
        final c = a.startedAtMs.compareTo(b.startedAtMs);
        return c != 0 ? c : a.uuid.compareTo(b.uuid);
      });
  final hits = <DeloadTriggerHit>[];

  // 1. misses on 2+ distinct main slots within the last 4 qualifying.
  final last4 = q.length > earlyMissWindow
      ? q.sublist(q.length - earlyMissWindow)
      : q;
  final missed = <String>{};
  final missUuids = <String>[];
  for (final e in last4) {
    var any = false;
    for (final s in e.missedSlots) {
      if (e.slotCapped(s)) continue;
      missed.add(s);
      any = true;
    }
    if (any) missUuids.add(e.uuid);
  }
  if (missed.length >= earlyMissSlots) {
    hits.add(
      DeloadTriggerHit(
        kind: DeloadTriggerKind.mainMisses,
        exposureUuids: missUuids,
        slotIds: missed.toList()..sort(),
        detail:
            'Missed ${missed.length} main lifts in the last '
            '${last4.length} sessions',
      ),
    );
  }

  // 2. Volume reps down on 3+ lifts in the latest qualifying Volume session.
  for (var i = q.length - 1; i >= 0; i--) {
    if (q[i].variant != Variant.volume) continue;
    if (q[i].volumeLiftsDown >= earlyVolumeLifts) {
      hits.add(
        DeloadTriggerHit(
          kind: DeloadTriggerKind.volumeRepsDown,
          exposureUuids: [q[i].uuid],
          detail:
              'Reps down on ${q[i].volumeLiftsDown} lifts vs last Volume '
              'day at the same load',
        ),
      );
    }
    break;
  }

  // 3. "Wrecked" twice within the 7-day window.
  final wrecked = [
    for (final e in q)
      if (e.wrecked && inWeeklyWindow(e.startedAtMs, nowMs, tzOffsetMs)) e,
  ];
  if (wrecked.length >= earlyWreckedCount) {
    hits.add(
      DeloadTriggerHit(
        kind: DeloadTriggerKind.wreckedTwice,
        exposureUuids: [for (final e in wrecked) e.uuid],
        detail:
            'Wrecked ${wrecked.length} times in the last '
            '$weeklyWindowDays days',
      ),
    );
  }

  // 4. TM held or cut on 2 consecutive exposures for 2+ main slots.
  final slots = <String>{
    for (final e in q)
      if (e.movesTm) ...e.tmMoveG.keys,
  };
  final stalled = <String>[];
  final stallUuids = <String>{};
  for (final slot in slots) {
    final seen = [
      for (final e in q)
        if (e.movesTm && e.tmMoveG.containsKey(slot) && !e.slotCapped(slot)) e,
    ];
    if (seen.length < earlyTmStallRun) continue;
    final run = seen.sublist(seen.length - earlyTmStallRun);
    if (run.every((e) => e.tmMoveG[slot]! <= 0)) {
      stalled.add(slot);
      stallUuids.addAll(run.map((e) => e.uuid));
    }
  }
  if (stalled.length >= earlyTmStallSlots) {
    stalled.sort();
    hits.add(
      DeloadTriggerHit(
        kind: DeloadTriggerKind.tmStalled,
        exposureUuids: stallUuids.toList()..sort(),
        slotIds: stalled,
        detail:
            'Training max held or cut twice running on '
            '${stalled.length} main lifts',
      ),
    );
  }
  return hits;
}

// ------------------------------------------------------------------ snooze

enum ProposalState {
  /// No proposal: in or past the deload, or no trigger holds.
  none,

  /// Show the proposal with its evidence.
  proposed,

  /// A trigger holds but "Not yet" is still in force.
  snoozed,

  /// Two snoozes used this block: proposals stopped; the scheduled deload
  /// still comes after step 4.
  stopped,
}

class EarlyDeloadProposal {
  const EarlyDeloadProposal(this.state, this.hits);
  final ProposalState state;
  final List<DeloadTriggerHit> hits;
  bool get show => state == ProposalState.proposed;
}

/// Decision for the home card. [sessionCount] is the finished-session count
/// the snooze was measured against (live ledger entries).
EarlyDeloadProposal proposeEarlyDeload({
  required Program program,
  required BlockPhase phase,
  required List<TriggerExposure> exposures,
  required int sessionCount,
  required int nowMs,
  required int tzOffsetMs,
}) {
  if (phase.kind != BlockPhaseKind.accumulating) {
    return const EarlyDeloadProposal(ProposalState.none, []);
  }
  final hits = earlyTriggers(
    exposures,
    blockNo: program.blockNo,
    nowMs: nowMs,
    tzOffsetMs: tzOffsetMs,
  );
  if (hits.isEmpty) return const EarlyDeloadProposal(ProposalState.none, []);
  if (program.snoozes >= maxSnoozesPerBlock) {
    return EarlyDeloadProposal(ProposalState.stopped, hits);
  }
  if (sessionCount < program.deloadSnoozeUntil) {
    return EarlyDeloadProposal(ProposalState.snoozed, hits);
  }
  return EarlyDeloadProposal(ProposalState.proposed, hits);
}

bool canSnooze(Program p) => p.snoozes < maxSnoozesPerBlock;

/// "Not yet": no re-proposal until [sessionCount] + 3 sessions are done.
/// Returns null when the block's snoozes are used up.
Program? snoozeEarlyDeload(Program p, int sessionCount) => canSnooze(p)
    ? p.copyWith(
        deloadSnoozeUntil: sessionCount + snoozeSessions,
        snoozes: p.snoozes + 1,
      )
    : null;
