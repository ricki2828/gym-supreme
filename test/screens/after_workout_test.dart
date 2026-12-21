import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/post_workout_screen.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/widgets/after_reveal.dart';
import 'package:gym_supreme/widgets/body_map.dart';

import 'fixtures.dart';
import 'session_summary_fixtures.dart';
import 'summary_fixtures.dart';

/// The after-workout animation: count-up, stack-in, muscles lighting in turn,
/// one ring and one haptic for a new best.
void main() {
  final counting = find.byKey(const Key('after.count'));

  /// Haptic calls made from now on.
  List<Object?> haptics(WidgetTester tester) {
    final calls = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          calls.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return calls;
  }

  Widget app(Widget home, {bool reduceMotion = false}) => MaterialApp(
    theme: gymAppTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    home: home,
  );

  /// Tall enough that every card is on screen at once.
  void tall(WidgetTester tester) {
    phone(tester);
    tester.view.physicalSize = const Size(1081.5, 8000);
  }

  /// First frame, then [ms] into the animation.
  Future<void> into(WidgetTester tester, int ms) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(Duration(milliseconds: ms));
  }

  Widget summary([SessionSummaryView? v]) =>
      SessionSummaryScreen(view: v ?? fullSummary, onDone: () {});

  Widget post() => PostWorkoutScreen(view: pushDone, onDone: () {});

  for (final (name, screen) in [('summary', summary), ('post', post)]) {
    group(name, () {
      testWidgets('weight counts up once, then rests', (tester) async {
        tall(tester);
        await tester.pumpWidget(app(screen()));
        await into(tester, 300);
        expect(counting, findsOneWidget);
        final mid = tester.widget<Text>(counting).data!;
        expect(mid, isNot(startsWith('7,220')));
        await tester.pumpAndSettle();
        expect(counting, findsNothing);
        expect(find.textContaining('7,220'), findsOneWidget);
        // A rebuild does not replay it.
        await tester.pumpWidget(app(screen()));
        await into(tester, 300);
        expect(counting, findsNothing);
      });

      testWidgets('one haptic for a new best, once', (tester) async {
        tall(tester);
        final calls = haptics(tester);
        await tester.pumpWidget(app(screen()));
        await tester.pumpAndSettle();
        expect(calls, hasLength(1));
        await tester.pumpWidget(app(screen()));
        await tester.pumpAndSettle();
        expect(calls, hasLength(1));
      });

      testWidgets('reduce motion: final at once, no haptic', (tester) async {
        tall(tester);
        final calls = haptics(tester);
        await tester.pumpWidget(app(screen(), reduceMotion: true));
        await tester.pump();
        expect(counting, findsNothing);
        expect(tester.hasRunningAnimations, isFalse);
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
      });

      testWidgets('a tap skips to the final state', (tester) async {
        tall(tester);
        final calls = haptics(tester);
        await tester.pumpWidget(app(screen()));
        await into(tester, 100);
        expect(counting, findsOneWidget);
        await tester.tap(find.byType(BodyMap));
        await tester.pump();
        expect(counting, findsNothing);
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
      });
    });
  }

  test(
    'NEW PB pop: starts small, ends at exactly 1, burst gone at both ends',
    () {
      expect(pbPopScale(0), closeTo(0.6, 1e-9));
      expect(pbPopScale(1), 1);
      expect(pbBurstAlpha(0), 0);
      expect(pbBurstAlpha(0.5), greaterThan(0));
      expect(pbBurstAlpha(1), 0);
    },
  );

  testWidgets('NEW PB badge: one per best, final at once with reduce motion', (
    tester,
  ) async {
    tall(tester);
    await tester.pumpWidget(app(post(), reduceMotion: true));
    await tester.pump();
    expect(find.text('NEW PB'), findsWidgets);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('muscles light one after another', (tester) async {
    tall(tester);
    await tester.pumpWidget(app(post()));
    await into(tester, 360);
    // Ignition is paint-only: the map keeps its fills and a progress, and
    // the order says who lights first.
    BodyMap map() => tester.widget<BodyMap>(find.byType(BodyMap));
    double level(String id) {
      final m = map();
      return BodyMap.igniteLevel(
        m.igniteOrder!.indexOf(id),
        m.igniteOrder!.length,
        m.igniteT,
      );
    }

    expect(map().igniteOrder!.length, greaterThan(1));
    final first = map().igniteOrder!.first, last = map().igniteOrder!.last;
    expect(level(first), greaterThan(level(last)));
    await tester.pumpAndSettle();
    expect(map().igniteT, 1);
    expect(level(first), level(last));
  });

  testWidgets('content below the fold waits until it is seen', (tester) async {
    phone(tester);
    final calls = haptics(tester);
    await tester.pumpWidget(app(summary()));
    await tester.pumpAndSettle();
    expect(calls, isEmpty, reason: 'the best is not on screen yet');
    await tester.scrollUntilVisible(find.text('PERSONAL BESTS'), 200);
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    // Away and back: no replay.
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
  });

  testWidgets('one jump of the list is enough to start a card', (tester) async {
    // Where the best sits, so the screen can be cut to just above it.
    tall(tester);
    await tester.pumpWidget(app(summary(), reduceMotion: true));
    final top = tester.getTopLeft(find.text('PERSONAL BESTS')).dy;
    await tester.pumpWidget(const SizedBox());
    tester.view.physicalSize = Size(1081.5, (top + 36) * 2.625);
    final calls = haptics(tester);
    await tester.pumpWidget(app(summary()));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(150);
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
  });

  testWidgets('waits out the push transition and a dialog on top', (
    tester,
  ) async {
    tall(tester);
    final calls = haptics(tester);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        navigatorKey: nav,
        home: const SizedBox(),
      ),
    );
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => summary()));
    await into(tester, 100);
    expect(tester.widget<Text>(counting).data, '0');
    showDialog<void>(
      context: nav.currentContext!,
      builder: (_) => const Dialog(child: Text('over')),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(counting).data, '0');
    expect(calls, isEmpty);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(counting, findsNothing);
    expect(calls, hasLength(1));
  });

  testWidgets('opened from History: nothing animates', (tester) async {
    tall(tester);
    final calls = haptics(tester);
    await tester.pumpWidget(app(summary(historySummary)));
    await tester.pump();
    expect(counting, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });
}
