import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:supreme_ui/supreme_ui.dart';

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
    double height = 1300,
  }) async {
    phone(tester, textScale: textScale);
    // Tall like the mock, so the whole card stack is in the picture.
    tester.view.physicalSize = Size(1081.5, height * 2.625);
    final home = SessionSummaryScreen(view: view, onDone: () {});
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: runSoloTheme(),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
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
    'short two-set session',
    (t) => shot(t, 'summary_short', shortSummary),
  );
  testWidgets(
    'timed only',
    (t) => shot(t, 'summary_timed_only', timedOnlySummary),
  );
  testWidgets(
    'six muscles with Other',
    (t) => shot(t, 'summary_six_muscles', sixMuscleSummary, height: 1600),
  );
  testWidgets(
    'history mode',
    (t) => shot(t, 'summary_history', historySummary, height: 1400),
  );
  testWidgets(
    'text 1.3x',
    (t) =>
        shot(t, 'summary_text_1_3x', fullSummary, textScale: 1.3, height: 2000),
  );
}
