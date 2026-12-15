import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/widgets/coach_widgets.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/fixtures.dart' show pushPlan;

/// Gym Today design A: contrast over the pairs actually drawn. Every Text
/// under the hero, the resume card and the coach card is resolved against the
/// nearest painted fill behind it (the same walk a reader's eye does) and
/// checked: >= 4.5:1 for small text, >= 3:1 for large (>= 24 px, or >= 18.66
/// px bold). On top of that, text straight on a lane field must be large:
/// white on Push is 4.39:1, on Legs 4.15:1, so small copy lives on plates.
double _lum(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double ratio(Color a, Color b) {
  final x = _lum(a), y = _lum(b);
  final hi = math.max(x, y), lo = math.min(x, y);
  return (hi + 0.05) / (lo + 0.05);
}

Color? _fillOf(Widget w) {
  if (w is DecoratedBox) {
    final d = w.decoration;
    if (d is BoxDecoration && d.color != null && d.color!.a > 0) {
      return d.color;
    }
    if (d is ShapeDecoration && d.color != null && d.color!.a > 0) {
      return d.color;
    }
  }
  if (w is Material && w.color != null && w.color!.a > 0) return w.color;
  if (w is ColoredBox && w.color.a > 0) return w.color;
  return null;
}

const _lanes = [
  Lit.push,
  Lit.pull,
  Lit.legs,
  Lit.core,
  Lit.engine,
  SupremeColors.gym,
];

/// (text, fg, bg, size, large) for every Text under [root].
List<(String, Color, Color, bool)> _pairs(WidgetTester t, Finder root) {
  final out = <(String, Color, Color, bool)>[];
  for (final e
      in find.descendant(of: root, matching: find.byType(Text)).evaluate()) {
    final w = e.widget as Text;
    final style = w.style;
    final fg = style?.color;
    if (fg == null) continue;
    Color bg = SupremeColors.bgPaper;
    e.visitAncestorElements((a) {
      final c = _fillOf(a.widget);
      if (c != null) {
        bg = c;
        return false;
      }
      return true;
    });
    final size = style?.fontSize ?? 14;
    final bold = (style?.fontWeight?.value ?? 400) >= 700;
    final large = size >= 24 || (size >= 18.66 && bold);
    out.add((w.data ?? w.textSpan?.toPlainText() ?? '', fg, bg, large));
  }
  return out;
}

void _check(List<(String, Color, Color, bool)> pairs) {
  expect(pairs, isNotEmpty);
  for (final (text, fg, bg, large) in pairs) {
    final r = ratio(fg, bg);
    expect(
      r,
      greaterThanOrEqualTo(large ? 3.0 : 4.5),
      reason: '"$text" ${large ? 'large' : 'small'} $fg on $bg = $r',
    );
    if (_lanes.contains(bg)) {
      expect(
        large,
        isTrue,
        reason: 'small text "$text" sits straight on a lane field $bg',
      );
    }
  }
}

Widget _app(Widget child, {double scale = 1}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(360, 1800),
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  ),
);

RotationHeroCard _hero(WorkoutType type, {bool busy = false}) =>
    RotationHeroCard(
      type: type,
      title: type.label,
      dayLine: 'ROTATION · DAY 1 OF 3',
      muscleLine: 'Chest · Shoulders · Triceps',
      plan: pushPlan,
      alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
      onStart: () {},
      onAlternative: (_) {},
      onPickMuscles: () {},
      onRotation: () {},
      onStartingWeights: () {},
      readyLine: 'Rested: last trained 5 days ago.',
      warning: busy ? 'Chest trained yesterday — do Pull instead?' : null,
      onWarningAccept: busy ? () {} : null,
      minutes: busy ? 45 : null,
      onMinutes: busy ? (_) {} : null,
      editing: busy,
      onToggleEdit: busy ? () {} : null,
      onSwapItem: busy ? (_) {} : null,
      onRemoveItem: busy ? (_) {} : null,
      onAddItem: busy ? () {} : null,
      coach: CoachChip(
        title: '3 × 10 Cable crunch at the end, +6 min',
        why: 'No direct core work in 3 weeks',
        onAccept: () {},
        onSkip: () {},
      ),
    );

void main() {
  group('hero', () {
    for (final type in WorkoutType.values) {
      for (final busy in [false, true]) {
        testWidgets('${type.label} busy=$busy', (t) async {
          await t.pumpWidget(_app(_hero(type, busy: busy)));
          _check(_pairs(t, find.byType(RotationHeroCard)));
        });
      }
    }
    testWidgets('only the title sits on the field, small copy does not', (
      t,
    ) async {
      await t.pumpWidget(_app(_hero(WorkoutType.push)));
      final on = _pairs(
        t,
        find.byType(RotationHeroCard),
      ).where((p) => p.$3 == Lit.push).map((p) => p.$1).toList();
      expect(on, ['PUSH DAY']);
    });
  });

  group('resume card', () {
    for (final type in WorkoutType.values) {
      testWidgets(type.label, (t) async {
        await t.pumpWidget(
          _app(
            ResumeCard(
              type: type,
              lift: 3,
              lifts: 5,
              set: 2,
              pausedWhen: 'Sunday',
              onResume: () {},
              onDiscard: () {},
            ),
          ),
        );
        _check(_pairs(t, find.byType(ResumeCard)));
      });
    }
  });

  test('the lane fields really are the numbers the design was built on', () {
    expect(ratio(Colors.white, Lit.push), closeTo(4.39, 0.01));
    expect(ratio(SupremeColors.ink900, Lit.push), closeTo(4.23, 0.01));
    expect(ratio(Colors.white, Lit.legs), closeTo(4.15, 0.01));
    // Core is white-on-3.33: large display type only.
    expect(ratio(Colors.white, Lit.core), closeTo(3.33, 0.02));
    expect(ratio(SupremeColors.ink700, SupremeColors.bgCard), greaterThan(8));
  });
}
