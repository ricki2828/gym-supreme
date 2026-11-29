/// Prescription: step table, increment-aware load resolution, back-offs,
/// deload main, warm-ups (plan 1.3). Integer grams, RIR in tenths.
library;

import 'model.dart';
import 'tm.dart';

/// Reps at load [loadG] given training max [tmG] and RIR [k10]:
/// `floor((300 x (tm - L) - k10 x L) / (10 x L))`. May be negative or zero.
int repsAt(int tmG, int loadG, int k10) {
  if (loadG <= 0) throw ArgumentError.value(loadG, 'loadG');
  return floorDiv(300 * (tmG - loadG) - k10 * loadG, 10 * loadG);
}

/// L*: `tm x 30 / (30 + r* + k)` in tenths, floored.
int targetLoadG(int tmG, int rStar, int k10) =>
    (tmG * 300) ~/ (300 + 10 * rStar + k10);

/// A step target: reps `r*` at RIR [k10] (plan 1.3 step table, Heavy).
class StepTarget {
  const StepTarget(this.repsStar, this.k10);
  final int repsStar;
  final int k10;
}

/// Heavy step targets for steps 1-4; step 3 is shown "1-2" (k = 1.5).
const List<StepTarget> heavySteps = [
  StepTarget(5, 30),
  StepTarget(5, 20),
  StepTarget(4, 15),
  StepTarget(3, 10),
];

/// Deload target: 3 @ RIR 4.
const StepTarget deloadStep = StepTarget(3, deloadTopK10);

StepTarget stepTarget(int step) {
  if (step < 1 || step > accumulationSteps) {
    throw RangeError.range(step, 1, accumulationSteps, 'step');
  }
  return heavySteps[step - 1];
}

enum PrescribeMode {
  /// Prescribe `r*` at `L` (fine steps).
  load,

  /// Reps mode, heaviest load giving 4-8 reps.
  repsBand,

  /// Reps mode, heaviest load giving 4-12 reps (N-B1).
  repsWidened,

  /// Ceiling gives more than 8 reps: capped here.
  capped,

  /// Every load gives under 4 reps (or L* below the smallest load).
  belowRange,
}

/// Fallback order when capped (plan 1.3 rule 3).
enum CappedFallback { harderVariant, unilateral, pauseReps }

/// The main lift for one session.
class MainPrescription {
  const MainPrescription({
    required this.mode,
    required this.topLoadG,
    required this.topReps,
    required this.topK10,
    required this.backOffSets,
    required this.backOffLoadG,
    required this.backOffReps,
    required this.backOffK10,
    this.fallbacks = const [],
    this.deload = false,
  });

  final PrescribeMode mode;
  final int topLoadG;

  /// The prescribed reps; autoreg compares against this (not `r*`).
  final int topReps;
  final int topK10;
  final int backOffSets;
  final int backOffLoadG;
  final int backOffReps;
  final int backOffK10;
  final List<CappedFallback> fallbacks;
  final bool deload;

  bool get capped => mode == PrescribeMode.capped;

  /// Next exposure is a calibration set (plan 1.3 rule 6).
  bool get calibrationNext => mode == PrescribeMode.belowRange;

  /// Ledger tags this prescription implies.
  List<String> tags(String slotId) => [
    if (deload) LedgerTags.deload,
    if (capped) LedgerTags.cappedFor(slotId),
    if (mode == PrescribeMode.belowRange) LedgerTags.belowRange,
  ];

  @override
  String toString() =>
      '${backOffSets == 0 ? '' : '1 x $topReps @ $topLoadG g, $backOffSets x $backOffReps @ $backOffLoadG g'} ($mode)';
}

/// Normalises a gym load list: positive, ascending, unique.
List<int> _loads(List<int> g) {
  final s = {...g.where((x) => x > 0)}.toList()..sort();
  if (s.isEmpty) throw ArgumentError('no usable gym loads');
  return s;
}

/// The top set by the resolution order of plan 1.3 rules 1-6. Returns
/// (mode, load, reps, fallbacks).
({PrescribeMode mode, int loadG, int reps, List<CappedFallback> fallbacks})
_resolveTop(int tmG, StepTarget t, List<int> g) {
  final lStar = targetLoadG(tmG, t.repsStar, t.k10);
  final ceiling = g.last;

  // Rule 1: largest load not above L*; none -> rule 6.
  int? l;
  for (final x in g) {
    if (x <= lStar) l = x;
  }
  if (l == null) {
    return (
      mode: PrescribeMode.belowRange,
      loadG: g.first,
      reps: repsAt(tmG, g.first, t.k10).clamp(1, repsMax),
      fallbacks: const <CappedFallback>[],
    );
  }

  // Rule 2: load mode if a step above exists and is at most 5% of L.
  final idx = g.indexOf(l);
  if (idx + 1 < g.length) {
    final above = g[idx + 1];
    if ((above - l) * 100 <= loadModeMaxStepPct * l) {
      return (
        mode: PrescribeMode.load,
        loadG: l,
        reps: t.repsStar,
        fallbacks: const <CappedFallback>[],
      );
    }
  }

  // Rule 3: capped when the ceiling gives more than 8 reps.
  final rCeil = repsAt(tmG, ceiling, t.k10);
  if (rCeil > cappedRepsTrigger) {
    return (
      mode: PrescribeMode.capped,
      loadG: ceiling,
      reps: rCeil < repsMax ? rCeil : repsMax,
      fallbacks: const [
        CappedFallback.harderVariant,
        CappedFallback.unilateral,
        CappedFallback.pauseReps,
      ],
    );
  }

  // Rules 4 and 5: heaviest load whose reps fall in the band, then widened.
  for (final (hi, mode) in [
    (repsBandHi, PrescribeMode.repsBand),
    (repsWideHi, PrescribeMode.repsWidened),
  ]) {
    for (var i = g.length - 1; i >= 0; i--) {
      final r = repsAt(tmG, g[i], t.k10);
      if (r >= repsBandLo && r <= hi) {
        return (
          mode: mode,
          loadG: g[i],
          reps: r,
          fallbacks: const <CappedFallback>[],
        );
      }
    }
  }

  // Rule 6: below range.
  return (
    mode: PrescribeMode.belowRange,
    loadG: g.first,
    reps: repsAt(tmG, g.first, t.k10).clamp(1, repsMax),
    fallbacks: const <CappedFallback>[],
  );
}

/// Back-off load (rule 7): one gym step below [topLoadG] if that step is at
/// most 15% of the top load, else the same load.
int backOffLoad(int topLoadG, List<int> gymLoads) {
  final g = _loads(gymLoads);
  final i = g.indexOf(topLoadG);
  if (i <= 0) return topLoadG;
  final below = g[i - 1];
  return (topLoadG - below) * 100 <= backOffMaxStepPct * topLoadG
      ? below
      : topLoadG;
}

/// Back-off reps at [loadG]: formula at k + 1 (tenths [k10]+10), clamped 1-12.
int backOffRepsAt(int tmG, int loadG, int stepK10) =>
    repsAt(tmG, loadG, stepK10 + 10).clamp(1, repsMax);

/// Prescription for accumulation [step] 1-4 (Heavy main), or the deload main
/// when [deload] is true ([step] is then ignored).
MainPrescription prescribeMain({
  required int tmG,
  required int step,
  required List<int> gymLoads,
  bool deload = false,
}) {
  if (tmG <= 0) throw ArgumentError.value(tmG, 'tmG');
  final g = _loads(gymLoads);
  if (deload) return _deloadMain(tmG, g);

  final t = stepTarget(step);
  final top = _resolveTop(tmG, t, g);
  final bLoad = backOffLoad(top.loadG, g);
  return MainPrescription(
    mode: top.mode,
    topLoadG: top.loadG,
    topReps: top.reps,
    topK10: t.k10,
    backOffSets: backOffSetsByStep[step - 1],
    backOffLoadG: bLoad,
    backOffReps: backOffRepsAt(tmG, bLoad, t.k10),
    backOffK10: t.k10 + 10,
    fallbacks: top.fallbacks,
  );
}

/// Deload main (r4 W2): top = step-1 load one gym step lower, reps by formula
/// at k = 4 clamped 3-6; one back-off a step lower again at k = 5, clamped 3-6.
MainPrescription _deloadMain(int tmG, List<int> g) {
  final step1 = _resolveTop(tmG, heavySteps[0], g);
  int lower(int load) {
    final i = g.indexOf(load);
    return i > 0 ? g[i - 1] : load;
  }

  final topL = lower(step1.loadG);
  final backL = lower(topL);
  int clampReps(int r) => r.clamp(deloadRepsMin, deloadRepsMax);
  return MainPrescription(
    mode: step1.mode,
    topLoadG: topL,
    topReps: clampReps(repsAt(tmG, topL, deloadTopK10)),
    topK10: deloadTopK10,
    backOffSets: backOffSetsDeload,
    backOffLoadG: backL,
    backOffReps: clampReps(repsAt(tmG, backL, deloadBackK10)),
    backOffK10: deloadBackK10,
    deload: true,
  );
}

/// One warm-up set.
class WarmupSet {
  const WarmupSet(this.loadG, this.reps);
  final int loadG;
  final int reps;
  @override
  bool operator ==(Object other) =>
      other is WarmupSet && other.loadG == loadG && other.reps == reps;
  @override
  int get hashCode => Object.hash(loadG, reps);
  @override
  String toString() => '$reps @ $loadG g';
}

/// Warm-ups: 50% x 5, 70% x 3, 85% x 1 of the top load, snapped to the nearest
/// gym load (ties down), duplicates merged (first kept), none at or above the
/// top load.
List<WarmupSet> warmups(int topLoadG, List<int> gymLoads) {
  final g = _loads(gymLoads);
  final out = <WarmupSet>[];
  final seen = <int>{};
  for (final (pct, reps) in warmupRamp) {
    final want100 = topLoadG * pct; // grams x 100
    var best = g.first;
    var bestD = (g.first * 100 - want100).abs();
    for (final x in g.skip(1)) {
      final d = (x * 100 - want100).abs();
      if (d < bestD) {
        best = x;
        bestD = d;
      }
    }
    if (best >= topLoadG || !seen.add(best)) continue;
    out.add(WarmupSet(best, reps));
  }
  return out;
}
