import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

void main() {
  Exercise ex(
    String name,
    List<String> primary, [
    List<String> second = const [],
  ]) => Exercise(
    id: name,
    name: name,
    primary: primary,
    secondary: second,
    equipmentSets: const [],
    load: 'dumbbell',
    unilateral: false,
    cue: '',
  );
  final cur = ex('cur', ['chest'], ['front-delts', 'triceps']);

  test('muscles that are missed, main or helping, in the lift\'s order', () {
    expect(skippedMuscles(cur, ex('a', ['chest'])), ['front-delts', 'triceps']);
    expect(skippedMuscles(cur, ex('a', ['triceps', 'chest'])), ['front-delts']);
    expect(
      skippedMuscles(cur, ex('a', ['chest'], ['triceps', 'front-delts'])),
      isEmpty,
    );
  });

  test('main muscles first, then the fewest missed, then the name', () {
    final list = [
      ex('b fly', ['chest'], ['front-delts']),
      ex('a pullover', ['chest', 'lats'], ['front-delts', 'triceps']),
      ex('z press', ['chest'], ['front-delts', 'triceps']),
      ex('a fly', ['chest'], ['front-delts']),
    ]..sort((a, b) => compareSwaps(cur, a, b));
    expect(list.map((e) => e.name), [
      'z press',
      'a fly',
      'b fly',
      'a pullover',
    ]);
  });
}
