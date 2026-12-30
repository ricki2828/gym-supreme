import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flex/exercises_sheet.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/swap_sheet.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

/// Unified "Edit exercises" framework + flex workouts, tapped through the real
/// app: needs GS_FEATURES with rotation, flex and the live flags of the release.
void main() {
  final skip = !(Features.flex && Features.rotation);
  late eng.Catalog catalog;
  late int now;
  late eng.GymEngine engine;
  late eng.MemoryStore store;
  late FlakyPort port;
  late GymDeps deps;
  late String gymId;

  setUp(() {
    catalog = eng.Catalog.fromJson(
      File('assets/exercises_taxonomy.json').readAsStringSync(),
      File('assets/exercises.json').readAsStringSync(),
    );
    progressRunner = (i) async => buildProgressFrom(i);
    liftDetailRunner = buildLiftDetailInline;
    now = DateTime.utc(2026, 12, 1, 1).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    port = FlakyPort();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(5),
      extrasLeavePlan: true,
    );
    final g = engine.gymFromPreset('condo', name: 'Condo gym');
    engine.saveGym(g);
    gymId = g.id;
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: catalog,
      appVersion: 'test',
      nowMs: () => now,
      tzOffsetMin: () => 480,
      store: store,
    );
  });

  Future<void> pumpRoot(WidgetTester tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: GymRoot(deps: deps),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(Key(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  /// Opens Today's unified Edit exercises sheet.
  Future<void> openTodayEdit(WidgetTester tester) =>
      tapKey(tester, 'today.hero.edit');

  /// Closes the unified Edit exercises sheet.
  Future<void> closeEdit(WidgetTester tester) =>
      tapKey(tester, 'exercises.done');

  /// Search, pick, choose, confirm.
  Future<void> add(
    WidgetTester tester,
    String search,
    String id, {
    List<String> taps = const [],
  }) async {
    await tester.enterText(find.byKey(const Key('add.search')), search);
    await tester.pumpAndSettle();
    await tapKey(tester, 'add.row.$id');
    for (final t in taps) {
      await tapKey(tester, t);
    }
    await tapKey(tester, 'add.confirm');
  }

  double y(WidgetTester t, String name) => t
      .getTopLeft(
        find.descendant(
          of: find.byKey(const Key('today.hero.lifts')),
          matching: find.text(name),
        ),
      )
      .dy;

  /// Logs every set that is up, and leaves the rests between them.
  Future<void> logAll(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      if (find.text('SKIP REST').evaluate().isNotEmpty) {
        await tester.tap(find.text('SKIP REST'));
      } else if (find.text('DONE').evaluate().isNotEmpty) {
        await tester.tap(find.text('DONE').first);
      } else {
        return;
      }
      now += 5000;
      await tester.pumpAndSettle();
    }
  }

  Future<void> pause(WidgetTester tester) => tapKey(tester, 'live.pause');

  group('unified Edit exercises & flex', skip: skip, () {
    testWidgets('"pull-ups" every workout, first, on Push and on Pull', (
      tester,
    ) async {
      await pumpRoot(tester);
      // One clean entry point on Today: no old inline shape toggle or footer add.
      expect(find.byKey(const Key('today.hero.edit')), findsOneWidget);
      expect(find.byKey(const Key('today.hero.shape')), findsNothing);
      expect(find.byKey(const Key('today.hero.add')), findsNothing);

      final planned = engine
          .suggest(
            gymId: gymId,
            muscleIds: eng.workoutType('push')!.muscles,
            typeId: 'push',
            seed: 1,
          )
          .items
          .first
          .name;
      await openTodayEdit(tester);
      await tapKey(tester, 'exercises.add');
      expect(find.textContaining('not ticked at this gym'), findsNothing);
      await add(
        tester,
        'pull-ups',
        'pullups',
        taps: ['add.often.all', 'add.sets.more'],
      );
      await closeEdit(tester);
      expect(find.text('every workout'), findsOneWidget);
      expect(find.text('4 SETS · AS MANY AS YOU CAN'), findsOneWidget);
      expect(y(tester, 'Pullups'), lessThan(y(tester, planned)));

      await pumpRoot(tester); // app reopened
      expect(y(tester, 'Pullups'), lessThan(y(tester, planned)));
      await tapKey(tester, 'today.hero.alt.pull');
      expect(find.text('every workout'), findsOneWidget);

      await openTodayEdit(tester);
      await tapKey(tester, 'exercises.remove.pullups');
      await tapKey(tester, 'kept.stop');
      await closeEdit(tester);
      expect(find.text('Pullups'), findsNothing);
      await pumpRoot(tester);
      expect(find.text('Pullups'), findsNothing);
    });

    testWidgets(
      'Today: reorder, rich SwapSheet (demos) & remove persist for today across restart',
      (tester) async {
        await pumpRoot(tester);
        final initial = engine
            .suggest(
              gymId: gymId,
              muscleIds: eng.workoutType('push')!.muscles,
              typeId: 'push',
              seed: 1,
            )
            .items;
        await openTodayEdit(tester);
        expect(find.byType(ExercisesSheet), findsOneWidget);

        // Reorder: move row 1 up to slot 0 via handle tap menu.
        await tapKey(tester, 'exercises.move.1');
        await tapKey(tester, 'exercises.up.1');
        await closeEdit(tester);
        expect(
          y(tester, initial[1].name),
          lessThan(y(tester, initial[0].name)),
        );

        // Reopen app: today's reorder survives restart!
        await pumpRoot(tester);
        expect(
          y(tester, initial[1].name),
          lessThan(y(tester, initial[0].name)),
        );

        // Swap via rich SwapSheet (not bare ListTile sheet).
        await openTodayEdit(tester);
        await tapKey(tester, 'exercises.swap.${initial[1].exerciseId}');
        expect(find.byType(SwapSheet), findsOneWidget);
        await tapKey(tester, 'swap.use');
        expect(find.byType(ExercisesSheet), findsOneWidget);
        await closeEdit(tester);
        expect(find.text(initial[1].name), findsNothing);

        // Next day: today's edits expire cleanly.
        now += 86400000;
        await pumpRoot(tester);
        expect(find.text(initial[1].name), findsOneWidget);
      },
    );

    testWidgets('just today, at the end; a type day', (tester) async {
      await pumpRoot(tester);
      await openTodayEdit(tester);
      await tapKey(tester, 'exercises.add');
      await add(tester, 'pull ups', 'pullups', taps: ['add.where.end']);
      await closeEdit(tester);
      expect(find.text('just today'), findsOneWidget);
      now += 86400000;
      await pumpRoot(tester);
      expect(find.text('Pullups'), findsNothing);
      await openTodayEdit(tester);
      await tapKey(tester, 'exercises.add');
      await add(tester, 'pullup', 'pullups', taps: ['add.often.type']);
      await closeEdit(tester);
      expect(find.text('every Push day'), findsOneWidget);
      await tapKey(tester, 'today.hero.alt.pull');
      expect(find.text('every Push day'), findsNothing);
    });

    testWidgets(
      'Live set & Rest: one Edit exercises sheet, 1-tap Swap kept, no EVERYTHING ELSE, live remove & live pin',
      (tester) async {
        await pumpRoot(tester);
        await tapKey(tester, 'today.hero.start');

        // Live set: 1-tap Swap kept beside title; menu has no Add / Do later.
        expect(find.byKey(const Key('live.swap')), findsOneWidget);
        expect(find.text('Edit exercises'), findsOneWidget);
        await tapKey(tester, 'live.menu');
        expect(find.byKey(const Key('menu.add')), findsNothing);
        expect(find.byKey(const Key('live.do_later')), findsNothing);
        await tester.tapAt(const Offset(10, 400));
        await tester.pumpAndSettle();

        // Open Edit exercises before first set: add pullups AND pin for Every workout!
        await tapKey(tester, 'live.change_order');
        expect(find.byType(ExercisesSheet), findsOneWidget);
        await tapKey(tester, 'exercises.add');
        await add(tester, 'pull-ups', 'pullups', taps: ['add.often.all']);
        // Back in Edit exercises: pullups is shown with its 'every workout' tag.
        expect(find.byKey(const Key('exercises.tag.pullups')), findsOneWidget);

        // Already-in-workout lift is marked 'In workout' (no silent MOVE mode).
        await tapKey(tester, 'exercises.add');
        await tester.enterText(find.byKey(const Key('add.search')), 'pullups');
        await tester.pumpAndSettle();
        expect(find.text('In workout'), findsOneWidget);
        await tapKey(tester, 'flex.close');

        // Remove an unstarted exercise live via ×!
        final snap0 = eng.SessionSnapshot.decode(
          (await port.readPendingJournal())!,
        );
        final toDrop = snap0.exercises.last;
        await tapKey(tester, 'exercises.remove.${toDrop.exerciseId}');
        final snap1 = eng.SessionSnapshot.decode(
          (await port.readPendingJournal())!,
        );
        expect(
          snap1.exercises.any((e) => e.exerciseId == toDrop.exerciseId),
          isFalse,
        );
        await closeEdit(tester);

        // Log set 1 -> Rest screen: NO EVERYTHING ELSE, NO rest.then.swap,
        // has Edit exercises and 1-tap Undo set!
        await tester.tap(find.text('DONE').first);
        now += 5000;
        await tester.pumpAndSettle();
        expect(find.text('EVERYTHING ELSE'), findsNothing);
        expect(find.byKey(const Key('rest.then.swap')), findsNothing);
        expect(find.text('Edit exercises'), findsOneWidget);
        expect(find.text('Undo set'), findsOneWidget);
        await tester.tap(find.text('SKIP REST'));
        await tester.pumpAndSettle();
        await pause(tester);

        // Because pullups was pinned to 'Every workout' from Live, it is kept in store!
        expect(
          eng
              .loadKeptLifts(store)
              .any(
                (k) =>
                    k.exerciseId == 'pullups' &&
                    k.scope == eng.KeptScope.all &&
                    !k.off,
              ),
          isTrue,
        );
      },
    );

    testWidgets('Pick muscles uses the same Edit exercises sheet', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.pick');
      await tester.tap(find.text('Chest'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'picker.edit');
      expect(find.byType(ExercisesSheet), findsOneWidget);
      await tapKey(tester, 'exercises.move.1');
      await tapKey(tester, 'exercises.up.1');
      await closeEdit(tester);
    });

    testWidgets('empty workout: add, log, save, edit saved workout, repeat', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.empty');
      expect(find.text('ADD AS YOU GO'), findsOneWidget);
      expect(find.text('EVERY SET LOGGED'), findsNothing);
      expect(find.text('Push stays next in your rotation.'), findsOneWidget);
      await tapKey(tester, 'live.add');
      expect(find.byKey(const Key('add.where.start')), findsNothing);
      await add(tester, 'pull-ups', 'pullups', taps: ['add.sets.less']);
      await logAll(tester);
      expect(find.text('WHAT NEXT?'), findsOneWidget);
      expect(find.text('5, 5 REPS'), findsOneWidget);
      await tapKey(tester, 'live.add');
      await add(tester, 'push-ups', 'pushups', taps: ['add.sets.less']);
      await logAll(tester);
      await tapKey(tester, 'own.workout.save');
      await tester.enterText(find.byKey(const Key('own.workout.name')), 'Ups');
      await tapKey(tester, 'own.workout.name.ok');
      await tester.ensureVisible(find.text('FINISH'));
      await tester.tap(find.text('FINISH'));
      await tester.pumpAndSettle();
      final w = store.workouts().single;
      expect((w.typeId, w.doneSets.length), (null, 4));
      expect(c2.loadRotation(store).nextId, 'push');

      // Reopen YOUR WORKOUTS and edit the saved workout via Edit exercises!
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.empty');
      expect(find.text('Pullups · Pushups'), findsOneWidget);
      await tapKey(tester, 'own.pick.edit.${w.uuid}');
      expect(find.byType(ExercisesSheet), findsOneWidget);
      await tapKey(tester, 'exercises.move.1');
      await tapKey(tester, 'exercises.up.1');
      await closeEdit(tester);
      expect(find.text('Pushups · Pullups'), findsOneWidget);
      await tapKey(tester, 'own.pick.${w.uuid}');
      expect(find.text('DONE'), findsWidgets);
      expect(find.text('ADD AS YOU GO'), findsNothing);
      await pause(tester);
    });

    testWidgets('own exercise: made, added, not planned, taken off', (
      tester,
    ) async {
      await pumpRoot(tester);
      await openTodayEdit(tester);
      await tapKey(tester, 'exercises.add');
      await tester.enterText(
        find.byKey(const Key('add.search')),
        'Towel hang row',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'add.make');
      await tapKey(tester, 'own.save'); // no muscle yet: nothing happens
      expect(find.byKey(const Key('own.page')), findsOneWidget);
      await tapKey(tester, 'own.log.weight');
      await tapKey(tester, 'own.muscle.3');
      await tapKey(tester, 'own.save');
      await tapKey(tester, 'add.confirm');
      expect(
        find.descendant(
          of: find.byType(ExercisesSheet),
          matching: find.text('Towel hang row'),
        ),
        findsOneWidget,
      );
      final x = eng.loadCustomExercises(store, catalog).single;
      expect(
        (x.log, x.appMayPlan, x.primary.single),
        (eng.CustomLog.weight, false, 'lats'),
      );
      await tapKey(tester, 'exercises.add');
      await tapKey(tester, 'add.show.mine');
      await tapKey(tester, 'add.own.${x.id}');
      await tapKey(tester, 'own.remove');
      expect(find.byKey(const Key('add.none')), findsOneWidget);
    });

    testWidgets('a planned own exercise he switches off leaves Today at once', (
      tester,
    ) async {
      eng.saveCustomExercise(
        store,
        catalog,
        eng.CustomExercise(
          id: 'custom-1',
          name: 'My press',
          log: eng.CustomLog.weight,
          primary: eng.workoutType('push')!.muscles,
          appMayPlan: true,
        ),
      );
      await pumpRoot(tester);
      expect(find.text('My press'), findsOneWidget);
      await openTodayEdit(tester);
      await tapKey(tester, 'exercises.add');
      await tapKey(tester, 'add.show.mine');
      await tapKey(tester, 'add.own.custom-1');
      await tapKey(tester, 'own.plan');
      await tapKey(tester, 'own.save');
      await tapKey(tester, 'flex.close');
      await closeEdit(tester);
      expect(find.text('My press'), findsNothing);
    });

    testWidgets('paused empty workout reads as his own on Today', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.empty');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('YOUR OWN WORKOUT'), findsOneWidget);
      expect(find.textContaining('OF 0'), findsNothing);
    });

    testWidgets(
      'small phone, big text: Edit exercises & taking off kept lift fit',
      (tester) async {
        await pumpRoot(tester);
        tester.view.physicalSize = const Size(320, 580) * 2.625;
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        await tester.pumpAndSettle();
        await openTodayEdit(tester);
        expect(tester.takeException(), isNull);
        await tapKey(tester, 'exercises.add');
        await add(tester, 'pull-ups', 'pullups', taps: ['add.often.all']);
        await tapKey(tester, 'exercises.remove.pullups');
        await tapKey(tester, 'kept.today');
        await closeEdit(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Pullups'), findsNothing);
        // Wait: today's shape persisted the removal for today, while standing rule stays for tomorrow.
        now += 86400000;
        await pumpRoot(tester);
        expect(find.text('Pullups'), findsOneWidget);
      },
    );

    testWidgets('"Stop adding it" also ends a wider choice under it', (
      tester,
    ) async {
      await pumpRoot(tester);
      for (final often in ['all', 'type', 'today']) {
        await openTodayEdit(tester);
        await tapKey(tester, 'exercises.add');
        // Pullups is already in plan after the first iteration: remove first or
        // test keepLift stacking directly via openTodayEdit.
        if (often != 'all') {
          await tapKey(tester, 'flex.close');
          await tapKey(tester, 'exercises.remove.pullups');
          await tapKey(tester, 'kept.today');
          await tapKey(tester, 'exercises.add');
        }
        await add(tester, 'pull-ups', 'pullups', taps: ['add.often.$often']);
        await closeEdit(tester);
      }
      expect(find.text('just today'), findsOneWidget);
      await openTodayEdit(tester);
      await tapKey(tester, 'exercises.remove.pullups');
      expect(find.text('It is in every workout now.'), findsOneWidget);
      await tapKey(tester, 'kept.stop');
      await closeEdit(tester);
      await pumpRoot(tester);
      expect(find.text('Pullups'), findsNothing);
    });

    testWidgets(
      'an own exercise taken off the list leaves the other days too',
      (tester) async {
        eng.saveCustomExercise(
          store,
          catalog,
          const eng.CustomExercise(
            id: 'custom-1',
            name: 'Ring rows',
            log: eng.CustomLog.reps,
            primary: ['lats'],
          ),
        );
        eng.keepLift(
          store,
          const eng.KeptLift(
            exerciseId: 'custom-1',
            scope: eng.KeptScope.type,
            typeId: 'pull',
          ),
          today: 0,
        );
        await pumpRoot(tester);
        await tapKey(tester, 'today.hero.alt.pull');
        expect(find.text('Ring rows'), findsOneWidget);
        await tapKey(tester, 'today.hero.alt.push');
        await openTodayEdit(tester);
        await tapKey(tester, 'exercises.add');
        await tapKey(tester, 'add.show.mine');
        await tapKey(tester, 'add.own.custom-1');
        await tapKey(tester, 'own.remove');
        await tapKey(tester, 'flex.close');
        await closeEdit(tester);
        await tapKey(tester, 'today.hero.alt.pull');
        expect(find.text('Ring rows'), findsNothing);
      },
    );

    testWidgets(
      'review fixes: saved workout reorder maps visible rows past unbuildable item',
      (tester) async {
        // First item is an unknown/deleted exercise that cannot be built;
        // visible rows are Pullups (0) and Pushups (1). Moving Pushups up
        // must swap Pushups ahead of Pullups, not move the unbuildable item.
        store.saveSetting(
          eng.flexSavedSettingKey,
          '{"v":1,"items":[{"id":"s1","name":"Custom","items":['
          '{"exercise_id":"custom-deleted","sets":3},'
          '{"exercise_id":"pullups","sets":3},'
          '{"exercise_id":"pushups","sets":3}]}]}',
        );
        await pumpRoot(tester);
        await tapKey(tester, 'today.hero.empty');
        await tapKey(tester, 'own.pick.edit.s1');
        await tapKey(tester, 'exercises.move.1');
        await tapKey(tester, 'exercises.up.1');
        await closeEdit(tester);
        final saved = eng.loadSavedWorkouts(store).single;
        final ids = [for (final i in saved.items) i.exerciseId];
        expect(ids.indexOf('pushups'), lessThan(ids.indexOf('pullups')));
      },
    );

    testWidgets(
      'review fixes: Today shape invalidates when Live pins a new kept lift',
      (tester) async {
        await pumpRoot(tester);
        // Reorder Push on Today (persists TodayPlanShape).
        await openTodayEdit(tester);
        await tapKey(tester, 'exercises.move.1');
        await tapKey(tester, 'exercises.up.1');
        await closeEdit(tester);

        // Start Push, pin Pullups to Every Push day from Live, then pause & discard.
        await tapKey(tester, 'today.hero.start');
        await tapKey(tester, 'live.change_order');
        await tapKey(tester, 'exercises.add');
        await add(tester, 'pull-ups', 'pullups', taps: ['add.often.type']);
        await closeEdit(tester);
        await tapKey(tester, 'live.menu');
        await tapKey(tester, 'live.discard');
        await tapKey(tester, 'discard.confirm');

        // Reopen Today: newly pinned Pullups MUST appear (shape fingerprint changed!).
        await pumpRoot(tester);
        expect(find.text('Pullups'), findsOneWidget);
        expect(find.text('every Push day'), findsOneWidget);
      },
    );
  });
}
