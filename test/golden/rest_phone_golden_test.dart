import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';

import '../screens/live_fixtures.dart';
import '../screens/planner_fixtures.dart';
import '../screens/rest_stats_fixtures.dart';
import '../screens/rest_stats_full_test.dart' show statsFull;
import '../support/dumbbell_art.dart';
import 'ledger_fixture.dart';

/// The rest screen as the phone builds it (planner, zones, reststats) on a
/// 360 x 760 phone with its status and gesture bars, unscrolled: the next set
/// and the lighter-weight choice are above the bottom buttons.
void main() {
  Future<void> open(WidgetTester tester, LiveView v, {double? height}) async {
    ledgerPhone(tester, height: height ?? 760);
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 48);
    await tester.pumpWidget(
      ledgerWrap(
        LiveScreen(
          view: v,
          zones: true,
          onReps: (_) {},
          onLoad: (_) {},
          onRestDelta: (_) {},
          onSkipRest: () {},
          onChangeOrder: () {},
          onDoLater: () {},
          onPause: () {},
          onFinish: () {},
          onUndo: () {},
          onEasier: (_) {},
          restPlanner: fakePlanner(nextExerciseId: 'incline-db'),
          restStats: statsCard(statsNormal),
          restStatsFull: statsFull(statsNormal),
          onRestStatsOpen: (_) {},
        ),
        live: true,
      ),
    );
    await loadDumbbell(tester);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  final plain = liveView(
    restLeftS: 75,
    doneSets: 2,
    leftSets: 13,
    setRows: benchRows(),
  );

  void aboveTheFold(WidgetTester tester, List<String> keys) {
    final fold = tester.getTopLeft(find.byKey(const Key('reststats.plan'))).dy;
    for (final k in keys) {
      expect(
        tester.getBottomLeft(find.byKey(Key(k))).dy,
        lessThanOrEqualTo(fold),
        reason: '$k is in view without a scroll',
      );
    }
  }

  testWidgets('the next set is in view at 360x760', (tester) async {
    await open(tester, plain);
    aboveTheFold(tester, ['rest.up_next_set', 'rest.set_table']);
  });

  testWidgets('so is the lighter-weight choice', (tester) async {
    await open(tester, easierView());
    aboveTheFold(tester, [
      'rest.up_next_set',
      'rest.easier.reason',
      'rest.easier.use',
      'rest.easier.keep',
    ]);
  });

  for (final (name, view, height) in [
    ('rest_phone_360x760', plain, 760.0),
    ('rest_phone_easier_360x760', easierView(), 760.0),
    ('rest_phone_full', plain, 1500.0),
  ]) {
    testWidgets(name, (tester) async {
      await open(tester, view, height: height);
      await expectLater(
        find.byType(LiveScreen),
        matchesGoldenFile('goldens/$name.png'),
      );
    });
  }
}
