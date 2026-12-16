// D2: the halve card's pure rules (which workouts, which sets, what they
// round to) and its two settings. The write itself is the existing
// engine.editWorkout; see test/screens/halve_card_test.dart.
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

final catalog = Catalog.fromJson(
  File('../../assets/exercises_taxonomy.json').readAsStringSync(),
  File('../../assets/exercises.json').readAsStringSync(),
);

SetRecord set(
  String id,
  String ex,
  int ord,
  int? load,
  int? reps, {
  bool skipped = false,
  SetKind kind = SetKind.reps,
}) => SetRecord(
  setId: id,
  exerciseId: ex,
  exerciseName: ex,
  exercisePosition: 0,
  setOrdinal: ord,
  loadG: load,
  reps: reps,
  skipped: skipped,
  kind: kind,
  completion: skipped ? null : Completion.tapUnchanged,
);

WorkoutRecord rec(String uuid, int endedAt, List<SetRecord> sets) =>
    WorkoutRecord(
      uuid: uuid,
      gymId: 'g',
      typeId: 'push',
      muscles: const ['chest'],
      startedAtMs: endedAt - 3600000,
      tzOffsetMin: 0,
      endedAtMs: endedAt,
      appVersion: 't',
      sets: sets,
    );

List<int> steps(String _) => [for (var k = 2; k <= 40; k += 2) k * 1000];

void main() {
  group('halveLoadG', () {
    test('half, on the nearest step', () {
      expect(halveLoadG(40000, steps('x')), 20000);
      expect(halveLoadG(36000, steps('x')), 18000);
      expect(halveLoadG(22000, steps('x')), 10000, reason: '11 ties low');
      expect(halveLoadG(26000, steps('x')), 12000, reason: '13 ties low');
      expect(halveLoadG(30000, steps('x')), 14000, reason: '15 ties low');
      expect(halveLoadG(28000, steps('x')), 14000);
    });

    test('no gym steps: the nearest 0.5 kg, ties lower, never 0', () {
      expect(halveLoadG(40000, const []), 20000);
      expect(halveLoadG(45000, const []), 22500);
      expect(halveLoadG(22500, const []), 11000, reason: '11.25 ties low');
      expect(halveLoadG(1000, const []), 500);
      expect(halveLoadG(500, const []), isNull, reason: 'nothing to halve');
    });

    test('never offers the same load or a heavier one', () {
      expect(halveLoadG(2000, steps('x')), isNull);
      expect(halveLoadG(1000, steps('x')), isNull);
      expect(halveLoadG(4000, steps('x')), 2000);
    });
  });

  group('halveLoadG off the gym list', () {
    test('half is more than one step below the lightest weight: null', () {
      final from30 = [30000, 32500, 35000, 40000];
      expect(halveLoadG(40000, from30), isNull);
      expect(halveLoadG(60000, from30), 30000, reason: 'half = 30: exact');
      expect(halveLoadG(63000, from30), 32500, reason: 'in range');
      expect(halveLoadG(62500, from30), 30000, reason: 'a tie goes lower');
      expect(halveLoadG(64000, from30), 32500, reason: 'within one step');
    });

    test('half is more than one step above the heaviest weight: null', () {
      expect(halveLoadG(90000, [10000, 12500, 15000]), isNull);
    });

    test('inside the list but more than 2.5 kg off half: null', () {
      final sparse = [3000, 9000, 26000];
      expect(halveLoadG(36000, sparse), isNull, reason: 'half 18: 9 or 26');
      expect(halveLoadG(18000, sparse), 9000, reason: 'half 9: exact');
      expect(halveLoadG(53000, sparse), 26000, reason: '26.5 is 0.5 off');
    });

    test('a line with no half is left off the card', () {
      final w = rec('w', 1000, [
        set('a1', 'dumbbell-bench-press', 1, 40000, 10),
        set('c1', 'incline-dumbbell-press', 1, 36000, 10),
      ]);
      final lines = halveLines(
        w,
        catalog,
        (id) => id == 'dumbbell-bench-press'
            ? [30000, 32500, 35000, 40000]
            : steps(id),
      );
      expect([for (final l in lines) l.exerciseId], ['incline-dumbbell-press']);
    });
  });

  group('halveLines', () {
    final w = rec('w1', 1000, [
      set('a1', 'dumbbell-bench-press', 1, 40000, 10),
      set('a2', 'dumbbell-bench-press', 2, 40000, 10),
      set('a3', 'dumbbell-bench-press', 3, 40000, 8),
      set('b1', 'barbell-bench-press-medium-grip', 1, 80000, 5),
      set('c1', 'cable-crossover', 1, 20000, 12),
      set('d1', 'incline-dumbbell-press', 1, 36000, 10),
      set('d2', 'incline-dumbbell-press', 2, 36000, 10, skipped: true),
      set('e1', 'dumbbell-flyes', 1, null, 12),
      set('f1', 'dumbbell-bicep-curl', 1, 0, 12),
    ]);

    test(
      'only counted dumbbell sets with a load, grouped by lift and load',
      () {
        final lines = halveLines(w, catalog, steps);
        expect(
          [for (final l in lines) l.exerciseId],
          ['dumbbell-bench-press', 'incline-dumbbell-press'],
        );
        final bench = lines.first;
        expect(bench.sets, 3);
        expect(bench.reps, isNull, reason: '10, 10, 8');
        expect(bench.fromG, 40000);
        expect(bench.toG, 20000);
        expect(bench.loggedText, 'logged 3 sets at 40\u00A0kg');
        expect(bench.toText, '20\u00A0kg each hand');
        expect([for (final e in bench.edits) e.setId], ['a1', 'a2', 'a3']);
        expect([for (final e in bench.edits) e.reps], [10, 10, 8]);
        final inc = lines.last;
        expect(inc.sets, 1, reason: 'the skipped set is not counted');
        expect(inc.loggedText, 'logged 1 × 10 at 36\u00A0kg');
        expect(inc.toText, '18\u00A0kg each hand');
      },
    );

    test('different loads of one lift are separate lines', () {
      final x = rec('w2', 1000, [
        set('a1', 'dumbbell-bench-press', 1, 40000, 10),
        set('a2', 'dumbbell-bench-press', 2, 44000, 10),
      ]);
      expect(
        [for (final l in halveLines(x, catalog, steps)) l.fromG],
        [40000, 44000],
      );
    });

    test('a workout with no dumbbell load has no lines', () {
      final x = rec('w3', 1000, [
        set('b1', 'barbell-bench-press-medium-grip', 1, 80000, 5),
      ]);
      expect(halveLines(x, catalog, steps), isEmpty);
    });
  });

  group('halveCardFor', () {
    late MemoryStore store;
    final w = rec('w1', 1000, [
      set('a1', 'dumbbell-bench-press', 1, 40000, 10),
    ]);
    setUp(() => store = MemoryStore());

    test('no stamp yet: no card', () {
      expect(halveCardFor(w, catalog, store, steps), isNull);
    });

    test('shows only for a workout that ended before the stamp', () {
      store.saveSetting(perHandLabelSinceKey, '2000');
      expect(halveCardFor(w, catalog, store, steps), isNotNull);
      store.saveSetting(perHandLabelSinceKey, '1000');
      expect(
        halveCardFor(w, catalog, store, steps),
        isNull,
        reason: 'ended AT the stamp is after the label',
      );
      store.saveSetting(perHandLabelSinceKey, '500');
      expect(halveCardFor(w, catalog, store, steps), isNull);
    });

    test('dismissed per workout, not for others; restore brings it back', () {
      store.saveSetting(perHandLabelSinceKey, '2000');
      final other = rec('w9', 1000, w.sets);
      dismissPerHand(store, 'w1');
      expect(halveCardFor(w, catalog, store, steps), isNull);
      expect(halveCardFor(other, catalog, store, steps), isNotNull);
      restorePerHand(store, 'w1');
      expect(halveCardFor(w, catalog, store, steps), isNotNull);
    });

    test('a malformed dismissed value reads as none, never throws', () {
      store.saveSetting(perHandLabelSinceKey, '2000');
      store.saveSetting(perHandDismissedKey, '{oops');
      expect(perHandDismissed(store), isEmpty);
      expect(halveCardFor(w, catalog, store, steps), isNotNull);
    });
  });

  group('era from the workout appVersion', () {
    final sets = [set('a1', 'dumbbell-bench-press', 1, 40000, 10)];
    WorkoutRecord at(String v) => WorkoutRecord(
      uuid: 'v',
      gymId: 'g',
      typeId: 'push',
      muscles: const ['chest'],
      startedAtMs: 1,
      tzOffsetMin: 0,
      endedAtMs: 1000,
      appVersion: v,
      sets: sets,
    );

    test('parseAppVersion reads the real formats, numerically', () {
      expect(parseAppVersion('0.4.1+1041 dogfood abc'), (0, 4, 1));
      expect(parseAppVersion('0.2.0+20'), (0, 2, 0));
      expect(parseAppVersion('0.1.0'), (0, 1, 0));
      expect(parseAppVersion('0.10.0+1'), (0, 10, 0));
      expect(parseAppVersion('local+7 dogfood'), isNull);
      expect(parseAppVersion(''), isNull);
      expect(parseAppVersion('t'), isNull);
    });

    test('older build: card, whatever the stamp says (even none)', () {
      final store = MemoryStore();
      expect(
        halveCardFor(at('0.4.1+1041 dogfood x'), catalog, store, steps),
        isNotNull,
      );
      expect(halveCardFor(at('0.1.0'), catalog, store, steps), isNotNull);
    });

    test('the labelled build or newer: no card, even before the stamp', () {
      final store = MemoryStore()..saveSetting(perHandLabelSinceKey, '999999');
      final (a, b, c) = firstEachHandVersion;
      expect(halveCardFor(at('$a.$b.$c+1'), catalog, store, steps), isNull);
      expect(
        halveCardFor(at('$a.${b + 1}.0+1'), catalog, store, steps),
        isNull,
      );
      expect(
        halveCardFor(at('$a.${b + 6}.0+1'), catalog, store, steps),
        isNull,
        reason: '0.10.0 is newer than 0.4.2, not older (no string compare)',
      );
    });

    test('no readable version: the stamp decides', () {
      final store = MemoryStore()..saveSetting(perHandLabelSinceKey, '2000');
      expect(halveCardFor(at('local+7'), catalog, store, steps), isNotNull);
      expect(halveCardFor(at(''), catalog, store, steps), isNotNull);
      store.saveSetting(perHandLabelSinceKey, '500');
      expect(halveCardFor(at(''), catalog, store, steps), isNull);
    });
  });

  group('ensurePerHandLabelSince', () {
    test('written once, never overwritten', () {
      final store = MemoryStore();
      expect(perHandLabelSince(store), isNull);
      expect(ensurePerHandLabelSince(store, 111), 111);
      expect(ensurePerHandLabelSince(store, 999), 111);
      expect(perHandLabelSince(store), 111);
    });
  });
}
