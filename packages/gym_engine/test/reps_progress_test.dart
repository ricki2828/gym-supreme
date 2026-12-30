import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

SetRecord _s(String ex, int ord, int? reps, {int? loadG, int pos = 0}) =>
    SetRecord(
      setId: '$ex-$pos-$ord-$reps',
      exerciseId: ex,
      exerciseName: ex,
      exercisePosition: pos,
      setOrdinal: ord,
      loadG: loadG,
      reps: reps,
      completion: Completion.adjusted,
    );

WorkoutRecord _w(String id, int atMs, List<SetRecord> sets) => WorkoutRecord(
  uuid: id,
  gymId: 'g',
  startedAtMs: atMs,
  tzOffsetMin: 0,
  endedAtMs: atMs + 1,
  sets: sets,
);

void main() {
  test('best set and all reps, oldest first, sets in order', () {
    final p = repsProgress([
      _w('b', 200, [_s('pullups', 1, 8), _s('pullups', 0, 6)]),
      _w('a', 100, [_s('pullups', 0, 5)]),
    ], 'pullups');
    expect([for (final x in p) x.workoutUuid], ['a', 'b']);
    expect((p.last.reps.first, p.last.best, p.last.total), (6, 8, 14));
  });

  test('added weight, other lifts and empty sets do not count', () {
    final p = repsProgress([
      _w('a', 100, [
        _s('pullups', 0, 5, loadG: 10000),
        _s('pushups', 0, 20),
        _s('pullups', 1, 0),
      ]),
      _w('b', 200, [_s('pullups', 0, 4, loadG: 0)]),
    ], 'pullups');
    expect([for (final x in p) (x.workoutUuid, x.total)], [('b', 4)]);
  });
}
