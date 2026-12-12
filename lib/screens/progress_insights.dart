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
    required this.key,
    required this.name,
    this.gymName,
    required this.thenKg,
    required this.nowKg,
    required this.thenAgo,
    required this.nowAgo,
  });

  /// [LiftCard.key]: a stack lift is one card per gym, so the name alone is
  /// not unique.
  final String key;
  final String name;

  /// Set for stack lifts: the numbers belong to this gym.
  final String? gymName;
  final double thenKg;
  final double nowKg;

  /// Weeks before this one that each best was set in (0 = this week).
  final int thenAgo;
  final int nowAgo;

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

/// Lanes in the order the app shows them. A lane with no usual and no sets
/// this week is left out (a "0 / 0" row says nothing); one with sets but no
/// usual shows its count with no tick.
LaneInsight? laneInsightOf(ProgressView v) {
  final rows = [
    for (final l in v.lanes)
      if (l.thisWeek > 0 || (l.usual ?? 0) > 0)
        LaneSets(l.name, l.thisWeek, (l.usual ?? 0) > 0 ? l.usual : null),
  ];
  if (rows.isEmpty) return null;
  final total = rows.fold<int>(0, (a, l) => a + l.thisWeek);
  final known = rows.any((l) => l.usual != null);
  final day = weekdayOf(v.today);
  var headline = total == 0
      ? 'No sets yet this week'
      : '$total ${total == 1 ? 'set' : 'sets'} so far';
  // Past its whole usual week already: a plain win.
  final ahead = rows
      .where((l) => l.usual != null && l.usual! >= 3 && l.thisWeek >= l.usual!)
      .toList();
  // Behind only late in the week (Thursday on) and the lane untouched.
  final behind = rows
      .where(
        (l) => day >= 4 && l.usual != null && l.usual! >= 3 && l.thisWeek == 0,
      )
      .toList();
  if (ahead.isNotEmpty && behind.isNotEmpty) {
    headline =
        '${ahead.first.name} climbing, ${_lower(behind.first.name)} behind';
  } else if (ahead.isNotEmpty) {
    headline = '${ahead.first.name} past its usual';
  } else if (behind.isNotEmpty) {
    headline = '${behind.first.name} not trained yet';
  }
  return LaneInsight(
    headline: headline,
    rows: rows,
    known: known,
    total: total,
  );
}

String _lower(String s) => s.toLowerCase();

VolumeInsight? volumeInsightOf(ProgressView v) {
  if (v.weeks.isEmpty) return null;
  final now = v.weeks.last;
  final usual = v.avg4WeekVolume;
  var chip = 'Nothing yet';
  var tone = DeltaTone.neutral;
  if (now.workouts > 0) {
    if (usual != null && usual > 0) {
      // Rounded down: 99.6% is never "100%".
      final pct = (now.kgReps / usual * 100).floor();
      if (now.kgReps >= usual) {
        chip = '$pct% of usual';
        tone = DeltaTone.better;
      } else {
        // Not over yet: short of a full week is not behind.
        chip = '$pct% of usual so far';
      }
    } else {
      // No usual: a first week, or a lifter back after weeks of nothing.
      chip = v.historyWeeks == 0 ? 'Week 1' : 'First week back';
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
    // Guard on the lift's ALL-TIME best being rough (an 11-12 rep estimate).
    // The trend holds only each week's best, with no per-point note, so a
    // lift with a solid best but a rough week still passes; per-point
    // roughness is a follow-up.
    if (c.rough) continue;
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
    final n = c.trend.length;
    out.add(
      MoverInsight(
        key: c.key,
        name: c.name,
        gymName: c.gymName,
        thenKg: then,
        nowKg: now,
        thenAgo: n - 1 - first,
        nowAgo: n - 1 - last,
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
