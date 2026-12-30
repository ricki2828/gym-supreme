import 'dart:convert';

import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

import 'delete_edit_test.dart' as d;

Catalog freshCatalog() => Catalog(
  muscles: d.catalog.muscles,
  equipment: d.catalog.equipment,
  presets: d.catalog.presets,
  exercises: d.catalog.exercises,
);

class Rig {
  Rig({bool extras = true, MemoryStore? store, Catalog? catalog})
    : store = store ?? MemoryStore(),
      catalog = catalog ?? freshCatalog() {
    e = GymEngine(
      catalog: this.catalog,
      store: this.store,
      nowMs: () => now,
      tzOffsetMin: () => 0,
      extrasLeavePlan: extras,
    );
    final g = e.gymFromPreset('condo');
    e.saveGym(g);
    gym = g.id;
  }
  final MemoryStore store;
  final Catalog catalog;
  late final GymEngine e;
  late final String gym;
  int now = DateTime.utc(2026, 12, 1, 10).millisecondsSinceEpoch;
  int get today => coachDay(now, 0);

  SessionPlan plan(String type) => e.suggest(
    gymId: gym,
    muscleIds: workoutType(type)!.muscles,
    typeId: type,
    minutes: 45,
  );

  PlannedItem item(String id, {int sets = 3, bool open = true}) => e
      .plannedAdd(gymId: gym, exerciseId: id, sets: sets, openReps: open)!
      .item;

  KeptPlan kept(SessionPlan p, {String? gymKit}) => planWithKept(
    p,
    keptFor(loadKeptLifts(store), p.typeId, today),
    catalog: catalog,
    kit: e.gym(gym)!.equipmentIds,
    build: (k) => item(k.exerciseId, sets: k.sets),
  );

  String run(SessionPlan p, {String? uuid, int reps = 10}) {
    var s = Session.start(p, nowMs: now, tzOffsetMin: 0, workoutUuid: uuid);
    while (s.currentSet != null) {
      now += 60000;
      final loaded = s.exercises[s.current!.exercise].loadKind != 'bodyweight';
      s = Session.done(
        s,
        s.currentSet!.setId,
        nowMs: now,
        reps: reps,
        loadG: loaded ? 20000 : null,
      );
    }
    s = Session.finish(s, nowMs: now);
    e.finishWorkout(s, rotation: true);
    return s.workoutUuid;
  }
}

List<String> ids(SessionPlan p) => [for (final i in p.items) i.exerciseId];

void main() {
  group('kept lifts', () {
    test('every workout: first on Push, moved to first on Pull, once', () {
      final r = Rig();
      // A lift Pull day plans itself, further down.
      final lift = ids(r.plan('pull')).last;
      keepLift(
        r.store,
        KeptLift(exerciseId: lift, scope: KeptScope.all, sets: 4),
        today: r.today,
      );
      for (final p in [r.plan('push'), r.plan('pull')]) {
        final k = r.kept(p).plan;
        expect(ids(k).first, lift);
        expect(ids(k).where((x) => x == lift), hasLength(1));
        expect(k.items.first.sets, hasLength(4));
        expect(k.typeId, p.typeId);
        expect(k.muscles, p.muscles);
        expect(
          ids(k).skip(1),
          ids(p).where((x) => x != lift),
          reason: 'nothing of the plan is lost',
        );
      }
    });

    test('type scope, end place, today scope and taking it off', () {
      final r = Rig();
      final t = r.today;
      keepLift(
        r.store,
        const KeptLift(
          exerciseId: 'pushups',
          scope: KeptScope.type,
          typeId: 'push',
          atStart: false,
        ),
        today: t,
      );
      List<KeptLift> at(String type, [int plus = 0]) =>
          keptFor(loadKeptLifts(r.store), type, t + plus);
      expect(at('push'), hasLength(1));
      expect(at('pull'), isEmpty);
      expect(ids(r.kept(r.plan('push')).plan).last, 'pushups');

      final once = KeptLift(
        exerciseId: 'pushups',
        scope: KeptScope.today,
        typeId: 'push',
        day: t,
        sets: 5,
      );
      keepLift(r.store, once, today: t);
      expect(at('push').single.sets, 5, reason: 'today wins today');
      expect(at('push', 1).single.sets, 3, reason: 'and is gone tomorrow');
      stopKeeping(r.store, once.id);
      expect(at('push').single.sets, 3);
      stopKeeping(r.store, at('push').single.id);
      expect(at('push'), isEmpty);
    });

    test('kit not ticked: stays at the gym he added it, else named', () {
      final r = Rig();
      expect(r.e.gym(r.gym)!.has('pull-up-bar'), isFalse);
      keepLift(
        r.store,
        const KeptLift(exerciseId: 'pullups', scope: KeptScope.all),
        today: r.today,
      );
      var k = r.kept(r.plan('push'));
      expect(ids(k.plan), isNot(contains('pullups')));
      expect(k.missing.single.exerciseId, 'pullups');
      keepLift(
        r.store,
        KeptLift(exerciseId: 'pullups', scope: KeptScope.all, gymIds: {r.gym}),
        today: r.today,
      );
      k = r.kept(r.plan('push'));
      expect(ids(k.plan).first, 'pullups');
      expect(k.missing, isEmpty);
    });

    test('the coach\'s extra set skips a kept lift', () {
      final r = Rig();
      final p = planWithPlaced(
        r.plan('push'),
        r.item('pullups'),
        atStart: true,
      );
      final q = planWithExtraSet(p, skip: {'pullups'});
      expect(q.items[0].sets, hasLength(3));
      expect(q.items[1].sets, hasLength(p.items[1].sets.length + 1));
    });

    test('as many as you can: a number per set, from last time', () {
      final r = Rig();
      expect([for (final s in r.item('pullups').sets) s.reps], [5, 5, 5]);
      r.run(planWithItems(emptyWorkout(r.gym), [r.item('pullups')]), reps: 6);
      expect(
        [for (final s in r.item('pullups', sets: 4).sets) s.reps],
        [
          6, 6, 6, 6, //
        ],
      );
      expect(
        r.e.plannedAdd(gymId: r.gym, exerciseId: 'pullups')!.item.openReps,
        isFalse,
      );
    });
  });

  group('extras leave the plan alone', () {
    c2.RotationWarning? after(bool extras, bool pullups, {String t = 'push'}) {
      final r = Rig(extras: extras);
      var p = r.plan(t);
      if (pullups) {
        p = planWithPlaced(p, r.item('pullups'), atStart: true);
      }
      r.run(p);
      expect(r.store.workouts().single.typeId, t);
      final rot = c2.loadRotation(r.store);
      expect(rot.nextId, t == 'push' ? 'pull' : 'legs');
      // The body map still tells the truth.
      expect(r.e.muscleStatus(gymId: r.gym)['lats']!.resting, pullups);
      return c2.rotationWarning(
        upcoming: rot.upcoming,
        status: r.e.muscleStatus(gymId: r.gym, forPlan: true),
      );
    }

    test('Push + pull-ups gives no tip against Pull', () {
      expect(after(false, true)?.suggestId, 'legs', reason: 'as today');
      expect(after(true, true), isNull);
      expect(after(true, false), isNull);
    });

    test('Pull after Push + pull-ups is planned as without them', () {
      final a = Rig(), b = Rig();
      a.run(planWithPlaced(a.plan('push'), a.item('pullups'), atStart: true));
      b.run(b.plan('push'));
      expect(ids(a.plan('pull')), ids(b.plan('pull')));
    });

    test('pull-ups on a real Pull day do count', () {
      final r = Rig();
      r.run(planWithItems(r.plan('pull'), [r.item('pullups')]));
      expect(
        r.e.muscleStatus(gymId: r.gym, forPlan: true)['lats']!.resting,
        isTrue,
      );
    });

    test('a workout of his own counts in full, rotation unmoved', () {
      final r = Rig();
      final before = c2.loadRotation(r.store).nextId;
      r.run(planWithItems(emptyWorkout(r.gym), [r.item('pullups')]));
      expect(c2.loadRotation(r.store).nextId, before);
      expect(r.store.workouts().single.typeId, isNull);
      expect(
        r.e.muscleStatus(gymId: r.gym, forPlan: true)['lats']!.resting,
        isTrue,
      );
    });
  });

  group('the add list', () {
    test('has pull-ups with no bar ticked, and says so', () {
      final r = Rig();
      final o = r.e.flexOptions(
        gymId: r.gym,
        muscles: workoutType('push')!.muscles,
      );
      final p = o.singleWhere((x) => x.exerciseId == 'pullups');
      expect(p.kitHere, isFalse);
      expect(p.todays, isFalse);
      expect(p.equipment, isNotEmpty);
      expect(p.bestReps, isNull);
      r.run(planWithItems(emptyWorkout(r.gym), [r.item('pullups')]), reps: 6);
      final q = r.e
          .flexOptions(gymId: r.gym)
          .singleWhere((x) => x.exerciseId == 'pullups');
      expect((q.bestReps, q.lastLine), (6, '3 × 6'));
    });
  });

  group('own exercises', () {
    CustomExercise ring({
      bool plan = false,
      CustomLog log = CustomLog.reps,
      String id = 'custom-1',
    }) => CustomExercise(
      id: id,
      name: 'Ring rows',
      log: log,
      primary: const ['lats'],
      appMayPlan: plan,
    );

    test('only in a plan when switched on', () {
      final r = Rig();
      bool offered() =>
          r.catalog.plannable.any((e) => e.id == 'custom-1') ||
          r.e
              .planAddOptions(plan: r.plan('pull'), limit: 999)
              .any((o) => o.exerciseId == 'custom-1');
      saveCustomExercise(r.store, r.catalog, ring());
      expect(offered(), isFalse);
      expect(
        r.e.flexOptions(gymId: r.gym).where((o) => o.custom).single.name,
        'Ring rows',
      );
      saveCustomExercise(r.store, r.catalog, ring(plan: true));
      expect(offered(), isTrue);
      saveCustomExercise(
        r.store,
        r.catalog,
        ring(plan: true, id: 'custom-1').copyWith(off: true),
      );
      expect(offered(), isFalse);
      expect(r.e.flexOptions(gymId: r.gym).where((o) => o.custom), isEmpty);
      expect(r.catalog.exercise('custom-1'), isNotNull);
    });

    test('a new engine on the same store knows it', () {
      final r = Rig();
      saveCustomExercise(r.store, r.catalog, ring());
      final again = Rig(store: r.store);
      expect(again.catalog.exercise('custom-1')?.name, 'Ring rows');
    });

    test('each kind can be logged and has weights to pick', () {
      final r = Rig();
      for (final (i, (log, unit)) in [
        (CustomLog.weight, LoadUnit.kg),
        (CustomLog.eachHand, LoadUnit.ea),
        (CustomLog.reps, LoadUnit.bodyweight),
      ].indexed) {
        final id = 'custom-$i';
        saveCustomExercise(r.store, r.catalog, ring(log: log, id: id));
        final add = r.e.plannedAdd(gymId: r.gym, exerciseId: id)!;
        expect(add.item.unit, unit);
        final steps = r.e.loadSteps(gymId: r.gym, exerciseId: id);
        expect(steps.loadsG.isEmpty, unit == LoadUnit.bodyweight);
        r.run(planWithItems(emptyWorkout(r.gym), [add.item]));
      }
      expect(
        r.e.loadSteps(gymId: r.gym, exerciseId: 'custom-0').loadsG.first,
        2500,
      );
      final an = StrengthAnalysis(
        workouts: r.store.workouts(),
        catalog: r.catalog,
        nowMs: r.now,
      );
      expect(an.bestFor('custom-0'), isNotNull);
    });
  });

  group('saved workouts', () {
    test('filled from the stored workout, repeated, taken off', () {
      final r = Rig();
      setSaveToRepeat(r.store, 'w1', 'Back extra');
      expect(savedNameOf(r.store, 'w1'), 'Back extra');
      settleSavedWorkouts(r.store);
      expect(loadSavedWorkouts(r.store), isEmpty, reason: 'not finished yet');
      r.run(
        planWithItems(emptyWorkout(r.gym), [
          r.item('pullups', sets: 2),
          r.item('pushups', sets: 4),
        ]),
        uuid: 'w1',
      );
      settleSavedWorkouts(r.store);
      final s = loadSavedWorkouts(r.store).single;
      expect(s.items, [
        (exerciseId: 'pullups', sets: 2),
        (exerciseId: 'pushups', sets: 4),
      ]);
      final p = savedWorkoutPlan(
        s,
        r.gym,
        build: (id, n) => r.item(id, sets: n),
      );
      expect(ids(p), ['pullups', 'pushups']);
      expect(p.typeId, isNull);
      expect(p.muscles, isEmpty);
      removeSavedWorkout(r.store, s.id);
      expect(loadSavedWorkouts(r.store), isEmpty);
    });

    test('switched off again before the end: not saved', () {
      final r = Rig();
      setSaveToRepeat(r.store, 'w1', 'x');
      setSaveToRepeat(r.store, 'w1', null);
      r.run(
        planWithItems(emptyWorkout(r.gym), [r.item('pullups')]),
        uuid: 'w1',
      );
      settleSavedWorkouts(r.store);
      expect(loadSavedWorkouts(r.store), isEmpty);
    });
  });

  group('export and import', () {
    test('all three travel; his own entries win; taken off stays off', () {
      final a = Rig();
      saveCustomExercise(
        a.store,
        a.catalog,
        const CustomExercise(
          id: 'custom-1',
          name: 'Ring rows',
          log: CustomLog.reps,
          primary: ['lats'],
        ),
      );
      const keep = KeptLift(exerciseId: 'custom-1', scope: KeptScope.all);
      keepLift(a.store, keep, today: a.today);
      setSaveToRepeat(a.store, 'w1', 'Rings');
      a.run(
        planWithItems(emptyWorkout(a.gym), [a.item('custom-1')]),
        uuid: 'w1',
      );
      settleSavedWorkouts(a.store);
      final file = a.e.export(appVersion: 't').json;

      final b = Rig();
      b.e.importBundle(file);
      expect(b.catalog.exercise('custom-1')?.name, 'Ring rows');
      expect(loadKeptLifts(b.store).single.exerciseId, 'custom-1');
      expect(loadSavedWorkouts(b.store).single.name, 'Rings');
      expect(b.store.workout('w1'), isNotNull);

      stopKeeping(a.store, keep.id);
      a.e.importBundle(file);
      expect(keptFor(loadKeptLifts(a.store), 'push', a.today), isEmpty);
    });

    test('merge adds only new ids; rubbish reads as empty', () {
      String row(List<String> ids) => jsonEncode({
        'v': 1,
        'items': [
          for (final i in ids) {'id': i},
        ],
      });
      expect(mergeFlexSetting(row(['a']), row(['a'])), isNull);
      expect(mergeFlexSetting(row(['a']), row(['b', 'a'])), row(['a', 'b']));
      expect(mergeFlexSetting('{', row(['b'])), row(['b']));
      expect(mergeFlexSetting(row(['a']), '[1]'), isNull);
      final s = MemoryStore()..saveSetting(flexKeptSettingKey, '{"items":[3]}');
      expect(loadKeptLifts(s), isEmpty);
    });
  });

  group('review findings', () {
    test('an extra he did on Push does not lead the next Pull plan', () {
      List<String> pull(bool extra) {
        final r = Rig();
        final p = r.plan('push');
        r.run(
          extra ? planWithPlaced(p, r.item('hammer-curls'), atStart: true) : p,
        );
        r.now += 86400000;
        return [for (final i in r.plan('pull').items) i.exerciseId];
      }

      expect(pull(true), pull(false));
    });

    test('"every Push day" takes over from "just today" at once', () {
      final r = Rig();
      void keep(KeptScope s, int sets, String gym) => keepLift(
        r.store,
        KeptLift(
          exerciseId: 'pullups',
          scope: s,
          typeId: s == KeptScope.all ? null : 'push',
          day: s == KeptScope.today ? r.today : null,
          sets: sets,
          gymIds: {gym},
        ),
        today: r.today,
      );
      keep(KeptScope.today, 3, 'a');
      keep(KeptScope.type, 5, 'b');
      final k = keptFor(loadKeptLifts(r.store), 'push', r.today).single;
      expect((k.scope, k.sets), (KeptScope.type, 5));
      expect(k.gymIds, {'a', 'b'});
    });

    test('flag off: an own exercise is known but never planned', () {
      final on = Rig();
      saveCustomExercise(
        on.store,
        on.catalog,
        const CustomExercise(
          id: 'custom-1',
          name: 'Ring rows',
          log: CustomLog.weight,
          primary: ['lats'],
          appMayPlan: true,
        ),
      );
      expect(on.catalog.plannable.any((e) => e.id == 'custom-1'), isTrue);
      final off = Rig(extras: false, store: on.store);
      expect(off.catalog.exercise('custom-1'), isNotNull);
      expect(off.catalog.plannable.any((e) => e.id == 'custom-1'), isFalse);
      off.e.importBundle(on.e.export(appVersion: 't').json);
      expect(off.catalog.plannable.any((e) => e.id == 'custom-1'), isFalse);
    });

    test('sets with added weight do not set the open reps', () {
      final r = Rig();
      r.run(planWithItems(emptyWorkout(r.gym), [r.item('pullups')]), reps: 12);
      r.now += 86400000;
      final p = r.item('pullups');
      expect([for (final s in p.sets) s.reps], [12, 12, 12]);
      expect(
        planWithExtraSet(planWithItems(emptyWorkout(r.gym), [p]))
            .items
            .single
            .openReps,
        isTrue,
      );
    });

    test('every order of choices: one winner a day, and stop means stop', () {
      const scopes = KeptScope.values;
      for (final first in scopes) {
        for (final second in scopes) {
          final why = '${first.name} then ${second.name}';
          final r = Rig();
          for (final s in [first, second]) {
            keepLift(
              r.store,
              KeptLift(
                exerciseId: 'pullups',
                scope: s,
                typeId: s == KeptScope.all ? null : 'push',
                day: s == KeptScope.today ? r.today : null,
                sets: s == second ? 5 : 2,
              ),
              today: r.today,
            );
          }
          List<KeptLift> on(String type, int day) =>
              keptFor(loadKeptLifts(r.store), type, day);
          // What he chose last is what he sees.
          expect(on('push', r.today).single.scope, second, reason: why);
          expect(on('push', r.today).single.sets, 5, reason: why);
          // Tomorrow, and on another type: only the choices that last.
          final standing = {first, second}..remove(KeptScope.today);
          expect(
            on('push', r.today + 1).length,
            standing.isEmpty ? 0 : 1,
            reason: why,
          );
          expect(
            on('pull', r.today).length,
            standing.contains(KeptScope.all) ? 1 : 0,
            reason: why,
          );
          // He is asked about the widest one still in force.
          final asked = widestKept(loadKeptLifts(r.store), 'pullups', 'push');
          expect(
            asked?.scope,
            standing.contains(KeptScope.all)
                ? KeptScope.all
                : standing.contains(KeptScope.type)
                ? KeptScope.type
                : null,
            reason: why,
          );
          stopKeepingIn(r.store, 'pullups', 'push', today: r.today);
          for (final type in ['push', 'pull']) {
            for (final day in [r.today, r.today + 1]) {
              expect(on(type, day), isEmpty, reason: '$why, $type');
            }
          }
        }
      }
    });
  });

  group('unified Edit exercises helpers', () {
    test('planWithReorder moves a lift cleanly and ignores bad bounds', () {
      final r = Rig();
      final p = r.plan('push');
      expect(p.items.length, greaterThanOrEqualTo(3));
      final moved = planWithReorder(p, 2, 0);
      expect(ids(moved), [ids(p)[2], ids(p)[0], ids(p)[1], ...ids(p).skip(3)]);
      expect(identical(planWithReorder(p, 1, 1), p), isTrue);
      expect(identical(planWithReorder(p, -1, 0), p), isTrue);
      expect(identical(planWithReorder(p, 0, 99), p), isTrue);
    });

    test(
      'TodayPlanShape persists for today, drops at midnight & on finish',
      () {
        final r = Rig();
        final base = r.plan('push');
        final baseIds = ids(base);
        final reordered = planWithReorder(base, 1, 0);
        saveTodayShape(
          r.store,
          TodayPlanShape(
            day: r.today,
            gymId: r.gym,
            typeId: 'push',
            minutes: 45,
            baseIds: baseIds,
            items: [
              for (final i in reordered.items)
                (
                  exerciseId: i.exerciseId,
                  sets: i.sets.length,
                  openReps: false,
                ),
            ],
          ),
        );
        final got = loadTodayShape(
          r.store,
          today: r.today,
          gymId: r.gym,
          typeId: 'push',
          minutes: 45,
          baseIds: baseIds,
        );
        expect(got, isNotNull);
        final rebuilt = applyTodayShape(
          base,
          got!,
          build: (id, sets, open) => r.item(id, sets: sets, open: open),
        )!;
        expect(ids(rebuilt), ids(reordered));

        // Different budget or next day does not match.
        expect(
          loadTodayShape(
            r.store,
            today: r.today,
            gymId: r.gym,
            typeId: 'push',
            minutes: 60,
            baseIds: baseIds,
          ),
          isNull,
        );
        expect(
          loadTodayShape(
            r.store,
            today: r.today + 1,
            gymId: r.gym,
            typeId: 'push',
            minutes: 45,
            baseIds: baseIds,
          ),
          isNull,
        );

        // Finishing Push clears today's shape.
        endTodaysKept(r.store, 'push');
        expect(
          loadTodayShape(
            r.store,
            today: r.today,
            gymId: r.gym,
            typeId: 'push',
            minutes: 45,
            baseIds: baseIds,
          ),
          isNull,
        );
      },
    );

    test('updateSavedWorkout replaces its exercise list', () {
      final r = Rig();
      final p = planWithItems(emptyWorkout(r.gym), [
        r.item('pullups', sets: 2),
        r.item('pushups', sets: 2),
      ]);
      setSaveToRepeat(r.store, 'w1', 'Upper');
      r.run(p, uuid: 'w1');
      settleSavedWorkouts(r.store);
      expect(loadSavedWorkouts(r.store).single.items.map((x) => x.exerciseId), [
        'pullups',
        'pushups',
      ]);
      updateSavedWorkout(r.store, 'w1', [
        (exerciseId: 'pushups', sets: 3),
        (exerciseId: 'pullups', sets: 4),
      ]);
      final updated = loadSavedWorkouts(r.store).single;
      expect(updated.items.map((x) => (x.exerciseId, x.sets)), [
        ('pushups', 3),
        ('pullups', 4),
      ]);
    });

    test(
      'Session.removeExercise clears running rest when nothing stays pending',
      () {
        final r = Rig();
        final p = planWithItems(emptyWorkout(r.gym), [
          r.item('pullups', sets: 1),
          r.item('pushups', sets: 1),
        ]);
        var s = Session.start(p, nowMs: r.now, tzOffsetMin: 0);
        s = Session.done(s, s.currentSet!.setId, nowMs: r.now + 1000, reps: 5);
        expect(s.rest, isNotNull);
        expect(s.current?.exercise, 1);
        final after = Session.removeExercise(s, 1);
        expect(after.exercises, hasLength(1));
        expect(after.current, isNull);
        expect(after.rest, isNull);
      },
    );
  });
}
