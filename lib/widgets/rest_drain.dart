import 'dart:math';

import 'package:flutter/material.dart';

/// The pulse covers the leading edge in the rest's last seconds.
const int restPulseS = 5;

/// Two lanes of the rest still to run. It has no clock of its own: each time
/// the view's [left] or [total] moves (once a second) it glides there, and in
/// the last [restPulseS] seconds the lanes join at the leading edge once per
/// step, so nothing loops. Reduce motion: it just steps.
class RestDrain extends StatefulWidget {
  const RestDrain({
    super.key,
    required this.left,
    required this.total,
    required this.ink,
  });

  final int left, total;
  final Color ink;

  @override
  State<RestDrain> createState() => _RestDrainState();
}

class _RestDrainState extends State<RestDrain>
    with SingleTickerProviderStateMixin {
  late final AnimationController _step = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
    value: 1,
  );
  late double _from, _to;

  double get _share =>
      widget.total <= 0 ? 0 : (widget.left / widget.total).clamp(0.0, 1.0);

  double get _now => _from + (_to - _from) * _step.value;

  @override
  void initState() {
    super.initState();
    _from = _to = _share;
  }

  @override
  void didUpdateWidget(RestDrain old) {
    super.didUpdateWidget(old);
    if (old.left == widget.left && old.total == widget.total) return;
    _from = _now;
    _to = _share;
    if (MediaQuery.disableAnimationsOf(context)) {
      _step.value = 1;
    } else {
      _step.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _step.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _step,
        builder: (context, _) => CustomPaint(
          key: const Key('rest.drain'),
          size: const Size(double.infinity, RestDrainPainter.height),
          painter: RestDrainPainter(
            fraction: still ? _share : _now,
            // Up fast, then fades over the rest of the second.
            pulse: still || widget.left > restPulseS || _step.isCompleted
                ? 0
                : sin(pi * sqrt(_step.value)),
            ink: widget.ink,
          ),
        ),
      ),
    );
  }
}

/// The draining lanes' paint: [fraction] of the rest still to run, and
/// [pulse] (0..1), the join at the leading edge in the last seconds.
class RestDrainPainter extends CustomPainter {
  const RestDrainPainter({
    required this.fraction,
    required this.pulse,
    required this.ink,
  });

  final double fraction, pulse;
  final Color ink;

  // As slim as they read: any taller and they touch the figures above.
  static const double lane = 3;
  static const double gap = 2;
  static const double height = 2 * lane + gap;

  @override
  void paint(Canvas canvas, Size size) {
    void lanes(double width, Paint paint) {
      canvas.drawRect(Rect.fromLTWH(0, 0, width, lane), paint);
      canvas.drawRect(Rect.fromLTWH(0, lane + gap, width, lane), paint);
    }

    lanes(size.width, Paint()..color = ink.withValues(alpha: 0.16));
    if (fraction <= 0) return;
    final w = max(lane, size.width * fraction);
    lanes(w, Paint()..color = ink);
    if (pulse <= 0) return;
    canvas.drawRect(
      Rect.fromLTRB(max(0.0, w - 3 * lane), lane, w, lane + gap),
      Paint()..color = ink.withValues(alpha: pulse),
    );
  }

  @override
  bool shouldRepaint(RestDrainPainter old) =>
      old.fraction != fraction || old.pulse != pulse || old.ink != ink;
}

/// A short sideways kick of the rest clock when ±15 moves the rest's [total]:
/// right for more, left for less. Paint only, so no tap target moves.
class RestKick extends StatefulWidget {
  const RestKick({super.key, required this.total, required this.child});

  final int? total;
  final Widget child;

  @override
  State<RestKick> createState() => _RestKickState();
}

class _RestKickState extends State<RestKick>
    with SingleTickerProviderStateMixin {
  late final AnimationController _kick = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    value: 1,
  );
  double _way = 1;

  @override
  void didUpdateWidget(RestKick old) {
    super.didUpdateWidget(old);
    final a = old.total, b = widget.total;
    if (a == null || b == null || a == b) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _way = b > a ? 1 : -1;
    _kick.forward(from: 0);
  }

  @override
  void dispose() {
    _kick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _kick,
    child: widget.child,
    builder: (context, child) {
      final bump = _kick.isCompleted ? 0.0 : sin(pi * _kick.value);
      return Transform(
        alignment: Alignment.centerLeft,
        transform: Matrix4.identity()
          ..translateByDouble(12 * _way * bump, 0, 0, 1)
          ..scaleByDouble(1 + 0.04 * bump, 1 + 0.04 * bump, 1, 1),
        child: child,
      );
    },
  );
}
