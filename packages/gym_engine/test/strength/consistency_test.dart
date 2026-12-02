// F5 slice 2: the consistency section (heatmap grid, weekly streak, month).
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const day = 86400000;

/// 2026-11-26 is a Thursday; its Monday is 2026-11-23.
final thursday = DateTime.utc(2026, 11, 26, 12).millisecondsSinceEpoch;
final monday = DateTime.utc(2026, 11, 23, 9).millisecondsSinceEpoch;

WorkoutRecord w(
  String id,
  int ms, {
  String? type,
  int tz = 0,
  bool done = true,
}) => WorkoutRecord(
  uuid: id,
  gymId: 'g',
  startedAtMs: ms,
  tzOffsetMin: tz,
  endedAtMs: ms + 3600000,
  typeId: type,
  sets: [
    if (done)
      const SetRecord(
        setId: 's',
        exerciseId: 'x',
        exerciseName: 'x',
        exercisePosition: 0,
        setOrdinal: 1,
        loadG: 10000,
        reps: 5,
      ),
  ],
);

Consistency c(List<WorkoutRecord> ws, {int now = 0, int tz = 0}) =>
    consistencyOf(ws, nowMs: now == 0 ? thursday : now, tzOffsetMin: tz);

void main() {
  test('12 weeks of 7 days, Monday first, ending this week', () {
    final r = c(const []);
    expect(r.weeks.length, 12);
    expect(r.weeks.every((wk) => wk.length == 7), isTrue);
    expect(r.weeks.last.first.date, DateTime.utc(2026, 11, 23));
    expect(r.weeks.last.last.date, DateTime.utc(2026, 11, 29));
    expect(r.weeks.first.first.date, DateTime.utc(2026, 9, 7));
  });

  test('days after today are future and never counted', () {
    final r = c([w('a', monday, type: 'push')]);
    final wk = r.weeks.last;
    expect(wk[0].sessions, 1);
    expect(wk[0].typeId, 'push');
    expect(wk[3].future, isFalse, reason: 'Thursday is today');
    expect(wk[4].future, isTrue);
  });

  test('a day with two workouts takes the later one\'s type', () {
    final r = c([
      w('a', monday, type: 'push'),
      w('b', monday + 4 * 3600000, type: 'pull'),
    ]);
    expect(r.weeks.last[0].sessions, 2);
    expect(r.weeks.last[0].typeId, 'pull');
  });

  test('a workout lands on its own local day', () {
    // 23:30 UTC on Sunday = Monday 07:30 at +08:00.
    final sunNight = DateTime.utc(2026, 11, 22, 23, 30).millisecondsSinceEpoch;
    final r = c([w('a', sunNight, tz: 480)]);
    expect(r.weeks.last[0].sessions, 1);
    expect(r.weeks[10][6].sessions, 0);
  });

  test('a workout with nothing done is not a session', () {
    final r = c([
      w('a', monday, done: false),
      w('b', monday + day, done: false),
      w('c', monday + 2 * day),
    ]);
    expect(r.sessionsInRange, 1);
    expect(r.sessionsThisMonth, 1);
    expect(r.weeks.last[0].sessions, 0);
    expect(r.streakWeeks, 0, reason: 'one real session is under two');
  });

  group('weekly streak (2+ sessions a week)', () {
    List<WorkoutRecord> weekOf(int mondayMs, int n, String p) => [
      for (var i = 0; i < n; i++) w('$p$i', mondayMs + i * day),
    ];

    test('counts back from this week or last, anchored to today', () {
      final ws = [
        ...weekOf(monday, 2, 'a'),
        ...weekOf(monday - 7 * day, 3, 'b'),
        ...weekOf(monday - 14 * day, 2, 'c'),
      ];
      expect(c(ws).streakWeeks, 3);
    });

    test('this week under two is not counted yet but does not break it', () {
      final ws = [
        ...weekOf(monday, 1, 'a'),
        ...weekOf(monday - 7 * day, 2, 'b'),
        ...weekOf(monday - 14 * day, 2, 'c'),
      ];
      expect(c(ws).streakWeeks, 2);
    });

    test('a last week under two means it has lapsed', () {
      final ws = [
        ...weekOf(monday, 1, 'a'),
        ...weekOf(monday - 7 * day, 1, 'b'),
        ...weekOf(monday - 14 * day, 3, 'c'),
      ];
      expect(c(ws).streakWeeks, 0);
    });

    test('anchored to today, not to the newest workout', () {
      // Newest workout is three weeks old: it is a lapsed streak.
      final ws = [
        ...weekOf(monday - 21 * day, 2, 'a'),
        ...weekOf(monday - 28 * day, 2, 'b'),
      ];
      expect(c(ws).streakWeeks, 0);
    });
  });

  test('sessions this month and in range', () {
    final ws = [
      w('a', DateTime.utc(2026, 11, 3, 9).millisecondsSinceEpoch),
      w('b', DateTime.utc(2026, 11, 24, 9).millisecondsSinceEpoch),
      w('c', DateTime.utc(2026, 10, 30, 9).millisecondsSinceEpoch),
    ];
    final r = c(ws);
    expect(r.sessionsThisMonth, 2);
    expect(r.sessionsInRange, 3);
  });
}
