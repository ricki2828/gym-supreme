import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';

import '../screens/fixtures.dart';
import '../screens/session_summary_fixtures.dart';

/// Goldens for the dark session summary (mock_summary.png). The screen is
/// rendered straight from fixtures, so no feature flag is needed.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    SessionSummaryView view, {
    double textScale = 1.0,
  }) async {
    phone(tester, textScale: textScale);
    final home = SessionSummaryScreen(view: view, onDone: () {});
    Future<void> pump(double height) async {
      tester.view.physicalSize = Size(1081.5, height * 2.625);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: gymAppTheme(),
          home: home,
        ),
      );
      await tester.pumpAndSettle();
    }

    // Size the surface to the content so the whole stack sits above the
    // pinned button: grow by whatever the list still scrolls.
    var height = 900.0;
    for (var i = 0; i < 3; i++) {
      await pump(height);
      final list = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      // The list only guesses its length until its end is laid out.
      for (var j = 0; j < 5 && list.pixels < list.maxScrollExtent; j++) {
        list.jumpTo(list.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      final extent = list.maxScrollExtent;
      list.jumpTo(0);
      await tester.pumpAndSettle();
      if (extent < 1) break;
      height += extent.ceilToDouble() + 8;
    }
    await pump(height);
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets('full session', (t) => shot(t, 'summary_full', fullSummary));
  testWidgets(
    'first ever session',
    (t) => shot(t, 'summary_first_ever', firstEverSummary),
  );
  testWidgets(
    'nothing logged',
    (t) => shot(t, 'summary_nothing_logged', nothingLoggedSummary),
  );
  testWidgets(
    'short two-set session',
    (t) => shot(t, 'summary_short', shortSummary),
  );
  testWidgets(
    'timed only',
    (t) => shot(t, 'summary_timed_only', timedOnlySummary),
  );
  testWidgets(
    'six muscles with Other',
    (t) => shot(t, 'summary_six_muscles', sixMuscleSummary),
  );
  testWidgets(
    'history mode',
    (t) => shot(t, 'summary_history', historySummary),
  );
  testWidgets(
    'top set down',
    (t) => shot(t, 'summary_top_set_down', topSetDownSummary),
  );
  testWidgets(
    'text 2x',
    (t) => shot(t, 'summary_text_2x', fullSummary, textScale: 2.0),
  );
  testWidgets(
    'text 1.3x',
    (t) => shot(t, 'summary_text_1_3x', fullSummary, textScale: 1.3),
  );
}
