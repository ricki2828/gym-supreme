import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance() + 0.05, lb = b.computeLuminance() + 0.05;
  return la > lb ? la / lb : lb / la;
}

/// The colour painted behind [e]: the nearest opaque fill above it, with
/// translucent fills blended over what lies further up.
Color _backgroundBehind(Element e) {
  final fills = <Color>[];
  e.visitAncestorElements((a) {
    final w = a.widget;
    Color? c;
    if (w is Material && w.type != MaterialType.transparency) c = w.color;
    if (w is ColoredBox) c = w.color;
    if (w is DecoratedBox && w.decoration is BoxDecoration) {
      c = (w.decoration as BoxDecoration).color;
    }
    if (w is Container && w.decoration is BoxDecoration) {
      c = (w.decoration as BoxDecoration).color;
    }
    if (c != null && c.a > 0) {
      fills.add(c);
      if (c.a >= 1) return false;
    }
    return true;
  });
  var bg = Lit.ground;
  for (final c in fills.reversed) {
    bg = Color.alphaBlend(c, bg);
  }
  return bg;
}

/// Rendered text colours against the fill actually behind them. Text drawn
/// deliberately dimmed (alpha < 1: disabled states) is skipped.
void _expectReadable(WidgetTester t, {double min = 4.5}) {
  var checked = 0;
  final bad = <String>[];
  for (final el in find.byType(RichText).evaluate()) {
    final rt = el.widget as RichText;
    final c = rt.text.style?.color;
    if (c == null || c.a < 1) continue;
    final txt = rt.text.toPlainText().trim();
    if (txt.isEmpty) continue;
    checked++;
    final bg = _backgroundBehind(el);
    final r = _contrast(c, bg);
    if (r < min) bad.add('"$txt" ${r.toStringAsFixed(2)}:1');
  }
  expect(checked, greaterThan(5), reason: 'found the screen text');
  expect(bad, isEmpty, reason: 'unreadable text on the Mixed set screen');
}

void main() {
  for (final zones in [false, true]) {
    testWidgets('Mixed set screen text reads (zones: $zones)', (t) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(
          theme: gymTheme(),
          home: LiveScreen(
            view: liveView(type: null, canSwap: true),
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
            zones: zones,
          ),
        ),
      );
      await t.pumpAndSettle();
      _expectReadable(t);
    });
  }
}
