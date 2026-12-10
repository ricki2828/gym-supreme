import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// The "Per side ..." words with the plates they name drawn beside them.
class PlateLine extends StatelessWidget {
  const PlateLine({
    super.key,
    required this.text,
    required this.platesG,
    required this.style,
    this.textKey,
  });

  final String text;
  final List<int>? platesG;
  final TextStyle style;
  final Key? textKey;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      // Always here, so a change from "can't make it" still clanks.
      PlateSleeve(platesG: platesG, ink: style.color ?? Colors.black),
      Flexible(
        child: Text(text, key: textKey, style: style),
      ),
    ],
  );
}

/// One end of the bar with exactly [platesG] on it; null draws nothing. A
/// change slides the new plates on, with a small recoil and a haptic tick.
class PlateSleeve extends StatefulWidget {
  const PlateSleeve({super.key, required this.platesG, required this.ink});

  final List<int>? platesG;
  final Color ink;

  @override
  State<PlateSleeve> createState() => _PlateSleeveState();
}

class _PlateSleeveState extends State<PlateSleeve>
    with SingleTickerProviderStateMixin {
  late final AnimationController _on = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );

  /// Plates, from the collar out, that were already on before this change.
  int _kept = 0;

  /// Frame time of the last plate change: a held stepper repeats faster than
  /// the slide, so those changes just show.
  Duration? _changed;

  static const Duration _held = Duration(milliseconds: 250);

  @override
  void didUpdateWidget(PlateSleeve old) {
    super.didUpdateWidget(old);
    final now = widget.platesG;
    if (listEquals(old.platesG, now)) return;
    final at = SchedulerBinding.instance.currentFrameTimeStamp;
    final repeat = _changed != null && at - _changed! < _held;
    _changed = at;
    if (now == null || repeat) {
      _on.value = 1;
      return;
    }
    final was = old.platesG ?? const [];
    var k = 0;
    while (k < was.length && k < now.length && was[k] == now[k]) {
      k++;
    }
    _kept = k;
    HapticFeedback.lightImpact();
    if (MediaQuery.disableAnimationsOf(context)) {
      _on.value = 1;
    } else {
      _on.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _on.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plates = widget.platesG;
    if (plates == null) return const SizedBox.shrink();
    final width = PlateSleevePainter.widthOf(plates);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: SizedBox(
          // A very heavy bar shrinks to fit; no plate is ever left off.
          width: min(width, 96),
          height: 24,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedBuilder(
              animation: _on,
              builder: (context, _) => CustomPaint(
                key: const Key('plates.sleeve'),
                size: Size(width, 24),
                painter: PlateSleevePainter(
                  platesG: plates,
                  t: _on.value,
                  ink: widget.ink,
                  kept: _kept,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One side of the bar: [platesG] from the collar out, those past [kept]
/// sliding on (with the clip) while [t] runs 0..1 (1 = seated).
class PlateSleevePainter extends CustomPainter {
  const PlateSleevePainter({
    required this.platesG,
    required this.t,
    required this.ink,
    this.kept = 0,
  });

  final List<int> platesG;
  final double t;
  final Color ink;
  final int kept;

  static const double _bar = 7, _collar = 3, _gap = 1, _clip = 4, _tail = 8;

  static double _wide(int g) => g >= 15000 ? 6 : (g >= 5000 ? 5 : 4);

  static double _tall(int g) => switch (g) {
    >= 25000 => 24,
    >= 20000 => 22,
    >= 15000 => 20,
    >= 10000 => 18,
    >= 5000 => 15,
    >= 2500 => 12,
    _ => 10,
  };

  static double widthOf(List<int> platesG) =>
      _bar +
      _collar +
      platesG.fold(0.0, (w, g) => w + _gap + _wide(g)) +
      _gap +
      _clip +
      _tail;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final solid = Paint()..color = ink;
    final faint = Paint()..color = ink.withValues(alpha: 0.45);
    void block(double x, double w, double h, Paint p) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, mid - h / 2, w, h),
        const Radius.circular(1.5),
      ),
      p,
    );
    block(0, size.width, 4, faint);
    block(_bar, _collar, 12, solid);
    // Slides in from the free end and settles with a small recoil.
    final slide = t >= 1 ? 0.0 : (1 - Curves.easeOutBack.transform(t)) * 12;
    var x = _bar + _collar;
    for (var i = 0; i < platesG.length; i++) {
      final g = platesG[i];
      x += _gap;
      block(x + (i >= kept ? slide : 0), _wide(g), _tall(g), solid);
      x += _wide(g);
    }
    block(x + _gap + slide, _clip, 8, faint);
  }

  @override
  bool shouldRepaint(PlateSleevePainter old) =>
      !listEquals(old.platesG, platesG) ||
      old.t != t ||
      old.kept != kept ||
      old.ink != ink;
}
