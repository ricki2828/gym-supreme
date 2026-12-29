import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/screens/view_models.dart' show WorkoutType;
import 'package:supreme_kit/supreme_kit.dart' show BestMoment, LaneIcons;

import '../support/lane_finder.dart';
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
      theme: gymAppTheme(),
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
    // The one best is the moment card's: no second card says it again.
    expect(find.byType(BestMoment), findsOneWidget);
    expect(find.text('Before: 10 × 22 kg each hand'), findsOneWidget);
    expect(find.text('PERSONAL BESTS'), findsNothing);
    expect(find.text('MORE BESTS'), findsNothing);
    expect(find.text('+6%'), findsOneWidget);
    expect(find.textContaining('e1RM 31.9 kg vs 30.2 kg'), findsOneWidget);
    expect(find.text('CHEST & FRONT DELTS'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    expect(find.textContaining('(you have 2)'), findsOneWidget);
  });

  testWidgets('two bests: one is the moment, the card lists the other', (
    t,
  ) async {
    await pump(t, sixMuscleSummary);
    expect(find.byType(BestMoment), findsOneWidget);
    expect(find.text('MORE BESTS'), findsOneWidget);
    expect(find.textContaining('Back squat ·'), findsNothing);
    expect(
      find.text('Dumbbell bench press · 10 × 24 kg each hand'),
      findsOneWidget,
    );
  });

  testWidgets('first-ever session shows honest empty states', (t) async {
    await pump(t, firstEverSummary);
    expect(find.textContaining('needs 3 timed rests'), findsOneWidget);
    expect(find.text('No new bests'), findsOneWidget);
    expect(find.text('No earlier sets of Bench in 90 days'), findsOneWidget);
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
      find.descendant(
        of: find.byKey(const Key('summary.done')),
        matching: find.text('BACK'),
      ),
      findsOneWidget,
    );
    await t.tap(find.byKey(const Key('summary.done')));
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

  testWidgets('trend empty states say why', (t) async {
    await pump(t, timedOnlySummary);
    expect(
      find.text('No load volume to compare yet (timed work)'),
      findsOneWidget,
    );
    expect(find.textContaining('you have'), findsNothing);
    await pump(t, untypedSummary);
    expect(find.text('Trends need a workout type'), findsOneWidget);
    expect(find.textContaining('session sessions'), findsNothing);
  });

  testWidgets('top-set empty states say why', (t) async {
    await pump(t, timedOnlySummary);
    expect(find.text('No loaded sets this session'), findsOneWidget);
    await pump(t, untypedSummary);
    expect(
      find.text('Bench: sets too high-rep to estimate a max'),
      findsOneWidget,
    );
    await pump(t, firstEverSummary);
    expect(find.text('No earlier sets of Bench in 90 days'), findsOneWidget);
    await pump(
      t,
      SessionSummaryView(
        type: WorkoutType.push,
        startedAt: DateTime(2026, 12, 1),
        gymName: 'Condo gym',
        durationS: 600,
        volumeKg: 900,
        setCount: 3,
        weeklyStreak: 0,
        verdict: 'A short session: 3 sets for your chest.',
        topSetLiftName: 'Bench',
        topSetMissing: SummaryTopSetMissing.noEarlierE1rm,
        trendMissing: SummaryTrendMissing.fewSessions,
      ),
    );
    expect(
      find.text('Bench: no earlier sets with a max to compare'),
      findsOneWidget,
    );
  });

  testWidgets('negative top set: down arrow, muted, signs consistent', (
    t,
  ) async {
    await pump(t, topSetDownSummary);
    expect(find.text('−5%'), findsOneWidget); // -4.5 rounds away from zero
    expect(laneIcon(LaneIcons.trendDown), findsOneWidget);
    expect(laneIcon(LaneIcons.trendUp), findsNothing);
    expect(find.textContaining('31.4 kg each hand'), findsOneWidget);
    expect(find.text('Volume 0% · Rest 0s'), findsOneWidget);
    expect(find.textContaining('+0'), findsNothing);
    await pump(t, fullSummary);
    expect(laneIcon(LaneIcons.trendUp), findsOneWidget);
  });

  testWidgets('Share shows only when wired, and taps', (t) async {
    await pump(t, fullSummary);
    expect(find.text('Share'), findsNothing);
    var shared = 0;
    phone(t);
    t.view.physicalSize = const Size(1081.5, 8000);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: SessionSummaryScreen(
          view: fullSummary,
          onDone: () {},
          onShare: () => shared++,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Share'));
    expect(shared, 1);
    expect(find.text('DONE'), findsOneWidget);
  });

  testWidgets('2x text does not overflow, header and streak chip included', (
    t,
  ) async {
    for (final v in [fullSummary, historySummary, sixMuscleSummary]) {
      await pump(t, v, textScale: 2.0);
      expect(t.takeException(), isNull);
      expect(find.text('6 WK STREAK'), findsOneWidget);
    }
  });

  testWidgets('2x text with Share + DONE does not overflow', (t) async {
    for (final v in [fullSummary, sixMuscleSummary]) {
      phone(t, textScale: 2.0);
      t.view.physicalSize = const Size(1081.5, 8000);
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: SessionSummaryScreen(view: v, onDone: () {}, onShare: () {}),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('DONE'), findsOneWidget);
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

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('time and volume keep a 20 dp gutter at ${scale}x', (t) async {
      await pump(t, fullSummary, textScale: scale);
      // As painted: the numerals scale down to their column.
      final time = t.getRect(find.text('48:12'));
      final volume = t.getRect(find.text('7,220'));
      expect(volume.left - time.right, greaterThanOrEqualTo(19.9));
    });
  }
}
