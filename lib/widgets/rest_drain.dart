import 'package:flutter/material.dart';

/// The draining rest bar's paint: [fraction] of the rest still to run, and
/// [pulse] (0..1), the glow on the leading edge in the last seconds.
class RestDrainPainter extends CustomPainter {
  const RestDrainPainter({
    required this.fraction,
    required this.pulse,
    required this.ink,
  });

  final double fraction, pulse;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(RestDrainPainter old) =>
      old.fraction != fraction || old.pulse != pulse || old.ink != ink;
}
