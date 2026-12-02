// F9: shaping a plan before Start. Pure plan functions, the engine's swap and
// add options, and that Session.start starts exactly the shaped plan.
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

import 'delete_edit_test.dart' as d;

void main() {
  late d.Rig r;
  late SessionPlan plan;
  setUp(() {
    r = d.Rig(MemoryStore());
    plan = r.engine.suggest(
      gymId: r.g1,
      muscleIds: const ['chest', 'front-delts', 'triceps'],
      typeId: 'push',
      minutes: 45,
    );
  });

  List<String> ids(SessionPlan p) => [for (final i in p.items) i.exerciseId];

  test('minutes arithmetic is suggest\'s own', () {
    expect(planMinutes(plan.items), plan.estimatedMinutes);
  });

  group('planWithout', () {
    test('drops the lift, recomputes minutes, keeps the rest in order', () {
      expect(plan.items.length, greaterThan(2));
      final gone = plan.items[1].exerciseId;
      final p = planWithout(plan, gone);
      expect(ids(p), [...ids(plan)]..remove(gone));
      expect(p.estimatedMinutes, lessThan(plan.estimatedMinutes));
      expect(p.gymId, plan.gymId);
      expect(p.typeId, plan.typeId);
      expect(p.muscles, plan.muscles);
    });

    test('the last lift stays; an unknown id is a no-op', () {
      var p = plan;
      for (final i in plan.items.skip(1)) {
        p = planWithout(p, i.exerciseId);
      }
      expect(p.items.length, 1);
      expect(identical(planWithout(p, p.items.first.exerciseId), p), isTrue);
      expect(identical(planWithout(plan, 'nope'), plan), isTrue);
    });
  });

  group('swap', () {
    test('options: same muscle, the kit allows it, none already planned', () {
      final id = plan.items.first.exerciseId;
      final cur = d.catalog.exercise(id)!;
      final opts = r.engine.planSwapOptions(plan: plan, exerciseId: id);
      expect(opts, isNotEmpty);
      expect(opts.length, lessThanOrEqualTo(8));
      final kit = r.engine.gym(r.g1)!.equipmentIds;
      for (final o in opts) {
        final e = d.catalog.exercise(o.exerciseId)!;
        expect(e.availableWith(kit), isTrue, reason: o.name);
        expect(e.primary.any(cur.primary.contains), isTrue, reason: o.name);
        expect(ids(plan), isNot(contains(o.exerciseId)));
      }
      expect(r.engine.planSwapOptions(plan: plan, exerciseId: 'nope'), isEmpty);
    });

    test('planWithSwap: same place, same sets and rest, new lift', () {
      final old = plan.items[1];
      final opt = r.engine
          .planSwapOptions(plan: plan, exerciseId: old.exerciseId)
          .first;
      final add = r.engine.plannedAdd(
        gymId: r.g1,
        exerciseId: opt.exerciseId,
        muscles: plan.muscles,
      )!;
      final p = planWithSwap(plan, old.exerciseId, add.item);
      expect(p.items[1].exerciseId, opt.exerciseId);
      expect(p.items[1].sets.length, old.sets.length);
      expect(p.items[1].restS, old.restS);
      expect(p.items[1].reason, contains(old.name));
      expect(
        [for (final i in p.items) i.exerciseId]
            .where((x) => x == old.exerciseId),
        isEmpty,
      );
      expect(p.items.length, plan.items.length);
      expect(ids(p).toSet().length, p.items.length, reason: 'no duplicates');
    });

    test('a lift already in the plan, or an unknown id, changes nothing', () {
      final other = plan.items.last;
      final first = plan.items.first;
      final dup = r.engine
          .plannedAdd(gymId: r.g1, exerciseId: other.exerciseId)!
          .item;
      expect(
        identical(planWithSwap(plan, first.exerciseId, dup), plan),
        isTrue,
      );
      expect(identical(planWithSwap(plan, 'nope', dup), plan), isTrue);
    });
  });

  group('add', () {
    test('options: the type\'s muscles, kit, not planned', () {
      final opts = r.engine.planAddOptions(plan: plan);
      expect(opts, isNotEmpty);
      expect(opts.length, lessThanOrEqualTo(12));
      for (final o in opts) {
        expect(ids(plan), isNot(contains(o.exerciseId)));
        expect(o.primary.any(plan.muscles.contains), isTrue, reason: o.name);
      }
    });

    test('planWithAdded appends, adds minutes; a duplicate is a no-op', () {
      final o = r.engine.planAddOptions(plan: plan).first;
      final add = r.engine.plannedAdd(
        gymId: r.g1,
        exerciseId: o.exerciseId,
        muscles: plan.muscles,
      )!;
      final p = planWithAdded(plan, add.item);
      expect(ids(p), [...ids(plan), o.exerciseId]);
      expect(p.estimatedMinutes, greaterThan(plan.estimatedMinutes));
      expect(identical(planWithAdded(p, add.item), p), isTrue);
    });
  });

  test('Session.start starts exactly the shaped plan', () {
    var p = planWithout(plan, plan.items[1].exerciseId);
    final o = r.engine.planAddOptions(plan: p).first;
    final add = r.engine.plannedAdd(
      gymId: r.g1,
      exerciseId: o.exerciseId,
      muscles: p.muscles,
    )!;
    p = planWithAdded(p, add.item);
    final swapId = p.items.first.exerciseId;
    final s0 = r.engine.planSwapOptions(plan: p, exerciseId: swapId).first;
    final sw = r.engine.plannedAdd(
      gymId: r.g1,
      exerciseId: s0.exerciseId,
      muscles: p.muscles,
    )!;
    p = planWithSwap(p, swapId, sw.item);
    final snap = Session.start(p, nowMs: r.now, tzOffsetMin: 480);
    expect([for (final e in snap.exercises) e.exerciseId], ids(p));
    expect(
      [for (final e in snap.exercises) e.sets.length],
      [for (final i in p.items) i.sets.length],
    );
  });
}
