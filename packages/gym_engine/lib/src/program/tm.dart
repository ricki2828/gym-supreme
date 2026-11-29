/// Training max: integer maths and the set rule (plan 1.3, W7).
library;

import '../strength/analysis.dart';
import 'model.dart';

/// Floor division for any sign (Dart `~/` truncates toward zero; r4 I2).
int floorDiv(int a, int b) {
  if (b <= 0) throw ArgumentError.value(b, 'b', 'must be positive');
  final q = a ~/ b;
  return (a % b != 0 && a < 0) ? q - 1 : q;
}

/// Half-up rounding of `n / d` for non-negative `n`, positive `d`.
int roundDivHalfUp(int n, int d) => (2 * n + d) ~/ (2 * d);

/// `tm_g = round(load_g x (30 + reps + rir) / 30)`, rir in tenths, half-up.
int tmFromSet(int loadG, int reps, int rirTenths) {
  if (loadG <= 0 || reps < 1 || rirTenths < 0) {
    throw ArgumentError('tmFromSet needs load > 0, reps >= 1, rir >= 0');
  }
  return roundDivHalfUp(loadG * (300 + 10 * reps + rirTenths), 300);
}

/// Percentage move: `tm_g = (tm_g x (1000 + d) + 500) div 1000`, [d10x] in
/// tenths of a percent. Always positive for sane TMs, so half-up is exact.
int tmMove(int tmG, int d10x) => (tmG * (1000 + d10x) + 500) ~/ 1000;

/// One past exposure of a lift, input to [tmFromExposures].
class TmExposure {
  const TmExposure({
    required this.startedAtMs,
    required this.loadG,
    required this.reps,
    required this.rirTenths,
    this.parked = false,
    this.paused = false,
    this.belowRange = false,
  });

  /// From the merged strength engine: a set verdict (typo guard, rejection)
  /// plus the effort tag. Rejected sets are not candidates.
  static TmExposure? fromVerdict(
    SetVerdict v, {
    required int rirTenths,
    bool paused = false,
    bool belowRange = false,
  }) {
    final s = v.set;
    if (v.rejected && v.reason != RejectReason.typoUnconfirmed) return null;
    final load = s.loadG, reps = s.reps;
    if (load == null || reps == null) return null;
    return TmExposure(
      startedAtMs: v.startedAtMs,
      loadG: load,
      reps: reps,
      rirTenths: rirTenths,
      parked: v.reason == RejectReason.typoUnconfirmed,
      paused: paused,
      belowRange: belowRange,
    );
  }

  final int startedAtMs;
  final int loadG;
  final int reps;

  /// Tapped RIR, or the target when untapped (plan 1.4), in tenths.
  final int rirTenths;

  /// Parked by G1a's typo guard.
  final bool parked;

  /// 3 s pause reps: "not comparable" (r4 I5).
  final bool paused;

  /// Tagged `below_range` at the time.
  final bool belowRange;

  int get tmG => tmFromSet(loadG, reps, rirTenths);

  bool get eligible => !parked && !paused && !belowRange;
}

/// TM set rule (plan 1.3, W7): the second-highest eligible exposure TM in the
/// last [tmWindowDays] days, ignoring exposures above 1.15 x the median of the
/// last 5; with one exposure only, that one x 0.95; none -> null.
int? tmFromExposures(List<TmExposure> exposures, {required int nowMs}) {
  final since = nowMs - tmWindowDays * msPerDay;
  final pool = [
    for (final e in exposures)
      if (e.eligible && e.startedAtMs >= since && e.startedAtMs <= nowMs) e,
  ]..sort((a, b) => a.startedAtMs.compareTo(b.startedAtMs));
  if (pool.isEmpty) return null;

  final recent = pool.length > tmRecentExposures
      ? pool.sublist(pool.length - tmRecentExposures)
      : pool;
  final vals = [for (final e in recent) e.tmG]..sort();
  final n = vals.length;
  // Even count: floor of the mean of the middle two.
  final median = n.isOdd
      ? vals[n ~/ 2]
      : (vals[n ~/ 2 - 1] + vals[n ~/ 2]) ~/ 2;

  final kept = [
    for (final e in pool)
      if (e.tmG * 1000 <= median * tmOutlierPermille) e.tmG,
  ]..sort((a, b) => b.compareTo(a));
  if (kept.isEmpty) return null;
  if (kept.length == 1) {
    return roundDivHalfUp(kept.first * tmSingleExposurePermille, 1000);
  }
  return kept[1];
}
