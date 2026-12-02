import 'package:gym_engine/src/api.dart' show MuscleStatus;
import 'package:gym_engine/src/cut2/rotation_warning.dart';
import 'package:gym_engine/src/model.dart' show workoutType;
import 'package:test/test.dart';

Map<String, MuscleStatus> status(Map<String, int?> daysByMuscle) => {
  for (final e in daysByMuscle.entries)
    e.key: MuscleStatus(
      muscleId: e.key,
      lastTrainedAtMs: e.value == null ? null : 1,
      daysSince: e.value,
      resting: e.value != null && e.value! <= 1,
      uncoveredAtGym: false,
    ),
};

void main() {
  test('rested next type: no warning', () {
    expect(
      rotationWarning(
        upcoming: ['push', 'pull', 'legs'],
        status: status({'chest': 3, 'quads': 0}),
      ),
      isNull,
    );
  });

  test('next type tired: names its muscles and the first fresh type', () {
    final push = workoutType('push')!.muscles;
    final w = rotationWarning(
      upcoming: ['push', 'pull', 'legs'],
      status: status({push.first: 1, 'quads': 0}),
    )!;
    expect(w.typeId, 'push');
    expect(w.muscleIds, [push.first]);
    expect(w.daysSince, 1);
    expect(w.suggestId, 'pull');
  });

  test('suggestion skips a tired type; none fresh gives null', () {
    final push = workoutType('push')!.muscles.first;
    final pull = workoutType('pull')!.muscles.first;
    final w = rotationWarning(
      upcoming: ['push', 'pull', 'legs'],
      status: status({push: 0, pull: 1}),
    )!;
    expect(w.suggestId, 'legs');
    final all = rotationWarning(
      upcoming: ['push', 'pull'],
      status: status({push: 0, pull: 1}),
    )!;
    expect(all.suggestId, isNull);
  });

  test('Engine (no muscles) never warns; empty rotation is null', () {
    expect(rotationWarning(upcoming: ['engine'], status: {}), isNull);
    expect(rotationWarning(upcoming: [], status: {}), isNull);
  });

  test('suggestion is limited to plannable types', () {
    final push = workoutType('push')!.muscles.first;
    final w = rotationWarning(
      upcoming: ['push', 'core', 'pull'],
      status: status({push: 0}),
      plannable: {'push', 'pull'},
    )!;
    expect(w.suggestId, 'pull');
    final none = rotationWarning(
      upcoming: ['push', 'core'],
      status: status({push: 0}),
      plannable: {'push'},
    )!;
    expect(none.suggestId, isNull);
  });

  test('daysSince is the freshest of the tired muscles', () {
    final push = workoutType('push')!.muscles;
    final w = rotationWarning(
      upcoming: ['push', 'pull'],
      status: status({push[0]: 2, push[1]: 1}),
    )!;
    expect(w.daysSince, 1);
  });
}
