import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/picker_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';

import 'fixtures.dart';
import 'lift_stats_fixtures.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';
import 'progress_fixtures.dart' as pf;

/// The stats of a lift ahead of its first set: what the sheet says, and every
/// way in.
void main() {
  void screen(WidgetTester t, double w, double h, {double scale = 1}) {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }

  final opened = <String>[];
  setUp(opened.clear);

  Widget live(
    LiveView view, {
    bool stats = true,
    bool planner = false,
    bool other = false,
    bool later = false,
  }) => MaterialApp(
    theme: gymLiveTheme(),
    home: LiveScreen(
      zones: true,
      view: view,
      onReps: (_) {},
      onLoad: (_) {},
      onDone: () {},
      onPause: () {},
      onFinish: () {},
      onSwap: () {},
      onAddSet: () {},
      onOpenLog: () {}, // the phone's build has it
      onForm: () {}, // so does the Form button
      onSkipRest: () {},
      onRestDelta: (_) {},
      onRestPlanDelta: (_) {},
      onChangeOrder: () {},
      onPickNext: (_) {},
      onStats: stats ? opened.add : null,
      restNextStats: other,
      onDoLater: later ? () {} : null,
      restPlanner: planner ? fakePlanner() : null,
    ),
  );

  /// Buttons a screen reader announces but cannot press.
  List<String> dead(WidgetTester t) {
    final out = <String>[];
    void visit(SemanticsNode n) {
      final d = n.getSemanticsData();
      final f = d.flagsCollection;
      if (f.isButton &&
          f.isEnabled != Tristate.isFalse &&
          !d.hasAction(SemanticsAction.tap)) {
        out.add(d.label);
      }
      n.visitChildren((c) {
        visit(c);
        return true;
      });
    }

    var root = t.getSemantics(find.byType(MaterialApp));
    while (root.parent != null) {
      root = root.parent!;
    }
    visit(root);
    return out;
  }

  group('what it says before the first set', () {
    Future<void> pump(WidgetTester t, Widget sheet, {double scale = 1}) async {
      screen(t, 360, 800, scale: scale);
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: Scaffold(body: sheet),
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.text('TODAY'), findsNothing, reason: 'nothing done today');
    }

    testWidgets('never done', (t) async {
      await pump(t, aheadSheet(press, const []));
      expect(find.text('FIRST TIME'), findsOneWidget);
      expect(
        find.text('A trend starts after your 2nd session of this lift.'),
        findsOneWidget,
      );
      expect(find.textContaining('LAST TIME'), findsNothing);
      expect(find.textContaining('HEAVIEST'), findsNothing);
    });

    testWidgets('done once: the number and last time, no one-dot chart', (
      t,
    ) async {
      await pump(t, aheadSheet(press, pressWeeks(1)));
      expect(
        find.text('A trend needs 2 sessions with an est. 1RM.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('reststats.full.chart')), findsNothing);
      expect(find.textContaining('LAST TIME'), findsOneWidget);
      expect(find.text('10×18 kg'), findsOneWidget);
    });

    testWidgets('a trend, last time and the rep maxes', (t) async {
      await pump(t, aheadSheet(press, pressWeeks(5)));
      expect(find.byKey(const Key('reststats.full.chart')), findsOneWidget);
      expect(find.text('10×22 kg'), findsOneWidget);
      expect(find.textContaining('HEAVIEST FOR AT LEAST'), findsOneWidget);
      expect(find.textContaining('NEW BEST'), findsNothing);
    });

    testWidgets('only at another gym: the trend, and says so', (t) async {
      await pump(t, aheadSheet(press, pressWeeks(3, gym: 'g2')));
      expect(find.byKey(const Key('reststats.full.chart')), findsOneWidget);
      expect(find.text('Nothing to compare at this gym yet.'), findsOneWidget);
      expect(find.textContaining('LAST TIME'), findsNothing);
    });

    testWidgets('a stack only at another gym: no numbers from there', (
      t,
    ) async {
      await pump(
        t,
        aheadSheet(
          cable,
          [cableElsewhere()],
          name: 'Cable crossover',
          unit: LoadUnit.kg,
        ),
      );
      expect(find.text('Nothing to compare at this gym yet.'), findsOneWidget);
      expect(find.text('FIRST TIME'), findsNothing);
    });

    testWidgets('bodyweight: reps from last time, no est. 1RM', (t) async {
      await pump(
        t,
        aheadSheet(
          pushup,
          [pushups()],
          name: 'Push-ups',
          unit: LoadUnit.bodyweight,
        ),
      );
      expect(find.text('No est. 1RM for this lift.'), findsOneWidget);
      expect(find.text('14 reps'), findsOneWidget);
    });

    testWidgets('three sessions, one with an est. 1RM: no false count', (
      t,
    ) async {
      await pump(
        t,
        aheadSheet(press, [
          pf.workout('a', 12, [pf.set(press, 1, 12, 15)]),
          pf.workout('b', 8, [
            pf.set(press, 1, 18, 10),
            pf.set(press, 2, 18, 10),
          ]),
          pf.workout('c', 4, [pf.set(press, 1, 12, 15)]),
        ]),
      );
      expect(find.textContaining('1 session'), findsNothing);
      expect(find.textContaining('2nd session'), findsNothing);
      expect(find.text('15×12 kg'), findsOneWidget);
    });

    testWidgets('1.3x text fits', (t) async {
      await pump(t, aheadSheet(press, pressWeeks(5)), scale: 1.3);
    });
  });

  group('set screen', () {
    testWidgets('the last-time line opens the current lift', (t) async {
      screen(t, 412, 915);
      await t.pumpWidget(live(liveView(canSwap: true)));
      await t.tap(find.byKey(const Key('live.stats')));
      expect(opened, ['dumbbell-bench-press']);
    });

    testWidgets('NEXT opens the lift after it', (t) async {
      screen(t, 412, 915);
      await t.pumpWidget(live(liveView()));
      expect(find.text('NEXT · STATS'), findsOneWidget);
      await t.tap(find.byKey(const Key('live.next_stats')));
      expect(opened, ['incline-dumbbell-press']);
    });

    testWidgets('off: no way in, the old strip', (t) async {
      screen(t, 412, 915);
      await t.pumpWidget(live(liveView(), stats: false));
      expect(find.byKey(const Key('live.stats')), findsNothing);
      expect(find.byKey(const Key('live.next_stats')), findsNothing);
      expect(find.text('NEXT'), findsOneWidget);
    });

    testWidgets('a timed lift has no stats to open', (t) async {
      screen(t, 412, 915);
      const plank = PlanItem(
        exerciseId: 'plank',
        name: 'Plank',
        sets: 3,
        reps: 60,
        loadG: null,
        unit: LoadUnit.timed,
      );
      await t.pumpWidget(
        live(
          liveView(
            name: 'Plank',
            unit: LoadUnit.timed,
            loadG: null,
            queue: const [plank, plank],
          ),
        ),
      );
      expect(find.byKey(const Key('live.stats')), findsNothing);
      expect(find.byKey(const Key('live.next_stats')), findsNothing);
    });

    for (final (w, h, scale) in [
      (360.0, 640.0, 1.0),
      (360.0, 740.0, 1.3),
      (320.0, 580.0, 1.0),
      (320.0, 580.0, 1.3),
    ]) {
      testWidgets('DONE stays above NEXT at ${w}x$h, ${scale}x', (t) async {
        screen(t, w, h, scale: scale);
        await t.pumpWidget(live(liveView(canSwap: true)));
        expect(t.takeException(), isNull);
        // The strip starts 8 dp above its label.
        final strip =
            t.getRect(find.byKey(const Key('live.next_stats'))).top - 8;
        expect(
          t.getRect(find.byType(BigButton).first).bottom,
          lessThanOrEqualTo(strip),
        );
      });
    }
  });

  group('rest screen', () {
    testWidgets('at a change of lift, the lift to come', (t) async {
      screen(t, 412, 1400);
      await t.pumpWidget(
        live(
          liveView(restLeftS: 60, atExerciseEnd: true),
          planner: true,
          other: true,
        ),
      );
      await t.tap(find.byKey(const Key('rest.next_stats')));
      expect(opened, ['dumbbell-bench-press']);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('Stats, Edit, menu and order fit at 320 dp, ${scale}x', (
        t,
      ) async {
        screen(t, 320, 1600, scale: scale);
        await t.pumpWidget(
          live(
            liveView(restLeftS: 60),
            planner: true,
            other: true,
            later: true,
          ),
        );
        expect(t.takeException(), isNull);
        for (final k in [
          'rest.change_set',
          'rest.next_stats',
          'live.menu',
          'live.change_order',
        ]) {
          final r = t.getRect(find.byKey(Key(k)));
          expect(r.width, greaterThanOrEqualTo(72), reason: k);
          expect(r.height, greaterThanOrEqualTo(48), reason: k);
          expect(r.right, lessThanOrEqualTo(320), reason: k);
        }
      });
    }

    testWidgets('mid-lift the card is unchanged', (t) async {
      screen(t, 412, 1400);
      await t.pumpWidget(live(liveView(restLeftS: 60), planner: true));
      expect(find.byKey(const Key('rest.next_stats')), findsNothing);
    });
  });

  testWidgets('order sheet: a tap opens any lift, a drag still moves', (
    t,
  ) async {
    screen(t, 412, 915);
    final moves = <(int, int)>[];
    await t.pumpWidget(
      MaterialApp(
        theme: gymLiveTheme(),
        home: Scaffold(
          body: ReorderSheet(
            view: liveView(),
            onMove: (a, b) => moves.add((a, b)),
            onStats: opened.add,
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('plan.stats.3')));
    expect(opened, ['dumbbell-shoulder-press']);
    expect(moves, isEmpty);

    final g = await t.startGesture(
      t.getCenter(find.byKey(const Key('plan.handle.1'))),
    );
    await t.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, 6));
      await t.pump();
    }
    await g.up();
    await t.pumpAndSettle();
    expect(moves, isNotEmpty);
    expect(opened, hasLength(1), reason: 'a drag is not a tap');
  });

  testWidgets('Today: a planned lift opens; not while shaping', (t) async {
    screen(t, 412, 1400);
    Widget hero({required bool editing}) => MaterialApp(
      theme: gymAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: RotationHeroCard(
            type: WorkoutType.push,
            title: 'Push',
            dayLine: 'ROTATION · DAY 1 OF 3',
            muscleLine: 'Chest',
            plan: pushPlan,
            alternatives: const [],
            onStart: () => fail('looking must not start'),
            onAlternative: (_) {},
            onPickMuscles: () {},
            editing: editing,
            onToggleEdit: () {},
            onSwapItem: (_) {},
            onRemoveItem: (_) {},
            onStats: opened.add,
          ),
        ),
      ),
    );
    await t.pumpWidget(hero(editing: false));
    await t.tap(find.byKey(const Key('today.hero.stats.cable-fly')));
    expect(opened, ['cable-fly']);
    await t.pumpWidget(hero(editing: true));
    expect(find.byKey(const Key('today.hero.stats.cable-fly')), findsNothing);
  });

  testWidgets('muscle picker: a planned lift opens', (t) async {
    screen(t, 412, 1400);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: PickerScreen(
          gym: const GymView(id: 'g', name: 'Condo', kit: {}),
          days: const {},
          selected: const {'chest'},
          plan: pushPlan,
          onReorder: (_, _) {},
          onStart: () => fail('looking must not start'),
          onStats: opened.add,
        ),
      ),
    );
    await t.pumpAndSettle();
    final row = find.byKey(const Key('plan.stats.0'));
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    expect(opened, ['dumbbell-bench-press']);
  });

  testWidgets('every way in can be pressed by a screen reader', (t) async {
    final handle = t.ensureSemantics();
    screen(t, 412, 1400);
    for (final w in <Widget>[
      live(liveView(canSwap: true)),
      live(
        liveView(restLeftS: 60, atExerciseEnd: true),
        planner: true,
        other: true,
      ),
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(body: aheadSheet(press, pressWeeks(3))),
      ),
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: PlanList(items: pushPlan.items, onStats: opened.add),
        ),
      ),
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: PlanList(
            items: pushPlan.items,
            onStats: opened.add,
            moveMenu: true,
            onReorder: (_, _) {},
          ),
        ),
      ),
    ]) {
      await t.pumpWidget(w);
      expect(dead(t), isEmpty);
    }
    handle.dispose();
  });
}
