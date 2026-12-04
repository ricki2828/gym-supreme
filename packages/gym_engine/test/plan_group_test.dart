// U1/U2: the rest screen's groups. Pure rules in classifyPlanCandidate:
// in plan, good swap, not today (resting or at the set cap), more.
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const names = {
  'chest': 'chest',
  'triceps': 'triceps',
  'front-delts': 'front delts',
  'quads': 'quads',
};

// Tue 1-Dec-2026 18:10 UTC.
final tue = DateTime.utc(2026, 12, 1, 18, 10).millisecondsSinceEpoch;

const fly = PlanRemaining('cable-fly', 'Cable fly', ['chest']);
const pushdown = PlanRemaining('cable-pushdown', 'Cable pushdown', ['triceps']);

PlanClass go({
  bool inPlan = false,
  List<String> primary = const ['chest'],
  Map<String, int> resting = const {},
  Map<String, int> hard = const {},
  List<PlanRemaining> remaining = const [fly, pushdown],
  int tz = 0,
  int cap = muscleSessionSetCap,
}) => classifyPlanCandidate(
  inPlan: inPlan,
  primary: primary,
  muscleNames: names,
  restingLastMs: resting,
  hardSetsToday: hard,
  remaining: remaining,
  tzOffsetMin: tz,
  cap: cap,
);

void main() {
  test('the cap is 6 and new (the engine had none)', () {
    expect(muscleSessionSetCap, 6);
  });

  test('in plan wins over everything, no reason', () {
    final c = go(inPlan: true, resting: {'chest': tue}, hard: {'chest': 9});
    expect(c.group, PlanGroup.inPlan);
    expect(c.reason, isNull);
    expect(c.replacesExerciseId, isNull);
  });

  test('good swap: shares a primary muscle with a lift still to do', () {
    final c = go(primary: const ['chest', 'triceps']);
    expect(c.group, PlanGroup.goodSwap);
    // Only the muscles it shares with the lift it replaces: Cable fly is chest.
    expect(c.reason, 'Chest · instead of Cable fly');
    expect(c.replacesExerciseId, 'cable-fly');
    expect(c.replacesName, 'Cable fly');
  });

  test('swap replaces the lift it shares most with; first on a tie', () {
    const two = PlanRemaining('press', 'Incline press', ['chest', 'triceps']);
    expect(
      go(
        primary: const ['chest', 'triceps'],
        remaining: const [fly, two],
      ).replacesExerciseId,
      'press',
    );
    expect(
      go(
        primary: const ['chest'],
        remaining: const [two, fly],
      ).replacesExerciseId,
      'press',
    );
  });

  test('no shared muscle is more, with no reason', () {
    final c = go(primary: const ['quads']);
    expect(c.group, PlanGroup.more);
    expect(c.reason, isNull);
    expect(c.replacesExerciseId, isNull);
  });

  test('nothing left to replace: more', () {
    expect(go(remaining: const []).group, PlanGroup.more);
  });

  test('resting muscle: not today, with day, time and wake day', () {
    final c = go(resting: {'chest': tue});
    expect(c.group, PlanGroup.notToday);
    expect(c.reason, 'Chest trained Tue 18:10, resting until Thu');
  });

  test('resting uses the local day (offset +8h pushes into Wednesday)', () {
    final c = go(resting: {'chest': tue}, tz: 480);
    expect(c.reason, 'Chest trained Wed 02:10, resting until Fri');
  });

  test('resting beats a swap match', () {
    expect(go(resting: {'chest': tue}).group, PlanGroup.notToday);
  });

  test('a resting muscle that is only the lift secondary does not count', () {
    expect(
      go(primary: const ['chest'], resting: {'triceps': tue}).group,
      PlanGroup.goodSwap,
    );
  });

  test('at the cap today: not today, with the count', () {
    final c = go(primary: const ['front-delts'], hard: {'front-delts': 6});
    expect(c.group, PlanGroup.notToday);
    expect(c.reason, 'Front delts already did 6 hard sets today');
  });

  test('one under the cap is fine; a custom cap is honoured', () {
    expect(go(hard: {'chest': 5}).group, PlanGroup.goodSwap);
    final c = go(hard: {'chest': 4}, cap: 4);
    expect(c.group, PlanGroup.notToday);
    expect(c.reason, 'Chest already did 4 hard sets today');
  });

  test('resting is reported before the cap; first primary muscle wins', () {
    final both = go(
      primary: const ['chest', 'triceps'],
      resting: {'triceps': tue},
      hard: {'chest': 8},
    );
    expect(both.reason, startsWith('Triceps trained Tue'));
    final capOnly = go(
      primary: const ['chest', 'triceps'],
      hard: {'chest': 8, 'triceps': 7},
    );
    expect(capOnly.reason, 'Chest already did 8 hard sets today');
  });

  test('an unknown muscle id still reads (capitalised id)', () {
    final c = classifyPlanCandidate(
      inPlan: false,
      primary: const ['mystery'],
      muscleNames: const {},
      restingLastMs: const {},
      hardSetsToday: const {'mystery': 6},
      remaining: const [],
      tzOffsetMin: 0,
    );
    expect(c.reason, 'Mystery already did 6 hard sets today');
  });
}
