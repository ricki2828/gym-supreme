import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

List<int> kgs(Iterable<num> k) => [for (final x in k) (x * 1000).round()];
final db = kgs([for (var i = 1; i <= 10; i++) i * 2.5]);

AutoregResult run(
  int reps,
  int target,
  int targetRir, {
  int? chip,
  int? merged,
  int tm = 30000,
  int misses = 0,
  List<String> tags = const [],
}) => autoreg(
  tmG: tm,
  misses: misses,
  reps: reps,
  targetReps: target,
  rirTarget10: targetRir,
  chip: chip,
  chip10Override: merged,
  tags: tags,
);

void main() {
  group('chip values', () {
    test('0/1/2 and 3+ = max(30, target)', () {
      expect(
        [
          for (final c in [0, 1, 2]) chipTenths(c, 30),
        ],
        [0, 10, 20],
      );
      expect(chipTenths(3, 30), 30);
      expect(chipTenths(3, 15), 30);
      expect(chipTenths(3, 40), 40); // deload
    });
    test('untapped = target', () {
      expect(chipTenths(null, 15), 15);
      expect(chipTenths(null, 20), 20);
    });
    test('merged chip = target', () => expect(mergedChipTenths(15), 15));
  });

  group('surplus bands at every boundary (target reps 4, RIR 2.0)', () {
    // reps and chip chosen to hit s10 exactly.
    final cases = <(int s10, SurplusBand band, int back, int tmAfter)>[
      (20, SurplusBand.bigSurplus, 25, 30750),
      (19, SurplusBand.onTarget, 0, 30300),
      (-5, SurplusBand.onTarget, 0, 30300),
      (-6, SurplusBand.slightlyShort, 0, 30000),
      (-15, SurplusBand.slightlyShort, 0, 30000),
      (-16, SurplusBand.miss, -50, 30000),
    ];
    for (final (s, band, back, tm) in cases) {
      test('s10 = $s', () {
        expect(bandOf(s), band);
        // Build s10 from reps delta 0 and a free chip10 offset.
        final r = autoreg(
          tmG: 30000,
          misses: 0,
          reps: 4,
          targetReps: 4,
          rirTarget10: 20,
          chip10Override: 20 + s,
        );
        expect(r.s10, s);
        expect((r.band, r.backOffDelta10x, r.tmG), (band, back, tm));
      });
    }
    test('bands cover a range of integers with no gaps', () {
      for (var s = -60; s <= 60; s++) {
        expect(bandOf(s), isNotNull);
      }
    });
  });

  group('target 1.5 (step 3)', () {
    test('chip 1 and 2 with target reps are on target (pure fn)', () {
      expect(run(4, 4, 15, chip: 1).s10, -5);
      expect(run(4, 4, 15, chip: 2).s10, 5);
      expect(run(4, 4, 15, chip: 1).band, SurplusBand.onTarget);
      expect(run(4, 4, 15, chip: 2).band, SurplusBand.onTarget);
    });
    test('merged 1-2 chip = 0', () {
      final r = run(4, 4, 15, merged: mergedChipTenths(15));
      expect(r.s10, 0);
      expect(r.band, SurplusBand.onTarget);
    });
    test('chips 0 and 3+', () {
      expect(run(4, 4, 15, chip: 0).s10, -15);
      expect(run(4, 4, 15, chip: 0).band, SurplusBand.slightlyShort);
      expect(run(4, 4, 15, chip: 3).s10, 15);
    });
  });

  test('deload "3+" chip = target, s10 0', () {
    expect(run(3, 3, 40, chip: 3).s10, 0);
  });

  test('step 4 chips 0/1/2/3+ at target RIR 1.0', () {
    expect(
      [
        for (final c in [0, 1, 2, 3]) run(5, 5, 10, chip: c).s10,
      ],
      [-10, 0, 10, 20],
    );
  });

  test('untapped = target RIR = default chip', () {
    expect(run(4, 4, 20).s10, 0);
    expect(run(4, 4, 20).tmG, 30300);
  });

  group('TM freeze', () {
    for (final t in [
      LedgerTags.deload,
      LedgerTags.reentry,
      LedgerTags.belowRange,
      LedgerTags.calibration,
    ]) {
      test('$t: no TM move, no miss, back-offs still regulate', () {
        final up = run(7, 4, 20, tags: [t]);
        expect((up.tmG, up.backOffDelta10x), (30000, 25));
        final miss = run(1, 4, 20, tags: [t], misses: 1);
        expect(
          (miss.tmG, miss.miss, miss.misses, miss.backOffDelta10x),
          (30000, false, 1, -50),
        );
      });
    }
  });

  group('misses', () {
    test('first miss counts, TM unchanged', () {
      final r = run(1, 4, 20);
      expect((r.miss, r.misses, r.tmG, r.repeatStep), (true, 1, 30000, false));
    });
    test('second miss: TM -5% and repeat the step', () {
      final r = run(1, 4, 20, misses: 1);
      expect((r.tmG, r.misses, r.repeatStep), (28500, 0, true));
    });
  });

  group('back-off adjust (r4 W1)', () {
    BackOff adj(
      int load,
      int reps,
      int d, {
      int tm = 30000,
      int k = 30,
      List<int>? g,
    }) => adjustBackOff(
      loadG: load,
      reps: reps,
      d10x: d,
      tmG: tm,
      backOffK10: k,
      gymLoads: g ?? db,
    );

    test('+2.5% at 22.5 x 7 -> 22.5 x 8 (never a no-op)', () {
      expect(adj(22500, 7, 25), BackOff(22500, 8));
    });
    test('-5% at 22.5 x 7 -> 22.5 x 5 (nearest, not floor)', () {
      expect(adj(22500, 7, -50), BackOff(22500, 5));
    });
    test('tie at 25 stays 25, reps -2', () {
      expect(adj(25000, 7, -50), BackOff(25000, 5));
    });
    test('fine-pin stack 50 x 8, -5% -> 47.5 x 11', () {
      final g = kgs([for (var i = 1; i <= 36; i++) i * 2.5]);
      expect(adj(50000, 8, -50, tm: 69667, k: 30, g: g), BackOff(47500, 11));
    });
    test('zero delta changes nothing', () {
      expect(adj(22500, 7, 0), BackOff(22500, 7));
    });
    test('at most one step, reps clamp 1..12', () {
      expect(adj(22500, 1, -50), BackOff(22500, 1));
      expect(adj(22500, 12, 25), BackOff(22500, 12));
      // A huge cut moves one gym step only.
      expect(adj(22500, 7, -300).loadG, 20000);
    });
    test('coarse conversion: 1 rep per 3% half-up', () {
      // +2.5% = 25 -> (25+15)/30 = 1; -5% = 50 -> 65/30 = 2; 10% = 100 -> 3
      expect(adj(22500, 7, 25).reps, 8);
      expect(adj(22500, 7, -50).reps, 5);
      expect(adj(22500, 7, -100, g: kgs([22.5])).reps, 4);
    });
    test('load not in the gym list: reps change only', () {
      expect(adj(23000, 7, 25), BackOff(23000, 8));
    });
  });
}
