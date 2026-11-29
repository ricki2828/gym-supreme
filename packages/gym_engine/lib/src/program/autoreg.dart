/// Auto-regulation after the main top set: the only mid-block TM mover
/// (plan 1.3, 1.4). Tenths everywhere; no doubles.
library;

import 'model.dart';
import 'prescribe.dart';
import 'tm.dart';

/// Chip value in tenths for a "reps left?" tap: 0=0, 1=10, 2=20,
/// 3+ = max(30, target). Untapped ([chip] null) = [rirTarget10]. The merged
/// "1-2" chip at target 1.5 is [rirTarget10] itself (pass null or use
/// [mergedChipTenths]).
int chipTenths(int? chip, int rirTarget10) {
  if (chip == null) return rirTarget10;
  if (chip < 0) throw RangeError.range(chip, 0, 3, 'chip');
  if (chip == 0) return 0;
  if (chip == 1) return 10;
  if (chip == 2) return 20;
  return rirTarget10 > 30 ? rirTarget10 : 30;
}

/// The merged "1-2" chip at step 3 is worth the target itself (15).
int mergedChipTenths(int rirTarget10) => rirTarget10;

/// `s10 = 10 x (reps - target reps) + (chip10 - rir_target10)`.
int surplusTenths({
  required int reps,
  required int targetReps,
  required int chip10,
  required int rirTarget10,
}) => 10 * (reps - targetReps) + (chip10 - rirTarget10);

enum SurplusBand { bigSurplus, onTarget, slightlyShort, miss }

SurplusBand bandOf(int s10) {
  if (s10 >= s10BigUp) return SurplusBand.bigSurplus;
  if (s10 >= s10OnTargetLo) return SurplusBand.onTarget;
  if (s10 >= s10HoldLo) return SurplusBand.slightlyShort;
  return SurplusBand.miss;
}

/// Exposures that never move the TM or count a miss (plan 1.3). Their
/// back-offs still auto-regulate for the day.
bool tmFrozenFor(Iterable<String> tags) => tags.any(
  (t) =>
      t == LedgerTags.deload ||
      t == LedgerTags.reentry ||
      t == LedgerTags.belowRange ||
      t == LedgerTags.calibration,
);

class AutoregResult {
  const AutoregResult({
    required this.s10,
    required this.band,
    required this.backOffDelta10x,
    required this.tmG,
    required this.misses,
    required this.miss,
    required this.repeatStep,
  });

  final int s10;
  final SurplusBand band;

  /// Back-off change this session, tenths of a percent (+25, 0, -50).
  final int backOffDelta10x;

  /// TM after the move (unchanged for frozen exposures).
  final int tmG;
  final int misses;

  /// This exposure counted as a miss.
  final bool miss;

  /// Second miss in the block: TM -5% and the slot repeats its step.
  final bool repeatStep;
}

/// Evaluates the top set. [targetReps] is the prescribed reps. [chip] is the
/// tapped value (0..3, 3 = "3+") or null when untapped; [chip10Override]
/// replaces it for the merged "1-2" chip.
AutoregResult autoreg({
  required int tmG,
  required int misses,
  required int reps,
  required int targetReps,
  required int rirTarget10,
  int? chip,
  int? chip10Override,
  Iterable<String> tags = const [],
}) {
  final c10 = chip10Override ?? chipTenths(chip, rirTarget10);
  final s10 = surplusTenths(
    reps: reps,
    targetReps: targetReps,
    chip10: c10,
    rirTarget10: rirTarget10,
  );
  final band = bandOf(s10);
  final backDelta = switch (band) {
    SurplusBand.bigSurplus => autoregBigUp,
    SurplusBand.onTarget => 0,
    SurplusBand.slightlyShort => 0,
    SurplusBand.miss => autoregBackOffCut,
  };
  if (tmFrozenFor(tags)) {
    return AutoregResult(
      s10: s10,
      band: band,
      backOffDelta10x: backDelta,
      tmG: tmG,
      misses: misses,
      miss: false,
      repeatStep: false,
    );
  }
  final tmDelta = switch (band) {
    SurplusBand.bigSurplus => autoregBigUp,
    SurplusBand.onTarget => autoregSmallUp,
    _ => 0,
  };
  var newTm = tmMove(tmG, tmDelta);
  var newMisses = misses;
  var repeat = false;
  final isMiss = band == SurplusBand.miss;
  if (isMiss) {
    newMisses = misses + 1;
    if (newMisses >= autoregMissesToCut) {
      newTm = tmMove(tmG, autoregMissTmCut);
      newMisses = 0;
      repeat = true;
    }
  }
  return AutoregResult(
    s10: s10,
    band: band,
    backOffDelta10x: backDelta,
    tmG: newTm,
    misses: newMisses,
    miss: isMiss,
    repeatStep: repeat,
  );
}

/// A re-planned back-off (load and reps).
class BackOff {
  const BackOff(this.loadG, this.reps);
  final int loadG;
  final int reps;
  @override
  bool operator ==(Object other) =>
      other is BackOff && other.loadG == loadG && other.reps == reps;
  @override
  int get hashCode => Object.hash(loadG, reps);
  @override
  String toString() => '$reps @ $loadG g';
}

/// Applies a back-off percentage change [d10x] (tenths of a percent) to a
/// pending back-off (r4 W1): snap the desired load to the nearest gym load
/// (ties to the current load, at most one step). Same load -> reps change by
/// `max(1, (|d| + 15) div 30)` with the sign of [d10x]; changed load -> reps
/// from the formula at k + 1 ([backOffK10]), clamped 1-12. Reps never leave
/// 1-12; a zero [d10x] changes nothing.
BackOff adjustBackOff({
  required int loadG,
  required int reps,
  required int d10x,
  required int tmG,
  required int backOffK10,
  required List<int> gymLoads,
}) {
  if (d10x == 0) return BackOff(loadG, reps);
  final g = ({...gymLoads.where((x) => x > 0)}.toList())..sort();
  final i = g.indexOf(loadG);
  // Desired load x 1000 vs candidate x 1000, all integers.
  final want = loadG * (1000 + d10x);
  var best = loadG;
  var bestD = (loadG * 1000 - want).abs();
  if (i >= 0) {
    for (final j in [i - 1, i + 1]) {
      if (j < 0 || j >= g.length) continue;
      final d = (g[j] * 1000 - want).abs();
      if (d < bestD) {
        best = g[j];
        bestD = d;
      }
    }
  }
  if (best == loadG) {
    final n = (d10x.abs() + 15) ~/ coarseTenthsPctPerRep;
    final step = n < 1 ? 1 : n;
    final r = reps + (d10x > 0 ? step : -step);
    return BackOff(loadG, r.clamp(1, repsMax));
  }
  return BackOff(best, repsAt(tmG, best, backOffK10).clamp(1, repsMax));
}
