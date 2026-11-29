import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const day = msPerDay;

TmExposure ex(
  int daysAgo,
  int load,
  int reps,
  int rir, {
  bool parked = false,
  bool paused = false,
  bool below = false,
}) => TmExposure(
  startedAtMs: 100 * day - daysAgo * day,
  loadG: load,
  reps: reps,
  rirTenths: rir,
  parked: parked,
  paused: paused,
  belowRange: below,
);

void main() {
  const now = 100 * day;
  group('integer helpers', () {
    test('floorDiv floors negatives (Dart ~/ truncates)', () {
      expect(-7 ~/ 2, -3);
      expect(floorDiv(-7, 2), -4);
      expect(floorDiv(7, 2), 3);
      expect(floorDiv(-8, 2), -4);
      expect(floorDiv(0, 5), 0);
    });
    test('roundDivHalfUp', () {
      expect(roundDivHalfUp(5, 2), 3);
      expect(roundDivHalfUp(4, 3), 1);
    });
    test('tmFromSet fixtures', () {
      expect(tmFromSet(22500, 10, 0), 30000);
      expect(tmFromSet(55000, 8, 0), 69667); // 69 666.67 rounds up
    });
    test('tmMove fixtures', () {
      expect(tmMove(30000, -50), 28500);
      expect(tmMove(30000, 25), 30750);
      expect(tmMove(30000, 10), 30300);
    });
  });

  group('tmFromExposures', () {
    test('none -> null', () => expect(tmFromExposures([], nowMs: now), isNull));

    test('one exposure -> x0.95', () {
      expect(tmFromExposures([ex(5, 22500, 10, 0)], nowMs: now), 28500);
    });

    test('second-highest of the eligible', () {
      final tms = tmFromExposures([
        ex(10, 22500, 10, 0), // 30000
        ex(5, 20000, 10, 0), // 26667
        ex(2, 21000, 10, 0), // 28000
      ], nowMs: now);
      expect(tms, 28000);
    });

    test('older than 90 days is ignored', () {
      expect(
        tmFromExposures([
          ex(91, 22500, 10, 0),
          ex(5, 20000, 10, 0),
        ], nowMs: now),
        roundDivHalfUp(tmFromSet(20000, 10, 0) * 950, 1000),
      );
    });

    test('typo-parked, paused and below_range are ignored', () {
      final r = tmFromExposures([
        ex(3, 90000, 5, 0, parked: true),
        ex(3, 90000, 5, 0, paused: true),
        ex(3, 90000, 5, 0, below: true),
        ex(2, 20000, 10, 0),
      ], nowMs: now);
      expect(r, roundDivHalfUp(tmFromSet(20000, 10, 0) * 950, 1000));
    });

    test('above 1.15 x median of last 5 is dropped', () {
      // Four at ~26667 and one at 40000 (> 1.15 x 26667).
      final r = tmFromExposures([
        ex(9, 20000, 10, 0),
        ex(8, 20000, 10, 0),
        ex(7, 20000, 10, 0),
        ex(6, 20000, 10, 0),
        ex(1, 30000, 10, 0), // 40000
      ], nowMs: now);
      expect(r, 26667);
    });

    test('outlier filter changes the answer (fails without it)', () {
      // Median of last 5 = 28000; 40000 > 1.15 x 28000 is dropped twice.
      // Kept 28000, 26667, 26667 -> second-highest 26667 (no filter: 40000).
      final r = tmFromExposures([
        ex(9, 20000, 10, 0), // 26667
        ex(8, 20000, 10, 0), // 26667
        ex(7, 21000, 10, 0), // 28000
        ex(6, 30000, 10, 0), // 40000
        ex(1, 30000, 10, 0), // 40000
      ], nowMs: now);
      expect(r, 26667);
    });

    test('RIR enters the TM', () {
      expect(
        tmFromExposures([ex(3, 20000, 5, 20), ex(2, 20000, 5, 20)], nowMs: now),
        tmFromSet(20000, 5, 20),
      );
    });
  });
}
