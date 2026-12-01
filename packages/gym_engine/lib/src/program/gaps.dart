/// Gaps between sessions are not deloads (plan 1.7). Pure; time passed in.
library;

import 'derive.dart';
import 'model.dart';
import 'tm.dart';

/// CONSTANT (plan 1.7): days since the last session at which the next one
/// repeats the step.
const int gapRepeatStepDays = 5;

/// CONSTANT (plan 1.7): days at which one `reentry` session is prescribed.
const int gapReentryDays = 10;

/// CONSTANT (plan 1.7): days at which a new block starts and TMs re-set.
const int gapNewBlockDays = 21;

/// CONSTANT (plan 1.7): re-entry TM move for the day only, tenths of a
/// percent (-5%).
const int reentryTmMove10x = -50;

/// CONSTANT (plan 1.7): re-entry RIR target, +1 (tenths).
const int reentryRirPlus10 = 10;

enum GapKind {
  /// Under 5 days.
  none,

  /// 5-9 days: repeat the step.
  repeatStep,

  /// 10-20 days: one `reentry` session.
  reentry,

  /// 21+ days: new block, TMs re-set (plan 1.3).
  newBlock,
}

/// Local calendar day number of [ms] under a fixed UTC offset [tzOffsetMs]
/// (floor division, so negative offsets and pre-epoch times are safe).
/// Required everywhere: callers convert the workout's `tz_offset_min`.
int localDayIndex(int ms, int tzOffsetMs) {
  final t = ms + tzOffsetMs;
  return (t - t % msPerDay) ~/ msPerDay;
}

/// Whole local calendar days from [lastMs] to [nowMs] (negative clamps to 0).
int daysBetween(int lastMs, int nowMs, int tzOffsetMs) {
  final d =
      localDayIndex(nowMs, tzOffsetMs) - localDayIndex(lastMs, tzOffsetMs);
  return d < 0 ? 0 : d;
}

GapKind gapKindForDays(int days) {
  if (days >= gapNewBlockDays) return GapKind.newBlock;
  if (days >= gapReentryDays) return GapKind.reentry;
  if (days >= gapRepeatStepDays) return GapKind.repeatStep;
  return GapKind.none;
}

class GapPlan {
  const GapPlan({
    required this.kind,
    required this.tagRepeat,
    required this.days,
    required this.step,
    required this.tagReentry,
    required this.newBlock,
    required this.rirPlus10,
  });

  final GapKind kind;
  final int days;

  /// Step the next session uses (the one he is in; 1 for a new block).
  final int step;

  /// Tag the next session [repeatStepTag]: the step restarts from this
  /// session (earlier sessions at [step] are voided).
  final bool tagRepeat;

  /// Tag the next session `reentry` (TM -5% for the day only, RIR +1; it
  /// moves no TM and counts no miss).
  final bool tagReentry;
  final bool newBlock;
  final int rirPlus10;

  /// Copy for the brief, or null when there is nothing to say.
  String? get copy => switch (kind) {
    GapKind.none => null,
    GapKind.repeatStep =>
      'Back after $days days. This step starts again from today.',
    GapKind.reentry =>
      'Back after $days days. Today is a re-entry: same lifts, lighter or '
          'fewer reps.',
    GapKind.newBlock =>
      'Back after $days days. New block: training maxes are re-set.',
  };

  /// Re-entry TM for the day only (never written back).
  int reentryTmG(int tmG) => tagReentry ? tmMove(tmG, reentryTmMove10x) : tmG;
}

/// Plan for the next session. [ordered] is the live ledger order, [shownStep]
/// the step derived from it. No entry = no gap. A gap is whole local days
/// since the last session of any type.
///
/// After a 5-20 day gap "repeat the step" restarts the step he is in, counted
/// from the gap: the next session is tagged [repeatStepTag] ([GapPlan.tagRepeat])
/// and the sessions he had already done at that step are voided
/// ([countedEntries]). It costs at most one step's sessions, never a whole
/// extra cycle on top. No repeat when the last session was a deload or sits
/// in another block (a break after a deload must not stretch the new block's
/// step 1); the re-entry tag and TM cut still apply. The caller skips this
/// while a deload phase is running.
GapPlan planAfterGap(
  List<OrderedEntry> ordered, {
  required int blockNo,
  required int shownStep,
  required int nowMs,
  required int tzOffsetMs,
}) {
  if (ordered.isEmpty) {
    return GapPlan(
      kind: GapKind.none,
      days: 0,
      step: shownStep,
      tagRepeat: false,
      tagReentry: false,
      newBlock: false,
      rirPlus10: 0,
    );
  }
  final last = ordered.last;
  final days = daysBetween(last.key.startedAtMs, nowMs, tzOffsetMs);
  final kind = gapKindForDays(days);
  final repeat =
      (kind == GapKind.repeatStep || kind == GapKind.reentry) &&
      !last.entry.isDeload &&
      last.entry.blockNo == blockNo;
  return GapPlan(
    kind: kind,
    days: days,
    step: kind == GapKind.newBlock ? 1 : shownStep,
    tagRepeat: repeat,
    tagReentry: kind == GapKind.reentry,
    newBlock: kind == GapKind.newBlock,
    rirPlus10: kind == GapKind.reentry ? reentryRirPlus10 : 0,
  );
}
