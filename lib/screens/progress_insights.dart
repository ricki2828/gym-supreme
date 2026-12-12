import 'package:supreme_visuals/supreme_visuals.dart' show DeltaTone;

import 'progress_model.dart';

/// What Progress and Home lead with, worked out once and kept free of
/// widgets so it can be tested: one verdict per insight, every figure against
/// the lifter's own usual. A week that is still going is never called behind
/// for being short of a full week.

/// Sessions a week that keep a streak (the rule in the "How this is worked
/// out" sheet).
const int streakSessions = 2;

/// The lane verdict.
class LaneInsight {
  const LaneInsight({
    required this.headline,
    required this.rows,
    required this.known,
    required this.total,
  });

  /// "Push past its usual", "Legs not trained yet", or the plain count.
  final String headline;
  final List<LaneSets> rows;

  /// Every lane has a usual to set the week against.
  final bool known;

  /// Main-muscle sets this week across the lanes.
  final int total;
}

/// This week's volume against the usual.
class VolumeInsight {
  const VolumeInsight({
    required this.kg,
    required this.workouts,
    required this.values,
    required this.labels,
    required this.usual,
    required this.chip,
    required this.tone,
  });
  final double kg;
  final int workouts;

  /// Weekly volumes, oldest first; the last is this week.
  final List<double> values;
  final List<String> labels;
  final double? usual;

  /// "72% of usual so far", "Week 1".
  final String chip;
  final DeltaTone tone;
}

/// One lift whose estimated best rose.
class MoverInsight {
  const MoverInsight({
    required this.name,
    required this.thenKg,
    required this.nowKg,
    required this.rough,
    required this.weeks,
  });
  final String name;
  final double thenKg;
  final double nowKg;

  /// The best is an 11-12 rep estimate.
  final bool rough;

  /// Weeks between the two bests.
  final int weeks;

  double get deltaKg => nowKg - thenKg;
  double get deltaPct => thenKg <= 0 ? 0 : deltaKg / thenKg * 100;
}

class StreakInsight {
  const StreakInsight({required this.weeks, required this.thisWeek});

  /// Consecutive weeks with [streakSessions] or more sessions.
  final int weeks;

  /// Sessions so far this week.
  final int thisWeek;
}

class ProgressInsights {
  const ProgressInsights({
    this.lanes,
    this.volume,
    this.movers = const [],
    this.streak,
  });
  final LaneInsight? lanes;
  final VolumeInsight? volume;
  final List<MoverInsight> movers;
  final StreakInsight? streak;

  bool get isEmpty =>
      lanes == null && volume == null && movers.isEmpty && streak == null;
}

/// Days of this week gone, Monday = 1 .. Sunday = 7, from [today]
/// ("YYYY-MM-DD"); 7 when it cannot be read (nothing is called behind).
int weekdayOf(String today) {
  final d = DateTime.tryParse(today);
  return d == null ? 7 : d.weekday;
}

/// Lanes in the order the app shows them.
LaneInsight? laneInsightOf(ProgressView v) {
  if (v.lanes.isEmpty) return null;
  final total = v.lanes.fold<int>(0, (a, l) => a + l.thisWeek);
  final known = v.lanes.every((l) => l.usual != null);
  final day = weekdayOf(v.today);
  String headline = '$total ${total == 1 ? 'set' : 'sets'} so far';
  if (known) {
    // Past its whole usual week already: a plain win.
    final ahead = v.lanes
        .where((l) => l.usual! >= 3 && l.thisWeek >= l.usual!)
        .toList();
    // Behind only when it is late in the week and the lane is untouched.
    final behind = v.lanes
        .where((l) => day >= 4 && l.usual! >= 3 && l.thisWeek == 0)
        .toList();
    if (ahead.isNotEmpty && behind.isNotEmpty) {
      headline =
          '${ahead.first.name} climbing, ${_lower(behind.first.name)} '
          'behind';
    } else if (ahead.isNotEmpty) {
      headline = '${ahead.first.name} past its usual';
    } else if (behind.isNotEmpty) {
      headline = '${behind.first.name} not trained yet';
    }
  } else {
    headline = total == 0 ? 'No sets yet this week' : headline;
  }
  return LaneInsight(
    headline: headline,
    rows: v.lanes,
    known: known,
    total: total,
  );
}

String _lower(String s) => s.toLowerCase();

VolumeInsight? volumeInsightOf(ProgressView v) {
  if (v.weeks.isEmpty) return null;
  final now = v.weeks.last;
  final usual = v.avg4WeekVolume;
  var chip = 'Week 1';
  var tone = DeltaTone.neutral;
  if (now.workouts == 0) {
    // Nothing yet: a zero is not a verdict.
    chip = usual == null ? 'Week 1' : 'Nothing yet';
  } else if (usual != null && usual > 0) {
    final pct = (now.kgReps / usual * 100).round();
    if (now.kgReps >= usual) {
      chip = '$pct% of usual';
      tone = DeltaTone.better;
    } else {
      // Not over yet: short of a full week is not behind.
      chip = '$pct% of usual so far';
    }
  }
  return VolumeInsight(
    kg: now.kgReps,
    workouts: now.workouts,
    values: [for (final w in v.weeks) w.kgReps],
    labels: [for (final w in v.weeks) w.label],
    usual: usual != null && usual > 0 ? usual : null,
    chip: chip,
    tone: tone,
  );
}

/// The lifts whose best rose most, biggest first, at most [limit]: the first
/// and the latest weekly best in the trend window, so it needs two weeks with
/// a set. A lift that did not rise is not a mover.
List<MoverInsight> moversOf(ProgressView v, {int limit = 3}) {
  final out = <MoverInsight>[];
  for (final c in v.cards) {
    int? first;
    int? last;
    for (var i = 0; i < c.trend.length; i++) {
      if (c.trend[i] == null) continue;
      first ??= i;
      last = i;
    }
    if (first == null || last == null || first == last) continue;
    final then = c.trend[first]!;
    final now = c.trend[last]!;
    if (then <= 0 || now <= then) continue;
    out.add(
      MoverInsight(
        name: c.name,
        thenKg: then,
        nowKg: now,
        rough: c.rough,
        weeks: last - first,
      ),
    );
  }
  out.sort((a, b) => b.deltaPct.compareTo(a.deltaPct));
  return out.take(limit).toList();
}

StreakInsight? streakInsightOf(ProgressView v) {
  final c = v.consistency;
  if (c == null || c.weeks.isEmpty) return null;
  final thisWeek = c.weeks.last
      .where((d) => !d.future)
      .fold<int>(0, (a, d) => a + d.sessions);
  return StreakInsight(weeks: c.streakWeeks, thisWeek: thisWeek);
}

ProgressInsights insightsOf(ProgressView v) => v.isEmpty
    ? const ProgressInsights()
    : ProgressInsights(
        lanes: laneInsightOf(v),
        volume: volumeInsightOf(v),
        movers: moversOf(v),
        streak: streakInsightOf(v),
      );
