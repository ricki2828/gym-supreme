import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/ghost_lines.dart';
import 'package:gym_supreme/widgets/cut2/timer_panel.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';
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
    if (w is DecoratedBox) {
      final d = w.decoration;
      if (d is BoxDecoration) c = d.color;
      if (d is ShapeDecoration) c = d.color;
    }
    if (w is Container) {
      final d = w.decoration;
      if (d is BoxDecoration) c = d.color;
      if (d is ShapeDecoration) c = d.color;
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
/// Empty: every control here is wired, so nothing is dimmed. Add a key only
/// with a comment saying why that control is disabled.
const _disabledControls = <Key>{};

bool _insideDisabledControl(Element e) {
  var hit = false;
  e.visitAncestorElements((a) {
    final k = a.widget.key;
    if (k != null && _disabledControls.contains(k)) {
      hit = true;
      return false;
    }
    return true;
  });
  return hit;
}

/// Rendered colours against the fill actually behind them: text >= 4.5:1,
/// icons >= 3:1. A translucent colour is composited over that fill first, so
/// dimmed text is measured as drawn.
void _expectReadable(WidgetTester t, String where) {
  var checked = 0;
  final bad = <String>[];
  for (final el in find.byType(RichText).evaluate()) {
    final rt = el.widget as RichText;
    final c = rt.text.style?.color;
    final txt = rt.text.toPlainText().trim();
    if (c == null || txt.isEmpty || _insideDisabledControl(el)) continue;
    checked++;
    final bg = _backgroundBehind(el);
    final r = _contrast(Color.alphaBlend(c, bg), bg);
    if (r < 4.5) bad.add('text "$txt" ${r.toStringAsFixed(2)}:1');
  }
  for (final el in find.byType(Icon).evaluate()) {
    final c = (el.widget as Icon).color ?? IconTheme.of(el).color;
    if (c == null || _insideDisabledControl(el)) continue;
    checked++;
    final bg = _backgroundBehind(el);
    final r = _contrast(Color.alphaBlend(c, bg), bg);
    if (r < 3) {
      bad.add('icon ${(el.widget as Icon).icon} ${r.toStringAsFixed(2)}:1');
    }
  }
  expect(checked, greaterThan(5), reason: 'found the screen text ($where)');
  expect(bad, isEmpty, reason: 'unreadable on the live set screen ($where)');
}

/// The ink LiveFlow passes today (flows.dart `_setExtra` / ADD TIMER):
/// the flood's ink, dark on a type colour, light on the Mixed canvas.
Color _flowInk(WorkoutType? type) => type?.onColour ?? Lit.ink;

/// The ghost line as LiveFlow builds it.
Widget _ghostExtra(WorkoutType? type) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final v in [
      GhostVerdict.ahead,
      GhostVerdict.behind,
      GhostVerdict.level,
    ])
      GhostSetLine(
        perHand: true,
        ink: _flowInk(type),
        line: SetGhostLine(
          verdict: v,
          ghostLoadG: 22500,
          ghostReps: 10,
          loadDeltaG: v == GhostVerdict.ahead ? 2500 : -2500,
          repsDelta: 0,
        ),
      ),
  ],
);

/// The timer panel as LiveFlow builds it.
Widget _timerExtra(
  WorkoutType? type,
  TimerBlock b,
  int elapsed,
  bool running,
) => Padding(
  padding: const EdgeInsets.only(top: 12),
  child: TimerPanel(
    block: b,
    elapsedAt: (_) => elapsed,
    running: running,
    nowMs: () => 0,
    onStart: () {},
    onRound: () {},
    onFinish: () {},
    ink: _flowInk(type),
  ),
);

/// ADD TIMER as LiveFlow builds it (classic layout action).
Widget _addTimer(WorkoutType? type) => BigButton(
  label: 'ADD TIMER',
  colour: _flowInk(type).withValues(alpha: 0.12),
  ink: _flowInk(type),
  fontSize: 22,
  height: 52,
  onTap: () {},
);

Future<void> _pump(
  WidgetTester t, {
  required WorkoutType? type,
  required bool zones,
  required bool timerBlock,
  required Widget extra,
  List<Widget> actions = const [],
  bool settle = true,
}) async {
  phone(t);
  // Tall enough that the ListView builds every row, the actions row at the
  // bottom included: a row that is not built is not measured.
  t.view.physicalSize = const Size(1081.5, 2401.875 * 3);
  await t.pumpWidget(
    MaterialApp(
      theme: gymTheme(),
      home: LiveScreen(
        view: liveView(type: type, canSwap: true, timerBlock: timerBlock),
        setExtra: extra,
        actions: actions,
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
        onAddTimer: () {},
        zones: zones,
      ),
    ),
  );
  if (settle) {
    await t.pumpAndSettle();
  } else {
    // A running TimerPanel ticks forever: it never settles.
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  // Every workout type plus Mixed (null), on both layouts.
  final types = <WorkoutType?>[null, ...WorkoutType.values];
  final blocks = <String, TimerBlock>{
    'emom': TimerBlock.emom(rounds: 20, leadInMs: 10000),
    'amrap': TimerBlock.amrap(capMs: 12 * 60000),
    'interval': TimerBlock.interval(workMs: 20000, restMs: 10000, rounds: 8),
  };
  for (final type in types) {
    final name = type?.label ?? 'Mixed';
    for (final zones in [false, true]) {
      testWidgets('ghost line + ADD TIMER read: $name, zones $zones', (
        t,
      ) async {
        await _pump(
          t,
          type: type,
          zones: zones,
          timerBlock: false,
          extra: _ghostExtra(type),
          actions: [_addTimer(type)],
        );
        // Classic layout only: the zones layout has no actions row (its ADD
        // TIMER lives in the menu). Fail loudly if the button was not built.
        if (!zones) {
          expect(
            find.text('ADD TIMER'),
            findsOneWidget,
            reason: 'ADD TIMER rendered in the actions row ($name)',
          );
        }
        _expectReadable(t, '$name ghost zones=$zones');
      });
      for (final e in blocks.entries) {
        testWidgets('timer panel reads: $name, ${e.key}, zones $zones', (
          t,
        ) async {
          final b = e.value;
          // Not started, running mid-block, and done (LOG IT).
          for (final (elapsed, running) in [
            (0, false),
            (25000, true),
            (b.totalMs, false),
          ]) {
            await _pump(
              t,
              type: type,
              zones: zones,
              timerBlock: true,
              extra: _timerExtra(type, b, elapsed, running),
              settle: false,
            );
            // The state really rendered: its clock is on screen.
            final st = b.stateAt(elapsed);
            final clock = formatClock(
              st.phase == TimerPhase.done ? 0 : st.phaseRemainingMs,
            );
            expect(
              find.text(clock),
              findsWidgets,
              reason: 'clock $clock at t=$elapsed',
            );
            _expectReadable(t, '$name ${e.key} t=$elapsed zones=$zones');
          }
        });
      }
    }
  }
}
