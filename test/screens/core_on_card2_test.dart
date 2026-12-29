import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart' show LaneSets;
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/insight_cards.dart';
import 'package:gym_supreme/widgets/session_log_sheet.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';
import 'session_log_test.dart' show sampleView;

/// Core orange is 2.76:1 on `card2` (ledger-spec section 4), so no Core mark
/// may sit on it. This walks what is on screen.
void main() {
  bool isCore(Color? c) =>
      c != null && c.a > 0 && c.withValues(alpha: 1) == Ledger.core;

  Color? solid(Widget w) {
    final c = switch (w) {
      ColoredBox(:final color) => color,
      Material(:final color, :final type)
          when type != MaterialType.transparency =>
        color,
      DecoratedBox(decoration: BoxDecoration(:final color)) => color,
      DecoratedBox(decoration: ShapeDecoration(:final color)) => color,
      _ => null,
    };
    return c != null && c.a == 1 ? c : null;
  }

  /// Every Core mark on screen; fails on one that is on `card2`.
  int coreMarks(WidgetTester t) {
    var marks = 0;
    for (final e in t.allElements) {
      final w = e.widget;
      if (w is LinearProgressIndicator) {
        final theme = ProgressIndicatorTheme.of(e);
        if (!isCore(w.valueColor?.value ?? w.color ?? theme.color)) continue;
        marks++;
        // The app's theme gives a bar without its own track a card2 one.
        expect(
          w.backgroundColor ?? theme.linearTrackColor,
          isNot(Ledger.card2),
          reason: 'bar track',
        );
        continue;
      }
      final own = switch (w) {
        ColoredBox(:final color) => color,
        DecoratedBox(decoration: BoxDecoration(:final color)) => color,
        DecoratedBox(decoration: ShapeDecoration(:final color)) => color,
        _ => null,
      };
      if (!isCore(own)) continue;
      marks++;
      // A white ring round the mark is its ground.
      if (w case DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            isUniform: true,
            top: BorderSide(
              color: Ledger.card,
              width: >= 2,
              style: BorderStyle.solid,
            ),
          ),
        ),
      )) {
        continue;
      }
      Color? ground;
      e.visitAncestorElements((a) => (ground = solid(a.widget)) == null);
      expect(ground, isNot(Ledger.card2), reason: '$w');
    }
    return marks;
  }

  testWidgets('the summary of a Core session', (t) async {
    phone(t);
    // Tall, so the lazy list builds every card.
    t.view.physicalSize = const Size(1081.5, 8000);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: SessionSummaryScreen(
          view: SessionSummaryView(
            type: WorkoutType.core,
            startedAt: DateTime(2026, 12, 1, 18, 30),
            gymName: 'Condo gym',
            durationS: 1500,
            volumeKg: 900,
            setCount: 9,
            weeklyStreak: 1,
            weekTypes: const {WorkoutType.core},
            verdict: 'Core work.',
            shares: const [
              SummaryShare(muscleId: 'abs', name: 'Abs', pct: 60),
              SummaryShare(muscleId: 'obliques', name: 'Obliques', pct: 40),
            ],
            topSetMissing: SummaryTopSetMissing.values.first,
            trendMissing: SummaryTrendMissing.fewSessions,
          ),
          onDone: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    // Two share bars and the week's Core tile, at least.
    expect(coreMarks(t), greaterThanOrEqualTo(3));
  });

  testWidgets('the session log of a Core session', (t) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymLiveTheme(),
        home: Scaffold(
          body: SessionLogSheet(
            view: sampleView,
            accent: Ledger.core,
            onEdit: (_, _) {},
            onAddSet: (_) {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(coreMarks(t), 1);
  });

  testWidgets('a painted Core lane bar gets the bg track', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LaneBalance(rows: [LaneSets('Core', 4, 6)], play: false, t: 1),
        ),
      ),
    );
    final bar = find.descendant(
      of: find.byType(LaneBalance),
      matching: find.byType(CustomPaint),
    );
    expect(
      t.renderObject(bar.last),
      paints
        ..rrect(color: Ledger.bg)
        ..rrect(color: Ledger.core),
    );
  });

  testWidgets('the set screen and the rest screen of a Core session', (
    t,
  ) async {
    phone(t);
    for (final rest in [null, 60]) {
      await t.pumpWidget(
        MaterialApp(
          theme: gymLiveTheme(),
          home: LiveScreen(
            zones: true,
            view: liveView(type: WorkoutType.core, restLeftS: rest),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(coreMarks(t), greaterThanOrEqualTo(1));
    }
  });
}
