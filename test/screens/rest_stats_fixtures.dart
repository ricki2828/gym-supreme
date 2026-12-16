import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/rest_stats_card.dart';

const _day = 86400000;

/// 16 Dec 2026, 01:00 UTC.
final statsNow = DateTime.utc(2026, 12, 16, 1).millisecondsSinceEpoch;

eng.RestPoint _p(int daysAgo, double kg, {bool today = false}) => eng.RestPoint(
  atMs: statsNow - daysAgo * _day,
  tzOffsetMin: 0,
  e1rmG: kg * 1000,
  today: today,
);

eng.RestSet _s(int reps, double kg) =>
    eng.RestSet(reps: reps, loadG: (kg * 1000).round());

final _earlier = [
  _p(20, 26.7),
  _p(17, 26.7),
  _p(13, 27.9),
  _p(10, 28.6),
  _p(6, 29.3),
];

final statsNormal = eng.RestStats(
  exerciseId: 'db-bench',
  points: [..._earlier, _p(0, 29.3, today: true)],
  changePct: 29.3 / 26.7 - 1,
  repMaxesG: const {5: 22000, 8: 22000, 10: 22000, 12: 18000},
  todaySets: [_s(10, 22), _s(10, 22)],
  lastSets: [_s(10, 22), _s(9, 22), _s(8, 22)],
  lastAtMs: statsNow - 6 * _day,
);

final statsBest = eng.RestStats(
  exerciseId: 'db-bench',
  points: [..._earlier, _p(0, 31.2, today: true)],
  newBest: true,
  bestG: 31200,
  previousBestG: 29300,
  changePct: 31.2 / 26.7 - 1,
  repMaxesG: const {5: 24000, 8: 24000, 10: 22000, 12: 18000},
  todaySets: [_s(10, 22), _s(9, 24)],
  lastSets: [_s(10, 22), _s(9, 22), _s(8, 22)],
  lastAtMs: statsNow - 6 * _day,
);

final statsFirst = eng.RestStats(
  exerciseId: 'db-bench',
  todaySets: [_s(10, 20)],
);

/// A bodyweight lift: reps against last time, no est. 1RM.
const statsNoEstimate = eng.RestStats(
  exerciseId: 'push-up',
  todaySets: [eng.RestSet(reps: 14)],
  lastSets: [eng.RestSet(reps: 12)],
  lastAtMs: 1,
);

RestStatsCard statsCard(
  eng.RestStats stats, {
  String name = 'Dumbbell bench press',
  LoadUnit unit = LoadUnit.kgEach,
  bool named = false,
}) => RestStatsCard(
  named: named,
  stats: stats,
  name: name,
  unit: unit,
  nowMs: statsNow,
  tzOffsetMin: 0,
);
