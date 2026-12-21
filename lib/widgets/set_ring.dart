import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A tile that has just been ticked off: a ring draws itself round its edge
/// once (320 ms) while the tile swells 6 % and settles. Paint and transform
/// only, on a small isolated layer. Reduce motion: nothing moves.
class SetRing extends StatefulWidget {
  const SetRing({
    super.key,
    required this.play,
    required this.colour,
    required this.radius,
    required this.child,
  });

  /// Plays once when the tile first shows with this true.
  final bool play;
  final Color colour;
  final double radius;
  final Widget child;

  static const Duration duration = Duration(milliseconds: 320);

  /// How far round the ring has drawn [t] (0..1) into the motion.
  static double drawn(double t) => Curves.easeOutCubic.transform(t.clamp(0, 1));

  /// The tile's scale [t] (0..1) into the motion: 1 at both ends, 1.06 at the
  /// peak.
  static double scaleAt(double t) =>
      1 + 0.06 * math.sin(math.pi * t.clamp(0, 1));

  /// One ring per set screen: true the first time [key] is seen, so coming
  /// back to the same screen (a resume, a rebuild) does not replay it.
  static bool claim(Object? key) {
    if (key == null || key == _last) return false;
    _last = key;
    return true;
  }

  static Object? _last;

  @visibleForTesting
  static void reset() => _last = null;

  @override
  State<SetRing> createState() => _SetRingState();
}

class _SetRingState extends State<SetRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: SetRing.duration,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.play && !_started && !MediaQuery.disableAnimationsOf(context)) {
      _started = true;
      _c.forward(from: 0);
    }
  }

  bool _started = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        if (_c.isCompleted) return child!;
        final t = _c.value;
        return Transform.scale(
          scale: SetRing.scaleAt(t),
          child: CustomPaint(
            key: const Key('live.set_ring'),
            foregroundPainter: _RingPainter(
              SetRing.drawn(t),
              widget.colour,
              widget.radius,
            ),
            child: child,
          ),
        );
      },
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.t, this.colour, this.radius);
  final double t;
  final Color colour;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(2),
          Radius.circular(radius + 2),
        ),
      );
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = colour,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.t != t || old.colour != colour || old.radius != radius;
}
