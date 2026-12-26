import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/swap_model.dart';
import 'package:gym_supreme/screens/swap_sheet.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';
import 'progress_fixtures.dart';
import 'swap_fixtures.dart';

/// Swapping a lift: what is offered, where each weight comes from, the sheet,
/// and the swap itself.
void main() {
  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late String here, hotel;

  setUp(() {
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: progressCatalog,
      store: store,
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      random: Random(3),
    );
    final dumbbells = [for (var kg = 2; kg <= 24; kg += 2) kg * 1000];
    final a = engine
        .gymFromPreset('condo', name: 'Condo gym')
        .withWeights('dumbbells', dumbbells);
    final b = engine.gymFromPreset('condo', name: 'Hotel gym');
    engine
      ..saveGym(a)
      ..saveGym(b);
    here = a.id;
    hotel = b.id;
  });

  eng.PlannedItem planned(String id, {int reps = 10, int? loadG = 18000}) {
    final e = progressCatalog.exercise(id)!;
    return eng.PlannedItem(
      exerciseId: id,
      name: e.name,
      unit: eng.LoadUnit.ea,
      sets: [
        for (var i = 0; i < 3; i++) eng.PlannedSet(loadG: loadG, reps: reps),
      ],
      repLo: 8,
      repHi: 12,
      restS: 90,
      reason: '',
      primary: e.primary,
    );
  }

  eng.SessionPlan plan() => eng.SessionPlan(
    gymId: here,
    typeId: 'push',
    muscles: const ['chest'],
    estimatedMinutes: 20,
    uncovered: const [],
    items: [
      planned('incline-dumbbell-press'),
      planned('arnold-dumbbell-press', loadG: 14000),
    ],
  );

  TypoGuard guard() =>
      TypoGuard(store: store, catalog: progressCatalog, nowMs: progressNow);

  SwapView swaps() => swapViewOf(
    engine: engine,
    catalog: progressCatalog,
    s: eng.Session.start(
      plan(),
      nowMs: progressNow,
      tzOffsetMin: 0,
      workoutUuid: 'live',
    ),
    index: 0,
    guard: guard(),
    nowMs: progressNow,
    tzOffsetMin: 0,
  );
  SwapOffer offer(String id) =>
      swaps().offers.firstWhere((o) => o.item.exerciseId == id);

  group('offers', () {
    test('full matches first; what is missed is named', () {
      final v = swaps();
      expect(v.gymName, 'Condo gym');
      expect(v.replacing.loadG, 18000);
      expect(v.targets.first, 'Chest');
      expect(v.targets, hasLength(3));
      expect(v.offers.take(3).map((o) => o.item.exerciseId), [
        'dumbbell-bench-press',
        'pushups',
        'standing-cable-chest-press',
      ]);
      for (final o in v.offers.take(3)) {
        expect(o.skips, isEmpty, reason: o.item.name);
      }
      final fly = offer('incline-dumbbell-flyes');
      expect(fly.skips, ['Triceps']);
      expect(fly.covers, hasLength(2));
      for (final o in v.offers) {
        expect({...o.covers, ...o.skips}, v.targets.toSet());
        expect(o.item.sets, hasLength(3), reason: 'the set count stays');
        expect(o.item.restS, 90, reason: 'the rest stays');
      }
      expect(offer('pushups').kit, 'No equipment');
      expect(offer('dumbbell-bench-press').kit, contains('Dumbbells'));
    });

    test('logged here: the engine\'s own next session, with its reason', () {
      store.upsertWorkout(
        workout('w', 3, [
          set('dumbbell-bench-press', 1, 22, 10),
          set('dumbbell-bench-press', 2, 22, 10),
          set('dumbbell-bench-press', 3, 22, 9),
        ], gym: here),
      );
      final o = offer('dumbbell-bench-press');
      expect(o.basis, SwapBasis.here);
      expect(o.estimate, isFalse);
      expect(o.load, '22 kg each hand');
      final next = engine.plannedAdd(
        gymId: here,
        exerciseId: 'dumbbell-bench-press',
      )!;
      expect(
        o.item.sets.map((s) => (s.loadG, s.reps)),
        next.item.sets.map((s) => (s.loadG, s.reps)),
      );
      expect(o.work, '3 × 10-11');
      expect(o.note, contains('10, 10, 9 reps at 22 kg on 23 Nov'));
      expect(o.item.loadFromStartingWeight, isFalse);
    });

    test('dumbbells logged elsewhere: down to a weight here, an estimate', () {
      store.upsertWorkout(
        workout('w', 3, [set('incline-dumbbell-flyes', 1, 15, 8)], gym: hotel),
      );
      final o = offer('incline-dumbbell-flyes');
      expect(o.basis, SwapBasis.elsewhere);
      expect(o.estimate, isTrue);
      expect(o.load, '14 kg each hand');
      expect(o.work, '3 × 8', reason: 'never more reps than he did');
      expect(
        o.note,
        'You did 8 × 15 kg each hand at Hotel gym on 23 Nov. The nearest '
        'weight here is 14 kg.',
      );
      expect(
        o.item.loadFromStartingWeight,
        isTrue,
        reason: 'the first set here is a cold start, as today',
      );
    });

    test('lighter than anything here: no weight rather than more', () {
      store.upsertWorkout(
        workout('w', 3, [set('incline-dumbbell-flyes', 1, 1, 8)], gym: hotel),
      );
      final o = offer('incline-dumbbell-flyes');
      expect(o.basis, SwapBasis.none);
      expect(o.load, isNull);
    });

    test('a machine weight from another gym is not used', () {
      store.upsertWorkout(
        workout('w', 3, [
          set('standing-cable-chest-press', 1, 40, 10),
        ], gym: hotel),
      );
      final o = offer('standing-cable-chest-press');
      expect(o.basis, SwapBasis.none);
      expect(o.load, isNull);
      expect(o.estimate, isFalse);
      expect(o.note, startsWith('No weight yet'));
    });

    test('a typed starting weight is an estimate', () {
      engine.setStartingWeight('incline-dumbbell-flyes', 12000);
      final o = offer('incline-dumbbell-flyes');
      expect(o.basis, SwapBasis.typed);
      expect(o.estimate, isTrue);
      expect(o.load, '12 kg each hand');
    });

    group('a likely typo gives no weight', () {
      /// A real session, then a newer one with 100 kg typed for 10 kg.
      Confirmation typoAt(String lift, String gym) {
        final slip = set(lift, 2, 100, 10);
        store
          ..upsertWorkout(workout('real', 10, [set(lift, 1, 14, 10)], gym: gym))
          ..upsertWorkout(
            workout('slip', 3, [set(lift, 1, 14, 10), slip], gym: gym),
          );
        return Confirmation(slip.setId, slip.loadG!, slip.reps!);
      }

      SwapOffer planner(String id) => swapOfferOf(
        engine: engine,
        catalog: progressCatalog,
        s: eng.Session.start(
          plan(),
          nowMs: progressNow,
          tzOffsetMin: 0,
          workoutUuid: 'live',
        ),
        replaceId: 'incline-dumbbell-press',
        newId: id,
        guard: guard(),
        nowMs: progressNow,
        tzOffsetMin: 0,
      )!;

      for (final (where, says) in [
        ('here', 'a set on 23 Nov is'),
        ('hotel', 'a set at Hotel gym on 23 Nov is'),
      ]) {
        test('$where, on the sheet and from the planner', () {
          const id = 'incline-dumbbell-flyes';
          // A typed weight must not step in quietly either.
          engine.setStartingWeight(id, 12000);
          final slip = typoAt(id, where == 'here' ? here : hotel);
          for (final o in [offer(id), planner(id)]) {
            expect((o.basis, o.load), (SwapBasis.held, null));
            expect(o.note, contains(says));
            expect(o.note, contains('Check it on Progress'));
            expect(o.said, 'no weight yet');
          }
          saveIgnored(store, [slip]);
          for (final o in [offer(id), planner(id)]) {
            expect((o.basis, o.load), (SwapBasis.held, null));
            expect(o.note, contains('you chose Ignore'));
          }
          saveIgnored(store, const []);
          saveConfirmed(store, [slip]);
          for (final o in [offer(id), planner(id)]) {
            expect(o.basis, isNot(SwapBasis.held));
            expect(o.load, isNotNull, reason: 'he said it is right');
          }
        });
      }
    });

    test('the planner\'s "Swap in" gives the same sets', () {
      store.upsertWorkout(
        workout('w', 3, [
          set('dumbbell-bench-press', 1, 22, 10),
          set('dumbbell-bench-press', 2, 22, 9),
        ], gym: here),
      );
      engine.setStartingWeight('incline-dumbbell-flyes', 12000);
      final s = eng.Session.start(
        plan(),
        nowMs: progressNow,
        tzOffsetMin: 0,
        workoutUuid: 'live',
      );
      for (final o in swaps().offers) {
        final p = swapOfferOf(
          engine: engine,
          catalog: progressCatalog,
          s: s,
          replaceId: 'incline-dumbbell-press',
          newId: o.item.exerciseId,
          guard: guard(),
          nowMs: progressNow,
          tzOffsetMin: 0,
        )!;
        expect((p.basis, p.said), (o.basis, o.said));
        expect(
          p.item.sets.map((x) => (x.loadG, x.reps)),
          o.item.sets.map((x) => (x.loadG, x.reps)),
          reason: o.item.name,
        );
        expect(p.item.restS, o.item.restS);
      }
    });

    test('never logged: no weight is made up from the replaced lift', () {
      for (final o in swaps().offers) {
        expect(o.load, isNull, reason: o.item.name);
        expect(o.estimate, isFalse);
      }
      expect(offer('pushups').basis, SwapBasis.bodyweight);
      expect(offer('pushups').work, '3 × 10');
    });
  });

  group('sheet', () {
    late List<SwapOffer> used;
    var cancelled = 0;
    Widget host(SwapView v) => MaterialApp(
      theme: gymAppTheme(),
      home: Scaffold(
        body: SwapSheet(view: v, onCancel: () => cancelled++, onUse: used.add),
      ),
    );
    setUp(() {
      used = [];
      cancelled = 0;
    });

    testWidgets('the best match is on; another can be picked', (tester) async {
      phone(tester);
      final sem = tester.ensureSemantics();
      final v = swapFixture();
      await tester.pumpWidget(host(v));
      expect(find.byKey(const Key('swap.offer.3')), findsNothing);
      await tester.tap(find.byKey(const Key('swap.use')));
      expect(used.single, same(v.offers.first));

      final second = find.byKey(const Key('swap.offer.1'));
      await tester.ensureVisible(second);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(second), isSemantics(isChecked: false));
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(second), isSemantics(isChecked: true));
      await tester.tap(find.byKey(const Key('swap.use')));
      expect(used.last, same(v.offers[1]));

      await tester.drag(
        find.byKey(const Key('swap.sheet')),
        const Offset(0, 3000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('swap.cancel')));
      expect(cancelled, 1);
      expect(used, hasLength(2));
      sem.dispose();
    });

    testWidgets('the rest are behind "Show more"', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(swapFixture()));
      final more = find.byKey(const Key('swap.more'));
      await tester.scrollUntilVisible(
        more,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Show 1 more'), findsOneWidget);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(more, findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('swap.offer.3')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    });

    testWidgets('only a guess is labelled Estimate', (tester) async {
      tester.view.physicalSize = const Size(400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(host(swapFixture()));
      Finder estimateIn(int i) => find.descendant(
        of: find.byKey(Key('swap.offer.$i')),
        matching: find.byKey(const Key('swap.estimate')),
      );
      expect(estimateIn(0), findsNothing);
      expect(estimateIn(1), findsOneWidget);
      expect(estimateIn(2), findsNothing);
    });

    testWidgets('nothing fits: says so, no button', (tester) async {
      phone(tester);
      final v = swapFixture();
      await tester.pumpWidget(
        host(
          SwapView(
            type: v.type,
            gymName: v.gymName,
            replacing: v.replacing,
            targets: v.targets,
            offers: const [],
          ),
        ),
      );
      expect(find.byKey(const Key('swap.empty')), findsOneWidget);
      expect(find.byKey(const Key('swap.use')), findsNothing);
      expect(find.byKey(const Key('swap.cancel')), findsOneWidget);
    });

    testWidgets('fits 320x580 at 1.3x', (tester) async {
      tester.view.physicalSize = const Size(320, 580);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(host(swapFixture()));
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('swap.more')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the lift that follows', () {
    for (final planner in [false, true]) {
      testWidgets('Swap on the rest screen, planner $planner', (tester) async {
        phone(tester);
        final asked = <String>[];
        Widget host(LiveView v) => MaterialApp(
          theme: gymLiveTheme(),
          home: LiveScreen(
            view: v,
            onRestDelta: (_) {},
            onSkipRest: () {},
            onFinish: () {},
            onSwapThen: asked.add,
            restPlanner: planner ? fakePlanner() : null,
          ),
        );
        await tester.pumpWidget(
          host(liveView(restLeftS: 60, canSwapThen: true)),
        );
        final button = find.byKey(const Key('rest.then.swap'));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        expect(asked, [pushPlan.items[1].exerciseId]);
        // A lift with a set logged cannot be swapped.
        await tester.pumpWidget(host(liveView(restLeftS: 60)));
        expect(button, findsNothing);
      });
    }

    test('it gets the plan he was shown; the lift on screen stays', () async {
      final c = LiveController(
        engine: engine,
        port: FlakyPort(),
        nowMs: () => progressNow,
        tzOffsetMin: 0,
        tick: const Duration(days: 1),
      );
      addTearDown(c.dispose);
      await c.start(plan());
      expect(c.view()!.canSwapThen, isTrue);
      final shown = planned('dumbbell-bench-press', reps: 8, loadG: 16000);
      expect(
        await c.swapIn(
          'arnold-dumbbell-press',
          'dumbbell-bench-press',
          item: shown,
        ),
        PlanResult.added,
      );
      final s = c.snapshot!;
      expect(s.exercises.map((e) => e.exerciseId), [
        'incline-dumbbell-press',
        'dumbbell-bench-press',
      ]);
      expect(s.current!.exercise, 0);
      expect(
        s.exercises[1].sets.map((x) => (x.targetLoadG, x.targetReps)),
        everyElement((16000, 8)),
      );
    });
  });
}
