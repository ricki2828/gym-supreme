import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

List<OrderedEntry> one({bool deload = false, int step = 2}) => [
  OrderedEntry(
    'w',
    LedgerEntry(
      type: DayType.push,
      variant: Variant.heavy,
      plannedVariant: Variant.heavy,
      step: step,
      blockNo: 1,
      tags: deload ? ['deload'] : const [],
    ),
    const WorkoutKey(startedAtMs: 100 * msPerDay + 3600000),
  ),
];

GapPlan plan(int days, {int shown = 3, List<OrderedEntry>? o}) => planAfterGap(
  o ?? one(),
  blockNo: 1,
  shownStep: shown,
  nowMs: (100 + days) * msPerDay + 7200000,
  tzOffsetMs: 0,
);

void main() {
  group('gap kinds at 4/5/9/10/20/21 days', () {
    final cases = {
      0: GapKind.none,
      4: GapKind.none,
      5: GapKind.repeatStep,
      9: GapKind.repeatStep,
      10: GapKind.reentry,
      20: GapKind.reentry,
      21: GapKind.newBlock,
      60: GapKind.newBlock,
    };
    cases.forEach(
      (d, k) => test('$d days = $k', () {
        expect(gapKindForDays(d), k);
        expect(plan(d).kind, k);
        expect(plan(d).days, d);
      }),
    );
  });

  test('5-20 days tag a repeat; the step is the one he is in', () {
    expect((plan(4).tagRepeat, plan(4).step), (false, 3));
    expect((plan(5).tagRepeat, plan(5).step), (true, 3));
    expect((plan(9).tagRepeat, plan(9).step), (true, 3));
    expect(plan(20).tagRepeat, isTrue);
    expect(plan(21).tagRepeat, isFalse, reason: 'new block');
  });

  test('no repeat after a deload or from another block', () {
    final afterDeload = plan(7, o: one(deload: true));
    expect(
      (afterDeload.kind, afterDeload.tagRepeat),
      (GapKind.repeatStep, false),
    );
    final reentryAfterDeload = plan(12, o: one(deload: true));
    expect(
      (reentryAfterDeload.tagReentry, reentryAfterDeload.tagRepeat),
      (true, false),
    );
    final other = planAfterGap(
      one(),
      blockNo: 2,
      shownStep: 1,
      nowMs: 107 * msPerDay + 7200000,
      tzOffsetMs: 0,
    );
    expect(
      (other.kind, other.tagRepeat, other.step),
      (GapKind.repeatStep, false, 1),
    );
  });

  test('re-entry: tag, TM -5% for the day, RIR +1, same step', () {
    final p = plan(12);
    expect((p.tagReentry, p.tagRepeat), (true, true));
    expect(p.step, 3);
    expect(p.rirPlus10, 10);
    expect(p.reentryTmG(30000), 28500);
    expect(p.copy, contains('Back after 12 days'));
    expect(plan(9).tagReentry, isFalse);
    expect(plan(9).reentryTmG(30000), 30000);
  });

  test('21+ days starts a new block at step 1', () {
    final p = plan(21);
    expect((p.newBlock, p.step, p.tagReentry), (true, 1, false));
  });

  test('last session a deload: the step is not pinned to it', () {
    expect(plan(6, o: one(deload: true, step: 1)).step, 3);
  });

  test('no history = no gap', () {
    final p = planAfterGap(
      const [],
      blockNo: 1,
      shownStep: 1,
      nowMs: 5 * msPerDay,
      tzOffsetMs: 0,
    );
    expect((p.kind, p.step, p.copy), (GapKind.none, 1, null));
  });

  test('whole local days, not elapsed hours', () {
    // 23h apart across midnight is 1 day; 25h within a day boundary is 1.
    expect(daysBetween(msPerDay - 3600000, msPerDay + 3600000, 0), 1);
    expect(daysBetween(0, msPerDay - 1, 0), 0);
    // A -5h offset moves the day boundary.
    expect(daysBetween(3 * 3600000, 6 * 3600000, -5 * 3600000), 1);
    expect(localDayIndex(-1, 0), -1);
  });
}
