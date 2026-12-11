import 'package:flutter/material.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:supreme_ui/supreme_ui.dart';

import '../lit_widgets.dart' show BigButton;
import 'ghost_lines.dart';
import 'timer_panel.dart';
import '../../theme/supreme_theme.dart';

/// The widgets LiveFlow puts on the live set screen (setExtra and the ADD
/// TIMER action). LiveFlow and the contrast test both build them here, so
/// the test always checks what the app really passes.

/// The running timer block under the current set.
Widget liveTimerExtra({
  required c2.TimerBlock block,
  required int Function(int nowMs) elapsedAt,
  required bool running,
  required int Function() nowMs,
  VoidCallback? onStart,
  VoidCallback? onRound,
  VoidCallback? onFinish,
}) => Padding(
  padding: const EdgeInsets.only(top: 12),
  child: TimerPanel(
    block: block,
    elapsedAt: elapsedAt,
    running: running,
    nowMs: nowMs,
    onStart: onStart,
    onRound: onRound,
    onFinish: onFinish,
  ),
);

/// The ghost line under the current set.
Widget liveGhostExtra({required c2.SetGhostLine line, bool perHand = false}) =>
    GhostSetLine(line: line, perHand: perHand);

/// "ADD TIMER" under a set that has no timer block.
Widget liveAddTimerButton({required VoidCallback onTap}) => BigButton(
  label: 'ADD TIMER',
  colour: SupremeColors.bgStone,
  ink: SupremeColors.ink900,
  fontSize: 22,
  height: 52,
  onTap: onTap,
  semanticLabel: 'Add a timer block to this exercise',
);
