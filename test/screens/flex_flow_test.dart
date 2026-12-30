import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/progress_model.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

/// His own workout setup, tapped through the real app: needs GS_FEATURES with
/// rotation, flex and the live flags of the release.
void main() {
  final skip = !(Features.flex && Features.rotation);
  late eng.Catalog catalog;
  late int now;
  late eng.GymEngine engine;
  late eng.MemoryStore store;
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
      port: FlakyPort(),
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

  /// Leaves the workout paused, so its clock stops.
  Future<void> pause(WidgetTester tester) async {
    await tapKey(tester, 'live.pause');
  }

  group('his own setup', skip: skip, () {
    testWidgets('"pull-ups" every workout, first, on Push and on Pull', (
      tester,
    ) async {
      await pumpRoot(tester);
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
      await tapKey(tester, 'today.hero.add');
      expect(find.textContaining('not ticked at this gym'), findsNothing);
      await add(
        tester,
        'pull-ups',
        'pullups',
        taps: ['add.often.all', 'add.sets.more'],
      );
      expect(find.text('every workout'), findsOneWidget);
      expect(find.text('4 SETS · AS MANY AS YOU CAN'), findsOneWidget);
      expect(y(tester, 'Pullups'), lessThan(y(tester, planned)));

      await pumpRoot(tester); // the app opened again
      expect(y(tester, 'Pullups'), lessThan(y(tester, planned)));
      await tapKey(tester, 'today.hero.alt.pull');
      expect(find.text('every workout'), findsOneWidget);

      await tapKey(tester, 'today.hero.shape');
      await tapKey(tester, 'today.hero.remove.pullups');
      await tapKey(tester, 'kept.stop');
      expect(find.text('Pullups'), findsNothing);
      await pumpRoot(tester);
      expect(find.text('Pullups'), findsNothing);
    });

    testWidgets('just today, at the end; a type day', (tester) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.add');
      await add(tester, 'pull ups', 'pullups', taps: ['add.where.end']);
      expect(find.text('just today'), findsOneWidget);
      now += 86400000;
      await pumpRoot(tester);
      expect(find.text('Pullups'), findsNothing);
      await tapKey(tester, 'today.hero.add');
      await add(tester, 'pullup', 'pullups', taps: ['add.often.type']);
      expect(find.text('every Push day'), findsOneWidget);
      await tapKey(tester, 'today.hero.alt.pull');
      expect(find.text('every Push day'), findsNothing);
    });

    testWidgets('empty workout: add, log, save, repeat; Push stays next', (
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

      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.empty');
      expect(find.text('Pullups · Pushups'), findsOneWidget);
      await tapKey(tester, 'own.pick.${w.uuid}');
      expect(find.text('DONE'), findsWidgets);
      expect(find.text('ADD AS YOU GO'), findsNothing);
      await pause(tester);
    });

    testWidgets('add from inside a planned workout before the first set', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.start');
      await tapKey(tester, 'live.menu');
      await tapKey(tester, 'menu.add');
      await add(tester, 'pull-ups', 'pullups');
      expect(
        find.textContaining(RegExp('pullups', caseSensitive: false)),
        findsWidgets,
      );
      await tapKey(tester, 'live.menu');
      expect(find.byKey(const Key('menu.add')), findsOneWidget);
      await tapKey(tester, 'menu.pause');
    });

    testWidgets('own exercise: made, added, not planned, taken off', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.add');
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
      expect(find.text('Towel hang row'), findsOneWidget);
      final x = eng.loadCustomExercises(store, catalog).single;
      expect(
        (x.log, x.appMayPlan, x.primary.single),
        (eng.CustomLog.weight, false, 'lats'),
      );
      await tapKey(tester, 'today.hero.add');
      await tapKey(tester, 'add.show.mine');
      await tapKey(tester, 'add.own.${x.id}');
      await tapKey(tester, 'own.remove');
      expect(find.byKey(const Key('add.none')), findsOneWidget);
    });

    testWidgets('a planned own exercise he switches off leaves Today at once', (
      tester,
    ) async {
      // Every push muscle at once: the app always plans it.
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
      await tapKey(tester, 'today.hero.add');
      await tapKey(tester, 'add.show.mine');
      await tapKey(tester, 'add.own.custom-1');
      await tapKey(tester, 'own.plan');
      await tapKey(tester, 'own.save');
      await tapKey(tester, 'flex.close');
      expect(find.text('My press'), findsNothing);
    });

    testWidgets('a lift still to do is moved, not added; quick taps open one', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.start');
      await tapKey(tester, 'live.menu');
      await tapKey(tester, 'menu.add');
      await add(tester, 'pull-ups', 'pullups', taps: ['add.where.end']);
      await tapKey(tester, 'live.menu');
      await tapKey(tester, 'menu.add');
      await tester.enterText(find.byKey(const Key('add.search')), 'pullups');
      await tester.pumpAndSettle();
      expect(find.text('In the list'), findsOneWidget);
      final row = tester.getCenter(find.byKey(const Key('add.row.pullups')));
      await tester.tapAt(row);
      await tester.tapAt(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add.options')), findsOneWidget);
      expect(find.byKey(const Key('add.sets')), findsNothing);
      expect(find.text('MOVE PULLUPS'), findsOneWidget);
      await tapKey(tester, 'add.where.end');
      await tapKey(tester, 'add.confirm');
      expect(find.text('Pullups is already there.'), findsOneWidget);
      await tapKey(tester, 'live.pause');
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

    testWidgets('small phone, big text: taking off a kept lift fits', (
      tester,
    ) async {
      await pumpRoot(tester);
      tester.view.physicalSize = const Size(320, 580) * 2.625;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      await tapKey(tester, 'today.hero.add');
      await add(tester, 'pull-ups', 'pullups', taps: ['add.often.all']);
      await tapKey(tester, 'today.hero.shape');
      await tapKey(tester, 'today.hero.remove.pullups');
      await tapKey(tester, 'kept.today');
      expect(find.text('Pullups'), findsNothing);
      await pumpRoot(tester);
      expect(find.text('Pullups'), findsOneWidget);
    });

    testWidgets('"Stop adding it" also ends a wider choice under it', (
      tester,
    ) async {
      await pumpRoot(tester);
      for (final often in ['all', 'type', 'today']) {
        await tapKey(tester, 'today.hero.add');
        await add(tester, 'pull-ups', 'pullups', taps: ['add.often.$often']);
      }
      expect(find.text('just today'), findsOneWidget);
      await tapKey(tester, 'today.hero.shape');
      await tapKey(tester, 'today.hero.remove.pullups');
      expect(find.text('It is in every Push day now.'), findsOneWidget);
      await tapKey(tester, 'kept.stop');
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
        await tapKey(tester, 'today.hero.add');
        await tapKey(tester, 'add.show.mine');
        await tapKey(tester, 'add.own.custom-1');
        await tapKey(tester, 'own.remove');
        await tapKey(tester, 'flex.close');
        await tapKey(tester, 'today.hero.alt.pull');
        expect(find.text('Ring rows'), findsNothing);
      },
    );

    testWidgets('the lift he is on cannot be moved, and the app says so', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tapKey(tester, 'today.hero.add');
      await add(tester, 'pull-ups', 'pullups');
      await tapKey(tester, 'today.hero.start');
      await tapKey(tester, 'live.menu');
      await tapKey(tester, 'menu.add');
      await add(tester, 'pull-ups', 'pullups', taps: ['add.where.end']);
      expect(find.textContaining('is the lift you are on'), findsOneWidget);
      await pause(tester);
    });
  });
}
