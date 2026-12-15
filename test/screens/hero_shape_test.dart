import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

/// F9: shape the plan on the Today hero before START. The flow tests need
/// GS_FEATURES with rotation (or `all`); the card tests run either way.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.GymEngine engine;
  late eng.MemoryStore store;
  late FlakyPort port;
  late GymDeps deps;
  late String gymId;

  setUp(() {
    now = DateTime.utc(2026, 12, 1, 1).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(5),
    );
    final g = engine.gymFromPreset('condo', name: 'Condo gym');
    engine.saveGym(g);
    gymId = g.id;
    port = FlakyPort();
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
    await tester.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await tester.pumpAndSettle();
  }

  eng.SessionPlan suggest(int minutes) => engine.suggest(
    gymId: gymId,
    muscleIds: eng.workoutType('push')!.muscles,
    typeId: 'push',
    minutes: minutes,
    seed: engine.counters().sessionsTotal + 1,
  );

  /// The lift names the hero shows, top to bottom.
  List<String> shown(WidgetTester t) => [
    for (final w in t.widgetList<Text>(
      find.descendant(
        of: find.byKey(const Key('today.hero.lifts')),
        matching: find.byType(Text),
      ),
    ))
      if (w.data != null &&
          !w.data!.contains('×') &&
          w.data != '+ Add exercise')
        w.data!,
  ];

  Future<void> leave(WidgetTester tester) async {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();
  }

  group('flow (rotation on)', () {
    final skip = !Features.rotation;

    testWidgets('30 / 45 / 60 min re-suggests with that budget', (
      tester,
    ) async {
      await pumpRoot(tester);
      for (final m in [30, 60, 45]) {
        await tester.ensureVisible(find.byKey(Key('today.hero.minutes.$m')));
        await tester.tap(find.byKey(Key('today.hero.minutes.$m')));
        await tester.pumpAndSettle();
        final want = suggest(m);
        expect(shown(tester), [
          for (final i in want.items) i.name,
        ], reason: '$m');
        expect(
          find.textContaining(
            '${want.items.length} '
            '${want.items.length == 1 ? 'lift' : 'lifts'} · '
            '${want.estimatedMinutes} min',
          ),
          findsOneWidget,
        );
      }
    }, skip: skip);

    testWidgets('Done shaping scrolls the hero back so START is on screen', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tester.tap(find.byKey(const Key('today.hero.shape')));
      await tester.pumpAndSettle();
      // Down to the bottom of the plate, where "Done shaping" is.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      final start = find.byKey(const Key('today.hero.start'));
      expect(
        tester.getRect(start).top,
        lessThan(0),
        reason: 'precondition: START has scrolled off the top',
      );
      final before = tester.getRect(start).top;
      final pill = tester.getRect(find.byKey(const Key('today.hero.shape')));
      await tester.tap(find.byKey(const Key('today.hero.shape')));
      await tester.pumpAndSettle();
      expect(
        find.text('Swap a lift'),
        findsOneWidget,
        reason:
            'Done shaping tapped? START top before $before, pill $pill, '
            'still editing: ${find.text('Done shaping').evaluate().length}',
      );
      final rect = tester.getRect(start);
      final h = tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(h));
    }, skip: skip);

    testWidgets('remove: the lift goes, the rest stay; START starts that', (
      tester,
    ) async {
      await pumpRoot(tester);
      final all = suggest(45).items;
      await tester.tap(find.byKey(const Key('today.hero.shape')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('today.hero.remove.${all[1].exerciseId}')),
      );
      await tester.pumpAndSettle();
      final want = [for (final i in all) i.name]..remove(all[1].name);
      expect(shown(tester), want);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      expect(find.byType(LiveScreen), findsOneWidget);
      final snap = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      expect([for (final e in snap.exercises) e.name], want);
      await leave(tester);
    }, skip: skip);

    testWidgets('swap picks an alternative in the same place', (tester) async {
      await pumpRoot(tester);
      final all = suggest(45).items;
      await tester.tap(find.byKey(const Key('today.hero.shape')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('today.hero.swap.${all[0].exerciseId}')));
      await tester.pumpAndSettle();
      expect(find.textContaining('SWAP '), findsOneWidget);
      final tile = find.byType(ListTile).first;
      final title = tester
          .widget<Text>(
            find.descendant(of: tile, matching: find.byType(Text)).first,
          )
          .data!;
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final names = shown(tester);
      expect(names.first, title);
      expect(names.contains(all[0].name), isFalse);
      expect(names.length, all.length);
      // Same set count as the lift it replaced.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      final snap = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      expect(snap.exercises.first.name, title);
      expect(snap.exercises.first.sets.length, all[0].sets.length);
      await leave(tester);
    }, skip: skip);

    testWidgets('+ Add exercise appends a lift of the type\'s muscles', (
      tester,
    ) async {
      await pumpRoot(tester);
      final all = suggest(45).items;
      await tester.tap(find.byKey(const Key('today.hero.shape')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('today.hero.add')));
      await tester.tap(find.byKey(const Key('today.hero.add')));
      await tester.pumpAndSettle();
      expect(find.text('ADD AN EXERCISE'), findsOneWidget);
      final tile = find.byType(ListTile).first;
      final title = tester
          .widget<Text>(
            find.descendant(of: tile, matching: find.byType(Text)).first,
          )
          .data!;
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(shown(tester), [for (final i in all) i.name, title]);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      final snap = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      expect(
        [for (final e in snap.exercises) e.name],
        [for (final i in all) i.name, title],
      );
      await leave(tester);
    }, skip: skip);

    testWidgets('a new budget or "Do Pull instead" drops his edits', (
      tester,
    ) async {
      await pumpRoot(tester);
      final all = suggest(45).items;
      await tester.tap(find.byKey(const Key('today.hero.shape')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('today.hero.remove.${all[1].exerciseId}')),
      );
      await tester.pumpAndSettle();
      expect(shown(tester).length, all.length - 1);
      await tester.ensureVisible(
        find.byKey(const Key('today.hero.minutes.60')),
      );
      await tester.tap(find.byKey(const Key('today.hero.minutes.60')));
      await tester.pumpAndSettle();
      expect(shown(tester), [for (final i in suggest(60).items) i.name]);
    }, skip: skip);

    testWidgets('START passes exactly the plan that is shown', (tester) async {
      await pumpRoot(tester);
      final want = [for (final i in suggest(30).items) i.name];
      await tester.ensureVisible(
        find.byKey(const Key('today.hero.minutes.30')),
      );
      await tester.tap(find.byKey(const Key('today.hero.minutes.30')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      final snap = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      expect([for (final e in snap.exercises) e.name], want);
      expect(jsonDecode(snap.encode())['type_id'], 'push');
      await leave(tester);
    }, skip: skip);

    testWidgets('starting weights set after the first-run pill reach START', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tester.ensureVisible(
        find.byKey(const Key('today.hero.minutes.45')),
      );
      await tester.tap(find.byKey(const Key('today.hero.minutes.45')));
      await tester.pumpAndSettle();
      // The hero is built cold: no starting weights yet.
      final cold = suggest(45);
      final lift = cold.items.firstWhere((i) => i.unit == eng.LoadUnit.kg);
      expect(lift.loadFromStartingWeight, isFalse);

      await tester.ensureVisible(
        find.byKey(const Key('today.hero.starting_weights')),
      );
      await tester.tap(find.byKey(const Key('today.hero.starting_weights')));
      await tester.pumpAndSettle();
      engine.setStartingWeight(lift.exerciseId, 33000);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      final warm = suggest(45).items
          .firstWhere((i) => i.exerciseId == lift.exerciseId);
      expect(warm.loadFromStartingWeight, isTrue);
      // The weight is snapped to what the gym can load (30 for 33 kg); a
      // stale cold-start plan would have no load at all.
      final want = warm.sets.first.loadG;
      expect(want, isNotNull);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      final snap = eng.SessionSnapshot.decode(
        (await port.readPendingJournal())!,
      );
      final ex = snap.exercises.firstWhere(
        (e) => e.exerciseId == lift.exerciseId,
      );
      // Nothing is logged yet: the started set carries the target load.
      expect(ex.sets.first.targetLoadG, want);
      expect(ex.sets.first.loadG, isNull);
      await leave(tester);
    }, skip: skip);

    testWidgets('a gym kit edit under the same id rebuilds the plan', (
      tester,
    ) async {
      phone(tester);
      final g1 = engine.gyms().single;
      Widget host(eng.Gym g) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RotationHero.maybe(
              deps: deps,
              gym: g,
              onStartPlan: (_) async {},
              onPickMuscles: () {},
            ),
          ),
        ),
      );
      await tester.pumpWidget(host(g1));
      await tester.pumpAndSettle();
      final before = shown(tester);
      // Drop the kit item that changes the plan.
      eng.Gym? g2;
      for (final id in g1.equipmentIds) {
        final g = g1.toggle(id);
        engine.saveGym(g);
        final names = [for (final i in suggest(45).items) i.name];
        if (names.join('|') != before.join('|')) {
          g2 = g;
          break;
        }
        engine.saveGym(g1);
      }
      expect(g2, isNotNull, reason: 'some kit item must matter');
      await tester.pumpWidget(host(g2!));
      await tester.pumpAndSettle();
      expect(shown(tester), [for (final i in suggest(45).items) i.name]);
      expect(shown(tester).join('|'), isNot(before.join('|')));
    }, skip: skip);
  });

  group('RotationHeroCard shaping controls', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      bool editing = false,
      SessionPlanView? plan,
      int? minutes = 45,
      bool controls = true,
      void Function(String)? onSwap,
      void Function(String)? onRemove,
      VoidCallback? onAdd,
      ValueChanged<int>? onMinutes,
      VoidCallback? onToggle,
      Size logical = const Size(412, 915),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = logical * 2.625;
      tester.view.devicePixelRatio = 2.625;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RotationHeroCard(
                type: WorkoutType.push,
                title: 'Push',
                dayLine: 'ROTATION · DAY 1 OF 3',
                muscleLine: 'Chest · Front delts · Triceps',
                plan: plan ?? pushPlan,
                alternatives: const [('pull', 'Pull')],
                onStart: () {},
                onAlternative: (_) {},
                onPickMuscles: () {},
                minutes: controls ? minutes : null,
                onMinutes: controls ? (onMinutes ?? (_) {}) : null,
                editing: editing,
                onToggleEdit: controls ? (onToggle ?? () {}) : null,
                onSwapItem: controls ? (onSwap ?? (_) {}) : null,
                onRemoveItem: controls ? (onRemove ?? (_) {}) : null,
                onAddItem: controls ? (onAdd ?? () {}) : null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('no callbacks: the plain hero', (tester) async {
      await pumpCard(tester, controls: false);
      expect(find.byKey(const Key('today.hero.shape')), findsNothing);
      expect(find.byKey(const Key('today.hero.minutes.30')), findsNothing);
    });

    testWidgets('not editing: chips and the pill, no row buttons', (
      tester,
    ) async {
      var picked = 0;
      await pumpCard(tester, onMinutes: (m) => picked = m);
      expect(find.text('Swap a lift'), findsOneWidget);
      expect(find.byKey(const Key('today.hero.add')), findsNothing);
      expect(
        find.byKey(Key('today.hero.swap.${pushPlan.items.first.exerciseId}')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('today.hero.minutes.60')));
      expect(picked, 60);
    });

    testWidgets('editing: swap and remove per row, add row, taps arrive', (
      tester,
    ) async {
      String? swapped, removed;
      var added = 0;
      await pumpCard(
        tester,
        editing: true,
        onSwap: (id) => swapped = id,
        onRemove: (id) => removed = id,
        onAdd: () => added++,
      );
      expect(find.text('Done shaping'), findsOneWidget);
      final first = pushPlan.items.first.exerciseId;
      await tester.tap(find.byKey(Key('today.hero.swap.$first')));
      await tester.tap(find.byKey(Key('today.hero.remove.$first')));
      await tester.ensureVisible(find.byKey(const Key('today.hero.add')));
      await tester.tap(find.byKey(const Key('today.hero.add')));
      expect([swapped, removed, added], [first, first, 1]);
    });

    testWidgets('the last lift cannot be removed', (tester) async {
      var removed = 0;
      await pumpCard(
        tester,
        editing: true,
        plan: SessionPlanView(
          type: WorkoutType.push,
          minutes: 15,
          items: [pushPlan.items.first],
        ),
        onRemove: (_) => removed++,
      );
      await tester.tap(
        find.byKey(Key('today.hero.remove.${pushPlan.items.first.exerciseId}')),
        warnIfMissed: false,
      );
      expect(removed, 0);
    });

    for (final c in [
      (const Size(320, 580), 1.3, '320x580 at 1.3x'),
      (const Size(412, 915), 1.3, '1.3x'),
    ]) {
      testWidgets('editing at ${c.$3}: no overflow, controls reachable', (
        tester,
      ) async {
        await pumpCard(tester, editing: true, logical: c.$1, textScale: c.$2);
        expect(tester.takeException(), isNull);
        for (final k in [
          'today.hero.shape',
          'today.hero.minutes.30',
          'today.hero.add',
        ]) {
          final f = find.byKey(Key(k));
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          expect(tester.getRect(f).right, lessThanOrEqualTo(c.$1.width));
        }
      });
    }
  });
}
