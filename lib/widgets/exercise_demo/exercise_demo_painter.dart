import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'exercise_demo_model.dart';

/// Ledger design-system tokens for the 3D-solved -> 2D vector demo player.
abstract final class ExerciseDemoPalette {
  static const Color canvas = Ledger.bg; // #F6F6F2
  static const Color surface = Ledger.card2; // #ECEAE2
  static const Color bodyNear = Color(0xFFE6E3DA);
  static const Color bodyFar = Color(0xFFD0CCC0);
  static const Color ink = Ledger.text; // #111317
  static const Color propDark = Color(0xFF22262E);
  static const Color propPad = Color(0xFF2A2F3A);
  static const Color propMid = Color(0xFF5A606E);
  static const Color primary = Ledger.accent; // #C41E83 (5.02:1 on #F6F6F2)
  static const Color secondary = Color(
    0xFFC87600,
  ); // 3.21:1 graphics on #F6F6F2
}

/// Depth-sorted Ledger 2D vector [CustomPainter] driven by Blender-projected
/// keyframes.
///
/// Key guarantees:
/// - Warm-stone Ledger editorial palette (`#F6F6F2` / `#ECEAE2` / `#111317`).
/// - Strict on-token `#C41E83` (primary) and `#C87600` (secondary) muscle
///   highlighting read dynamically from [primary] & [secondary] at runtime.
/// - Painter's-algorithm depth sorting by interpolated 3D camera Z, including
///   limb-chain split occlusion when an arm wraps across the torso.
/// - Pre-computed cached dashed guide paths (zero per-frame `computeMetrics`).
/// - Phase-based [shouldRepaint] avoids wasted repaints during peak & rest holds.
class ExerciseDemoPainter extends CustomPainter {
  ExerciseDemoPainter({
    required this.clip,
    required Set<String> primary,
    required Set<String> secondary,
    required this.cycleU,
    this.backgroundColor = ExerciseDemoPalette.canvas,
    this.showProgressBar = true,
  }) : primary = Set<String>.unmodifiable(primary),
       secondary = Set<String>.unmodifiable(secondary),
       _activeMuscles = Set<String>.unmodifiable({...primary, ...secondary}),
       _sampledPhase = clip.repPhase(cycleU);

  final ExerciseDemoClip clip;
  final Set<String> primary;
  final Set<String> secondary;
  final Set<String> _activeMuscles;
  final double cycleU;
  final Color backgroundColor;
  final bool showProgressBar;
  final (double, double) _sampledPhase;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || size.width <= 0 || size.height <= 0) return;

    final dim = math.min(size.width, size.height);
    final dx = (size.width - dim) * 0.5;
    final dy = (size.height - dim) * 0.5;

    canvas.save();
    canvas.drawRect(Offset.zero & size, Paint()..color = backgroundColor);
    canvas.translate(dx, dy);
    canvas.scale(dim, dim);

    final (phase, effort) = _sampledPhase;
    final frame = clip.samplePhase(phase, activeMuscles: _activeMuscles);

    _drawStageGround(canvas);
    _drawGuides(canvas);

    // Group visible active muscle indices by parent anatomical draw group
    final musclesByGroup = <String, List<int>>{};
    for (
      int i = 0;
      i < clip.muscleMeta.length && i < frame.muscles.length;
      i++
    ) {
      final meta = clip.muscleMeta[i];
      if (!_activeMuscles.contains(meta.slug)) continue;
      if (frame.muscles[i].visibility <= 0.02) continue;
      musclesByGroup.putIfAbsent(meta.group, () => <int>[]).add(i);
    }

    final items = <_DrawItem>[];

    for (final sp in clip.staticProps) {
      items.add(_DrawItem(sp.z, (c) => _drawStaticProp(c, sp)));
    }
    for (final dp in frame.props) {
      items.add(_DrawItem(dp.sortZ, (c) => _drawDynamicProp(c, dp)));
    }

    items.add(
      _DrawItem(
        frame.torsoZ,
        (c) => _drawTorsoCore(
          c,
          frame,
          musclesByGroup['torso'] ?? const [],
          effort,
        ),
      ),
    );

    _enqueueArmChain(
      items,
      frame,
      upperIdx: LimbIndex.uL,
      forearmIdx: LimbIndex.fL,
      handIdx: 0,
      upperKey: 'uL',
      forearmKey: 'fL',
      musclesByGroup: musclesByGroup,
      effort: effort,
    );
    _enqueueArmChain(
      items,
      frame,
      upperIdx: LimbIndex.uR,
      forearmIdx: LimbIndex.fR,
      handIdx: 1,
      upperKey: 'uR',
      forearmKey: 'fR',
      musclesByGroup: musclesByGroup,
      effort: effort,
    );
    _enqueueLegChain(
      items,
      frame,
      thighIdx: LimbIndex.tL,
      shinIdx: LimbIndex.sL,
      shoeIdx: 0,
      thighKey: 'tL',
      shinKey: 'sL',
      musclesByGroup: musclesByGroup,
      effort: effort,
    );
    _enqueueLegChain(
      items,
      frame,
      thighIdx: LimbIndex.tR,
      shinIdx: LimbIndex.sR,
      shoeIdx: 1,
      thighKey: 'tR',
      shinKey: 'sR',
      musclesByGroup: musclesByGroup,
      effort: effort,
    );

    items.sort((a, b) => b.z.compareTo(a.z));
    for (final item in items) {
      item.draw(canvas);
    }

    if (showProgressBar) {
      _drawProgressBar(canvas, phase);
    }

    canvas.restore();
  }

  double _depthBlendT(double segZ, double torsoZ) =>
      ((torsoZ - segZ) / 360.0 + 0.62).clamp(0.0, 1.0);

  Color _stoneFillForDepth(double segZ, double torsoZ) => Color.lerp(
    ExerciseDemoPalette.bodyFar,
    ExerciseDemoPalette.bodyNear,
    _depthBlendT(segZ, torsoZ),
  )!;

  double _outlineForDepth(double segZ, double torsoZ) {
    final t = _depthBlendT(segZ, torsoZ);
    return 0.0092 + (0.0112 - 0.0092) * t;
  }

  /// Strict on-token Ledger muscle fill (never washes out primary/secondary contrast).
  Color? _muscleFill(String slug, double effort, double visibility) {
    if (visibility <= 0.02) return null;
    // Smooth fade only at grazing horizon (vis < 0.45); full crisp Ledger token above 0.45
    final visRamp = (visibility / 0.45).clamp(0.0, 1.0);
    final effAlpha = (0.92 + 0.06 * effort.clamp(0.0, 1.0)) * visRamp;
    if (primary.contains(slug)) {
      return ExerciseDemoPalette.primary.withValues(
        alpha: effAlpha.clamp(0.0, 1.0),
      );
    }
    if (secondary.contains(slug)) {
      return ExerciseDemoPalette.secondary.withValues(
        alpha: (effAlpha * 0.98).clamp(0.0, 1.0),
      );
    }
    return null;
  }

  void _enqueueArmChain(
    List<_DrawItem> items,
    ExerciseDemoFrame frame, {
    required int upperIdx,
    required int forearmIdx,
    required int handIdx,
    required String upperKey,
    required String forearmKey,
    required Map<String, List<int>> musclesByGroup,
    required double effort,
  }) {
    final upper = frame.limbs[upperIdx];
    final forearm = frame.limbs[forearmIdx];
    final hand = frame.hands[handIdx];
    final uMuscles = musclesByGroup[upperKey] ?? const [];
    final fMuscles = musclesByGroup[forearmKey] ?? const [];

    final torsoZ = frame.torsoZ;
    final splitByTorso =
        (upper.zMid > torsoZ + 45.0 && forearm.zMid < torsoZ - 25.0) ||
        (upper.zMid < torsoZ - 45.0 && forearm.zMid > torsoZ + 25.0);

    if (splitByTorso) {
      items.add(
        _DrawItem(upper.zMid, (c) {
          final fill = _stoneFillForDepth(upper.zMid, torsoZ);
          final pU = _limbPath(upper, bulge: 0.003);
          _paintFused(
            c,
            [pU],
            fill,
            outlineW: _outlineForDepth(upper.zMid, torsoZ),
          );
          _drawClippedMuscles(c, pU, frame, uMuscles, effort);
        }),
      );
      items.add(
        _DrawItem(math.min(forearm.zMid, hand.z), (c) {
          final fill = _stoneFillForDepth(forearm.zMid, torsoZ);
          final pF = _limbPath(forearm, bulge: 0.002);
          final pH = Path()
            ..addOval(
              Rect.fromCircle(center: hand.center, radius: hand.radius),
            );
          _paintFused(
            c,
            [pF, pH],
            fill,
            outlineW: _outlineForDepth(forearm.zMid, torsoZ),
          );
          _drawClippedMuscles(c, pF, frame, fMuscles, effort);
        }),
      );
      return;
    }

    final chainZ = math.min(upper.zMid, forearm.zMid);
    items.add(
      _DrawItem(chainZ, (c) {
        final fill = _stoneFillForDepth(
          (upper.zMid + forearm.zMid) * 0.5,
          torsoZ,
        );
        final outW = _outlineForDepth(chainZ, torsoZ);
        final pU = _limbPath(upper, bulge: 0.003);
        final pF = _limbPath(forearm, bulge: 0.002);
        final pH = Path()
          ..addOval(Rect.fromCircle(center: hand.center, radius: hand.radius));

        final foreshortenedOverlap = forearm.zMid < upper.zMid - 75.0;
        if (foreshortenedOverlap) {
          _paintFused(
            c,
            [pU],
            _stoneFillForDepth(upper.zMid, torsoZ),
            outlineW: outW,
          );
          _drawClippedMuscles(c, pU, frame, uMuscles, effort);
          _paintFused(
            c,
            [pF, pH],
            _stoneFillForDepth(forearm.zMid, torsoZ),
            outlineW: outW,
          );
          _drawClippedMuscles(c, pF, frame, fMuscles, effort);
        } else {
          _paintFused(c, [pU, pF, pH], fill, outlineW: outW);
          _drawClippedMuscles(c, pU, frame, uMuscles, effort);
          _drawClippedMuscles(c, pF, frame, fMuscles, effort);
        }
      }),
    );
  }

  void _enqueueLegChain(
    List<_DrawItem> items,
    ExerciseDemoFrame frame, {
    required int thighIdx,
    required int shinIdx,
    required int shoeIdx,
    required String thighKey,
    required String shinKey,
    required Map<String, List<int>> musclesByGroup,
    required double effort,
  }) {
    final thigh = frame.limbs[thighIdx];
    final shin = frame.limbs[shinIdx];
    final shoe = frame.shoes[shoeIdx];
    final tMuscles = musclesByGroup[thighKey] ?? const [];
    final sMuscles = musclesByGroup[shinKey] ?? const [];
    final torsoZ = frame.torsoZ;
    final legZ = thigh.zMid * 0.6 + shin.zMid * 0.4;
    final sortZ = (legZ - torsoZ).abs() < 65.0 ? torsoZ + 18.0 : legZ;

    items.add(
      _DrawItem(sortZ, (c) {
        final fill = _stoneFillForDepth(legZ, torsoZ);
        final outW = _outlineForDepth(legZ, torsoZ);
        final pT = _limbPath(thigh, bulge: 0.005);
        final pS = _limbPath(shin, bulge: 0.004);

        final kneeForeshortened = shin.zMid < thigh.zMid - 120.0;
        if (kneeForeshortened) {
          _paintFused(
            c,
            [pT],
            _stoneFillForDepth(thigh.zMid, torsoZ),
            outlineW: outW,
          );
          _drawClippedMuscles(c, pT, frame, tMuscles, effort);
          _paintFused(
            c,
            [pS],
            _stoneFillForDepth(shin.zMid, torsoZ),
            outlineW: outW,
          );
          _drawClippedMuscles(c, pS, frame, sMuscles, effort);
        } else {
          _paintFused(c, [pT, pS], fill, outlineW: outW);
          _drawClippedMuscles(c, pT, frame, tMuscles, effort);
          _drawClippedMuscles(c, pS, frame, sMuscles, effort);
        }
        _drawShoe(c, shoe, _depthBlendT(legZ, torsoZ));
      }),
    );
  }

  void _drawTorsoCore(
    Canvas canvas,
    ExerciseDemoFrame frame,
    List<int> torsoMuscleIndices,
    double effort,
  ) {
    final torsoPath = _closedSmoothPath(frame.torsoPoints);
    final neckPath = _limbPath(frame.neck);
    final headPath = _closedSmoothPath(frame.headPoints);

    _paintFused(
      canvas,
      [torsoPath, neckPath, headPath],
      ExerciseDemoPalette.bodyNear,
      outlineW: 0.0115,
    );

    canvas.drawPath(
      headPath,
      Paint()
        ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.24)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0034
        ..strokeJoin = StrokeJoin.round,
    );

    _drawClippedMuscles(canvas, torsoPath, frame, torsoMuscleIndices, effort);
  }

  void _drawClippedMuscles(
    Canvas canvas,
    Path clipPath,
    ExerciseDemoFrame frame,
    List<int> indices,
    double effort,
  ) {
    if (indices.isEmpty) return;
    canvas.save();
    canvas.clipPath(clipPath);
    for (final idx in indices) {
      final meta = clip.muscleMeta[idx];
      final patch = frame.muscles[idx];
      final fillCol = _muscleFill(meta.slug, effort, patch.visibility);
      if (fillCol == null || patch.points.length < 3) continue;
      final path = _closedSmoothPath(patch.points);
      canvas.drawPath(path, Paint()..color = fillCol);
      canvas.drawPath(
        path,
        Paint()
          ..color = ExerciseDemoPalette.ink.withValues(
            alpha: 0.56 * patch.visibility,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.0032
          ..strokeJoin = StrokeJoin.round,
      );
      if (patch.points.length >= 6) {
        final a = patch.points[1];
        final b = patch.points[patch.points.length ~/ 2 + 1];
        final mid = Offset.lerp(a, b, 0.5)!;
        final ctrl = Offset.lerp(mid, patch.points[3], 0.28)!;
        final fiber = Path()
          ..moveTo(a.dx + (b.dx - a.dx) * 0.20, a.dy + (b.dy - a.dy) * 0.20)
          ..quadraticBezierTo(
            ctrl.dx,
            ctrl.dy,
            a.dx + (b.dx - a.dx) * 0.80,
            a.dy + (b.dy - a.dy) * 0.80,
          );
        canvas.drawPath(
          fiber,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.28 * patch.visibility)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.0024
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    canvas.restore();
  }

  void _drawShoe(Canvas canvas, ShoeSegment shoe, double depthT) {
    final dx = shoe.toe.dx - shoe.heel.dx;
    final dy = shoe.toe.dy - shoe.heel.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    final fill = Color.lerp(
      ExerciseDemoPalette.propMid,
      ExerciseDemoPalette.propDark,
      depthT,
    )!;
    if (len < 1e-4) {
      canvas.drawCircle(shoe.heel, shoe.radius, Paint()..color = fill);
      return;
    }
    final path = _capsulePath(
      shoe.heel,
      shoe.toe,
      shoe.radius * 0.78,
      shoe.radius * 0.60,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = ExerciseDemoPalette.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0068
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(path, Paint()..color = fill);
    final soleOffset = Offset(0, shoe.radius * 0.42);
    canvas.drawLine(
      shoe.heel + soleOffset,
      shoe.toe + soleOffset,
      Paint()
        ..color = ExerciseDemoPalette.surface.withValues(
          alpha: 0.55 + 0.30 * depthT,
        )
        ..strokeWidth = 0.0036
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawStaticProp(Canvas canvas, StaticPropSpec sp) {
    switch (sp.type) {
      case 'beam':
        final col = sp.tone == 'mid'
            ? ExerciseDemoPalette.propMid
            : ExerciseDemoPalette.propDark;
        final w = sp.data[4].clamp(0.007, 0.024);
        canvas.drawLine(
          Offset(sp.data[0], sp.data[1]),
          Offset(sp.data[2], sp.data[3]),
          Paint()
            ..color = col
            ..strokeWidth = w
            ..strokeCap = StrokeCap.round,
        );
      case 'poly':
        if (sp.points.length < 3) return;
        final path = Path()..addPolygon(sp.points, true);
        final fill = sp.tone == 'pad'
            ? ExerciseDemoPalette.propPad
            : ExerciseDemoPalette.propDark;
        canvas.drawPath(path, Paint()..color = fill);
        canvas.drawPath(
          path,
          Paint()
            ..color = ExerciseDemoPalette.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.0042
            ..strokeJoin = StrokeJoin.round,
        );
      case 'pulley':
        final c = Offset(sp.data[0], sp.data[1]);
        final r = sp.data[2].clamp(0.010, 0.024);
        canvas.drawCircle(c, r, Paint()..color = ExerciseDemoPalette.surface);
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = ExerciseDemoPalette.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.0055,
        );
        canvas.drawCircle(
          c,
          r * 0.35,
          Paint()..color = ExerciseDemoPalette.ink,
        );
    }
  }

  void _drawDynamicProp(Canvas canvas, DynamicPropFrame dp) {
    final d = dp.data;
    switch (dp.type) {
      case 'bar':
      case 'beam':
        final a = Offset(d[0], d[1]);
        final b = Offset(d[2], d[3]);
        final w = d[4].clamp(0.007, 0.022);
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = ExerciseDemoPalette.ink
            ..strokeWidth = w + 0.0045
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = dp.type == 'beam'
                ? ExerciseDemoPalette.propDark
                : ExerciseDemoPalette.propMid
            ..strokeWidth = w
            ..strokeCap = StrokeCap.round,
        );
      case 'kb':
        _drawKettlebell(canvas, d);
      case 'band':
        final a = Offset(d[0], d[1]);
        final b = Offset(d[2], d[3]);
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.78)
            ..strokeWidth = 0.0115
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = ExerciseDemoPalette.propMid
            ..strokeWidth = 0.0068
            ..strokeCap = StrokeCap.round,
        );
      case 'plate':
        _drawCutawayPlateEllipse(canvas, Offset(d[0], d[1]), d[2], d[3], d[4]);
      case 'db':
        _drawDumbbell3D(canvas, d);
      case 'cable':
        canvas.drawLine(
          Offset(d[0], d[1]),
          Offset(d[2], d[3]),
          Paint()
            ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.72)
            ..strokeWidth = 0.0044
            ..strokeCap = StrokeCap.round,
        );
      case 'handle':
        final h = Offset(d[0], d[1]);
        final p = Offset(d[2], d[3]);
        final dir = p - h;
        final len = dir.distance;
        final ux = len > 1e-4 ? dir.dx / len : 0.0;
        final uy = len > 1e-4 ? dir.dy / len : -1.0;
        final px = -uy;
        final py = ux;
        final apex = Offset(h.dx + ux * 0.026, h.dy + uy * 0.026);
        final g1 = Offset(h.dx + px * 0.016, h.dy + py * 0.016);
        final g2 = Offset(h.dx - px * 0.016, h.dy - py * 0.016);
        final stirrup = Path()
          ..moveTo(apex.dx, apex.dy)
          ..lineTo(g1.dx, g1.dy)
          ..lineTo(g2.dx, g2.dy)
          ..close();
        canvas.drawPath(
          stirrup,
          Paint()
            ..color = ExerciseDemoPalette.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.0045
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawLine(
          g1,
          g2,
          Paint()
            ..color = ExerciseDemoPalette.propDark
            ..strokeWidth = 0.0095
            ..strokeCap = StrokeCap.round,
        );
    }
  }

  void _drawKettlebell(Canvas canvas, List<double> d) {
    final h = Offset(d[0], d[1]);
    final b = Offset(d[2], d[3]);
    final r = d[4].clamp(0.014, 0.052);
    final dir = h - b;
    final len = dir.distance;
    final ux = len > 1e-4 ? dir.dx / len : 0.0;
    final uy = len > 1e-4 ? dir.dy / len : -1.0;
    final px = -uy;
    final py = ux;

    // Arch handle from bell shoulders through grip point `h`
    final leftBase = Offset(b.dx + px * r * 0.68, b.dy + py * r * 0.68);
    final rightBase = Offset(b.dx - px * r * 0.68, b.dy - py * r * 0.68);
    final handlePath = Path()
      ..moveTo(leftBase.dx, leftBase.dy)
      ..quadraticBezierTo(
        h.dx + px * r * 0.72,
        h.dy + py * r * 0.72,
        h.dx,
        h.dy,
      )
      ..quadraticBezierTo(
        h.dx - px * r * 0.72,
        h.dy - py * r * 0.72,
        rightBase.dx,
        rightBase.dy,
      );
    canvas.drawPath(
      handlePath,
      Paint()
        ..color = ExerciseDemoPalette.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0115
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      handlePath,
      Paint()
        ..color = ExerciseDemoPalette.propMid
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0058
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Solid iron kettlebell body with subtle editorial highlight arc
    canvas.drawCircle(b, r, Paint()..color = ExerciseDemoPalette.propDark);
    canvas.drawCircle(
      b,
      r,
      Paint()
        ..color = ExerciseDemoPalette.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0068,
    );
    canvas.drawCircle(
      Offset(b.dx - r * 0.24, b.dy - r * 0.24),
      r * 0.22,
      Paint()..color = ExerciseDemoPalette.surface.withValues(alpha: 0.45),
    );
  }

  void _drawCutawayPlateEllipse(
    Canvas canvas,
    Offset center,
    double rx,
    double ry,
    double angleRad,
  ) {
    final safeRx = math.max(rx, 0.008);
    final safeRy = math.max(ry, 0.005);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angleRad);

    final outer = Rect.fromCenter(
      center: Offset.zero,
      width: safeRx * 2,
      height: safeRy * 2,
    );
    canvas.drawOval(
      outer,
      Paint()..color = ExerciseDemoPalette.propDark.withValues(alpha: 0.24),
    );
    canvas.drawOval(
      outer,
      Paint()
        ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0085,
    );
    final inner = Rect.fromCenter(
      center: Offset.zero,
      width: safeRx * 1.46,
      height: safeRy * 1.46,
    );
    canvas.drawOval(
      inner,
      Paint()
        ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.36)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0036,
    );
    final hub = Rect.fromCenter(
      center: Offset.zero,
      width: safeRx * 0.48,
      height: safeRy * 0.48,
    );
    canvas.drawOval(hub, Paint()..color = ExerciseDemoPalette.surface);
    canvas.drawOval(
      hub,
      Paint()
        ..color = ExerciseDemoPalette.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0044,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: safeRx * 0.18,
        height: safeRy * 0.18,
      ),
      Paint()..color = ExerciseDemoPalette.ink,
    );
    canvas.restore();
  }

  void _drawDumbbell3D(Canvas canvas, List<double> d) {
    final p0 = Offset(d[0], d[1]);
    final p1 = Offset(d[2], d[3]);
    final e0Rx = d[5], e0Ry = d[6], e0Ang = d[7], e0Z = d[8];
    final e1Rx = d[9], e1Ry = d[10], e1Ang = d[11], e1Z = d[12];

    void drawHead(Offset c, double rx, double ry, double ang, bool isNear) {
      final sRx = math.max(rx, 0.011);
      final sRy = math.max(ry, 0.008);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(ang);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: sRx * 2,
        height: sRy * 2,
      );
      canvas.drawOval(
        rect,
        Paint()
          ..color = isNear
              ? ExerciseDemoPalette.propDark
              : ExerciseDemoPalette.propMid,
      );
      canvas.drawOval(
        rect,
        Paint()
          ..color = ExerciseDemoPalette.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.0052,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: sRx * 0.72,
          height: sRy * 0.72,
        ),
        Paint()
          ..color = ExerciseDemoPalette.surface.withValues(
            alpha: isNear ? 0.85 : 0.55,
          ),
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: sRx * 0.28,
          height: sRy * 0.28,
        ),
        Paint()..color = ExerciseDemoPalette.ink,
      );
      canvas.restore();
    }

    final e0Far = e0Z >= e1Z;
    if (e0Far) {
      drawHead(p0, e0Rx, e0Ry, e0Ang, false);
    } else {
      drawHead(p1, e1Rx, e1Ry, e1Ang, false);
    }

    canvas.drawLine(
      p0,
      p1,
      Paint()
        ..color = ExerciseDemoPalette.ink
        ..strokeWidth = 0.0135
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      p0,
      p1,
      Paint()
        ..color = ExerciseDemoPalette.propMid
        ..strokeWidth = 0.0082
        ..strokeCap = StrokeCap.round,
    );

    if (e0Far) {
      drawHead(p1, e1Rx, e1Ry, e1Ang, true);
    } else {
      drawHead(p0, e0Rx, e0Ry, e0Ang, true);
    }
  }

  void _drawStageGround(Canvas canvas) {
    final (x0, x1) = clip.groundSpan;
    final cx = (x0 + x1) * 0.5;
    final span = math.max(0.24, x1 - x0);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, clip.floorY + 0.012),
        width: span * 0.94,
        height: 0.042,
      ),
      Paint()..color = ExerciseDemoPalette.surface,
    );
    canvas.drawLine(
      Offset(x0, clip.floorY),
      Offset(x1, clip.floorY),
      Paint()
        ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.16)
        ..strokeWidth = 0.0036
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawGuides(Canvas canvas) {
    if (clip.guides.isEmpty) return;
    canvas.drawPath(
      clip.dashedGuidesPath,
      Paint()
        ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.0036
        ..strokeCap = StrokeCap.round,
    );
    final dotPaint = Paint()
      ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.28);
    for (final pts in clip.guides) {
      if (pts.length < 2) continue;
      canvas.drawCircle(pts.first, 0.0052, dotPaint);
      canvas.drawCircle(pts.last, 0.0052, dotPaint);
    }
  }

  void _drawProgressBar(Canvas canvas, double phase) {
    const y = 0.960;
    const x0 = 0.32;
    const span = 0.36;
    canvas.drawLine(
      const Offset(x0, y),
      const Offset(x0 + span, y),
      Paint()
        ..color = ExerciseDemoPalette.ink.withValues(alpha: 0.09)
        ..strokeWidth = 0.0062
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      const Offset(x0, y),
      Offset(x0 + span * phase.clamp(0.0, 1.0), y),
      Paint()
        ..color = ExerciseDemoPalette.primary.withValues(alpha: 0.88)
        ..strokeWidth = 0.0062
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paintFused(
    Canvas canvas,
    List<Path> paths,
    Color fill, {
    double outlineW = 0.011,
  }) {
    final halo = Paint()
      ..color = ExerciseDemoPalette.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = outlineW
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final body = Paint()..color = fill;
    for (final p in paths) {
      canvas.drawPath(p, halo);
    }
    for (final p in paths) {
      canvas.drawPath(p, body);
    }
  }

  Path _limbPath(LimbCapsule c, {double bulge = 0.0}) =>
      _capsulePath(c.a, c.b, c.r1, c.r2, bulge: bulge);

  Path _capsulePath(
    Offset a,
    Offset b,
    double r1,
    double r2, {
    double bulge = 0.0,
  }) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 1e-4) {
      return Path()
        ..addOval(Rect.fromCircle(center: a, radius: math.max(r1, r2)));
    }
    final ang = math.atan2(dy, dx);
    final midT = (r1 + r2) * 0.5 + bulge;
    final midB = (r1 + r2) * 0.5 + bulge * 0.45;
    final local = Path()
      ..arcTo(
        Rect.fromCircle(center: Offset.zero, radius: r1),
        math.pi * 0.5,
        math.pi,
        false,
      )
      ..cubicTo(len * 0.32, -midT, len * 0.68, -r2 * 1.03, len, -r2)
      ..arcTo(
        Rect.fromCircle(center: Offset(len, 0), radius: r2),
        -math.pi * 0.5,
        math.pi,
        false,
      )
      ..cubicTo(len * 0.68, r2 * 1.03, len * 0.32, midB, 0, r1)
      ..close();
    final m = Matrix4.identity()
      ..translateByDouble(a.dx, a.dy, 0.0, 1.0)
      ..rotateZ(ang);
    return local.transform(m.storage);
  }

  Path _closedSmoothPath(List<Offset> pts) {
    final n = pts.length;
    if (n < 3) return Path();
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    const tension = 1.0 / 6.0;
    for (int i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % n];
      final p3 = pts[(i + 2) % n];
      path.cubicTo(
        p1.dx + (p2.dx - p0.dx) * tension,
        p1.dy + (p2.dy - p0.dy) * tension,
        p2.dx - (p3.dx - p1.dx) * tension,
        p2.dy - (p3.dy - p1.dy) * tension,
        p2.dx,
        p2.dy,
      );
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(ExerciseDemoPainter oldDelegate) {
    if (!identical(oldDelegate.clip, clip)) return true;
    if (oldDelegate.backgroundColor != backgroundColor) return true;
    if (oldDelegate.showProgressBar != showProgressBar) return true;
    if (!setEquals(oldDelegate.primary, primary)) return true;
    if (!setEquals(oldDelegate.secondary, secondary)) return true;
    // Compare resolved (phase, effort) instead of raw cycleU so peak & rest holds
    // skip redundant 60 fps canvas repaints!
    final (oldP, oldE) = oldDelegate._sampledPhase;
    final (newP, newE) = _sampledPhase;
    return (oldP - newP).abs() > 1e-4 || (oldE - newE).abs() > 1e-4;
  }
}

class _DrawItem {
  const _DrawItem(this.z, this.draw);
  final double z;
  final void Function(Canvas) draw;
}
