import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'session_summary_fixtures.dart';

Future<void> pump(
  WidgetTester tester,
  SessionSummaryView view, {
  double textScale = 1.0,
  VoidCallback? onDone,
}) async {
  phone(tester, textScale: textScale);
  // Tall, so the lazy ListView builds every card.
  tester.view.physicalSize = const Size(1081.5, 8000);
  await tester.pumpWidget(
    MaterialApp(
      theme: runSoloTheme(),
      home: SessionSummaryScreen(view: view, onDone: onDone),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('full session shows every card with real numbers', (t) async {
    await pump(t, fullSummary);
    expect(find.text('PUSH, DONE'), findsOneWidget);
    expect(find.textContaining('PUSH · TUE 1 DEC · CONDO GYM'), findsOneWidget);
    expect(find.text('48:12'), findsOneWidget);
    expect(find.text('1:34'), findsOneWidget);
    expect(find.text('14 rests · rest timer as run'), findsOneWidget);
    expect(find.text('Dumbbell bench press · 10 × 24 kg ea'), findsOneWidget);
    expect(find.text('+6%'), findsOneWidget);
    expect(find.textContaining('e1RM 31.9 vs 30.2'), findsOneWidget);
    expect(find.text('CHEST & FRONT DELTS'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    expect(find.textContaining('(you have 2)'), findsOneWidget);
  });

  testWidgets('first-ever session shows honest empty states', (t) async {
    await pump(t, firstEverSummary);
    expect(find.textContaining('needs 3 timed rests'), findsOneWidget);
    expect(find.text('No new bests'), findsOneWidget);
    expect(
      find.textContaining('no earlier sets of Bench in 90 days'),
      findsOneWidget,
    );
    expect(find.text('TRENDS · STILL BUILDING'), findsOneWidget);
    expect(find.textContaining('(you have 0)'), findsOneWidget);
    // A real first session still has its muscle breakdown.
    expect(find.text('CHEST & TRICEPS'), findsOneWidget);
    expect(find.textContaining('MUSCLE BREAKDOWN'), findsOneWidget);
    expect(find.text('NOTHING LOGGED'), findsNothing);
  });

  testWidgets('no time-under-tension anywhere', (t) async {
    for (final v in [fullSummary, firstEverSummary, sixMuscleSummary]) {
      await pump(t, v);
      expect(
        find.textContaining(RegExp('under tension', caseSensitive: false)),
        findsNothing,
      );
    }
  });

  testWidgets('Other row absent with 3 or fewer muscles', (t) async {
    await pump(t, timedOnlySummary);
    expect(find.text('Other'), findsNothing);
    await pump(t, shortSummary);
    expect(find.text('Other'), findsNothing);
    await pump(t, sixMuscleSummary);
    expect(find.text('Other'), findsOneWidget);
  });

  testWidgets('history mode says Back and shows the date', (t) async {
    var back = 0;
    await pump(t, historySummary, onDone: () => back++);
    expect(find.text('PUSH'), findsOneWidget);
    expect(find.text('TUE 1 DEC 2026'), findsOneWidget);
    expect(find.text('DONE'), findsNothing);
    expect(
      find.descendant(of: find.byType(BigButton), matching: find.text('BACK')),
      findsOneWidget,
    );
    await t.tap(find.byType(BigButton));
    expect(back, 1);
  });

  testWidgets('nothing logged: dash for volume, no breakdown', (t) async {
    await pump(t, nothingLoggedSummary);
    expect(find.text('Nothing logged this session.'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0'), findsOneWidget, reason: 'sets');
    expect(find.text('NOTHING LOGGED'), findsOneWidget);
    expect(find.textContaining('MUSCLE BREAKDOWN'), findsNothing);
    await pump(t, timedOnlySummary);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0 kg'), findsNothing);
  });

  testWidgets('stats labels stay on one line at 1.3x', (t) async {
    await pump(t, fullSummary, textScale: 1.3);
    for (final l in ['TIME', 'VOLUME', 'SETS']) {
      final h = t.getSize(find.text(l)).height;
      expect(h, lessThan(30), reason: '$l wrapped');
    }
  });

  testWidgets('trends card shows once there is a trend', (t) async {
    await pump(t, sixMuscleSummary);
    expect(find.text('Volume −4% · Rest +12s'), findsOneWidget);
    expect(find.text('TRENDS · STILL BUILDING'), findsNothing);
  });

  testWidgets('1.3x text does not overflow', (t) async {
    for (final v in [fullSummary, firstEverSummary, sixMuscleSummary]) {
      await pump(t, v, textScale: 1.3);
      expect(t.takeException(), isNull);
    }
  });
}
