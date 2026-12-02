import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';

/// Rows for the History search screen, newest first: `n` workouts rotating
/// push / pull / legs over two gyms.
List<HistoryRowView> historyRowsOf(int n) => [
  for (var i = 0; i < n; i++)
    HistoryRowView(
      uuid: 'h$i',
      startedAt: DateTime.utc(2026, 11, 28).subtract(Duration(days: i * 2)),
      gymName: i.isEven ? 'Condo' : 'Basement',
      type: const [WorkoutType.push, WorkoutType.pull, WorkoutType.legs][i % 3],
      durationS: 3000 + i * 60,
      volumeKg: 4000.0 + i * 100,
      setCount: 12 + i % 4,
    ),
];

const historyGyms = [
  (id: 'condo', name: 'Condo'),
  (id: 'basement', name: 'Basement'),
];

/// A fetch over [rows] that records each query it is asked. With [filter],
/// it also applies the query's type, mixed, gym (by name, lower-cased) and
/// since parts to the rows, so a screenshot shows rows that match its chips.
/// The text part is never applied (rows carry no exercise names).
class FakeHistory {
  FakeHistory(this.rows, {this.filter = false});
  final List<HistoryRowView> rows;
  final bool filter;
  final queries = <eng.HistoryQuery>[];
  int lastLimit = 0;

  bool _matches(HistoryRowView r, eng.HistoryQuery q) {
    if (q.mixedOnly) {
      if (r.type != null) return false;
    } else if (q.typeId != null && r.type?.name != q.typeId) {
      return false;
    }
    if (q.gymId != null && r.gymName.toLowerCase() != q.gymId) return false;
    final since = q.sinceMs;
    if (since != null && r.startedAt.millisecondsSinceEpoch < since) {
      return false;
    }
    return true;
  }

  List<HistoryRowView> call(eng.HistoryQuery q, int limit, int offset) {
    queries.add(q);
    lastLimit = limit;
    final all = filter
        ? [
            for (final r in rows)
              if (_matches(r, q)) r,
          ]
        : rows;
    return all.skip(offset).take(limit).toList();
  }
}
