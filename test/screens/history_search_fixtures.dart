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

/// A fetch over [rows] that records each query it is asked.
class FakeHistory {
  FakeHistory(this.rows);
  final List<HistoryRowView> rows;
  final queries = <eng.HistoryQuery>[];
  int lastLimit = 0;

  List<HistoryRowView> call(eng.HistoryQuery q, int limit, int offset) {
    queries.add(q);
    lastLimit = limit;
    return rows.skip(offset).take(limit).toList();
  }
}
