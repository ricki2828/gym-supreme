import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/coach_widgets.dart';

/// The coach widgets are plain widgets over plain data: every proposal has
/// both answers, the review has Done and Undo, and nothing overflows at a
/// large text size. Synthetic copy only.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the chip has Accept and Skip, and both arrive', (tester) async {
    var accepted = 0;
    var skipped = 0;
    await pump(
      tester,
      CoachChip(
        title: '3 × 10 Cable crunch at the end, +6 min',
        why: 'No direct core work in 3 weeks',
        onAccept: () => accepted++,
        onSkip: () => skipped++,
      ),
    );
    expect(find.text('Why: No direct core work in 3 weeks'), findsOneWidget);
    await tester.tap(find.byKey(const Key('coach.accept')));
    await tester.tap(find.byKey(const Key('coach.skip')));
    expect((accepted, skipped), (1, 1));
  });

  testWidgets('added line: Undo arrives', (tester) async {
    var undone = 0;
    await pump(
      tester,
      CoachAdded(
        text: 'Added to your next session: core finisher at the end.',
        onUndo: () => undone++,
      ),
    );
    await tester.tap(find.byKey(const Key('coach.undo')));
    expect(undone, 1);
  });

  testWidgets('suggestion row: Apply and Not now, evidence drawn', (
    tester,
  ) async {
    var applied = 0;
    var later = 0;
    await pump(
      tester,
      CoachSuggestionRow(
        title: 'Add a set to your next Legs day',
        why: 'Legs ran behind the other lanes in 4 of 4 weeks',
        evidenceLabel: 'LEGS SETS · 4 WEEKS',
        values: const [5, 4, 6, 5],
        usual: 12,
        onApply: () => applied++,
        onNotNow: () => later++,
      ),
      textScale: 1.3,
    );
    expect(find.text('LEGS SETS · 4 WEEKS'), findsOneWidget);
    await tester.tap(find.byKey(const Key('coach.apply')));
    await tester.tap(find.byKey(const Key('coach.notnow')));
    expect((applied, later), (1, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty state counts the days left, honestly', (tester) async {
    await pump(tester, const CoachEmpty(days: 12, needed: 21));
    expect(
      find.text('Needs 3 weeks of sessions to suggest anything.'),
      findsOneWidget,
    );
    expect(find.text('12 days so far, 9 to go.'), findsOneWidget);
    await pump(tester, const CoachEmpty(days: 0, needed: 21));
    expect(find.text('Log a session to start.'), findsOneWidget);
  });

  group('review sheet', () {
    testWidgets('Undo returns true', (tester) async {
      bool? got;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () async => got = await showCoachReview(
              context,
              kicker: 'PLAN EDIT · PUSH DAY',
              before: const [CoachLine('Bench press 3 × 8')],
              beforeMinutes: '40 min',
              after: const [CoachLine('Bench press 3 × 8')],
              afterMinutes: '40 min',
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('coach.sheet.undo')));
      await tester.pumpAndSettle();
      expect(got, isTrue);
    });

    testWidgets('Done returns false', (tester) async {
      bool? got;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () async => got = await showCoachReview(
              context,
              kicker: 'PLAN EDIT · PUSH DAY',
              before: const [CoachLine('Bench press 3 × 8')],
              beforeMinutes: '40 min',
              after: const [
                CoachLine('Bench press 3 × 8'),
                CoachLine('Cable crunch 3 × 10', tag: 'new'),
              ],
              afterMinutes: '46 min',
              minutesDelta: '+6',
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      expect(find.text('REVIEW CHANGE'), findsOneWidget);
      expect(find.text(coachPrivacyLine), findsOneWidget);
      expect(find.text('new'), findsOneWidget);
      expect(find.text('+6'), findsOneWidget);
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      expect(got, isFalse);
    });
  });
}
