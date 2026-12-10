import 'package:flutter/material.dart';

/// One side of the bar: [platesG] from the collar out, the newest ones sliding
/// on while [t] runs 0..1 (1 = seated).
class PlateSleevePainter extends CustomPainter {
  const PlateSleevePainter({
    required this.platesG,
    required this.t,
    required this.ink,
  });

  final List<int> platesG;
  final double t;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(PlateSleevePainter old) =>
      old.platesG != platesG || old.t != t || old.ink != ink;
}
