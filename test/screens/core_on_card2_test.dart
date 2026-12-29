import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';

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
      if (w is LinearProgressIndicator && isCore(w.valueColor?.value)) {
        marks++;
        expect(w.backgroundColor, isNot(Ledger.card2), reason: 'bar track');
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
