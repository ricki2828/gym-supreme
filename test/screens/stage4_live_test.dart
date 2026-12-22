import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart' show WorkoutType;
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/live_clock.dart';
import 'package:gym_supreme/widgets/roll_text.dart';
import 'package:gym_supreme/widgets/scroll_compress.dart';
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, SetPip, SetPipState, SlimPipPainter;
import 'package:supreme_ui/supreme_ui.dart';

import '../support/roll_finder.dart';
import 'live_fixtures.dart';

/// WCAG luminance and contrast.
double l(Color c) {
  double f(double v) =>
      v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

double ratio(Color a, Color b) {
  final x = l(a), y = l(b);
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

/// Stage 4 on the live screen: the LOG chip is a real thumb target, the rest
/// clock rolls and follows the scoped clock without rebuilding the screen, the
/// set just logged runs its lap once, and the exercise title compresses on scroll.
void main() {
  Widget screen(
    LiveView v, {
    bool zones = false,
    bool reduce = false,
    Widget Function(Widget)? wrap,
  }) {
    final s = LiveScreen(
      view: v,
      onReps: (_) {},
      onLoad: (_) {},
      onDone: () {},
      onRestDelta: (_) {},
      onSkipRest: () {},
      onReorder: (_, _) {},
      onDoLater: () {},
      onPickNext: (_) {},
      onChangeOrder: () {},
      onPause: () {},
      onFinish: () {},
      onDiscard: () {},
      onRestPlanDelta: (_) {},
      onOpenLog: () {},
      zones: zones,
    );
    return MaterialApp(
      theme: gymLiveTheme(),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 800),
          disableAnimations: reduce,
        ),
        child: wrap == null ? s : wrap(s),
      ),
    );
  }

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(720, 1600);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  setUp(resetFreshSet);

  for (final zones in [false, true]) {
    testWidgets('D1: the LOG chip is at least 48 dp tall (zones: $zones)', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(screen(liveView(), zones: zones));
      final chip = find.byKey(const Key('live.log'));
      expect(chip, findsOneWidget);
      final size = t.getSize(
        find.descendant(of: chip, matching: find.byType(Container)).first,
      );
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    });
  }

  testWidgets('the rest clock is per-digit and follows the scoped clock', (
    t,
  ) async {
    phone(t);
    final clock = ValueNotifier(const LiveClock(760, 75));
    addTearDown(clock.dispose);
    await t.pumpWidget(
      screen(
        liveView(restLeftS: 75),
        wrap: (s) => LiveClockScope(clock: clock, child: s),
      ),
    );
    expect(rollClock('1:15'), findsOneWidget);
    clock.value = const LiveClock(761, 74);
    await t.pump();
    expect(rollClock('1:14'), findsOneWidget);
    expect(
      find.text('12:41'),
      findsOneWidget,
      reason: 'the session clock follows too',
    );
    await t.pumpAndSettle();
  });

  testWidgets('without a scope the rest clock shows the view', (t) async {
    phone(t);
    await t.pumpWidget(screen(liveView(restLeftS: 75)));
    expect(rollClock('1:15'), findsOneWidget);
    expect(find.byType(RollDigits), findsOneWidget);
  });

  /// The lap of the just-logged set's check: 1 at rest, null without one.
  double? lap(WidgetTester t) {
    final pip = find.byWidgetPredicate(
      (w) => w is SetPip && w.state == SetPipState.logged,
    );
    if (pip.evaluate().isEmpty) return null;
    if (t.widget<SetPip>(pip).slim) {
      final bar = find.descendant(of: pip, matching: find.byType(CustomPaint));
      return (t.widget<CustomPaint>(bar).painter! as SlimPipPainter).lap;
    }
    return t
        .widget<LaneIcon>(
          find.descendant(of: pip, matching: find.byType(LaneIcon)),
        )
        .lap;
  }

  Future<void> intoLap(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    await t.pump(const Duration(milliseconds: 100));
  }

  test('the lap is claimed once per set screen', () {
    expect(claimFreshSet('a'), isTrue);
    expect(claimFreshSet('a'), isFalse);
    expect(claimFreshSet('b'), isTrue);
    expect(claimFreshSet(null), isFalse);
  });

  for (final zones in [false, true]) {
    testWidgets(
      'the set just logged laps once, then not again (zones: $zones)',
      (t) async {
        phone(t);
        await t.pumpWidget(screen(liveView(setId: 's3'), zones: zones));
        expect(lap(t), isNull, reason: 'its number is still there');
        await intoLap(t);
        expect(lap(t), inExclusiveRange(0, 1));
        await t.pumpAndSettle();
        expect(lap(t), 1);
        // The same set screen again (a rebuild, a resume): no second lap.
        await t.pumpWidget(
          screen(liveView(setId: 's3', reps: 11), zones: zones),
        );
        await intoLap(t);
        expect(lap(t), 1);
      },
    );
  }

  testWidgets('reduce motion: logged at once, no lap', (t) async {
    phone(t);
    await t.pumpWidget(screen(liveView(setId: 's3'), reduce: true));
    await t.pump();
    expect(lap(t), 1);
  });

  testWidgets('the next set straight after (same tree, no rest) laps too', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(screen(liveView(setId: 's3')));
    await t.pumpAndSettle();
    await t.pumpWidget(screen(liveView(setId: 's4')));
    await intoLap(t);
    expect(lap(t), inExclusiveRange(0, 1));
    await t.pumpAndSettle();
  });

  testWidgets('all done: the summary time follows the scoped clock', (t) async {
    phone(t);
    final clock = ValueNotifier(const LiveClock(600, null));
    addTearDown(clock.dispose);
    await t.pumpWidget(
      screen(
        liveView(allDone: true, doneSets: 5),
        wrap: (s) => LiveClockScope(clock: clock, child: s),
      ),
    );
    expect(find.textContaining('10:00'), findsWidgets);
    clock.value = const LiveClock(601, null);
    await t.pump();
    expect(find.textContaining('10:01'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const Key('live.allDoneSummary')),
        matching: find.text('10:01'),
      ),
      findsOneWidget,
      reason: 'the summary card moves with the header clock',
    );
  });

  for (final type in [...WorkoutType.values, null]) {
    testWidgets('the current set is the lane colour, its number readable: '
        '${type?.label ?? 'mixed'}', (t) async {
      phone(t);
      await t.pumpWidget(screen(liveView(type: type)));
      await t.pumpAndSettle();
      final now = t.widget<SetPip>(
        find.byWidgetPredicate(
          (w) => w is SetPip && w.state == SetPipState.now,
        ),
      );
      final look = now.look!;
      expect(look.accent, type?.colour ?? Ledger.text);
      expect(ratio(look.ink, look.accent), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('a first set (nothing logged) has no lit check', (t) async {
    phone(t);
    await t.pumpWidget(screen(liveView(setId: 's1', atExerciseEnd: true)));
    await t.pump(const Duration(milliseconds: 100));
    expect(lap(t), isNull);
  });

  testWidgets('the exercise title compresses into the strip on scroll', (
    t,
  ) async {
    t.view.physicalSize = const Size(720, 900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(screen(liveView()));
    expect(find.byKey(const Key('live.compress')), findsNothing);
    await t.drag(find.byType(ListView).first, const Offset(0, -300));
    await t.pump();
    final strip = find.byKey(const Key('live.compress'));
    expect(strip, findsOneWidget);
    expect(
      find.descendant(of: strip, matching: find.text('DUMBBELL BENCH PRESS')),
      findsOneWidget,
    );
  });

  testWidgets('the strip is only whole once the big title has left', (t) async {
    t.view.physicalSize = const Size(720, 900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(screen(liveView()));
    final big = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.data == 'DUMBBELL BENCH PRESS' &&
          (w.style?.fontSize ?? 0) > 30,
    );
    final top = t.getTopLeft(big).dy;
    final bottom = t.getBottomLeft(big).dy;
    final strip = find.byKey(const Key('live.compress'));
    // Walk the list up; the moment the strip is whole, the title is clear.
    for (var i = 0; i < 40; i++) {
      await t.drag(find.byType(ListView).first, const Offset(0, -8));
      await t.pump();
      if (strip.evaluate().isEmpty) {
        if (big.evaluate().isEmpty) continue;
        expect(
          t.getBottomLeft(big).dy,
          greaterThan(ScrollCompress.height - 1),
          reason: 'no strip while the big title is still under its place',
        );
        continue;
      }
      final o = t.widget<Opacity>(
        find.ancestor(of: strip, matching: find.byType(Opacity)).first,
      );
      if (o.opacity == 1) {
        if (big.evaluate().isEmpty) return; // long gone
        expect(
          t.getBottomLeft(big).dy,
          lessThanOrEqualTo(ScrollCompress.height),
          reason: 'whole strip while the title ($top..$bottom) still shows',
        );
        return;
      }
    }
    fail('the strip never became whole');
  });

  test('D2: the pink accent is never small text on white', () {
    // The accent is 4.21:1 on white: it is for borders and fills. The kicker
    // and chip text on those cards is Ledger.text / text2.
    expect(ratio(Ledger.accent, Ledger.card), lessThan(4.5));
    expect(ratio(Ledger.text2, Ledger.card), greaterThanOrEqualTo(4.5));
    expect(ratio(Ledger.text2, Ledger.accentSoft), greaterThanOrEqualTo(4.5));
    expect(ratio(Ledger.text, Ledger.accentSoft), greaterThanOrEqualTo(4.5));
  });

  test('D2 guard: no text style takes Ledger.accent as its colour', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (RegExp(
          r'(kicker|LitType\.(body|cap|display)|_cap|_body|_num)\([^)]*Ledger\.accent\b',
        ).hasMatch(lines[i])) {
          hits.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(hits, isEmpty, reason: 'small text in the accent fails AA on white');
  });
}
