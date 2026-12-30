import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';
import 'package:supreme_kit/supreme_kit.dart' show SetPip;

import 'live_fixtures.dart';

/// F4: the set screen in zones (Features.zones, passed as `zones: true`).
void main() {
  var paused = 0;
  var finished = 0;
  var discarded = 0;
  var later = 0;
  var order = 0;
  var timer = 0;
  final rest = <int>[];

  /// The rest the "controller" holds: a tap moves it and the screen rebuilds.
  var restS = 90;
  void Function()? rebuild;

  Widget host({
    LiveView? view,
    bool timers = false,
    bool zones = true,
    bool swap = true,
    VoidCallback? onLog,
    int? logCount,
  }) => MaterialApp(
    theme: gymLiveTheme(),
    home: StatefulBuilder(
      builder: (context, set) {
        rebuild = () => set(() {});
        return LiveScreen(
          zones: zones,
          onOpenLog: onLog,
          view:
              view ??
              liveView(
                canSwap: swap,
                doneSets: logCount ?? 2,
                leftSets: 6,
                restS: restS,
              ),
          onReps: (_) {},
          onLoad: (_) {},
          onDone: () {},
          onPause: () => paused++,
          onFinish: () => finished++,
          onDiscard: () => discarded++,
          onDoLater: () => later++,
          onChangeOrder: () => order++,
          onSwap: () {},
          onAddSet: () {},
          onRestPlanDelta: (d) {
            rest.add(d);
            restS = (restS + d).clamp(0, 600);
            rebuild?.call();
          },
          onAddTimer: timers ? () => timer++ : null,
          onForm: () {},
        );
      },
    ),
  );

  void screen(WidgetTester t, double w, double h, {double scale = 1.0}) {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }

  setUp(() {
    paused = finished = discarded = later = order = timer = 0;
    restS = 90;
    rest.clear();
  });

  Future<void> menu(WidgetTester t, String key) async {
    await t.tap(find.byKey(const Key('live.menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }

  for (final c in [
    (320.0, 580.0, 1.0, '320x580'),
    (360.0, 740.0, 1.3, '1.3x text'),
    (320.0, 580.0, 1.3, '320x580 at 1.3x'),
  ]) {
    testWidgets('${c.$4}: DONE is fully on screen above the NEXT strip', (
      tester,
    ) async {
      screen(tester, c.$1, c.$2, scale: c.$3);
      await tester.pumpWidget(host());
      final done = tester.getRect(find.text('DONE'));
      final nextTop = tester.getTopLeft(find.text('NEXT')).dy;
      expect(done.top, greaterThanOrEqualTo(0));
      expect(done.bottom, lessThanOrEqualTo(nextTop));
      // And tappable: its button, not just its label, is inside the stage.
      final button = tester.getRect(find.byType(BigButton).first);
      expect(button.bottom, lessThanOrEqualTo(nextTop));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the set strip is a slim bar; the classic one is numbered', (
    tester,
  ) async {
    screen(tester, 360, 800);
    await tester.pumpWidget(host());
    for (final e in find.byType(SetPip, skipOffstage: false).evaluate()) {
      expect(e.size!.height, SetPip.slimHeight);
    }
    expect(find.byType(SetPip, skipOffstage: false), findsWidgets);
    await tester.pumpWidget(host(zones: false));
    expect(tester.getSize(find.byType(SetPip).first).height, greaterThan(40));
  });

  testWidgets('no pinned Finish bar; Finish asks, from the menu', (
    tester,
  ) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host());
    expect(find.text('Finish workout'), findsNothing);
    expect(find.byKey(const Key('live.finish')), findsNothing);
    await menu(tester, 'live.finish');
    expect(find.text('Finish this workout?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('finish.confirm')));
    await tester.pumpAndSettle();
    expect(finished, 1);
  });

  testWidgets('the menu: Pause, Do later, Discard; Add timer only if offered', (
    tester,
  ) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host());
    await tester.tap(find.byKey(const Key('live.menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu.timer')), findsNothing);
    await tester.tapAt(const Offset(5, 400)); // close
    await tester.pumpAndSettle();
    await menu(tester, 'menu.pause');
    await menu(tester, 'live.do_later');
    expect([paused, later], [1, 1]);

    await tester.pumpWidget(host(timers: true));
    await menu(tester, 'menu.timer');
    expect(timer, 1);

    await menu(tester, 'live.discard');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(discarded, 0, reason: 'asks first');
  });

  testWidgets('the back chevron pauses; keys stay reachable', (tester) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host());
    await tester.tap(find.byKey(const Key('live.pause')));
    expect(paused, 1);
    expect(find.text('LIFT 1/5 · SET 3/3'), findsOneWidget);
  });

  testWidgets('Rest pill opens a -15 / +15 sheet and reports the change', (
    tester,
  ) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host());
    expect(find.textContaining('Rest 1:30'), findsOneWidget);
    expect(find.text('THEN REST 1:30'), findsNothing, reason: 'tall card gone');
    await tester.tap(find.byKey(const Key('live.rest')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rest.sheet.value')), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('15 seconds more rest'));
    await tester.pumpAndSettle();
    expect(rest, [15]);
    expect(
      tester.widget<Text>(find.byKey(const Key('rest.sheet.value'))).data,
      '1:45',
    );
    await tester.tap(find.bySemanticsLabel('15 seconds less rest'));
    await tester.tap(find.bySemanticsLabel('15 seconds less rest'));
    await tester.pumpAndSettle();
    expect(rest, [15, -15, -15]);
  });

  testWidgets('NEXT strip names the next lift and opens the order sheet', (
    tester,
  ) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host());
    expect(find.byKey(const Key('live.up_next')), findsOneWidget);
    expect(find.text('Order · 4 left'), findsOneWidget);
    await tester.tap(find.byKey(const Key('live.change_order')));
    expect(order, 1);
    // The clipped inline list is gone.
    expect(find.byType(PlanList), findsNothing);
    expect(find.textContaining('HOLD A ROW TO DRAG'), findsNothing);
  });

  testWidgets('stage: Swap, last time, THIS SET group, DONE', (tester) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host());
    expect(find.byKey(const Key('live.swap')), findsOneWidget);
    expect(find.text('THIS SET'), findsOneWidget);
    expect(find.bySemanticsLabel('More reps'), findsOneWidget);
    expect(find.bySemanticsLabel('More kilograms'), findsOneWidget);
    expect(
      find.text('Last time 3 sets · 10 × 22 kg each hand'),
      findsOneWidget,
    );
    expect(find.text('DONE'), findsOneWidget);
    await tester.pumpWidget(host(swap: false));
    expect(find.byKey(const Key('live.swap')), findsNothing);
  });

  testWidgets('zones off: the classic layout, Finish in the menu', (
    tester,
  ) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host(zones: false));
    expect(find.byKey(const Key('live.finish')), findsNothing);
    await menu(tester, 'live.finish');
    expect(find.byKey(const Key('finish.confirm')), findsOneWidget);
    expect(find.text('THIS SET'), findsNothing);
  });

  testWidgets('LOG pill (F3 slot): shown with a callback, hidden without', (
    tester,
  ) async {
    screen(tester, 412, 915);
    await tester.pumpWidget(host());
    expect(find.byKey(const Key('live.log')), findsNothing);
    var opened = 0;
    await tester.pumpWidget(host(onLog: () => opened++, logCount: 7));
    expect(find.text('LOG 7'), findsOneWidget);
    expect(find.bySemanticsLabel('Session log, 7 sets logged'), findsOneWidget);
    await tester.tap(find.byKey(const Key('live.log')));
    expect(opened, 1);
    // At 320 dp the line drops to SET 3/3 so the pill, clock and menu fit.
    screen(tester, 320, 580);
    await tester.pumpWidget(host(onLog: () => opened++, logCount: 12));
    expect(find.text('SET 3/3'), findsOneWidget);
    expect(find.text('LOG 12'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final log = tester.getRect(find.byKey(const Key('live.log')));
    final menu = tester.getRect(find.byKey(const Key('live.menu')));
    expect(log.right, lessThanOrEqualTo(menu.left + 1));
    expect(menu.right, lessThanOrEqualTo(320));
  });
}
