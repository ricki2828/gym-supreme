import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

List<int> kgs(Iterable<num> k) => [for (final x in k) (x * 1000).round()];

/// Fixture dumbbells: 2.5 kg steps from 2.5 to 25.
final db = kgs([for (var i = 1; i <= 10; i++) i * 2.5]);

/// Cable stack: pins every 5 kg to 90.
final cable = kgs([for (var i = 1; i <= 18; i++) i * 5]);

void main() {
  group('repsAt', () {
    test('negative numerator floors', () {
      // load far above TM
      expect(repsAt(30000, 60000, 30), lessThan(0));
      expect(repsAt(30000, 25000, 30), 3);
    });
  });

  group('DB bench TM 30 kg, steps 1-4 (plan fixture)', () {
    void check(
      int step,
      int topKg10,
      int topReps,
      int sets,
      int backKg10,
      int backReps,
      PrescribeMode mode,
    ) {
      final p = prescribeMain(tmG: 30000, step: step, gymLoads: db);
      expect(p.topLoadG, topKg10 * 100, reason: 'top load');
      expect(p.topReps, topReps, reason: 'top reps');
      expect(p.backOffSets, sets);
      expect(p.backOffLoadG, backKg10 * 100);
      expect(p.backOffReps, backReps);
      expect(p.mode, mode);
    }

    test(
      'step 1: 1 x 7 @ 22.5, 3 x 11 @ 20',
      () => check(1, 225, 7, 3, 200, 11, PrescribeMode.repsBand),
    );
    test(
      'step 2: 1 x 4 @ 25, 3 x 7 @ 22.5',
      () => check(2, 250, 4, 3, 225, 7, PrescribeMode.repsBand),
    );
    test(
      'step 3: 1 x 4 @ 25, 3 x 7 @ 22.5',
      () => check(3, 250, 4, 3, 225, 7, PrescribeMode.repsBand),
    );
    test(
      'step 4: 1 x 5 @ 25, 2 x 8 @ 22.5 (ceiling counts as coarse)',
      () => check(4, 250, 5, 2, 225, 8, PrescribeMode.repsBand),
    );
  });

  test('cable row TM 69 667, step 2: 1 x 6 @ 55, 3 x 8 @ 50', () {
    final p = prescribeMain(tmG: 69667, step: 2, gymLoads: cable);
    expect(
      (p.topLoadG, p.topReps, p.backOffSets, p.backOffLoadG, p.backOffReps),
      (55000, 6, 3, 50000, 8),
    );
  });

  group('ceiling, step 4', () {
    test('TM 33 -> 8 reps at 25, in band', () {
      final p = prescribeMain(tmG: 33000, step: 4, gymLoads: db);
      expect(
        (p.mode, p.topLoadG, p.topReps),
        (PrescribeMode.repsBand, 25000, 8),
      );
    });
    test('TM 34 -> capped, ceiling, reps 9, fallback order', () {
      final p = prescribeMain(tmG: 34000, step: 4, gymLoads: db);
      expect((p.mode, p.topLoadG, p.topReps), (PrescribeMode.capped, 25000, 9));
      expect(p.fallbacks, [
        CappedFallback.harderVariant,
        CappedFallback.unilateral,
        CappedFallback.pauseReps,
      ]);
      expect(p.tags('push-h-main'), ['capped:push-h-main']);
    });
    test('capped reps clamp at 12', () {
      final p = prescribeMain(tmG: 60000, step: 1, gymLoads: db);
      expect((p.mode, p.topReps), (PrescribeMode.capped, 12));
    });
  });

  test('widened band: TM 14.5 kg, 2 kg steps, step 1 -> 10 x 10', () {
    final g = kgs([2, 4, 6, 8, 10, 12, 14, 16]);
    final p = prescribeMain(tmG: 14500, step: 1, gymLoads: g);
    expect(
      (p.mode, p.topLoadG, p.topReps),
      (PrescribeMode.repsWidened, 10000, 10),
    );
  });

  group('below range', () {
    test('L* below the smallest load -> smallest load, calibration next', () {
      final p = prescribeMain(tmG: 2000, step: 1, gymLoads: db);
      expect(p.mode, PrescribeMode.belowRange);
      expect(p.topLoadG, 2500);
      expect(p.topReps, greaterThanOrEqualTo(1));
      expect(p.calibrationNext, isTrue);
      expect(p.tags('s'), contains(LedgerTags.belowRange));
    });
    test('every load gives < 4 reps', () {
      // TM 26.5, loads 23 (r = 3) and 30 (negative): none reaches 4.
      final p = prescribeMain(tmG: 26500, step: 4, gymLoads: kgs([23, 30]));
      expect(p.mode, PrescribeMode.belowRange);
      expect(p.topLoadG, 23000);
      expect(p.topReps, 3);
      expect(p.calibrationNext, isTrue);
    });
  });

  test('load mode: fine steps keep r* at L', () {
    final g = kgs([for (var i = 20; i <= 40; i++) i * 1.0]); // 1 kg steps
    final p = prescribeMain(tmG: 40000, step: 2, gymLoads: g);
    expect(p.mode, PrescribeMode.load);
    expect(p.topReps, 5);
    expect(p.topLoadG, 40000 * 300 ~/ 370 ~/ 1000 * 1000); // 32 kg
  });

  group('back-off sets by step', () {
    test('3/3/3/2 and deload 1', () {
      final sets = [
        for (var s = 1; s <= 4; s++)
          prescribeMain(tmG: 30000, step: s, gymLoads: db).backOffSets,
      ];
      expect(sets, [3, 3, 3, 2]);
      expect(
        prescribeMain(
          tmG: 30000,
          step: 1,
          gymLoads: db,
          deload: true,
        ).backOffSets,
        1,
      );
    });
    test('back-off stays on the same load when the step is over 15%', () {
      expect(backOffLoad(5000, kgs([2.5, 5])), 5000); // -50%
      expect(backOffLoad(25000, db), 22500);
      expect(backOffLoad(2500, db), 2500); // no step below
    });
    test('back-off reps clamp to at least 1', () {
      expect(backOffRepsAt(10000, 25000, 30), 1);
    });
  });

  test('deload main TM 30 000: 1 x 6 @ 20, 1 x 6 @ 17.5', () {
    final p = prescribeMain(tmG: 30000, step: 1, gymLoads: db, deload: true);
    expect(
      (p.topLoadG, p.topReps, p.backOffSets, p.backOffLoadG, p.backOffReps),
      (20000, 6, 1, 17500, 6),
    );
    expect(p.deload, isTrue);
    expect(p.tags('s'), contains(LedgerTags.deload));
  });

  group('warm-ups', () {
    test('50/70/85% snapped to nearest, deduped, below top', () {
      final w = warmups(25000, db);
      // 12.5 (tie -> lower 12.5 exists), 17.5, 21.25 -> tie 20/22.5 -> 20
      expect(w, [
        WarmupSet(12500, 5),
        WarmupSet(17500, 3),
        WarmupSet(20000, 1),
      ]);
    });
    test('duplicates merge, first kept', () {
      final w = warmups(5000, kgs([2.5, 5]));
      expect(w, [WarmupSet(2500, 5)]);
    });
  });

  test('step bounds', () {
    expect(() => stepTarget(0), throwsRangeError);
    expect(() => stepTarget(5), throwsRangeError);
    expect(
      () => prescribeMain(tmG: 0, step: 1, gymLoads: db),
      throwsArgumentError,
    );
  });
}
