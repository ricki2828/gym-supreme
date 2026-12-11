// The rest bar, its final-5 s pulse, the ±15 digit kick (M04) and the drawn
// plates under "Per side ..." (M05).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/plate_sleeve.dart';
import 'package:gym_supreme/widgets/rest_drain.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';

void main() {
  var skipped = 0;
  setUp(() => skipped = 0);
  // One instance: a fresh ThemeData per pump would animate the theme itself.
  final theme = gymLiveTheme();

  Widget host(LiveView view, {bool planner = false, bool still = false}) =>
      MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: LiveScreen(
          view: view,
          onReps: (_) {},
          onLoad: (_) {},
          onDone: () {},
          onRestDelta: (_) {},
          onSkipRest: () => skipped++,
          restPlanner: planner ? fakePlanner() : null,
        ),
      );

  Future<void> show(
    WidgetTester tester,
    LiveView view, {
    bool planner = false,
    bool still = false,
  }) async {
    phone(tester);
    await tester.pumpWidget(host(view, planner: planner, still: still));
  }

  LiveView rest(int left, [int total = 120]) =>
      liveView(restLeftS: left, restTotalS: total);

  final bar = find.byKey(const Key('rest.drain'));
  RestDrainPainter drain(WidgetTester tester) =>
      tester.widget<CustomPaint>(bar).painter! as RestDrainPainter;

  for (final planner in [false, true]) {
    final layout = planner ? 'planner' : 'classic';

    testWidgets('$layout: the bar shows the share of rest left and drains', (
      tester,
    ) async {
      await show(tester, rest(60), planner: planner);
      expect(bar, findsOneWidget);
      expect(drain(tester).fraction, closeTo(0.5, 1e-9));
      await show(tester, rest(59), planner: planner);
      await tester.pump(const Duration(milliseconds: 500));
      expect(drain(tester).fraction, closeTo(59.5 / 120, 1e-3));
      await tester.pumpAndSettle();
      expect(drain(tester).fraction, closeTo(59 / 120, 1e-9));
    });

    testWidgets('$layout: +15 kicks the digits right, -15 left', (
      tester,
    ) async {
      await show(tester, rest(60), planner: planner);
      final home = tester.getTopLeft(find.text('1:00')).dx;
      await show(tester, rest(75, 135), planner: planner);
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(find.text('1:15')).dx, greaterThan(home + 4));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('1:15')).dx, closeTo(home, 0.01));
      await show(tester, rest(60), planner: planner);
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.getTopLeft(find.text('1:00')).dx, lessThan(home - 4));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('SKIP REST answers on the same tap, mid-kick', (tester) async {
    await show(tester, rest(60));
    await show(tester, rest(75, 135));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.text('SKIP REST'));
    expect(skipped, 1);
    expect(bar, findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('the leading edge pulses only in the last 5 seconds', (
    tester,
  ) async {
    await show(tester, rest(31));
    await show(tester, rest(30));
    await tester.pump(const Duration(milliseconds: 100));
    expect(bar, findsOneWidget);
    expect(drain(tester).pulse, 0);
    await show(tester, rest(5));
    await tester.pump(const Duration(milliseconds: 100));
    expect(drain(tester).pulse, greaterThan(0));
    // One shot a second: it settles, so nothing loops.
    await tester.pumpAndSettle();
    expect(drain(tester).pulse, 0);
    await show(tester, rest(3));
    await tester.pumpAndSettle();
  });

  testWidgets('reduce motion: the bar steps, no pulse, no kick', (
    tester,
  ) async {
    await show(tester, rest(60), still: true);
    final home = tester.getTopLeft(find.text('1:00')).dx;
    await show(tester, rest(4), still: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(bar, findsOneWidget);
    expect(drain(tester).fraction, closeTo(4 / 120, 1e-9));
    expect(drain(tester).pulse, 0);
    expect(tester.getTopLeft(find.text('0:04')).dx, closeTo(home, 0.01));
    expect(tester.hasRunningAnimations, isFalse);
  });

  group('plates', () {
    final sleeve = find.byKey(const Key('plates.sleeve'));
    PlateSleevePainter plates(WidgetTester tester) =>
        tester.widget<CustomPaint>(sleeve).painter! as PlateSleevePainter;

    LiveView barbell(List<int>? g, {int? left, String? line}) => liveView(
      name: 'Barbell bench press',
      unit: LoadUnit.kg,
      loadG: 62500,
      targetLoadG: 62500,
      plateLine: line ?? 'Per side 20 + 1.25',
      platesG: g,
      restLeftS: left,
    );

    for (final (where, left, planner) in [
      ('set screen', null, false),
      ('rest screen', 60, false),
      ('rest planner', 60, true),
    ]) {
      testWidgets('$where: draws exactly the plates named', (tester) async {
        await show(
          tester,
          barbell([20000, 1250], left: left),
          planner: planner,
        );
        expect(sleeve, findsOneWidget);
        expect(plates(tester).platesG, [20000, 1250]);
        expect(plates(tester).t, 1);
        expect(find.text('Per side 20 + 1.25'), findsOneWidget);
      });
    }

    testWidgets('no exact load: the words, no drawing', (tester) async {
      const line = 'Can’t make it exactly. Nearest: 60 (20) or 65 (20 + 2.5)';
      await show(tester, barbell(null, line: line));
      expect(find.text(line), findsOneWidget);
      expect(sleeve, findsNothing);
    });

    testWidgets('a change slides plates on once, then settles', (tester) async {
      await show(tester, barbell([20000]));
      await show(tester, barbell([20000, 1250]));
      await tester.pump(const Duration(milliseconds: 100));
      expect(sleeve, findsOneWidget);
      expect(plates(tester).platesG, [20000, 1250]);
      expect(plates(tester).t, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(plates(tester).t, 1);
      // The same plates in a new list (every 1 s rebuild): nothing moves.
      await show(tester, barbell([20000, 1250]));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('a held stepper: no buzz or slide per repeat', (tester) async {
      var ticks = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') ticks++;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await show(tester, barbell([20000]));
      await show(tester, barbell([20000, 1250]));
      expect(ticks, 1);
      for (final g in [
        [20000, 2500],
        [20000, 5000],
        [20000, 10000],
      ]) {
        await tester.pump(const Duration(milliseconds: 120));
        await show(tester, barbell(g));
        await tester.pump();
        expect(plates(tester).platesG, g);
        expect(plates(tester).t, 1);
        expect(ticks, 1);
      }
      // Released: the next single change clanks again.
      await tester.pump(const Duration(milliseconds: 400));
      await show(tester, barbell([20000]));
      await tester.pump(const Duration(milliseconds: 100));
      expect(plates(tester).t, inExclusiveRange(0, 1));
      expect(ticks, 2);
      await tester.pumpAndSettle();
    });

    testWidgets('reduce motion: seated at once', (tester) async {
      await show(tester, barbell([20000]), still: true);
      await show(tester, barbell([20000, 1250]), still: true);
      await tester.pump(const Duration(milliseconds: 50));
      expect(sleeve, findsOneWidget);
      expect(plates(tester).t, 1);
    });
  });
}
