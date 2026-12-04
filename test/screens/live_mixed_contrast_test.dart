import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/ghost_lines.dart';
import 'package:gym_supreme/widgets/cut2/timer_panel.dart';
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

/// Controls that are genuinely disabled (dimmed on purpose), by widget key.
/// Empty: every control on these screens is wired in the test, so nothing is
/// dimmed. Add a key here only with a comment saying why it is disabled.
const _disabledControls = <Key>{};

bool _insideDisabledControl(Element e) {
  var hit = false;
  e.visitAncestorElements((a) {
    if (a.widget.key != null && _disabledControls.contains(a.widget.key)) {
      hit = true;
      return false;
    }
    return true;
  });
  return hit;
}

/// Rendered text colours against the fill actually behind them. A
/// translucent text colour is composited over that fill first, so dimmed
/// text is measured as it is drawn.
void _expectReadable(WidgetTester t, {double min = 4.5}) {
  var checked = 0;
  final bad = <String>[];
  for (final el in find.byType(RichText).evaluate()) {
    final rt = el.widget as RichText;
    final c = rt.text.style?.color;
    if (c == null) continue;
    final txt = rt.text.toPlainText().trim();
    if (txt.isEmpty || _insideDisabledControl(el)) continue;
    checked++;
    final bg = _backgroundBehind(el);
    final r = _contrast(Color.alphaBlend(c, bg), bg);
    if (r < min) bad.add('"$txt" ${r.toStringAsFixed(2)}:1');
  }
  expect(checked, greaterThan(5), reason: 'found the screen text');
  expect(bad, isEmpty, reason: 'unreadable text on the live set screen');
}

enum _Extra { ghost, timer }

Widget _extra(_Extra x, Color ink) => switch (x) {
  _Extra.ghost => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final v in [
        GhostVerdict.ahead,
        GhostVerdict.behind,
        GhostVerdict.level,
      ])
        GhostSetLine(
          perHand: true,
          ink: ink,
          line: SetGhostLine(
            verdict: v,
            ghostLoadG: 22500,
            ghostReps: 10,
            loadDeltaG: v == GhostVerdict.ahead ? 2500 : -2500,
            repsDelta: 0,
          ),
        ),
    ],
  ),
  _Extra.timer => TimerPanel(
    block: TimerBlock.emom(rounds: 20, leadInMs: 10000),
    elapsedAt: (_) => 0,
    running: false,
    nowMs: () => 0,
    onStart: () {},
    onRound: () {},
    onFinish: () {},
    ink: ink,
  ),
};

void main() {
  // Every workout type plus Mixed (null): the flood colour changes, and the
  // ink and the dark controls on it must follow.
  final types = <WorkoutType?>[null, ...WorkoutType.values];
  for (final type in types) {
    for (final x in _Extra.values) {
      for (final zones in [false, true]) {
        if (x == _Extra.timer && zones) continue;
        final name = type?.label ?? 'Mixed';
        testWidgets('set screen text reads: $name, ${x.name}, zones $zones', (
          t,
        ) async {
          phone(t);
          final ink = type?.onColour ?? Lit.ink;
          await t.pumpWidget(
            MaterialApp(
              theme: gymTheme(),
              home: LiveScreen(
                view: liveView(
                  type: type,
                  canSwap: true,
                  timerBlock: x == _Extra.timer,
                ),
                setExtra: _extra(x, ink),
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
  }
}
