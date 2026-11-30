/// Sets-per-muscle ramp (plan 1.6): frozen baselines, per-step adds, caps,
/// the trailing 7-day window and time-budget cuts. Pure; time passed in.
library;

import '../engine.dart' show maxSuggestedLifts;
import 'gaps.dart';
import 'model.dart';

// ---------------------------------------------------------------- constants

/// CONSTANT (plan 1.6, W4): trailing weekly total is the last 7 local
/// calendar days including today.
const int weeklyWindowDays = 7;

/// CONSTANT (plan 1.6): per-session fractional-set cap per muscle.
const int sessionSetCap = 10;

/// CONSTANT (plan 1.6): the add stops while the trailing weekly total is
/// above this.
const int weeklySetCap = 20;

/// CONSTANT (plan 1.6): block-1 baseline = mean of this many last same-type
/// sessions.
const int baselineHistorySessions = 3;

/// CONSTANT (plan 1.6): baseline clamps (inclusive) and no-history defaults.
const int leadBaselineMin = 4;
const int leadBaselineMax = 8;
const int secondaryBaselineMin = 2;
const int secondaryBaselineMax = 4;
const int leadBaselineDefault = 6;
const int secondaryBaselineDefault = 3;

/// CONSTANT (plan 1.6): sets added per muscle per step.
const int rampAddPerStep = 1;

/// CONSTANT (plan 1.6, 1.7): a deload cycle runs sets x 0.5.
const double deloadSetsFactor = 0.5;

/// CONSTANT (plan 1.6, proposal): minutes per working set (work + rest), and
/// for a main-lift set (3 min rest).
const int minutesPerSet = 3;
const int minutesPerMainSet = 4;

// ------------------------------------------------------------------- sets

/// Fractional working sets: primary 1, secondary 0.5 (plan 1.6).
num fractionalSets({int primary = 0, int secondary = 0}) =>
    primary + secondary * 0.5;

/// A finished session's fractional sets by muscle (ledger warm-ups already
/// excluded by the caller).
class MuscleSets {
  const MuscleSets(this.startedAtMs, this.byMuscle);
  final int startedAtMs;
  final Map<String, num> byMuscle;
}

/// True when [ms] falls in the last [weeklyWindowDays] local calendar days
/// including today: today is day 1, six days ago is day 7 (in), seven days
/// ago is day 8 (out).
bool inWeeklyWindow(int ms, int nowMs, int tzOffsetMs) {
  final age = localDayIndex(nowMs, tzOffsetMs) - localDayIndex(ms, tzOffsetMs);
  return age >= 0 && age < weeklyWindowDays;
}

/// Trailing weekly fractional sets for [muscle].
num trailingWeeklySets(
  Iterable<MuscleSets> sessions,
  String muscle, {
  required int nowMs,
  required int tzOffsetMs,
}) {
  num total = 0;
  for (final s in sessions) {
    if (inWeeklyWindow(s.startedAtMs, nowMs, tzOffsetMs)) {
      total += s.byMuscle[muscle] ?? 0;
    }
  }
  return total;
}

// -------------------------------------------------------------- baselines

num _roundHalf(num v) => (v * 2).round() / 2;

/// One muscle's history for the block-1 baseline: [lead] is its role on the
/// variant, [sessions] its fractional sets in recent same-type sessions,
/// oldest first.
class MuscleHistory {
  const MuscleHistory({required this.lead, this.sessions = const []});
  final bool lead;
  final List<num> sessions;
}

/// Block-1 baseline for one muscle: mean of the last three same-type
/// sessions (to the nearest half set), clamped lead 4-8 / secondary 2-4;
/// no history = 6 / 3.
num initialBaseline(MuscleHistory h) {
  final lo = h.lead ? leadBaselineMin : secondaryBaselineMin;
  final hi = h.lead ? leadBaselineMax : secondaryBaselineMax;
  if (h.sessions.isEmpty) {
    return h.lead ? leadBaselineDefault : secondaryBaselineDefault;
  }
  final recent = h.sessions.length > baselineHistorySessions
      ? h.sessions.sublist(h.sessions.length - baselineHistorySessions)
      : h.sessions;
  final mean = recent.fold<num>(0, (a, b) => a + b) / recent.length;
  return _roundHalf(mean).clamp(lo, hi);
}

/// Freezes block-1 baselines: variant key ('push-h') -> muscle -> history.
Map<String, Map<String, num>> freezeInitialBaselines(
  Map<String, Map<String, MuscleHistory>> history,
) => {
  for (final v in history.entries)
    v.key: {for (final m in v.value.entries) m.key: initialBaseline(m.value)},
};

/// Baselines for the next block (plan 1.6, N3-W4): the previous block's
/// step-2 level, i.e. what he trained at step 2 = frozen baseline plus entry
/// 0 of `ramp_adds` (the add earned by completing step 1), if step 2
/// completed ([rawStepAtEnd] >= 3), else the frozen baseline. Applies to the
/// 9-week cap too.
///
/// Clamped to the plan 1.6 ranges: lead 4-8, secondary 2-4. A priority muscle
/// (`prev.priority`) that is secondary on a variant clamps to 2-8 (lead
/// ceiling, secondary floor), so it can carry its adds without jumping up at
/// a block start and is not clamped back down. [muscleIsLead] classifies every muscle of every variant in
/// `prev.baselines` (variant key -> muscle -> is lead); an unclassified one
/// throws [ArgumentError] rather than silently becoming secondary.
Map<String, Map<String, num>> nextBlockBaselines(
  Program prev, {
  required int rawStepAtEnd,
  required Map<String, Map<String, bool>> muscleIsLead,
}) {
  final step2Done = rawStepAtEnd >= 3;
  return {
    for (final v in prev.baselines.entries)
      v.key: {
        for (final m in v.value.entries)
          m.key: _clampBaseline(
            step2Done
                ? m.value + _addsThrough(prev.rampAdds[v.key]?[m.key], 1)
                : m.value,
            lead:
                muscleIsLead[v.key]?[m.key] ??
                (throw ArgumentError('unclassified muscle ${v.key}/${m.key}')),
            priority: prev.priority.contains(m.key),
          ),
      },
  };
}

/// Lead 4-8, secondary 2-4; a priority muscle that is secondary on the
/// variant gets 2-8 (low floor kept, lead ceiling).
num _clampBaseline(num v, {required bool lead, required bool priority}) =>
    v.clamp(
      lead ? leadBaselineMin : secondaryBaselineMin,
      lead || priority ? leadBaselineMax : secondaryBaselineMax,
    );

int _addsThrough(List<int>? adds, int step) {
  if (adds == null) return 0;
  var t = 0;
  for (var i = 0; i < step && i < adds.length; i++) {
    t += adds[i];
  }
  return t;
}

// ------------------------------------------------------------------- ramp

/// Per-session fractional-set target for a muscle at [step] (1-4): frozen
/// baseline plus the adds earned by the steps completed before it (entries
/// 0 .. step-2 of `ramp_adds`), capped at [sessionSetCap]. Baselines never
/// change mid-block; only the adds grow.
num rampTarget(num baseline, List<int>? adds, int step) {
  final s = step.clamp(1, accumulationSteps);
  return (baseline + _addsThrough(adds, s - 1)).clamp(0, sessionSetCap);
}

/// Deload target for a muscle: sets x 0.5.
num deloadTarget(num target) => target * deloadSetsFactor;

/// Deload sets for a lift: half, rounded up, at least 1.
int deloadSets(int sets) => sets <= 1 ? 1 : (sets + 1) ~/ 2;

/// Recovery gate for a lead muscle's add: no "Wrecked" on that type's last
/// session and the same-variant reps held at the same load.
bool recoveredFor({required bool wreckedLastSession, required bool repsHeld}) =>
    !wreckedLastSession && repsHeld;

/// Sets to add to [muscle] for the next step: +1 when the muscle is a lead
/// or priority muscle on the variant, it recovered, the target is under the
/// session cap and the trailing weekly total is not above the weekly cap.
int rampAdd({
  required bool lead,
  required bool priority,
  required bool recovered,
  required num currentTarget,
  required num trailingWeekly,
}) {
  if (!(lead || priority) || !recovered) return 0;
  if (currentTarget >= sessionSetCap) return 0;
  if (trailingWeekly > weeklySetCap) return 0;
  return rampAddPerStep;
}

/// Records the adds earned when [completedStep] (1-4) completes, on
/// [variantKey]: entry `completedStep - 1` of `ramp_adds`, applied from the
/// next step on. Idempotent: it overwrites that entry. Baselines are
/// untouched.
Program withRampAdds(
  Program p,
  String variantKey,
  int completedStep,
  Map<String, int> addsByMuscle,
) {
  if (completedStep < 1 || completedStep > accumulationSteps) {
    throw RangeError.range(
      completedStep,
      1,
      accumulationSteps,
      'completedStep',
    );
  }
  final next = {
    for (final v in p.rampAdds.entries)
      v.key: {for (final m in v.value.entries) m.key: List<int>.of(m.value)},
  };
  final variant = next.putIfAbsent(variantKey, () => {});
  for (final e in addsByMuscle.entries) {
    final list = variant.putIfAbsent(e.key, () => []);
    while (list.length < accumulationSteps) {
      list.add(0);
    }
    list[completedStep - 1] = e.value;
  }
  return p.copyWith(rampAdds: next);
}

// ------------------------------------------------------------ time budget

enum LiftRole { main, lead, secondary, extra }

class PlannedLift {
  const PlannedLift({
    required this.id,
    required this.role,
    required this.sets,
    int? prevStepSets,
  }) : prevStepSets = prevStepSets ?? sets;
  final String id;
  final LiftRole role;
  final int sets;

  /// Lead lifts can be cut back to this (the previous step's sets).
  final int prevStepSets;

  PlannedLift withSets(int n) =>
      PlannedLift(id: id, role: role, sets: n, prevStepSets: prevStepSets);

  int get minutes =>
      sets * (role == LiftRole.main ? minutesPerMainSet : minutesPerSet);
}

class TimeBudgetResult {
  const TimeBudgetResult({
    required this.lifts,
    required this.droppedSets,
    required this.overBudget,
  });
  final List<PlannedLift> lifts;

  /// Sets removed (a dropped lift counts all its sets).
  final int droppedSets;

  /// Nothing left to cut and still over: the main lift is never cut.
  final bool overBudget;

  /// Tag the ledger entry `time_capped` when anything was cut.
  bool get timeCapped => droppedSets > 0;

  /// Brief copy, e.g. "2 sets dropped".
  String? get copy => droppedSets == 0
      ? null
      : '$droppedSets ${droppedSets == 1 ? 'set' : 'sets'} dropped';
}

int _minutes(List<PlannedLift> l) => l.fold(0, (a, b) => a + b.minutes);

/// Cuts a session to [budgetMinutes] and [maxLifts]. Order: secondary-muscle
/// sets (down to 1 per lift), extra accessories (last first), lead-muscle
/// sets back to the previous step. Never the main lift. When over the lift
/// count, extras then secondary lifts are removed whole, last first.
TimeBudgetResult applyTimeBudget(
  List<PlannedLift> planned, {
  required int budgetMinutes,
  int maxLifts = maxSuggestedLifts,
}) {
  var lifts = List<PlannedLift>.of(planned);
  var dropped = 0;

  int lastIndexWhere(bool Function(PlannedLift) f) => lifts.lastIndexWhere(f);

  void dropLift(int i) {
    dropped += lifts[i].sets;
    lifts.removeAt(i);
  }

  bool cutOnce() {
    final tooMany = lifts.length > maxLifts;
    if (!tooMany) {
      // 1. secondary-muscle sets, one at a time from the biggest (last on tie).
      var best = -1;
      for (var i = 0; i < lifts.length; i++) {
        final l = lifts[i];
        if (l.role == LiftRole.secondary &&
            l.sets > 1 &&
            (best < 0 || l.sets >= lifts[best].sets)) {
          best = i;
        }
      }
      if (best >= 0) {
        lifts[best] = lifts[best].withSets(lifts[best].sets - 1);
        dropped += 1;
        return true;
      }
    }
    // 2. extra accessories, last first.
    var i = lastIndexWhere((l) => l.role == LiftRole.extra);
    if (i >= 0) {
      dropLift(i);
      return true;
    }
    if (tooMany) {
      i = lastIndexWhere((l) => l.role == LiftRole.secondary);
      if (i >= 0) {
        dropLift(i);
        return true;
      }
      return false;
    }
    // 3. lead-muscle sets back toward the previous step.
    var lead = -1;
    for (var j = 0; j < lifts.length; j++) {
      final l = lifts[j];
      if (l.role == LiftRole.lead &&
          l.sets > l.prevStepSets &&
          (lead < 0 ||
              l.sets - l.prevStepSets >=
                  lifts[lead].sets - lifts[lead].prevStepSets)) {
        lead = j;
      }
    }
    if (lead >= 0) {
      lifts[lead] = lifts[lead].withSets(lifts[lead].sets - 1);
      dropped += 1;
      return true;
    }
    return false;
  }

  while (_minutes(lifts) > budgetMinutes || lifts.length > maxLifts) {
    if (!cutOnce()) break;
  }
  return TimeBudgetResult(
    lifts: lifts,
    droppedSets: dropped,
    overBudget: _minutes(lifts) > budgetMinutes || lifts.length > maxLifts,
  );
}
