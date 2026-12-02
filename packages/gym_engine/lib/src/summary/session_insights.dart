/// Session insights for the summary card (verdict, muscle shares, rest,
/// top set vs usual, trend). Pure functions over finished workouts.
library;

import '../catalog.dart';
import '../model.dart';
import '../strength/e1rm.dart';

/// One row of the muscle split. [muscleId] is `other` for the remainder.
class MuscleShare {
  const MuscleShare({
    required this.muscleId,
    required this.name,
    required this.pct,
  });
  final String muscleId;
  final String name;
  final int pct;

  @override
  String toString() => 'MuscleShare($muscleId $pct%)';
}

/// Average rest between counted sets, as the timer was actually run.
class RestStat {
  const RestStat({required this.avgMs, required this.count});
  final int avgMs;
  final int count;
}

/// The session's main lift: best e1RM today against the 90-day usual.
class TopSetVsUsual {
  const TopSetVsUsual({
    required this.exerciseId,
    required this.exerciseName,
    required this.e1rmKg,
    required this.usualKg,
    required this.deltaPct,
  });
  final String exerciseId;
  final String exerciseName;
  final double e1rmKg;
  final double usualKg;
  final double deltaPct;
}

/// This session against the mean of the last 3 earlier same-type sessions.
class TrendStat {
  const TrendStat({
    required this.volumeDeltaPct,
    required this.restDeltaMs,
    required this.sessions,
  });
  final double volumeDeltaPct;
  final int? restDeltaMs;
  final int sessions;
}

/// Why [SessionInsights.topSet] is null.
enum TopSetMissing {
  /// Bodyweight or timed work only: no loaded reps sets.
  noLoadedSets,

  /// The chosen lift has no valid e1RM (e.g. every set over the rep cap).
  noE1rm,

  /// There is an e1RM but no earlier counted sets of that lift in the 90-day
  /// window.
  noHistory,

  /// Earlier counted sets of that lift exist in the window, but none gives an
  /// e1RM (all over the rep cap, or no load).
  noEarlierE1rm,
}

/// Why [SessionInsights.trend] is null.
enum TrendMissing {
  /// The workout has no type.
  untyped,

  /// Fewer than 3 earlier same-type sessions with counted sets.
  fewSessions,

  /// The mean volume of the last 3 is 0, so a percent change is undefined.
  noVolume,
}

class SessionInsights {
  const SessionInsights({
    required this.verdict,
    required this.verdictEmphasis,
    required this.shares,
    required this.rest,
    required this.topSet,
    required this.trend,
    required this.earlierSameType,
    this.topSetLiftId,
    this.topSetLiftName,
    this.topSetMissing,
    this.trendMissing,
    this.otherMuscleIds = const [],
  });

  /// One deterministic line.
  final String verdict;

  /// A substring of [verdict] to bold, or null.
  final String? verdictEmphasis;

  /// Top 3 muscles plus an `other` row; empty when no counted sets.
  final List<MuscleShare> shares;

  /// Null = not enough data.
  final RestStat? rest;
  final TopSetVsUsual? topSet;

  /// Null when fewer than 3 earlier same-type sessions.
  final TrendStat? trend;
  final int earlierSameType;

  /// The lift picked for [topSet] by the count rule, set even when [topSet]
  /// is null. Null only when there are no counted loaded reps sets.
  final String? topSetLiftId;
  final String? topSetLiftName;

  /// Why [topSet] is null; null when it is not.
  final TopSetMissing? topSetMissing;

  /// Why [trend] is null; null when it is not.
  final TrendMissing? trendMissing;

  /// Muscle ids folded into the `other` row, in weight order. Empty when
  /// there is no Other row.
  final List<String> otherMuscleIds;
}

/// Set removals are only marked from this build on (live `removed_at_ms`,
/// history `forgetStartAfterRemoval`). A workout edited in history before it
/// may have had a set removed with no marker, so the pair spanning the gap
/// would read as one long rest. We cannot tell value edits from removals in
/// those workouts, so they get no rest. Edits made on or after this date keep
/// theirs.
final int kRestRemovalTrackedSinceMs = DateTime.utc(
  2026,
  12,
  6,
).millisecondsSinceEpoch;

const int _minRestPairs = 3;
// setExerciseRest clamps at 600 s but extendRest has no upper bound, so a
// genuine longer rest is dropped (not misreported). 5 s of slack for the Done tap.
const int _maxRestMs = 10 * 60 * 1000 + 5000;
const int _pauseSlackMs = 1000;
const int _usualWindowMs = 90 * 24 * 3600 * 1000;
const int _trendSessions = 3;

/// Counted sets weighted per muscle (primary 1.0, secondary 0.5), skipped
/// sets excluded. Timed blocks count. Keys follow no particular order.
Map<String, double> countedMuscleWeights(
  Iterable<WorkoutRecord> workouts,
  Catalog catalog,
) {
  final out = <String, double>{};
  for (final w in workouts) {
    for (final s in w.sets) {
      if (!s.counts) continue;
      final ex = catalog.exercise(s.exerciseId);
      if (ex == null) continue;
      for (final m in ex.primary) {
        out[m] = (out[m] ?? 0) + 1.0;
      }
      for (final m in ex.secondary) {
        if (ex.primary.contains(m)) continue;
        out[m] = (out[m] ?? 0) + 0.5;
      }
    }
  }
  return out;
}

/// Top 3 muscles by weighted counted sets plus an `other` remainder row,
/// as whole percents summing to exactly 100. Reusable over any list of
/// workouts (week / month / year body maps).
List<MuscleShare> muscleShares(
  Iterable<WorkoutRecord> workouts,
  Catalog catalog,
) => _sharesAndOther(workouts, catalog).shares;

/// Muscle ids folded into the `other` row of [muscleShares], in weight
/// order; empty when that row is absent.
List<String> otherMuscleIds(
  Iterable<WorkoutRecord> workouts,
  Catalog catalog,
) => _sharesAndOther(workouts, catalog).other;

({List<MuscleShare> shares, List<String> other}) _sharesAndOther(
  Iterable<WorkoutRecord> workouts,
  Catalog catalog,
) {
  final weights = countedMuscleWeights(workouts, catalog);
  final order = [for (final m in catalog.muscles) m.id];
  int rank(String id) {
    final i = order.indexOf(id);
    return i < 0 ? order.length : i; // unknown ids sort after real muscles
  }

  final ranked =
      [
        for (final e in weights.entries)
          if (e.value > 0) e,
      ]..sort((a, b) {
        final c = b.value.compareTo(a.value);
        return c != 0 ? c : rank(a.key).compareTo(rank(b.key));
      });
  if (ranked.isEmpty) return (shares: const [], other: const []);
  final total = ranked.fold<double>(0, (a, e) => a + e.value);
  final top = ranked.take(3).toList();
  final restWeight = ranked.skip(3).fold<double>(0, (a, e) => a + e.value);
  final rows = <(String, String, double)>[
    for (final e in top) (e.key, _muscleName(catalog, e.key), e.value),
    if (restWeight > 0) ('other', 'Other', restWeight),
  ];
  final pcts = _largestRemainder([for (final r in rows) r.$3 / total * 100]);
  final shares = [
    for (var i = 0; i < rows.length; i++)
      // An Other row that rounds to 0% is left out (sum stays 100).
      if (!(rows[i].$1 == 'other' && pcts[i] == 0))
        MuscleShare(muscleId: rows[i].$1, name: rows[i].$2, pct: pcts[i]),
  ];
  final hasOther = shares.any((x) => x.muscleId == 'other');
  return (
    shares: shares,
    other: hasOther ? [for (final e in ranked.skip(3)) e.key] : const [],
  );
}

String _muscleName(Catalog c, String id) {
  for (final m in c.muscles) {
    if (m.id == id) return m.name;
  }
  return id;
}

/// Integer percents summing to exactly 100 (ties go to the earlier row).
List<int> _largestRemainder(List<double> raw) {
  final floors = [for (final r in raw) r.floor()];
  var left = 100 - floors.fold(0, (a, b) => a + b);
  final idx = List.generate(raw.length, (i) => i)
    ..sort((a, b) {
      final c = (raw[b] - floors[b]).compareTo(raw[a] - floors[a]);
      return c != 0 ? c : a.compareTo(b);
    });
  for (final i in idx) {
    if (left <= 0) break;
    floors[i]++;
    left--;
  }
  return floors;
}

/// Rests (ms) between consecutive counted sets, from stored timestamps.
///
/// A set's `startedAtMs` is when it became ready (rest timer end, or the
/// moment rest was cut short) and `endedAtMs` is the Done tap, so
/// `next.start - prev.end` is the rest as he ran it. A pair is dropped when
/// a timestamp is missing, the rest is outside (0, 10 min + 5 s], a set between
/// them was skipped, the clock was paused between them, or offsets are
/// missing. Removing a counted set (live delete or history edit) forgets the
/// next set's start (see `forgetStartAfterRemoval`), so that pair drops; a
/// value edit changes no timestamp.
List<int> restsMs(WorkoutRecord w) {
  final edited = w.editedAtMs;
  if (edited != null && edited < kRestRemovalTrackedSinceMs) return const [];
  final sets = [
    for (final s in w.sets)
      if (s.endedAtMs != null) s,
  ]..sort((a, b) => a.endedAtMs!.compareTo(b.endedAtMs!));
  final out = <int>[];
  for (var i = 1; i < sets.length; i++) {
    final prev = sets[i - 1];
    final next = sets[i];
    if (!prev.counts || !next.counts) continue;
    final start = next.startedAtMs;
    if (start == null) continue;
    final rest = start - prev.endedAtMs!;
    if (rest <= 0 || rest > _maxRestMs) continue;
    final po = prev.offsetMs;
    final no = next.offsetMs;
    if (po == null || no == null) continue;
    final paused = (next.endedAtMs! - prev.endedAtMs!) - (no - po);
    if (paused.abs() > _pauseSlackMs) continue;
    out.add(rest);
  }
  return out;
}

RestStat? restStat(WorkoutRecord w) {
  final r = restsMs(w);
  if (r.length < _minRestPairs) return null;
  return RestStat(
    avgMs: (r.fold(0, (a, b) => a + b) / r.length).round(),
    count: r.length,
  );
}

String _verdict(
  WorkoutRecord w,
  List<MuscleShare> shares,
  int pbCount,
  void Function(String?) setEmphasis,
) {
  final counted = [
    for (final s in w.sets)
      if (s.counts) s,
  ];
  if (counted.isEmpty) {
    setEmphasis(null);
    return 'Nothing logged this session.';
  }
  final named = [
    for (final s in shares)
      if (s.muscleId != 'other') s.name.toLowerCase(),
  ];
  final m1 = named.isEmpty ? 'muscles' : named[0];
  String body;
  String? emphasis;
  final reps = [
    for (final s in counted)
      if (s.kind == SetKind.reps && s.reps != null) s,
  ];
  if (counted.length < 3) {
    final n = counted.length;
    body = 'A short session: $n ${n == 1 ? 'set' : 'sets'} for your $m1.';
  } else if (counted.every((s) => s.kind == SetKind.timed)) {
    body = named.length > 1
        ? 'Timed work for your $m1 and ${named[1]}.'
        : 'Timed work for your $m1.';
  } else {
    var strength = 0, hyper = 0, endur = 0;
    for (final s in reps) {
      final r = s.reps!;
      if (r <= 5) {
        strength++;
      } else if (r <= 12) {
        hyper++;
      } else {
        endur++;
      }
    }
    final n = reps.length;
    String lead;
    // 60% as integers: 5 * x >= 3 * n.
    if (n == 0) {
      lead = 'Worked your $m1';
      emphasis = 'your $m1';
    } else if (5 * strength >= 3 * n) {
      lead = 'Heavy low-rep sets put the focus on strength for your $m1';
      emphasis = 'strength for your $m1';
    } else if (5 * hyper >= 3 * n) {
      lead =
          'Repeated working sets in the 6-12 range put the focus on '
          'hypertrophy for your $m1';
      emphasis = 'hypertrophy for your $m1';
    } else if (5 * endur >= 3 * n) {
      lead = 'High-rep sets put the focus on muscular endurance for your $m1';
      emphasis = 'muscular endurance for your $m1';
    } else {
      lead = 'A mix of rep ranges worked your $m1';
      emphasis = 'your $m1';
    }
    final String support;
    if (named.length >= 3) {
      support = ', with ${named[1]} and ${named[2]} as support.';
    } else if (named.length == 2) {
      support = ', with ${named[1]} as support.';
    } else {
      support = '.';
    }
    body = '$lead$support';
  }
  if (pbCount > 0) {
    body += ' $pbCount new ${pbCount == 1 ? 'best' : 'bests'}.';
  }
  setEmphasis(emphasis);
  return body;
}

TopSetVsUsual? topSetVsUsual(WorkoutRecord w, List<WorkoutRecord> earlier) =>
    _topSet(w, earlier).topSet;

({
  String? liftId,
  String? liftName,
  TopSetVsUsual? topSet,
  TopSetMissing? missing,
})
_topSet(WorkoutRecord w, List<WorkoutRecord> earlier) {
  final loaded = [
    for (final s in w.sets)
      if (s.counts &&
          s.kind == SetKind.reps &&
          (s.loadG ?? 0) > 0 &&
          (s.reps ?? 0) > 0)
        s,
  ];
  if (loaded.isEmpty) {
    return (
      liftId: null,
      liftName: null,
      topSet: null,
      missing: TopSetMissing.noLoadedSets,
    );
  }
  final byLift = <String, List<SetRecord>>{};
  for (final s in loaded) {
    (byLift[s.exerciseId] ??= []).add(s);
  }
  int volume(List<SetRecord> l) => l.fold(0, (a, s) => a + s.loadG! * s.reps!);
  int firstPos(List<SetRecord> l) =>
      l.map((s) => s.exercisePosition).reduce((a, b) => a < b ? a : b);
  final ids = byLift.keys.toList()
    ..sort((a, b) {
      final x = byLift[a]!, y = byLift[b]!;
      var c = y.length.compareTo(x.length);
      if (c == 0) c = volume(y).compareTo(volume(x));
      if (c == 0) c = firstPos(x).compareTo(firstPos(y));
      return c;
    });
  final id = ids.first;
  double? best(Iterable<SetRecord> sets) {
    double? b;
    for (final s in sets) {
      final e = e1rm(s.loadG, s.reps)?.grams;
      if (e != null && (b == null || e > b)) b = e;
    }
    return b;
  }

  final name = byLift[id]!.first.exerciseName;
  final now = best(byLift[id]!);
  if (now == null) {
    return (
      liftId: id,
      liftName: name,
      topSet: null,
      missing: TopSetMissing.noE1rm,
    );
  }
  final since = w.startedAtMs - _usualWindowMs;
  final earlierSets = [
    for (final p in earlier)
      if (p.startedAtMs >= since && p.startedAtMs < w.startedAtMs)
        for (final s in p.sets)
          if (s.counts && s.kind == SetKind.reps && s.exerciseId == id) s,
  ];
  final usual = best(earlierSets);
  if (usual == null) {
    return (
      liftId: id,
      liftName: name,
      topSet: null,
      missing: earlierSets.isEmpty
          ? TopSetMissing.noHistory
          : TopSetMissing.noEarlierE1rm,
    );
  }
  return (
    liftId: id,
    liftName: name,
    missing: null,
    topSet: TopSetVsUsual(
      exerciseId: id,
      exerciseName: name,
      e1rmKg: now / 1000,
      usualKg: usual / 1000,
      deltaPct: (now / usual - 1) * 100,
    ),
  );
}

({TrendStat? trend, TrendMissing? missing}) _trend(
  WorkoutRecord w,
  RestStat? rest,
  List<WorkoutRecord> same,
) {
  if (w.typeId == null) return (trend: null, missing: TrendMissing.untyped);
  if (same.length < _trendSessions) {
    return (trend: null, missing: TrendMissing.fewSessions);
  }
  final last = same.sublist(same.length - _trendSessions);
  final meanVol =
      last.fold<int>(0, (a, p) => a + p.volumeGReps) / _trendSessions;
  if (meanVol == 0) return (trend: null, missing: TrendMissing.noVolume);
  int? restDelta;
  if (rest != null) {
    final avgs = [
      for (final p in last)
        if (restStat(p) case final r?) r.avgMs,
    ];
    if (avgs.length >= 2) {
      restDelta =
          rest.avgMs - (avgs.fold(0, (a, b) => a + b) / avgs.length).round();
    }
  }
  return (
    missing: null,
    trend: TrendStat(
      volumeDeltaPct: (w.volumeGReps / meanVol - 1) * 100,
      restDeltaMs: restDelta,
      sessions: _trendSessions,
    ),
  );
}

/// Insights for [w] as of its own time: [earlier] is every non-deleted
/// workout before it, oldest first. [pbCount] comes from the same PB source
/// as the summary.
SessionInsights sessionInsights(
  WorkoutRecord w,
  List<WorkoutRecord> earlier,
  Catalog catalog, {
  required int pbCount,
}) {
  final shares = muscleShares([w], catalog);
  String? emphasis;
  final verdict = _verdict(w, shares, pbCount, (e) => emphasis = e);
  final rest = restStat(w);
  final same = w.typeId == null
      ? const <WorkoutRecord>[]
      : [
          for (final p in earlier)
            // Empty sessions are not a baseline (as summary() does).
            if (p.typeId == w.typeId && p.doneSets.isNotEmpty) p,
        ];
  final top = _topSet(w, earlier);
  final trend = _trend(w, rest, same);
  return SessionInsights(
    verdict: verdict,
    verdictEmphasis: emphasis,
    shares: shares,
    rest: rest,
    topSet: top.topSet,
    trend: trend.trend,
    earlierSameType: same.length,
    topSetLiftId: top.liftId,
    topSetLiftName: top.liftName,
    topSetMissing: top.missing,
    trendMissing: trend.missing,
    otherMuscleIds: otherMuscleIds([w], catalog),
  );
}
