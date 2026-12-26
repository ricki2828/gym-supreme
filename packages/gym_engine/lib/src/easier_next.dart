/// A lighter next set after missed reps, offered on the rest screen. Pure: it
/// reads the snapshot and proposes; nothing is stored and nothing changes
/// until he taps it ([applyEasierNext]).
library;

import 'model.dart';
import 'program/autoreg.dart';
import 'program/model.dart';
import 'session.dart';
import 'snapshot.dart';
import 'strength/e1rm.dart';

/// Two choices for the next set: the lighter one, or the weight he just used.
class EasierNext {
  const EasierNext({
    required this.setId,
    required this.missedSetId,
    required this.missedOrdinal,
    required this.plannedReps,
    required this.short,
    required this.loadG,
    required this.reps,
    required this.keepLoadG,
    required this.keepReps,
    required this.using,
  });

  /// The next set, and the logged set that fell short.
  final String setId;
  final String missedSetId;
  final int missedOrdinal;

  /// The reps that set was planned at, and how many were missing.
  final int plannedReps;
  final int short;

  /// The lighter choice.
  final int loadG;
  final int reps;

  /// The weight he just used, and the reps the next set has with it: what he
  /// just got when both sets were planned the same, else its own plan.
  final int keepLoadG;
  final int keepReps;

  /// The next set holds the lighter choice now (else the other one).
  final bool using;
}

/// The lighter choice for the current set of [s], or null when there is
/// nothing sound to say. [gymLoadsG]: the loads this gym has for the lift.
///
/// The numbers are the engine's own back-off rule for a missed set
/// ([bandOf], [adjustBackOff]): two or more reps under the plan is a miss, the
/// load comes down 5% to the nearest load the gym has, at most one step. Never
/// more reps than the next set's own plan: the reps may fall from set to set
/// (11, 9, 8), only the planned load has to be the same.
///
/// Null for: a bodyweight, timed or first-time set; a set planned heavier or
/// lighter than the one before it (a warm-up or a pyramid); a miss at more
/// weight than planned; a set he has changed himself; a load with no lighter
/// step near enough; a lighter weight that would not give more reps than he
/// just got.
EasierNext? easierNextOf(SessionSnapshot s, List<int> gymLoadsG) {
  final at = s.current;
  return at == null ? null : _easierAt(s, at.exercise, at.set, gymLoadsG);
}

/// [easierNextOf] for set [i] of lift [e].
EasierNext? _easierAt(SessionSnapshot s, int e, int i, List<int> gymLoadsG) {
  final ex = s.exercises[e];
  if (s.finished || i < 1 || i >= ex.sets.length) return null;
  final next = ex.sets[i];
  final prev = ex.sets[i - 1];
  if (prev.state != SetState.done ||
      next.state != SetState.pending ||
      prev.kind != SetKind.reps ||
      next.kind != SetKind.reps ||
      next.block != null ||
      next.entry == SetEntry.typed) {
    return null;
  }
  final load = prev.loadG, reps = prev.reps;
  final planLoad = prev.planLoadG, planReps = prev.planReps;
  if (load == null || load <= 0 || reps == null || reps < 1) return null;
  if (planLoad == null || planReps == null || load > planLoad) return null;
  final nextPlan = next.planReps;
  if (next.planLoadG != planLoad || nextPlan != planReps) return null;
  if (nextPlan == null) return null;
  final s10 = surplusTenths(
    reps: reps,
    targetReps: planReps,
    chip10: 0,
    rirTarget10: 0,
  );
  if (bandOf(s10) != SurplusBand.miss) return null;
  final max = e1rm(load, reps);
  if (max == null) return null;
  final lighter = adjustBackOff(
    loadG: load,
    reps: nextPlan,
    d10x: autoregBackOffCut,
    tmG: max.grams.floor(),
    backOffK10: 0,
    gymLoads: gymLoadsG,
  );
  if (lighter.loadG >= load) return null;
  final aim = lighter.reps < nextPlan ? lighter.reps : nextPlan;
  if (aim <= reps) return null;
  // Session carries his reps on only to sets planned at the same reps.
  final keep = nextPlan == planReps ? reps : nextPlan;
  final using = next.targetLoadG == lighter.loadG && next.targetReps == aim;
  final keeping = next.targetLoadG == load && next.targetReps == keep;
  if (!using && !keeping) return null;
  return EasierNext(
    setId: next.setId,
    missedSetId: prev.setId,
    missedOrdinal: prev.setOrdinal,
    plannedReps: planReps,
    short: planReps - reps,
    loadG: lighter.loadG,
    reps: aim,
    keepLoadG: load,
    keepReps: keep,
    using: using,
  );
}

/// Takes the lighter choice ([use]) or goes back to the weight he just used.
/// One [Session.retarget]: one rev, and the lock screen's Done logs it. No-op
/// when that choice is already set or [easierNextOf] has nothing to say.
SessionSnapshot applyEasierNext(
  SessionSnapshot s,
  List<int> gymLoadsG, {
  required bool use,
}) {
  final e = easierNextOf(s, gymLoadsG);
  return e == null || e.using == use ? s : _choose(s, e, use: use);
}

SessionSnapshot _choose(SessionSnapshot s, EasierNext e, {required bool use}) =>
    Session.retarget(
      s,
      e.setId,
      loadG: use ? e.loadG : e.keepLoadG,
      reps: use ? e.reps : e.keepReps,
    );

/// [s] as it was before the lighter choice, for a change to the missed set
/// [missedSetId] (undo, a corrected rep count, a delete): the reason for the
/// lighter weight may be gone. Looks in the lift that holds the missed set,
/// which is not the current one after "Do this lift later"; [gymLoadsG] are
/// the loads for that lift. A set he changed himself after taking the lighter
/// one (a rep more, another weight) is his own choice and stays as it is. Keeps the rev, so the caller's own transition is
/// the only step.
SessionSnapshot withoutEasierNext(
  SessionSnapshot s,
  List<int> gymLoadsG, {
  required String missedSetId,
}) {
  for (var x = 0; x < s.exercises.length; x++) {
    final i = s.exercises[x].sets.indexWhere((q) => q.setId == missedSetId);
    if (i < 0) continue;
    final e = x == s.current?.exercise
        ? _easierAt(s, x, i + 1, gymLoadsG)
        : null;
    if (e == null || !e.using) return s;
    return _choose(s, e, use: false).copyWith(rev: s.rev);
  }
  return s;
}
