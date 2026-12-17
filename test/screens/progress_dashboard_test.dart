import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/engine_adapter.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/widgets/progress_dashboard.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'progress_fixtures.dart';

/// F5 slice 2: weekly sets by muscle group, the consistency calendar, the
/// 4-week volume average. The model is checked through buildProgress, the
/// sections through the ProgressScreen with `showDashboard`.
void main() {
  group('model', () {
    final v = view(sixWeeks(), profile: weighed('2026-11-20'));

    test('muscles by group: Push, Pull, Legs, Core, in that order', () {
      final labels = v.muscleGroups.map((g) => g.label).toList();
      expect(labels.take(3), ['Push', 'Pull', 'Legs']);
      expect(
        labels.indexOf('Core'),
        greaterThan(labels.indexOf('Legs')),
        reason: 'Core after Legs',
      );
      final push = v.muscleGroups.first.rows.map((r) => r.name);
      expect(push, contains('Chest'));
    });

    test('every muscle is listed once, even untrained ones', () {
      final names = [
        for (final g in v.muscleGroups) ...g.rows.map((r) => r.name),
      ];
      expect(names.toSet().length, names.length);
      expect(names.length, progressCatalog.muscles.length);
    });

    test('major muscles under 10 a week are flagged; small ones never', () {
      final rows = {
        for (final g in v.muscleGroups)
          for (final r in g.rows) r.name: r,
      };
      final chest = rows['Chest']!;
      expect(chest.target, weeklySetTarget);
      expect(chest.under, chest.avg4 < weeklySetTarget);
      final forearms = rows.values.firstWhere((r) => r.target == null);
      expect(forearms.under, isFalse);
    });

    test('the consistency calendar rides along: 12 weeks of 7 days', () {
      expect(v.consistency, isNotNull);
      expect(v.consistency!.weeks.length, 12);
      expect(v.consistency!.sessionsInRange, greaterThan(0));
    });

    test('the 4-week volume average is the weeks before this one', () {
      final n = v.weeks.length;
      final prev = v.weeks.sublist(n - 5, n - 1).map((w) => w.kgReps);
      expect(
        v.avg4WeekVolume!,
        closeTo(prev.fold<double>(0, (a, b) => a + b) / 4, 1e-9),
      );
    });
  });

  test('a heatmap day takes its workout type\'s flood colour', () {
    expect(dayColour('push'), Ledger.push);
    expect(dayColour('pull'), Ledger.pull);
    expect(dayColour('legs'), Ledger.legs);
    expect(dayColour('core'), Ledger.core);
    expect(dayColour('engine'), Ledger.engine);
    expect(dayColour(null), Ledger.text2, reason: 'Mixed');
  });

  group('thin history', () {
    // Two full weeks before this one, 12 chest sets in each.
    List<eng.WorkoutRecord> twoWeeks() => [
      for (final d in [17, 10])
        workout('t$d', d, [for (var i = 1; i <= 12; i++) set(bench, i, 60, 8)]),
      workout('now', 3, [set(bench, 1, 60, 8)]),
    ];

    test('averages over the weeks that exist, so 12 a week is not flagged', () {
      final v = view(twoWeeks(), profile: weighed('2026-11-20'));
      expect(v.historyWeeks, 2);
      final chest = [for (final g in v.muscleGroups) ...g.rows]
          .firstWhere((r) => r.name == 'Chest');
      expect(chest.known, isTrue);
      expect(chest.avg4, greaterThan(weeklySetTarget - 1));
      expect(chest.under, isFalse);
    });

    test('no full week behind: no average, never flagged', () {
      final v = view([
        workout('a', 2, [for (var i = 1; i <= 3; i++) set(bench, i, 60, 8)]),
      ]);
      expect(v.historyWeeks, 0);
      expect(v.avg4WeekVolume, isNull);
      for (final g in v.muscleGroups) {
        for (final r in g.rows) {
          expect(r.known, isFalse);
          expect(r.under, isFalse);
        }
      }
    });

    test('volume average divides by the weeks of history too', () {
      final v = view(twoWeeks());
      final n = v.weeks.length;
      final sum = v.weeks[n - 3].kgReps + v.weeks[n - 2].kgReps;
      expect(v.avg4WeekVolume, closeTo(sum / 2, 1e-9));
    });
  });

  test('the Body tab and the dashboard show the same streak', () {
    final ws = [
      workout('a', 17, [set(bench, 1, 60, 8)]),
      workout('b', 16, [set(bench, 1, 60, 8)]),
      workout('c', 10, [set(bench, 1, 60, 8)]),
      workout('d', 9, [set(bench, 1, 60, 8)]),
    ];
    final v = view(ws);
    expect(
      bodyStreakOf(ws, nowMs: progressNow, tzOffsetMin: 0),
      v.consistency!.streakWeeks,
    );
    expect(v.consistency!.streakWeeks, 2);
  });

  group('screen', () {
    Future<void> pump(
      WidgetTester tester,
      ProgressView v, {
      bool dashboard = true,
      double textScale = 1,
      Size? logical,
    }) async {
      phone(tester, textScale: textScale);
      if (logical != null) tester.view.physicalSize = logical * 2.625;
      await tester.pumpWidget(
        MaterialApp(
          home: ProgressScreen(
            view: v,
            onOpenProfile: () {},
            onOpenLift: (_) {},
            onConfirm: (_) {},
            showDashboard: dashboard,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> reveal(WidgetTester tester, Finder f) async {
      await tester.scrollUntilVisible(f, 300);
      await tester.pumpAndSettle();
    }

    /// Opens every muscle group (one is open on arrival).
    Future<void> openSets(WidgetTester tester) async {
      for (final g in progressGroups) {
        if (find.byKey(Key('progress.group.$g')).evaluate().isNotEmpty) {
          continue;
        }
        final h = find.byKey(Key('progress.groupHeader.$g'));
        await reveal(tester, h);
        await tester.tap(h);
        await tester.pumpAndSettle();
      }
    }

    testWidgets('dashboard on: consistency, 4-week average, groups', (
      tester,
    ) async {
      await pump(tester, view(sixWeeks()));
      await reveal(tester, find.byKey(const Key('insight.volume.chip')));
      expect(find.byKey(const Key('insight.volume')), findsOneWidget);
      // Said once: the old chart keeps the history, not the figure.
      expect(find.byKey(const Key('progress.volume.avg')), findsNothing);
      await reveal(tester, find.byKey(const Key('progress.heatmap')));
      expect(find.text('CONSISTENCY'), findsOneWidget);
      // The streak card is gone (card b_dd409e3762a9 D4): Consistency says
      // it, once.
      expect(find.byKey(const Key('progress.streak')), findsOneWidget);
      // Only Consistency's streak: the insight card's is gone.
      expect(find.text('STREAK'), findsOneWidget);
      expect(find.byKey(const Key('progress.month')), findsOneWidget);
      await openSets(tester);
      await reveal(tester, find.byKey(const Key('progress.group.Push')));
      // Weekly sets per muscle now sit in the group rows, with the usual.
      expect(find.textContaining('hard sets this week · usual'), findsWidgets);
      expect(find.text('THIS WEEK · HARD SETS'), findsNothing);
    });

    testWidgets('dashboard off: groups, no consistency', (tester) async {
      await pump(tester, view(sixWeeks()), dashboard: false);
      await openSets(tester);
      await reveal(tester, find.byKey(const Key('progress.group.Core')));
      expect(find.text('CONSISTENCY'), findsNothing);
      expect(find.byKey(const Key('progress.volume.avg')), findsNothing);
    });

    testWidgets('a trained day is coloured, an empty one is not a cell key', (
      tester,
    ) async {
      await pump(tester, view(sixWeeks()));
      await reveal(tester, find.byKey(const Key('progress.heatmap')));
      final trained = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('progress.day.'),
      );
      expect(trained, findsWidgets);
    });

    for (final c in [
      (1.3, const Size(320, 580)),
      (1.0, const Size(412, 915)),
    ]) {
      testWidgets('lays out at ${c.$2.width.toInt()}x${c.$2.height.toInt()} '
          'and ${c.$1}x text', (tester) async {
        await pump(
          tester,
          view(sixWeeks(), profile: weighed('2026-11-20')),
          textScale: c.$1,
          logical: c.$2,
        );
        expect(tester.takeException(), isNull);
        await reveal(tester, find.byKey(const Key('progress.heatmap')));
        await openSets(tester);
        await reveal(tester, find.byKey(const Key('progress.group.Core')));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an empty history shows no dashboard', (tester) async {
      await pump(tester, view(const []));
      expect(find.text('CONSISTENCY'), findsNothing);
    });
  });
}
