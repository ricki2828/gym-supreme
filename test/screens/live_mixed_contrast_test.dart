import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_engine/cut2.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/ghost_lines.dart';
import 'package:gym_supreme/widgets/cut2/live_extras.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;

import 'fixtures.dart';
import 'live_fixtures.dart';

import 'package:supreme_ui/supreme_ui.dart' show Ledger;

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
  var bg = Ledger.bg;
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
  for (final el in find.byType(LaneIcon).evaluate()) {
    final c = (el.widget as LaneIcon).color ?? IconTheme.of(el).color;
    if (c == null || _insideDisabledControl(el)) continue;
    // The handle of a row that cannot be dragged is dimmed.
    if ((el.widget as LaneIcon).icon == LaneIcons.drag && c.a < 0.5) continue;
    checked++;
    final bg = _backgroundBehind(el);
    final r = _contrast(Color.alphaBlend(c, bg), bg);
    if (r < 3) {
      final name = (el.widget as LaneIcon).icon.name;
      bad.add('icon $name ${r.toStringAsFixed(2)}:1');
    }
  }
  expect(checked, greaterThan(5), reason: 'found the screen text ($where)');
  expect(bad, isEmpty, reason: 'unreadable on the live set screen ($where)');
}

/// The ghost lines, built by the same helper LiveFlow uses.
Widget _ghostExtra() => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final v in [
      GhostVerdict.ahead,
      GhostVerdict.behind,
      GhostVerdict.level,
    ])
      liveGhostExtra(
        perHand: true,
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

/// The timer panel, built by the same helper LiveFlow uses.
Widget _timerExtra(TimerBlock b, int elapsed, bool running) => liveTimerExtra(
  block: b,
  elapsedAt: (_) => elapsed,
  running: running,
  nowMs: () => 0,
  onStart: () {},
  onRound: () {},
  onFinish: () {},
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
      theme: gymLiveTheme(),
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
          extra: _ghostExtra(),
          actions: [liveAddTimerButton(onTap: () {})],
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
        // The three ghost lines (ahead, behind, level) were really built.
        expect(find.byType(GhostSetLine), findsNWidgets(3));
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
              extra: _timerExtra(b, elapsed, running),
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
