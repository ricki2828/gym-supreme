/// F5 slice 2: the consistency section of Progress. Pure functions over the
/// finished workouts and an injected clock; no storage, no UI.
library;

import '../model.dart';

/// One calendar day of the heatmap.
class ConsistencyDay {
  const ConsistencyDay({
    required this.date,
    required this.sessions,
    this.typeId,
    this.future = false,
  });

  /// The local calendar date, as a UTC midnight.
  final DateTime date;

  /// Workouts that day.
  final int sessions;

  /// The type of the day's LAST workout (a Mixed one is null); the colour.
  final String? typeId;

  /// After today: drawn empty, never counted.
  final bool future;
}

class Consistency {
  const Consistency({
    required this.weeks,
    required this.streakWeeks,
    required this.sessionsThisMonth,
    required this.sessionsInRange,
  });

  /// Oldest week first; each week is Monday..Sunday (7 days).
  final List<List<ConsistencyDay>> weeks;

  /// Consecutive weeks with 2+ sessions up to this week or the one before:
  /// this week still under 2 is not counted yet and does not break it; but
  /// a LAST week under 2 means the streak has lapsed (0).
  final int streakWeeks;
  final int sessionsThisMonth;

  /// Sessions across the [weeks] shown.
  final int sessionsInRange;
}

DateTime _localDay(int ms, int tz) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms + tz * 60000, isUtc: true);
  return DateTime.utc(d.year, d.month, d.day);
}

/// Monday of [d]'s week.
DateTime _monday(DateTime d) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).subtract(Duration(days: d.weekday - DateTime.monday));

/// The last [weeks] weeks up to the one holding [nowMs] (placed by
/// [tzOffsetMin], the phone's offset; each workout uses its own stored offset
/// for its own day).
Consistency consistencyOf(
  Iterable<WorkoutRecord> workouts, {
  required int nowMs,
  required int tzOffsetMin,
  int weeks = 12,
}) {
  final today = _localDay(nowMs, tzOffsetMin);
  final thisMonday = _monday(today);
  final first = thisMonday.subtract(Duration(days: 7 * (weeks - 1)));

  final perDay = <int, ({int n, String? type, int at})>{};
  final perWeek = <int, int>{};
  var month = 0;
  for (final w in workouts) {
    // Started then finished with nothing done is not a session (same rule
    // as the engine's counters and weekly streak).
    if (w.doneSets.isEmpty) continue;
    final day = _localDay(w.startedAtMs, w.tzOffsetMin);
    if (day.isAfter(today)) continue;
    final key = day.millisecondsSinceEpoch;
    final cur = perDay[key];
    // The day's colour: its latest workout.
    final newer = cur == null || w.startedAtMs >= cur.at;
    perDay[key] = (
      n: (cur?.n ?? 0) + 1,
      type: newer ? w.typeId : cur.type,
      at: newer ? w.startedAtMs : cur.at,
    );
    final wk = _monday(day).millisecondsSinceEpoch;
    perWeek[wk] = (perWeek[wk] ?? 0) + 1;
    if (day.year == today.year && day.month == today.month) month++;
  }

  var inRange = 0;
  final grid = [
    for (var wi = 0; wi < weeks; wi++)
      [
        for (var d = 0; d < 7; d++)
          () {
            final date = first.add(Duration(days: 7 * wi + d));
            final hit = perDay[date.millisecondsSinceEpoch];
            final future = date.isAfter(today);
            if (hit != null) inRange += hit.n;
            return ConsistencyDay(
              date: date,
              sessions: hit?.n ?? 0,
              typeId: hit?.type,
              future: future,
            );
          }(),
      ],
  ];

  int at(DateTime monday) => perWeek[monday.millisecondsSinceEpoch] ?? 0;
  var w = thisMonday;
  if (at(w) < 2) w = w.subtract(const Duration(days: 7));
  var streak = 0;
  while (at(w) >= 2) {
    streak++;
    w = w.subtract(const Duration(days: 7));
  }
  return Consistency(
    weeks: grid,
    streakWeeks: streak,
    sessionsThisMonth: month,
    sessionsInRange: inRange,
  );
}
