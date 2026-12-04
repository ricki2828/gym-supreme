// #110 gate P1 proof: a backup import must not re-arm the halve card, or one
// tap could halve real loads a second time.
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

final catalog = Catalog.fromJson(
  File('../../assets/exercises_taxonomy.json').readAsStringSync(),
  File('../../assets/exercises.json').readAsStringSync(),
);

const hour = 3600000;
final oldEra = DateTime.utc(2026, 12, 2, 9).millisecondsSinceEpoch;
final label = DateTime.utc(2026, 12, 4, 1).millisecondsSinceEpoch;
final newEra = DateTime.utc(2026, 12, 4, 9).millisecondsSinceEpoch;
final reinstall = DateTime.utc(2026, 12, 6, 9).millisecondsSinceEpoch;

SetRecord set(String id, int ord, int load) => SetRecord(
  setId: id,
  exerciseId: 'dumbbell-bench-press',
  exerciseName: 'Dumbbell bench press',
  exercisePosition: 0,
  setOrdinal: ord,
  loadG: load,
  reps: 10,
  completion: Completion.tapUnchanged,
  startedAtMs: 1000 + ord,
  endedAtMs: 2000 + ord,
  offsetMs: 500 + ord,
);

WorkoutRecord workout(String uuid, int endedAt, String version, int load) =>
    WorkoutRecord(
      uuid: uuid,
      gymId: 'g',
      typeId: 'push',
      muscles: const ['chest'],
      startedAtMs: endedAt - hour,
      tzOffsetMin: 0,
      endedAtMs: endedAt,
      appVersion: version,
      sets: [set('$uuid:1', 1, load), set('$uuid:2', 2, load)],
    );

List<int> steps(String _) => [for (var k = 2; k <= 60; k += 2) k * 1000];

GymEngine engineOn(MemoryStore s, int now) => GymEngine(
  catalog: catalog,
  store: s,
  nowMs: () => now,
  tzOffsetMin: () => 0,
);

void main() {
  test('export -> fresh phone -> import: no card on halved, dismissed or '
      'new-era workouts', () {
    // The old phone: the first launch of the labelled build stamped `label`.
    final srcStore = MemoryStore();
    final src = engineOn(srcStore, label + hour);
    srcStore.saveSetting(perHandLabelSinceKey, '$label');
    srcStore.upsertGym(const Gym(id: 'g', name: 'Condo', kit: {}));
    // A: logged under the old wording at 40 kg; halved through the card.
    srcStore.upsertWorkout(workout('A', oldEra, '0.4.1+1', 40000));
    // B: old era, answered "They're right".
    srcStore.upsertWorkout(workout('B', oldEra + hour, '0.4.1+1', 36000));
    // C: logged after the label, in the labelled build (loads are per hand).
    srcStore.upsertWorkout(workout('C', newEra, '0.4.2+1', 20000));
    final cardA = halveCardFor(
      srcStore.workout('A')!,
      catalog,
      srcStore,
      steps,
    )!;
    src.editWorkout('A', halveEdits(cardA));
    dismissPerHand(srcStore, 'A');
    dismissPerHand(srcStore, 'B');
    expect(
      halveCardFor(srcStore.workout('A')!, catalog, srcStore, steps),
      isNull,
    );
    expect(
      halveCardFor(srcStore.workout('B')!, catalog, srcStore, steps),
      isNull,
    );
    expect(
      halveCardFor(srcStore.workout('C')!, catalog, srcStore, steps),
      isNull,
    );

    final file = src.export(appVersion: '0.4.2+1').json;

    // The new phone: GymRoot stamps the first launch, then he imports.
    final dstStore = MemoryStore();
    final dst = engineOn(dstStore, reinstall);
    dstStore.upsertGym(const Gym(id: 'g', name: 'Condo', kit: {}));
    ensurePerHandLabelSince(dstStore, reinstall);
    dst.importBundle(file);

    expect(perHandDismissed(dstStore), {'A', 'B'});
    final shown = <String>[];
    for (final u in ['A', 'B', 'C']) {
      final w = dstStore.workout(u);
      expect(w, isNotNull, reason: 'imported $u');
      final card = halveCardFor(w!, catalog, dstStore, steps);
      if (card != null) {
        shown.add(
          '$u: card offered '
          '(${[for (final l in card) '${l.fromG ~/ 1000} -> ${l.toG ~/ 1000} kg'].join(', ')})',
        );
      }
    }
    expect(shown, isEmpty, reason: 'the card was re-armed by the import');
  });

  test('appVersion decides the era, not the stamp or the end time', () {
    final st = MemoryStore()..saveSetting(perHandLabelSinceKey, '$reinstall');
    // Ended long before the (reinstall) stamp, yet logged by the new build.
    st.upsertWorkout(workout('N', oldEra, '0.4.2+1', 40000));
    st.upsertWorkout(workout('O', oldEra, '0.4.1+1', 40000));
    expect(halveCardFor(st.workout('N')!, catalog, st, steps), isNull);
    expect(halveCardFor(st.workout('O')!, catalog, st, steps), isNotNull);
  });

  test('his own dismissed list is kept and unioned, not replaced', () {
    final src = MemoryStore()..saveSetting(perHandDismissedKey, '["A","B"]');
    final file = engineOn(src, label).export(appVersion: '0.4.2+1').json;
    final dstStore = MemoryStore()
      ..saveSetting(perHandDismissedKey, '["Z","B"]');
    final c = engineOn(dstStore, reinstall).importBundle(file);
    expect(perHandDismissed(dstStore), {'A', 'B', 'Z'});
    expect(c.appSettingsRestored, greaterThan(0));
  });

  test(
    'a corrupt own dismissed value merges as empty: no throw, ids added',
    () {
      final src = MemoryStore()..saveSetting(perHandDismissedKey, '["A"]');
      final file = engineOn(src, label).export(appVersion: '0.4.2+1').json;
      for (final bad in ['{oops', '{"a":1}', '"str"', '']) {
        final dstStore = MemoryStore()..saveSetting(perHandDismissedKey, bad);
        final c = engineOn(dstStore, reinstall).importBundle(file);
        expect(perHandDismissed(dstStore), {'A'}, reason: 'own = $bad');
        expect(c.appSettingsRestored, greaterThan(0), reason: 'own = $bad');
      }
    },
  );

  test('a halved workout is in the dismissed list after the tap path', () {
    final st = MemoryStore()..saveSetting(perHandLabelSinceKey, '$label');
    st.upsertWorkout(workout('H', oldEra, '0.4.1+1', 40000));
    dismissPerHand(st, 'H');
    expect(perHandDismissed(st), {'H'});
    expect(halveCardFor(st.workout('H')!, catalog, st, steps), isNull);
  });

  test('halveLoadG never writes a non-half: 40 kg with no ~20 kg step is '
      'left off the card', () {
    // A gym whose dumbbells start at 30 kg: half of 40 is 20, nowhere near 30.
    final w = workout('X', oldEra, '0.4.1+1', 40000);
    final lines = halveLines(w, catalog, (_) => [30000, 32500, 35000, 40000]);
    expect(
      [for (final l in lines) '${l.fromG ~/ 1000} -> ${l.toG ~/ 1000} kg'],
      isEmpty,
      reason: 'a line that is not half must not be offered',
    );
  });
}
