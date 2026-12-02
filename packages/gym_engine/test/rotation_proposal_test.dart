import 'dart:io';
import 'dart:math';

import 'package:gym_engine/cut2.dart';
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

/// F1: Today proposes a plan for a rotation type by suggesting over that
/// type's muscles, tagged with the type, so finishing it moves the rotation.
void main() {
  final catalog = Catalog.fromJson(
    File('../../assets/exercises_taxonomy.json').readAsStringSync(),
    File('../../assets/exercises.json').readAsStringSync(),
  );
  late GymEngine engine;
  late Gym gym;
  setUp(() {
    engine = GymEngine(
      catalog: catalog,
      store: MemoryStore(),
      nowMs: () => DateTime.utc(2026, 12, 1, 1).millisecondsSinceEpoch,
      tzOffsetMin: () => 480,
      random: Random(1),
    );
    gym = engine.gymFromPreset('condo');
    engine.saveGym(gym);
  });

  SessionPlan propose(String typeId, {int minutes = 45}) => engine.suggest(
    gymId: gym.id,
    muscleIds: workoutType(typeId)!.muscles,
    typeId: typeId,
    minutes: minutes,
    seed: 1,
  );

  for (final id in defaultRotationOrder) {
    test('$id: a non-empty plan tagged with its type, inside the budget', () {
      final p = propose(id);
      expect(p.typeId, id);
      expect(p.items, isNotEmpty);
      expect(p.estimatedMinutes, lessThanOrEqualTo(45));
    });
  }

  test('the proposal is deterministic for a seed', () {
    final a = propose('push').items.map((i) => i.exerciseId).toList();
    final b = propose('push').items.map((i) => i.exerciseId).toList();
    expect(a, b);
  });

  test('a shorter budget never lengthens the plan', () {
    expect(
      propose('legs', minutes: 30).items.length,
      lessThanOrEqualTo(propose('legs', minutes: 60).items.length),
    );
  });

  test('engine type has no muscles: nothing to propose', () {
    expect(workoutType('engine')!.muscles, isEmpty);
  });

  test('doing Pull instead of Push moves the pointer past Pull', () {
    final r = Rotation.defaults();
    expect(r.nextId, 'push');
    expect(r.completed(propose('pull').typeId).nextId, 'legs');
  });
}
