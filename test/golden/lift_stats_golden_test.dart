import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:gym_supreme/widgets/lift_stats_sheet.dart';

import '../screens/fixtures.dart';
import '../screens/lift_stats_fixtures.dart';
import '../screens/live_fixtures.dart';
import '../screens/planner_fixtures.dart';
import '../screens/rest_stats_fixtures.dart' show statsBest, statsCard;
import '../support/dumbbell_art.dart';
import 'ledger_fixture.dart';

/// A lift's stats ahead of its first set (flag `reststats`): the ways in and
/// the sheet, drawn from the real engine.
void main() {
  LiveScreen setOne({LiveView? view, Widget? planner, Widget? stats}) =>
      LiveScreen(
        zones: true,
        view:
            view ??
            liveView(
              canSwap: true,
              leftSets: 15,
              rail: const [SetTile.current, SetTile.pending, SetTile.pending],
            ),
        onReps: (_) {},
        onLoad: (_) {},
        onDone: () {},
        onPause: () {},
        onFinish: () {},
        onSwap: () {},
        onAddSet: () {},
        onSkipSet: () {},
        onOpenLog: () {},
        onSkipRest: () {},
        onRestDelta: (_) {},
        onRestPlanDelta: (_) {},
        onChangeOrder: () {},
        onPickNext: (_) {},
        onStats: (_) {},
        restNextStats: planner != null,
        restPlanner: planner,
        restStats: stats,
      );

  Future<void> shot(
    WidgetTester t,
    String name,
    Widget home, {
    double scale = 1,
    double height = 800,
    double width = 360,
    void Function(BuildContext context)? open,
  }) async {
    ledgerPhone(t, textScale: scale, height: height, width: width);
    await t.pumpWidget(ledgerWrap(home, live: true));
    await loadDumbbell(t);
    await t.pumpAndSettle();
    if (open != null) {
      open(t.element(find.byWidget(home)));
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets('set 1', (t) => shot(t, 'liftstats_set_one', setOne()));
  testWidgets(
    'set 1, 1.3x',
    (t) => shot(t, 'liftstats_set_one_1_3x', setOne(), scale: 1.3),
  );
  testWidgets(
    'set 1, 320x580',
    (t) => shot(t, 'liftstats_set_one_320', setOne(), width: 320, height: 580),
  );
  testWidgets(
    'rest at a change of lift',
    (t) => shot(
      t,
      'liftstats_rest_next',
      setOne(
        view: liveView(
          restLeftS: 75,
          doneSets: 3,
          leftSets: 12,
          atExerciseEnd: true,
          name: 'Incline dumbbell press',
          queue: pushPlan.items.sublist(1),
          justDone: 'Dumbbell bench press · set 3 of 3',
        ),
        planner: fakePlanner(nextExerciseId: 'incline-dumbbell-press'),
        stats: statsCard(statsBest, named: true),
      ),
      height: 1000,
    ),
  );

  void sheet(
    BuildContext context,
    String lift,
    List<eng.WorkoutRecord> history,
    String name,
    LoadUnit unit,
  ) => unawaited(
    showLiftStatsSheet(
      context,
      nowMs: () => liftNow,
      tzOffsetMin: 0,
      view: () => (name: name, unit: unit, stats: aheadStats(lift, history)),
    ),
  );

  const bench = 'Dumbbell bench press';
  for (final (id, lift, name, unit, history, scale) in [
    ('trend', press, bench, LoadUnit.kgEach, pressWeeks(5), 1.0),
    ('trend_1_3x', press, bench, LoadUnit.kgEach, pressWeeks(5), 1.3),
    ('once', press, bench, LoadUnit.kgEach, pressWeeks(1), 1.0),
    ('first', press, bench, LoadUnit.kgEach, <eng.WorkoutRecord>[], 1.0),
    ('other_gym', press, bench, LoadUnit.kgEach, pressWeeks(4, gym: 'g2'), 1.0),
    ('bodyweight', pushup, 'Push-ups', LoadUnit.bodyweight, [pushups()], 1.0),
  ]) {
    testWidgets(
      'sheet: $id',
      (t) => shot(
        t,
        'liftstats_sheet_$id',
        setOne(),
        scale: scale,
        open: (c) => sheet(c, lift, history, name, unit),
      ),
    );
  }

  testWidgets(
    'order sheet',
    (t) => shot(
      t,
      'liftstats_order',
      setOne(),
      open: (c) => unawaited(
        showReorderSheet(
          c,
          listenable: ValueNotifier(0),
          view: liveView,
          onMove: (_, _) {},
          onStats: (_) {},
        ),
      ),
    ),
  );

  for (final scale in [1.0, 1.3]) {
    final name = 'liftstats_today${scale == 1 ? '' : '_1_3x'}';
    testWidgets(name, (t) async {
      ledgerPhone(t, textScale: scale, height: 900);
      await t.pumpWidget(
        ledgerWrap(
          Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                RotationHeroCard(
                  type: WorkoutType.push,
                  title: 'Push',
                  dayLine: 'ROTATION · DAY 1 OF 3',
                  muscleLine: 'Chest · Front delts · Triceps',
                  plan: pushPlan,
                  alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
                  onStart: () {},
                  onAlternative: (_) {},
                  onPickMuscles: () {},
                  minutes: 45,
                  onMinutes: (_) {},
                  onToggleEdit: () {},
                  onStats: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$name.png'),
      );
    });
  }
}
