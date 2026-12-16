import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';

import '../screens/live_fixtures.dart';
import '../screens/planner_fixtures.dart';
import '../screens/rest_stats_fixtures.dart';
import '../support/dumbbell_art.dart';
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
    );
    await tester.pumpWidget(ledgerWrap(home, live: true));
    await loadDumbbell(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byWidget(card), findsOneWidget);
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
}
