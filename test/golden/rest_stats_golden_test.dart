import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';

import '../screens/live_fixtures.dart';
import '../screens/planner_fixtures.dart';
import '../screens/rest_stats_fixtures.dart';
import '../support/dumbbell_art.dart';
import '../screens/rest_stats_full_test.dart' show statsFull;
import 'ledger_fixture.dart';

/// The rest screen with the trend card (flag `reststats`), planner layout.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget card, {
    double textScale = 1,
    double height = 1400,
    bool atExerciseEnd = false,
    Widget? full,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height);
    final home = LiveScreen(
      view: liveView(
        restLeftS: 75,
        doneSets: 5,
        leftSets: 10,
        atExerciseEnd: atExerciseEnd,
        justDone: 'Dumbbell bench press · set 2 of 3',
      ),
      onReps: (_) {},
      onLoad: (_) {},
      onRestDelta: (_) {},
      onSkipRest: () {},
      onChangeOrder: () {},
      onDoLater: () {},
      onPickNext: (_) {},
      onPause: () {},
      onFinish: () {},
      onUndo: () {},
      restPlanner: fakePlanner(nextExerciseId: 'incline-db'),
      restStats: card,
      restStatsFull: full,
      restStatsOpen: full != null,
      onRestStatsOpen: full == null ? null : (_) {},
    );
    await tester.pumpWidget(ledgerWrap(home, live: true));
    await loadDumbbell(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // On a short phone the card is under the next set: scroll to it.
    if (find.byWidget(full ?? card).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.byWidget(card),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byWidget(card));
      await tester.pumpAndSettle();
    }
    expect(find.byWidget(full ?? card), findsOneWidget);
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets(
    'trend',
    (t) => shot(t, 'reststats_trend', statsCard(statsNormal)),
  );
  testWidgets(
    'trend 1.3x',
    (t) => shot(
      t,
      'reststats_trend_1_3x',
      statsCard(statsNormal),
      textScale: 1.3,
      height: 1800,
    ),
  );
  testWidgets(
    'new best',
    (t) => shot(t, 'reststats_best', statsCard(statsBest)),
  );
  testWidgets(
    'new best 360x640',
    (t) => shot(t, 'reststats_best_360x640', statsCard(statsBest), height: 640),
  );
  testWidgets(
    'first time',
    (t) => shot(t, 'reststats_first', statsCard(statsFirst)),
  );
  testWidgets(
    'no estimate',
    (t) => shot(
      t,
      'reststats_no_estimate',
      statsCard(statsNoEstimate, name: 'Push-up', unit: LoadUnit.bodyweight),
    ),
  );
  testWidgets(
    'exercise change',
    (t) => shot(
      t,
      'reststats_boundary',
      statsCard(statsBest, named: true),
      atExerciseEnd: true,
    ),
  );

  for (final (name, stats, scale, height) in [
    ('reststats_full', statsNormal, 1.0, 800.0),
    ('reststats_full_best', statsBest, 1.0, 800.0),
    ('reststats_full_first', statsFirst, 1.0, 800.0),
    ('reststats_full_1_3x', statsBest, 1.3, 800.0),
    ('reststats_full_1_3x_tall', statsBest, 1.3, 1200.0),
    ('reststats_full_360x640', statsNormal, 1.0, 640.0),
  ]) {
    testWidgets(
      name,
      (t) => shot(
        t,
        name,
        statsCard(stats),
        full: statsFull(stats),
        textScale: scale,
        height: height,
      ),
    );
  }
}
