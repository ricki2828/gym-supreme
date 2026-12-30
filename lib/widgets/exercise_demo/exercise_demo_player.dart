import 'package:flutter/material.dart';

import 'exercise_demo_model.dart';
import 'exercise_demo_painter.dart';

/// Smooth 60 fps Ledger 2D vector exercise demo player.
///
/// Designed for 1-tap Form Sheets, Exercise Detail, and Swap Sheet previews
/// (never placed on the active set-logging surface per `DESIGN.md`).
///
/// - Paint-only (`RepaintBoundary` + `CustomPaint`, zero per-frame layout).
/// - Respects [MediaQuery.disableAnimationsOf]: stops its ticker immediately
///   and freezes cleanly at [ExerciseDemoClip.peakPhase].
/// - Pausing via `playing: false` freezes at the current cycle frame rather
///   than snapping away to peak.
/// - Accepts live [primary] and [secondary] muscle sets from `exercises.json`.
class ExerciseDemoPlayer extends StatefulWidget {
  const ExerciseDemoPlayer({
    super.key,
    required this.clip,
    required this.primary,
    required this.secondary,
    this.size = 240,
    this.staticPhase,
    this.playing = true,
    this.showProgressBar = true,
    this.backgroundColor = ExerciseDemoPalette.canvas,
    this.semanticLabel,
  });

  final ExerciseDemoClip clip;
  final Set<String> primary;
  final Set<String> secondary;
  final double size;

  /// When non-null, freezes the player at normalized cycle value `0..1` with
  /// no active animation ticker (useful for static previews & golden tests).
  final double? staticPhase;

  final bool playing;
  final bool showProgressBar;
  final Color backgroundColor;
  final String? semanticLabel;

  @override
  State<ExerciseDemoPlayer> createState() => _ExerciseDemoPlayerState();
}

class _ExerciseDemoPlayerState extends State<ExerciseDemoPlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.clip.duration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(ExerciseDemoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip.duration != widget.clip.duration) {
      _controller.duration = widget.clip.duration;
    }
    if (oldWidget.clip.id != widget.clip.id &&
        widget.staticPhase == null &&
        widget.playing) {
      _controller.value = 0.0;
    }
    _syncPlayback();
  }

  void _syncPlayback() {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (widget.staticPhase != null) {
      _controller.stop();
      _controller.value = widget.staticPhase!;
    } else if (reducedMotion) {
      _controller.stop();
      _controller.value = widget.clip.peakPhase;
    } else if (!widget.playing) {
      // Hold current frame on user pause instead of snapping away to peak
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final defaultLabel =
        '${widget.clip.id.replaceAll('-', ' ')} exercise form demo';
    return Semantics(
      label: widget.semanticLabel ?? defaultLabel,
      image: true,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            size: Size.square(widget.size),
            painter: ExerciseDemoPainter(
              clip: widget.clip,
              primary: widget.primary,
              secondary: widget.secondary,
              cycleU: widget.staticPhase ?? _controller.value,
              backgroundColor: widget.backgroundColor,
              showProgressBar: widget.showProgressBar,
            ),
          ),
        ),
      ),
    );
  }
}
