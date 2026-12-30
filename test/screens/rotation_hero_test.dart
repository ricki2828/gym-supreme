import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/picker_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/starting_weights_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'progress_fixtures.dart' as pf;

/// F1: Today leads with the rotation's next workout. The flow tests need
/// `--dart-define=GS_FEATURES=all` (CI runs the suite both ways); the card
/// widget tests run either way.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.GymEngine engine;
  late eng.MemoryStore store;
  late GymDeps deps;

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
    engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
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

  Future<void> pumpRoot(WidgetTester tester, {double textScale = 1}) async {
    phone(tester, textScale: textScale);
    await tester.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await tester.pumpAndSettle();
  }

  testWidgets('every lift has the same two lines: name, then EA', (t) async {
    phone(t);
    final sem = t.ensureSemantics();
    final lifts = [
      for (final i in pushPlan.items)
        if (i.unit != LoadUnit.timed) i,
    ];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RotationHeroCard(
              type: WorkoutType.push,
              title: 'Push',
              dayLine: 'ROTATION · DAY 1 OF 3',
              muscleLine: 'Chest',
              plan: pushPlan,
              alternatives: const [],
              onStart: () {},
              onAlternative: (_) {},
              onPickMuscles: () {},
              onStats: (_) {},
            ),
          ),
        ),
      ),
    );
    final heights = {
      for (final i in lifts)
        t
            .getSize(find.byKey(Key('today.hero.stats.${i.exerciseId}')))
            .height
            .round(),
    };
    // The first row has no 1 dp rule above it.
    expect(heights.reduce(max) - heights.reduce(min), lessThanOrEqualTo(1));
    // Two lines: what to do stands under the name.
    final cable = lifts.firstWhere((i) => i.unit == LoadUnit.kg);
    final row = find.byKey(Key('today.hero.stats.${cable.exerciseId}'));
    final name = t.getRect(
      find.descendant(of: row, matching: find.text(cable.name)),
    );
    final work = t.getRect(
      find.descendant(of: row, matching: find.textContaining('KG')),
    );
    expect(work.top, greaterThanOrEqualTo(name.bottom));
    expect(work.left, moreOrLessEquals(name.left, epsilon: 0.5));
    expect(find.text('3 × 10 · 22 KG EA'), findsOneWidget);
    expect(find.textContaining('EACH HAND'), findsNothing);
    // Read out in full.
    expect(
      find.bySemanticsLabel(RegExp('22 kg each hand. See stats')),
      findsOneWidget,
    );
    sem.dispose();
  });

  testWidgets('while shaping, a lift is still read out as "each hand"', (
    t,
  ) async {
    phone(t);
    final sem = t.ensureSemantics();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RotationHeroCard(
              type: WorkoutType.push,
              title: 'Push',
              dayLine: 'ROTATION · DAY 1 OF 3',
              muscleLine: 'Chest',
              plan: pushPlan,
              alternatives: const [],
              onStart: () {},
              onAlternative: (_) {},
              onPickMuscles: () {},
              editing: true,
              onToggleEdit: () {},
              onSwapItem: (_) {},
              onRemoveItem: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('3 × 10 · 22 KG EA'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('3 × 10 · 22 kg each hand')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'KG EA\b')), findsNothing);
    sem.dispose();
  });

  group('hero warning line', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      String? warning,
      VoidCallback? onAccept,
    }) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RotationHeroCard(
                type: WorkoutType.push,
                title: 'Push',
                dayLine: 'ROTATION · DAY 1 OF 3',
                muscleLine: 'Chest',
                plan: pushPlan,
                alternatives: const [('pull', 'Pull')],
                onStart: () {},
                onAlternative: (_) {},
                onPickMuscles: () {},
                warning: warning,
                onWarningAccept: onAccept,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('no warning: no line', (tester) async {
      await pumpCard(tester);
      expect(find.byKey(const Key('today.hero.warning')), findsNothing);
    });

    testWidgets('warning line shows and its tap arrives', (tester) async {
      var taps = 0;
      await pumpCard(
        tester,
        warning: 'Chest trained yesterday — do Pull instead?',
        onAccept: () => taps++,
      );
      expect(
        find.text('Chest trained yesterday — do Pull instead?'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('today.hero.warning')));
      expect(taps, 1);
    });
  });

  group('flag on', () {
    final skip = !Features.rotation; // needs GS_FEATURES=rotation|all

    testWidgets('Today shows the next type with the planned lifts', (
      tester,
    ) async {
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.hero')), findsOneWidget);
      expect(find.text('PUSH DAY'), findsOneWidget);
      expect(find.text('START PUSH'), findsOneWidget);
      final plan = engine.suggest(
        gymId: engine.gyms().single.id,
        muscleIds: eng.workoutType('push')!.muscles,
        typeId: 'push',
        minutes: 45,
        seed: engine.counters().sessionsTotal + 1,
      );
      expect(plan.items, isNotEmpty);
      for (final i in plan.items) {
        expect(find.text(i.name), findsWidgets);
      }
      expect(find.text('LIGHT SOMETHING UP'), findsNothing);
    }, skip: skip);

    /// A finished push workout [ago] before now.
    void pushed(Duration ago) {
      final at = now - ago.inMilliseconds;
      store.upsertWorkout(
        eng.WorkoutRecord(
          uuid: 'p',
          gymId: engine.gyms().single.id,
          typeId: 'push',
          startedAtMs: at - 3600000,
          endedAtMs: at,
          tzOffsetMin: 480,
          sets: [
            for (var i = 1; i <= 3; i++)
              pf.set('barbell-bench-press-medium-grip', i, 40, 8),
          ],
        ),
      );
    }

    testWidgets('a rested type says when it was last trained', (tester) async {
      pushed(const Duration(days: 5));
      await pumpRoot(tester);
      expect(find.text('Rested: last trained 5 days ago.'), findsOneWidget);
    }, skip: skip);

    testWidgets('a resting type: the warning, no ready line', (tester) async {
      pushed(const Duration(hours: 20));
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.hero.warning')), findsOneWidget);
      expect(find.byKey(const Key('today.hero.ready')), findsNothing);
    }, skip: skip);

    /// Progress states the same day Today offers.
    Future<void> openProgress(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Progress'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Engine next: Today and Progress both say Engine', (
      tester,
    ) async {
      progressRunner = buildProgressInline;
      addTearDown(() => progressRunner = (i) => compute(buildProgressFrom, i));
      c2.saveRotation(store, c2.Rotation(const ['engine', 'push']));
      pushed(const Duration(days: 5));
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.hero')), findsNothing);
      expect(find.text('READY FOR ENGINE'), findsOneWidget);
      await openProgress(tester);
      expect(find.text('READY FOR ENGINE'), findsOneWidget);
    }, skip: skip);

    testWidgets('push resting: Progress names the day Today suggests', (
      tester,
    ) async {
      progressRunner = buildProgressInline;
      addTearDown(() => progressRunner = (i) => compute(buildProgressFrom, i));
      pushed(const Duration(hours: 20));
      await pumpRoot(tester);
      expect(find.textContaining('do Pull instead?'), findsOneWidget);
      await openProgress(tester);
      expect(find.text('READY FOR PULL'), findsOneWidget);
    }, skip: skip);

    testWidgets('a date ahead of the clock: no "0 days ago"', (tester) async {
      pushed(const Duration(days: -2));
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.hero')), findsOneWidget);
      expect(find.textContaining('0 days ago'), findsNothing);
    }, skip: skip);

    testWidgets('START goes straight to the live screen', (tester) async {
      await pumpRoot(tester);
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      expect(find.byType(LiveScreen), findsOneWidget);
      expect(find.byType(PickerScreen), findsNothing);
      // Leave via Pause: disposes the live 1 s ticker (no pending timer).
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    }, skip: skip);

    testWidgets('a double tap on START starts once', (tester) async {
      await pumpRoot(tester);
      final start = find.byKey(const Key('today.hero.start'));
      await tester.tap(start);
      await tester.tap(start, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(LiveScreen), findsOneWidget);
      expect(find.textContaining('still waiting to be saved'), findsNothing);
      // Leave via Pause: disposes the live 1 s ticker (no pending timer).
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    }, skip: skip);

    testWidgets('no lifts for the next type: old Today, chip included', (
      tester,
    ) async {
      // Engine has no muscles, so nothing to propose for it.
      c2.saveRotation(store, c2.Rotation(const ['engine']));
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.hero')), findsNothing);
      expect(find.text('LIGHT SOMETHING UP'), findsOneWidget);
      expect(find.text('Condo gym'), findsOneWidget);
    }, skip: skip);

    testWidgets('Do Pull instead swaps the card; the pointer stays', (
      tester,
    ) async {
      await pumpRoot(tester);
      await tester.ensureVisible(find.byKey(const Key('today.hero.alt.pull')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.alt.pull')));
      await tester.pumpAndSettle();
      expect(find.text('PULL DAY'), findsOneWidget);
      expect(find.text('START PULL'), findsOneWidget);
      expect(c2.loadRotation(store).nextId, 'push', reason: 'not skipped');
      await tester.ensureVisible(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      expect(find.byType(LiveScreen), findsOneWidget);
      // Leave via Pause: disposes the live 1 s ticker (no pending timer).
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    }, skip: skip);

    testWidgets('first run: Set starting weights is in the hero card', (
      tester,
    ) async {
      await pumpRoot(tester);
      final pill = find.byKey(const Key('today.hero.starting_weights'));
      expect(pill, findsOneWidget);
      await tester.ensureVisible(pill);
      await tester.pumpAndSettle();
      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(find.byType(StartingWeightsScreen), findsOneWidget);
    }, skip: skip);

    testWidgets('with starting weights set the pill is gone', (tester) async {
      final lift = engine.startingWeightLifts(gymId: engine.gyms().single.id);
      engine.setStartingWeight(lift.first.exerciseId, 20000);
      await pumpRoot(tester);
      expect(
        find.byKey(const Key('today.hero.starting_weights')),
        findsNothing,
      );
    }, skip: skip);

    testWidgets('Pick muscles opens the picker', (tester) async {
      await pumpRoot(tester);
      // The shaping controls pushed this card down: scroll it into reach.
      await tester.ensureVisible(find.byKey(const Key('today.hero.pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.pick')));
      await tester.pumpAndSettle();
      expect(find.byType(PickerScreen), findsOneWidget);
    }, skip: skip);

    testWidgets('an empty rotation keeps the old button', (tester) async {
      c2.saveRotation(store, c2.Rotation(const []));
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.hero')), findsNothing);
      expect(find.text('LIGHT SOMETHING UP'), findsOneWidget);
    }, skip: skip);

    for (final scale in [1.3]) {
      testWidgets('START is on screen at 320x580 and ${scale}x text', (
        tester,
      ) async {
        phone(tester, textScale: scale);
        tester.view.physicalSize = const Size(320 * 2.625, 580 * 2.625);
        await tester.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final start = find.byKey(const Key('today.hero.start'));
        expect(start, findsOneWidget);
        // The page scrolls; START is reachable and tappable.
        await tester.ensureVisible(start);
        await tester.pumpAndSettle();
        final r = tester.getRect(start);
        expect(r.bottom, lessThanOrEqualTo(580));
        expect(r.top, greaterThanOrEqualTo(0));
      }, skip: skip);
    }
  });

  testWidgets('flag off: Today is unchanged', (tester) async {
    await pumpRoot(tester);
    expect(find.byKey(const Key('today.hero')), findsNothing);
    expect(find.text('LIGHT SOMETHING UP'), findsOneWidget);
  }, skip: Features.rotation); // only meaningful with the flag off

  group('RotationHeroCard', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required Size logical,
      double textScale = 1,
      void Function(String)? onAlt,
      VoidCallback? onStart,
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
                plan: pushPlan,
                alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
                onStart: onStart ?? () {},
                onAlternative: onAlt ?? (_) {},
                onPickMuscles: () {},
                onRotation: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('1.3x text on a 320x580 phone: no overflow, START reachable', (
      tester,
    ) async {
      await pumpCard(tester, logical: const Size(320, 580), textScale: 1.3);
      expect(tester.takeException(), isNull);
      final start = find.byKey(const Key('today.hero.start'));
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      expect(tester.getRect(start).bottom, lessThanOrEqualTo(580));
    });

    testWidgets('taps: START and Do Legs instead', (tester) async {
      var started = 0;
      String? alt;
      await pumpCard(
        tester,
        logical: const Size(412, 915),
        onStart: () => started++,
        onAlt: (id) => alt = id,
      );
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.tap(find.byKey(const Key('today.hero.alt.legs')));
      expect(started, 1);
      expect(alt, 'legs');
      expect(find.text('5 lifts · 45 min'), findsNothing);
      expect(find.textContaining('lifts · 45 min'), findsOneWidget);
    });
  });
}
