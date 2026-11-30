import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

LedgerEntry e(
  DayType t,
  Variant v, {
  Variant? planned,
  int block = 1,
  List<String> tags = const [],
  Map<String, String> slots = const {},
}) => LedgerEntry(
  type: t,
  variant: v,
  plannedVariant: planned ?? v,
  step: 1,
  blockNo: block,
  tags: tags,
  slots: slots,
);

/// Builds a ledger + keys: workouts at consecutive days.
({Ledger ledger, Map<String, WorkoutKey> keys}) build(
  List<LedgerEntry> es, {
  int startDay = 1,
}) {
  final m = <String, LedgerEntry>{};
  final k = <String, WorkoutKey>{};
  for (var i = 0; i < es.length; i++) {
    final id = 'w${(100 + i)}';
    m[id] = es[i];
    k[id] = WorkoutKey(startedAtMs: (startDay + i) * msPerDay);
  }
  return (ledger: Ledger(m), keys: k);
}

List<OrderedEntry> ord(List<LedgerEntry> es) {
  final b = build(es);
  return orderedEntries(b.ledger, b.keys);
}

void main() {
  const P = DayType.push, U = DayType.pull, L = DayType.legs;
  const H = Variant.heavy, V = Variant.volume;

  group('order key', () {
    test('shuffled map order gives the same result', () {
      final a = build([e(P, H), e(U, H), e(L, H), e(P, V)]);
      final shuffled = Ledger({
        for (final k in a.ledger.entries.keys.toList().reversed)
          k: a.ledger.entries[k]!,
      });
      expect(
        [for (final o in orderedEntries(shuffled, a.keys)) o.uuid],
        [for (final o in orderedEntries(a.ledger, a.keys)) o.uuid],
      );
    });
    test('ties break on ended_at then uuid', () {
      final l = Ledger({'b': e(P, H), 'a': e(P, V), 'c': e(P, H)});
      final keys = {
        'a': const WorkoutKey(startedAtMs: 5, endedAtMs: 9),
        'b': const WorkoutKey(startedAtMs: 5, endedAtMs: 9),
        'c': const WorkoutKey(startedAtMs: 5, endedAtMs: 1),
      };
      expect(
        [for (final o in orderedEntries(l, keys)) o.uuid],
        ['c', 'a', 'b'],
      );
    });
    test('entries without a live workout are ignored', () {
      final b = build([e(P, H), e(P, V)]);
      final keys = {...b.keys}..remove('w101');
      expect(orderedEntries(b.ledger, keys).length, 1);
      // So the owed variant ignores the deleted workout.
      expect(owedVariant(P, orderedEntries(b.ledger, keys)), V);
    });
  });

  group('owed variant', () {
    test('no entry = Heavy', () => expect(owedVariant(P, []), H));
    test('opposite of the last for that type', () {
      final o = ord([e(P, H), e(U, H), e(L, H), e(P, V)]);
      expect(owedVariant(P, o), H);
      expect(owedVariant(U, o), V);
      expect(owedVariant(L, o), V);
    });
    test('usual order P-H, Pu-H, L-H, P-V, Pu-V, L-V', () {
      final es = <LedgerEntry>[];
      final seq = [P, U, L, P, U, L];
      final want = [H, H, H, V, V, V];
      for (var i = 0; i < 6; i++) {
        expect(owedVariant(seq[i], ord(es)), want[i]);
        es.add(e(seq[i], want[i]));
      }
    });
    test('displaced session: owed variant is its planned one', () {
      final o = ord([e(L, H), e(L, V, planned: H)]);
      expect(owedVariant(L, o), H);
    });
    test('deleting an older workout changes nothing except via derivation', () {
      final b = build([e(P, H), e(U, H), e(P, V)]);
      final keys = {...b.keys}..remove('w101'); // older pull
      expect(owedVariant(P, orderedEntries(b.ledger, keys)), H);
      expect(owedVariant(U, orderedEntries(b.ledger, keys)), H);
    });
  });

  group('cycle step', () {
    List<LedgerEntry> cycles(int n, {int block = 1}) => [
      for (var i = 0; i < n * 2; i++)
        for (final t in [P, U, L]) e(t, H, block: block),
    ];
    test('starts at 1; min over types; two exposures per step', () {
      expect(rawCycleStep(ord([]), 1), 1);
      expect(rawCycleStep(ord([e(P, H), e(P, V), e(U, H), e(U, V)]), 1), 1);
      expect(rawCycleStep(ord(cycles(1)), 1), 2);
      expect(rawCycleStep(ord([...cycles(1), e(P, H), e(P, V)]), 1), 2);
    });
    test('raw 4 -> shown 4, raw 5 -> shown 4 and deload (r4 W3)', () {
      final o4 = ord(cycles(3));
      expect(rawCycleStep(o4, 1), 4);
      final s4 = deloadState(
        o4,
        blockNo: 1,
        blockStartedMs: 0,
        nowMs: 30 * msPerDay,
      );
      expect((s4.rawStep, s4.shownStep, s4.inDeload), (4, 4, false));
      final o5 = ord(cycles(4));
      final s5 = deloadState(
        o5,
        blockNo: 1,
        blockStartedMs: 0,
        nowMs: 30 * msPerDay,
      );
      expect((s5.rawStep, s5.shownStep, s5.inDeload), (5, 4, true));
    });
    test('other blocks and deload entries do not count', () {
      final o = ord([...cycles(1, block: 0), ...cycles(1)]);
      expect(rawCycleStep(o, 1), 2);
      final d = ord([
        ...cycles(4),
        e(P, H, tags: [LedgerTags.deload]),
      ]);
      expect(rawCycleStep(d, 1), 5);
    });
    test('Legs H displaced twice still advances (the Legs V counts)', () {
      final es = <LedgerEntry>[];
      for (var i = 0; i < 4; i++) {
        es.addAll([e(P, H), e(U, H), e(L, V, planned: H)]);
      }
      expect(rawCycleStep(ord(es), 1), 3);
    });
    test('9-week cap deloads even with steps left', () {
      final s = deloadState(
        ord(cycles(1)),
        blockNo: 1,
        blockStartedMs: 0,
        nowMs: 9 * 7 * msPerDay,
      );
      expect((s.capReached, s.inDeload, s.shownStep), (true, true, 2));
      final before = deloadState(
        ord(cycles(1)),
        blockNo: 1,
        blockStartedMs: 0,
        nowMs: 9 * 7 * msPerDay - 1,
      );
      expect(before.inDeload, isFalse);
    });
  });

  group('gap restart (repeat_step) voids the step in progress', () {
    LedgerEntry at(DayType t, int step, {List<String> tags = const []}) =>
        LedgerEntry(
          type: t,
          variant: H,
          plannedVariant: H,
          step: step,
          blockNo: 1,
          tags: tags,
        );
    test('earlier sessions at the tagged session step are voided', () {
      final o = ord([
        // Step 1 complete (6), then 3 sessions at step 2.
        for (var i = 0; i < 2; i++)
          for (final t in [P, U, L]) at(t, 1),
        for (final t in [P, U, L]) at(t, 2),
        // Gap, then the restart session at step 2.
        at(P, 2, tags: [repeatStepTag]),
      ]);
      expect(rawCycleStep(o, 1), 2);
      expect(exposuresOf(P, o, 1), 3, reason: '2 (step 1) + the restart');
      expect(exposuresOf(U, o, 1), 2);
      expect(
        deloadState(
          o,
          blockNo: 1,
          blockStartedMs: 0,
          nowMs: 30 * msPerDay,
        ).rawStep,
        2,
      );
      expect(countedEntries(o).length, 9 - 3 + 1);
    });
    test('nothing in progress (boundary gap): nothing voided', () {
      final o = ord([
        for (var i = 0; i < 2; i++)
          for (final t in [P, U, L]) at(t, 1),
        at(P, 2, tags: [repeatStepTag]),
      ]);
      expect(countedEntries(o).length, 7);
      expect(rawCycleStep(o, 1), 2);
    });
    test('deload entries and other blocks are never voided', () {
      final d = LedgerEntry(
        type: P,
        variant: H,
        plannedVariant: H,
        step: 2,
        blockNo: 1,
        tags: const ['deload'],
      );
      final o = ord([
        d,
        LedgerEntry(
          type: U,
          variant: H,
          plannedVariant: H,
          step: 2,
          blockNo: 0,
        ),
        at(P, 2, tags: [repeatStepTag]),
      ]);
      expect(countedEntries(o).length, 3);
    });
  });

  group('deload completion', () {
    final base = [
      for (var i = 0; i < 8; i++)
        for (final t in [P, U, L]) e(t, H),
    ];
    test('each type one deload exposure', () {
      final es = [
        ...base,
        e(P, H, tags: ['deload']),
        e(U, H, tags: ['deload']),
      ];
      var s = deloadState(
        ord(es),
        blockNo: 1,
        blockStartedMs: 0,
        nowMs: 27 * msPerDay,
      );
      expect(s.complete, isFalse);
      es.add(e(L, H, tags: ['deload']));
      s = deloadState(
        ord(es),
        blockNo: 1,
        blockStartedMs: 0,
        nowMs: 27 * msPerDay,
      );
      expect((s.complete, s.deloadExposures[L]), (true, 1));
    });
    test('8 days after the first deload session', () {
      final es = [
        ...base,
        e(P, H, tags: ['deload']),
      ];
      final o = ord(es);
      final first = o.last.key.startedAtMs;
      expect(
        deloadState(
          o,
          blockNo: 1,
          blockStartedMs: 0,
          nowMs: first + 8 * msPerDay - 1,
        ).complete,
        isFalse,
      );
      expect(
        deloadState(
          o,
          blockNo: 1,
          blockStartedMs: 0,
          nowMs: first + 8 * msPerDay,
        ).complete,
        isTrue,
      );
    });
  });

  group('legs H displaced twice', () {
    List<LedgerEntry> cyc(bool displaced) => [
      e(P, H),
      e(U, H),
      displaced ? e(L, V, planned: H) : e(L, H),
      e(P, V),
      e(U, V),
      displaced ? e(L, V, planned: H) : e(L, V),
    ];
    test('two displaced cycles force Heavy', () {
      expect(legsHeavyForced(ord([...cyc(true), ...cyc(true)]), 1), isTrue);
    });
    test('one displaced cycle does not', () {
      expect(legsHeavyForced(ord([...cyc(false), ...cyc(true)]), 1), isFalse);
      expect(legsHeavyForced(ord(cyc(true)), 1), isFalse);
    });
    test('a trailing half cycle is not a cycle (3 displaced Legs)', () {
      final legs3 = [
        e(L, V, planned: H),
        e(L, V, planned: H),
        e(L, V, planned: H),
      ];
      expect(legsHeavyForced(ord(legs3), 1), isFalse);
      expect(legsHeavyForced(ord([...legs3, e(L, V, planned: H)]), 1), isTrue);
    });
  });

  group('swap history', () {
    test('markers where the slot exercise changes', () {
      final b = build([
        e(P, H, slots: {'push-h': 'a'}),
        e(P, V, slots: {'push-v': 'x'}),
        e(P, H, slots: {'push-h': 'a'}),
        e(P, H, slots: {'push-h': 'b'}),
        e(P, H, slots: {'push-h': 'b'}),
      ]);
      final sw = swapHistory(orderedEntries(b.ledger, b.keys));
      expect(sw.length, 1);
      expect(
        (
          sw.single.slotId,
          sw.single.fromExerciseId,
          sw.single.toExerciseId,
          sw.single.atWorkoutUuid,
        ),
        ('push-h', 'a', 'b', 'w103'),
      );
    });
  });
}
