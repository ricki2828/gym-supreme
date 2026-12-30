import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Offset, Path;

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// Immutable data model and 60 fps Catmull-Rom interpolator for Gym Supreme's
/// 3D-solved -> 2D Ledger vector exercise demos.
///
/// Supports both:
/// - **Per-lift lazy assets** (`ExerciseDemoClip.loadAsset('assets/exercise_demos/<id>.json')`),
///   which avoids decoding a >1 MB combined catalog on the UI isolate when scaled to 103 lifts.
/// - **Combined bundles** (`ExerciseDemoBundle.loadAsset('assets/exercise_demos/demos_gate.json')`).
///
/// Zero runtime 3D dependencies: Blender 4.0.2 solves 3D kinematics offline and
/// exports compact quantized 2D projected keyframes, while primary/secondary
/// muscle colors are supplied dynamically at runtime from `assets/exercises.json`.
class ExerciseDemoBundle {
  const ExerciseDemoBundle({required this.version, required this.exercises});

  final int version;
  final Map<String, ExerciseDemoClip> exercises;

  ExerciseDemoClip? operator [](String exerciseId) => exercises[exerciseId];

  static Future<ExerciseDemoBundle> loadAsset(
    String assetPath, {
    AssetBundle? bundle,
  }) async {
    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    return ExerciseDemoBundle.fromJsonString(raw);
  }

  factory ExerciseDemoBundle.fromJsonString(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException(
        'ExerciseDemoBundle root must be a JSON object',
      );
    }
    return ExerciseDemoBundle.fromJson(decoded);
  }

  factory ExerciseDemoBundle.fromJson(Map<String, Object?> json) {
    final version = _requireInt(json['v'], 'v');
    if (version != 1) {
      throw FormatException('Unsupported ExerciseDemoBundle version: $version');
    }
    final q = _requirePositiveDouble(json['q'], 'q');
    final invQ = 1.0 / q;
    final rawExercises = json['exercises'];
    if (rawExercises is! Map<String, Object?>) {
      throw const FormatException(
        'Missing exercises map in ExerciseDemoBundle',
      );
    }
    final parsed = <String, ExerciseDemoClip>{};
    for (final entry in rawExercises.entries) {
      final exMap = entry.value;
      if (exMap is! Map<String, Object?>) {
        throw FormatException('Invalid exercise payload for ${entry.key}');
      }
      parsed[entry.key] = ExerciseDemoClip.fromJson(entry.key, exMap, invQ);
    }
    return ExerciseDemoBundle(version: version, exercises: parsed);
  }
}

class ExerciseDemoClip {
  ExerciseDemoClip({
    required this.id,
    required this.duration,
    required List<double> tempo,
    required this.peakPhase,
    required this.floorY,
    required this.groundSpan,
    required this.guides,
    required this.staticProps,
    required this.muscleMeta,
    required this.frames,
  }) : tempo = List.unmodifiable(tempo) {
    if (this.tempo.length < 4) {
      throw FormatException('Clip "$id" requires 4 tempo values');
    }
    // lift + hold + lower must fit in one cycle; the rest is the bottom pause.
    if (this.tempo.any((v) => !v.isFinite || v < 0) ||
        this.tempo[0] + this.tempo[1] + this.tempo[2] > 1.0 + 1e-6) {
      throw FormatException('Clip "$id" tempo out of range: ${this.tempo}');
    }
    if (frames.isEmpty) {
      throw FormatException('Clip "$id" must contain at least 1 frame');
    }
    final first = frames.first;
    final torsoLen = first.torsoPoints.length;
    final headLen = first.headPoints.length;
    final muscleCount = muscleMeta.length;
    final propCount = first.props.length;
    for (int fi = 0; fi < frames.length; fi++) {
      final f = frames[fi];
      if (f.torsoPoints.length != torsoLen || f.headPoints.length != headLen) {
        throw FormatException(
          'Clip "$id" frame $fi has ragged silhouette lengths',
        );
      }
      if (f.limbs.length != 8 || f.hands.length != 2 || f.shoes.length != 2) {
        throw FormatException(
          'Clip "$id" frame $fi has invalid limb/hand/shoe counts',
        );
      }
      if (f.muscles.length != muscleCount) {
        throw FormatException(
          'Clip "$id" frame $fi muscle count != muscleMeta count',
        );
      }
      if (f.props.length != propCount) {
        throw FormatException('Clip "$id" frame $fi has ragged prop count');
      }
      // Interpolation pairs prop i with prop i of the next frame.
      for (int pi = 0; pi < propCount; pi++) {
        if (f.props[pi].type != first.props[pi].type ||
            f.props[pi].data.length != first.props[pi].data.length) {
          throw FormatException(
            'Clip "$id" frame $fi prop $pi differs from frame 0',
          );
        }
      }
      for (int mi = 0; mi < muscleCount; mi++) {
        if (f.muscles[mi].points.length != first.muscles[mi].points.length) {
          throw FormatException(
            'Clip "$id" frame $fi muscle $mi has ragged vertex count',
          );
        }
      }
    }
  }

  final String id;
  final Duration duration;
  final List<double> tempo;
  final double peakPhase;
  final double floorY;
  final (double, double) groundSpan;
  final List<List<Offset>> guides;
  final List<StaticPropSpec> staticProps;
  final List<MuscleTrackMeta> muscleMeta;
  final List<ExerciseDemoFrame> frames;

  /// Lazily pre-computed dashed guide path (avoids per-frame `computeMetrics` at 60 fps).
  Path? _cachedDashedGuides;
  Path get dashedGuidesPath => _cachedDashedGuides ??= _buildDashedGuidesPath();

  static Future<ExerciseDemoClip> loadAsset(
    String assetPath, {
    AssetBundle? bundle,
  }) async {
    // The repository's LRU is the only cache: the bundle must not keep the raw
    // JSON of every lift ever opened.
    final raw = await (bundle ?? rootBundle).loadString(
      assetPath,
      cache: false,
    );
    return ExerciseDemoClip.fromJsonString(raw);
  }

  factory ExerciseDemoClip.fromJsonString(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException(
        'ExerciseDemoClip root must be a JSON object',
      );
    }
    final version = _requireInt(decoded['v'], 'v');
    if (version != 1) {
      throw FormatException('Unsupported ExerciseDemoClip version: $version');
    }
    final q = _requirePositiveDouble(decoded['q'], 'q');
    final id = decoded['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Standalone ExerciseDemoClip missing "id"');
    }
    return ExerciseDemoClip.fromJson(id, decoded, 1.0 / q);
  }

  factory ExerciseDemoClip.fromJson(
    String id,
    Map<String, Object?> json,
    double invQ,
  ) {
    final tempoRawObj = json['tempo'];
    if (tempoRawObj is! List<Object?> || tempoRawObj.length < 4) {
      throw FormatException('Clip "$id" invalid tempo array');
    }
    final tempoRaw = tempoRawObj
        .map((e) => _requireDouble(e, 'tempo'))
        .toList(growable: false);

    final gSpanObj = json['gSpan'];
    if (gSpanObj is! List<Object?> || gSpanObj.length < 2) {
      throw FormatException('Clip "$id" invalid gSpan');
    }

    final guidesRaw = _optionalList(json['guides'], 'guides') ?? const [];
    final guides = <List<Offset>>[
      for (final g in guidesRaw)
        () {
          if (g is! List<Object?>) {
            throw FormatException('Clip "$id" guide track must be a list');
          }
          return <Offset>[
            for (final pt in g)
              () {
                if (pt is! List<Object?> || pt.length < 2) {
                  throw FormatException(
                    'Clip "$id" guide point must have at least 2 coordinates',
                  );
                }
                return Offset(
                  _requireDouble(pt[0], 'guide.x') * invQ,
                  _requireDouble(pt[1], 'guide.y') * invQ,
                );
              }(),
          ];
        }(),
    ];
    final sPropsRaw = _optionalList(json['sProps'], 'sProps') ?? const [];
    final staticProps = <StaticPropSpec>[
      for (final sp in sPropsRaw)
        () {
          if (sp is! Map<String, Object?>) {
            throw FormatException('Clip "$id" static prop must be an object');
          }
          return StaticPropSpec.fromJson(sp, invQ);
        }(),
    ];
    final mMetaRaw = _optionalList(json['mMeta'], 'mMeta') ?? const [];
    final muscleMeta = <MuscleTrackMeta>[
      for (final m in mMetaRaw)
        () {
          if (m is! List<Object?> ||
              m.length < 2 ||
              m[0] is! String ||
              m[1] is! String) {
            throw FormatException(
              'Clip "$id" mMeta entry must be [slug, group]',
            );
          }
          return MuscleTrackMeta(slug: m[0]! as String, group: m[1]! as String);
        }(),
    ];
    final framesRaw = json['frames'];
    if (framesRaw is! List<Object?> || framesRaw.isEmpty) {
      throw FormatException('Clip "$id" has empty frames');
    }
    final frames = <ExerciseDemoFrame>[
      for (final f in framesRaw)
        () {
          if (f is! Map<String, Object?>) {
            throw FormatException('Clip "$id" frame must be an object');
          }
          return ExerciseDemoFrame.fromJson(f, invQ);
        }(),
    ];
    final durationMs = _requireInt(json['dur'], 'dur').clamp(200, 30000);
    return ExerciseDemoClip(
      id: id,
      // Data-driven rep cycle length from clip JSON (not a hardcoded UI timing).
      duration: Duration(
        microseconds: durationMs * Duration.microsecondsPerMillisecond,
      ),
      tempo: tempoRaw,
      peakPhase: _requireDouble(json['peak'], 'peak').clamp(0.0, 1.0),
      floorY: _requireDouble(json['floorY'], 'floorY') * invQ,
      groundSpan: (
        _requireDouble(gSpanObj[0], 'gSpan[0]') * invQ,
        _requireDouble(gSpanObj[1], 'gSpan[1]') * invQ,
      ),
      guides: guides,
      staticProps: staticProps,
      muscleMeta: muscleMeta,
      frames: frames,
    );
  }

  /// Asymmetric ease-in-out rep phase `(p, effort)` for normalized cycle `u` in `0..1`.
  (double, double) repPhase(double u) {
    final t1 = tempo[0];
    final h1 = tempo[1];
    final t2 = tempo[2];
    final wrapped = u.isNaN || !u.isFinite ? 0.0 : (u % 1.0 + 1.0) % 1.0;
    if (wrapped < t1) {
      final x = _easeInOutCubic(wrapped / math.max(1e-6, t1));
      return (x, 0.35 + 0.55 * x);
    }
    if (wrapped < t1 + h1) {
      return (1.0, 1.0);
    }
    if (wrapped < t1 + h1 + t2) {
      final x = _easeInOutCubic((wrapped - t1 - h1) / math.max(1e-6, t2));
      return (1.0 - x, 1.0 - 0.55 * x);
    }
    return (0.0, 0.30);
  }

  /// Interpolates smoothly at rep phase `p` in `0..1` using Catmull-Rom splines.
  ///
  /// When [activeMuscles] is provided, inactive muscle tracks are skipped without
  /// allocating interpolated vertex lists (zero extra 60 fps overhead even when
  /// all 16 taxonomy slugs are exported in the JSON).
  ExerciseDemoFrame samplePhase(double p, {Set<String>? activeMuscles}) {
    if (frames.length <= 1) return frames.first;
    final clamped = p.clamp(0.0, 1.0);
    final scaled = clamped * (frames.length - 1);
    final i1 = scaled.floor().clamp(0, frames.length - 2);
    final t = scaled - i1;
    final i0 = (i1 - 1).clamp(0, frames.length - 1);
    final i2 = (i1 + 1).clamp(0, frames.length - 1);
    final i3 = (i1 + 2).clamp(0, frames.length - 1);
    return ExerciseDemoFrame.catmullRom(
      frames[i0],
      frames[i1],
      frames[i2],
      frames[i3],
      t,
      muscleMeta: muscleMeta,
      activeMuscles: activeMuscles,
    );
  }

  Path _buildDashedGuidesPath() {
    final dashed = Path();
    for (final pts in guides) {
      if (pts.length < 2) continue;
      final smooth = _openSmoothPath(pts);
      for (final m in smooth.computeMetrics()) {
        for (double d = 0; d < m.length; d += 0.022) {
          dashed.addPath(
            m.extractPath(d, math.min(d + 0.011, m.length)),
            Offset.zero,
          );
        }
      }
    }
    return dashed;
  }

  static Path _openSmoothPath(List<Offset> pts) {
    final n = pts.length;
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    if (n == 2) {
      path.lineTo(pts[1].dx, pts[1].dy);
      return path;
    }
    const tension = 1.0 / 6.0;
    for (int i = 0; i < n - 1; i++) {
      final p0 = pts[math.max(0, i - 1)];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[math.min(n - 1, i + 2)];
      path.cubicTo(
        p1.dx + (p2.dx - p0.dx) * tension,
        p1.dy + (p2.dy - p0.dy) * tension,
        p2.dx - (p3.dx - p1.dx) * tension,
        p2.dy - (p3.dy - p1.dy) * tension,
        p2.dx,
        p2.dy,
      );
    }
    return path;
  }

  static double _easeInOutCubic(double t) {
    final x = t.clamp(0.0, 1.0);
    return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
  }
}

class MuscleTrackMeta {
  const MuscleTrackMeta({required this.slug, required this.group});

  final String slug;
  final String group;
}

class StaticPropSpec {
  const StaticPropSpec({
    required this.type,
    required this.tone,
    required this.z,
    required this.data,
    required this.points,
  });

  final String type;
  final String tone;
  final double z;
  final List<double> data;
  final List<Offset> points;

  factory StaticPropSpec.fromJson(Map<String, Object?> json, double invQ) {
    final type = json['t'];
    if (type is! String || type.isEmpty) {
      throw const FormatException('StaticPropSpec missing string "t"');
    }
    final tone = json['tone'] ?? 'dark';
    if (tone is! String) {
      throw const FormatException('StaticPropSpec "tone" must be a string');
    }
    if (type == 'poly') {
      final rawPts = json['pts'];
      if (rawPts is! List<Object?> || rawPts.length < 6) {
        throw const FormatException('StaticPropSpec poly requires >= 6 coords');
      }
      return StaticPropSpec(
        type: type,
        tone: tone,
        z: _requireDouble(json['z'], 'poly.z'),
        data: const [],
        points: _parseOffsets(rawPts, invQ),
      );
    }
    final rawDObj = json['d'];
    if (rawDObj is! List<Object?>) {
      throw FormatException('StaticPropSpec "$type" missing "d" array');
    }
    final rawD = rawDObj
        .map((e) => _requireDouble(e, 'sProp.d'))
        .toList(growable: false);
    if (type == 'beam') {
      if (rawD.length < 6) {
        throw const FormatException('StaticPropSpec beam requires 6 values');
      }
      return StaticPropSpec(
        type: type,
        tone: tone,
        z: rawD[5],
        data: [
          rawD[0] * invQ,
          rawD[1] * invQ,
          rawD[2] * invQ,
          rawD[3] * invQ,
          rawD[4] * invQ,
        ],
        points: const [],
      );
    }
    if (rawD.length < 4) {
      throw FormatException('StaticPropSpec "$type" requires >= 4 values');
    }
    return StaticPropSpec(
      type: type,
      tone: tone,
      z: rawD[3],
      data: [rawD[0] * invQ, rawD[1] * invQ, rawD[2] * invQ],
      points: const [],
    );
  }
}

class LimbCapsule {
  const LimbCapsule({
    required this.a,
    required this.b,
    required this.r1,
    required this.r2,
    required this.zA,
    required this.zB,
  });

  final Offset a;
  final Offset b;
  final double r1;
  final double r2;
  final double zA;
  final double zB;

  double get zMid => (zA + zB) * 0.5;
  double get zMin => math.min(zA, zB);

  static LimbCapsule catmullRom(
    LimbCapsule p0,
    LimbCapsule p1,
    LimbCapsule p2,
    LimbCapsule p3,
    double t,
  ) {
    return LimbCapsule(
      a: _crOffset(p0.a, p1.a, p2.a, p3.a, t),
      b: _crOffset(p0.b, p1.b, p2.b, p3.b, t),
      r1: _lerp(p1.r1, p2.r1, t),
      r2: _lerp(p1.r2, p2.r2, t),
      zA: _lerp(p1.zA, p2.zA, t),
      zB: _lerp(p1.zB, p2.zB, t),
    );
  }
}

class HandDisc {
  const HandDisc({required this.center, required this.radius, required this.z});

  final Offset center;
  final double radius;
  final double z;

  static HandDisc catmullRom(
    HandDisc p0,
    HandDisc p1,
    HandDisc p2,
    HandDisc p3,
    double t,
  ) {
    return HandDisc(
      center: _crOffset(p0.center, p1.center, p2.center, p3.center, t),
      radius: _lerp(p1.radius, p2.radius, t),
      z: _lerp(p1.z, p2.z, t),
    );
  }
}

class ShoeSegment {
  const ShoeSegment({
    required this.heel,
    required this.toe,
    required this.radius,
    required this.z,
  });

  final Offset heel;
  final Offset toe;
  final double radius;
  final double z;

  static ShoeSegment catmullRom(
    ShoeSegment p0,
    ShoeSegment p1,
    ShoeSegment p2,
    ShoeSegment p3,
    double t,
  ) {
    return ShoeSegment(
      heel: _crOffset(p0.heel, p1.heel, p2.heel, p3.heel, t),
      toe: _crOffset(p0.toe, p1.toe, p2.toe, p3.toe, t),
      radius: _lerp(p1.radius, p2.radius, t),
      z: _lerp(p1.z, p2.z, t),
    );
  }
}

class MusclePatchFrame {
  const MusclePatchFrame({
    required this.visibility,
    required this.z,
    required this.points,
  });

  static const MusclePatchFrame hidden = MusclePatchFrame(
    visibility: 0.0,
    z: 0.0,
    points: [],
  );

  final double visibility;
  final double z;
  final List<Offset> points;

  static MusclePatchFrame catmullRom(
    MusclePatchFrame p0,
    MusclePatchFrame p1,
    MusclePatchFrame p2,
    MusclePatchFrame p3,
    double t,
  ) {
    final vis = _lerp(p1.visibility, p2.visibility, t).clamp(0.0, 1.0);
    if (vis <= 0.02) return hidden;
    final len = p1.points.length;
    return MusclePatchFrame(
      visibility: vis,
      z: _lerp(p1.z, p2.z, t),
      points: [
        for (int i = 0; i < len; i++)
          _crOffset(p0.points[i], p1.points[i], p2.points[i], p3.points[i], t),
      ],
    );
  }
}

class DynamicPropFrame {
  const DynamicPropFrame({required this.type, required this.data});

  final String type;
  final List<double> data;

  double get sortZ => switch (type) {
    'bar' || 'beam' || 'plate' || 'kb' => data[5],
    'db' => data[4],
    'cable' || 'handle' || 'band' => data[4],
    _ => 0.0,
  };

  static DynamicPropFrame fromJson(Map<String, Object?> json, double invQ) {
    final type = json['t'];
    if (type is! String || type.isEmpty) {
      throw const FormatException('DynamicPropFrame missing string "t"');
    }
    final rawObj = json['d'];
    if (rawObj is! List<Object?>) {
      throw FormatException('DynamicPropFrame "$type" missing "d" array');
    }
    final raw = rawObj
        .map((e) => _requireDouble(e, 'prop.d'))
        .toList(growable: false);
    void need(int n) {
      if (raw.length < n) {
        throw FormatException('DynamicPropFrame "$type" requires $n values');
      }
    }

    final scaled = switch (type) {
      'bar' || 'beam' => () {
        need(6);
        return [
          raw[0] * invQ,
          raw[1] * invQ,
          raw[2] * invQ,
          raw[3] * invQ,
          raw[4] * invQ,
          raw[5],
        ];
      }(),
      'kb' => () {
        need(6);
        return [
          raw[0] * invQ,
          raw[1] * invQ,
          raw[2] * invQ,
          raw[3] * invQ,
          raw[4] * invQ,
          raw[5],
        ];
      }(),
      'plate' => () {
        need(6);
        return [
          raw[0] * invQ,
          raw[1] * invQ,
          raw[2] * invQ,
          raw[3] * invQ,
          raw[4] * 0.1 * math.pi / 180.0,
          raw[5],
        ];
      }(),
      'db' => () {
        need(13);
        return [
          raw[0] * invQ,
          raw[1] * invQ,
          raw[2] * invQ,
          raw[3] * invQ,
          raw[4],
          raw[5] * invQ,
          raw[6] * invQ,
          raw[7] * 0.1 * math.pi / 180.0,
          raw[8],
          raw[9] * invQ,
          raw[10] * invQ,
          raw[11] * 0.1 * math.pi / 180.0,
          raw[12],
        ];
      }(),
      'cable' || 'handle' || 'band' => () {
        need(5);
        return [
          raw[0] * invQ,
          raw[1] * invQ,
          raw[2] * invQ,
          raw[3] * invQ,
          raw[4],
        ];
      }(),
      _ => raw,
    };
    return DynamicPropFrame(type: type, data: scaled);
  }

  static DynamicPropFrame catmullRom(
    DynamicPropFrame p0,
    DynamicPropFrame p1,
    DynamicPropFrame p2,
    DynamicPropFrame p3,
    double t,
  ) {
    final d0 = p0.data;
    final d1 = p1.data;
    final d2 = p2.data;
    final d3 = p3.data;
    switch (p1.type) {
      case 'bar':
      case 'beam':
      case 'kb':
        return DynamicPropFrame(
          type: p1.type,
          data: [
            _cr(d0[0], d1[0], d2[0], d3[0], t),
            _cr(d0[1], d1[1], d2[1], d3[1], t),
            _cr(d0[2], d1[2], d2[2], d3[2], t),
            _cr(d0[3], d1[3], d2[3], d3[3], t),
            _lerp(d1[4], d2[4], t),
            _lerp(d1[5], d2[5], t),
          ],
        );
      case 'plate':
        return DynamicPropFrame(
          type: 'plate',
          data: [
            _cr(d0[0], d1[0], d2[0], d3[0], t),
            _cr(d0[1], d1[1], d2[1], d3[1], t),
            _lerp(d1[2], d2[2], t),
            _lerp(d1[3], d2[3], t),
            _lerpEllipseAngle(d1[4], d2[4], t),
            _lerp(d1[5], d2[5], t),
          ],
        );
      case 'db':
        return DynamicPropFrame(
          type: 'db',
          data: [
            _cr(d0[0], d1[0], d2[0], d3[0], t),
            _cr(d0[1], d1[1], d2[1], d3[1], t),
            _cr(d0[2], d1[2], d2[2], d3[2], t),
            _cr(d0[3], d1[3], d2[3], d3[3], t),
            _lerp(d1[4], d2[4], t),
            _lerp(d1[5], d2[5], t),
            _lerp(d1[6], d2[6], t),
            _lerpEllipseAngle(d1[7], d2[7], t),
            _lerp(d1[8], d2[8], t),
            _lerp(d1[9], d2[9], t),
            _lerp(d1[10], d2[10], t),
            _lerpEllipseAngle(d1[11], d2[11], t),
            _lerp(d1[12], d2[12], t),
          ],
        );
      case 'cable':
      case 'handle':
      case 'band':
        return DynamicPropFrame(
          type: p1.type,
          data: [
            _cr(d0[0], d1[0], d2[0], d3[0], t),
            _cr(d0[1], d1[1], d2[1], d3[1], t),
            _cr(d0[2], d1[2], d2[2], d3[2], t),
            _cr(d0[3], d1[3], d2[3], d3[3], t),
            _lerp(d1[4], d2[4], t),
          ],
        );
      default:
        return p1;
    }
  }
}

/// Limb index order matching `tools/exercise_demos/export_demos.py`.
abstract final class LimbIndex {
  static const int uL = 0;
  static const int fL = 1;
  static const int uR = 2;
  static const int fR = 3;
  static const int tL = 4;
  static const int sL = 5;
  static const int tR = 6;
  static const int sR = 7;
}

class ExerciseDemoFrame {
  const ExerciseDemoFrame({
    required this.torsoZ,
    required this.torsoPoints,
    required this.neck,
    required this.headZ,
    required this.headPoints,
    required this.limbs,
    required this.hands,
    required this.shoes,
    required this.muscles,
    required this.props,
  });

  final double torsoZ;
  final List<Offset> torsoPoints;
  final LimbCapsule neck;
  final double headZ;
  final List<Offset> headPoints;
  final List<LimbCapsule> limbs;
  final List<HandDisc> hands;
  final List<ShoeSegment> shoes;
  final List<MusclePatchFrame> muscles;
  final List<DynamicPropFrame> props;

  factory ExerciseDemoFrame.fromJson(Map<String, Object?> json, double invQ) {
    final tRaw = _optionalList(json['t'], 't');
    if (tRaw == null || tRaw.length < 7) {
      throw const FormatException('Invalid torso silhouette in frame');
    }
    final torsoZ = _requireDouble(tRaw[0], 'torso.z');
    final torsoPts = _parseOffsets(tRaw.sublist(1), invQ);

    final nRaw = _optionalList(json['n'], 'n');
    if (nRaw == null || nRaw.length < 7) {
      throw const FormatException('Invalid neck segment in frame');
    }
    final neckZ = _requireDouble(nRaw[6], 'neck.z');
    final neck = LimbCapsule(
      a: Offset(
        _requireDouble(nRaw[0], 'neck.x0') * invQ,
        _requireDouble(nRaw[1], 'neck.y0') * invQ,
      ),
      b: Offset(
        _requireDouble(nRaw[2], 'neck.x1') * invQ,
        _requireDouble(nRaw[3], 'neck.y1') * invQ,
      ),
      r1: _requireDouble(nRaw[4], 'neck.r1') * invQ,
      r2: _requireDouble(nRaw[5], 'neck.r2') * invQ,
      zA: neckZ,
      zB: neckZ,
    );

    final hRaw = _optionalList(json['h'], 'h');
    if (hRaw == null || hRaw.length < 7) {
      throw const FormatException('Invalid head silhouette in frame');
    }
    final headZ = _requireDouble(hRaw[0], 'head.z');
    final headPts = _parseOffsets(hRaw.sublist(1), invQ);

    final lRaw = _optionalList(json['l'], 'l');
    if (lRaw == null || lRaw.length != 8) {
      throw const FormatException('Frame must contain exactly 8 limb segments');
    }
    final limbs = <LimbCapsule>[
      for (final seg in lRaw)
        () {
          if (seg is! List<Object?> || seg.length < 8) {
            throw const FormatException('Limb segment requires 8 values');
          }
          return LimbCapsule(
            a: Offset(
              _requireDouble(seg[0], 'limb.ax') * invQ,
              _requireDouble(seg[1], 'limb.ay') * invQ,
            ),
            b: Offset(
              _requireDouble(seg[2], 'limb.bx') * invQ,
              _requireDouble(seg[3], 'limb.by') * invQ,
            ),
            r1: _requireDouble(seg[4], 'limb.r1') * invQ,
            r2: _requireDouble(seg[5], 'limb.r2') * invQ,
            zA: _requireDouble(seg[6], 'limb.zA'),
            zB: _requireDouble(seg[7], 'limb.zB'),
          );
        }(),
    ];

    final hdRaw = _optionalList(json['hd'], 'hd');
    if (hdRaw == null || hdRaw.length != 2) {
      throw const FormatException('Frame must contain exactly 2 hands');
    }
    final hands = <HandDisc>[
      for (final h in hdRaw)
        () {
          if (h is! List<Object?> || h.length < 4) {
            throw const FormatException('Hand entry requires 4 values');
          }
          return HandDisc(
            center: Offset(
              _requireDouble(h[0], 'hand.x') * invQ,
              _requireDouble(h[1], 'hand.y') * invQ,
            ),
            radius: _requireDouble(h[2], 'hand.r') * invQ,
            z: _requireDouble(h[3], 'hand.z'),
          );
        }(),
    ];

    final shRaw = _optionalList(json['sh'], 'sh');
    if (shRaw == null || shRaw.length != 2) {
      throw const FormatException('Frame must contain exactly 2 shoes');
    }
    final shoes = <ShoeSegment>[
      for (final sh in shRaw)
        () {
          if (sh is! List<Object?> || sh.length < 6) {
            throw const FormatException('Shoe entry requires 6 values');
          }
          return ShoeSegment(
            heel: Offset(
              _requireDouble(sh[0], 'shoe.hx') * invQ,
              _requireDouble(sh[1], 'shoe.hy') * invQ,
            ),
            toe: Offset(
              _requireDouble(sh[2], 'shoe.tx') * invQ,
              _requireDouble(sh[3], 'shoe.ty') * invQ,
            ),
            radius: _requireDouble(sh[4], 'shoe.r') * invQ,
            z: _requireDouble(sh[5], 'shoe.z'),
          );
        }(),
    ];

    final mRaw = _optionalList(json['m'], 'm') ?? const [];
    final muscles = <MusclePatchFrame>[
      for (final m in mRaw)
        () {
          if (m is! List<Object?> || m.length < 8) {
            throw const FormatException('Muscle patch requires >= 8 values');
          }
          return MusclePatchFrame(
            visibility: (_requireDouble(m[0], 'muscle.vis') / 100.0).clamp(
              0.0,
              1.0,
            ),
            z: _requireDouble(m[1], 'muscle.z'),
            points: _parseOffsets(m.sublist(2), invQ),
          );
        }(),
    ];

    final prRaw = _optionalList(json['pr'], 'pr') ?? const [];
    final props = <DynamicPropFrame>[
      for (final p in prRaw)
        () {
          if (p is! Map<String, Object?>) {
            throw const FormatException('Dynamic prop must be an object');
          }
          return DynamicPropFrame.fromJson(p, invQ);
        }(),
    ];

    return ExerciseDemoFrame(
      torsoZ: torsoZ,
      torsoPoints: torsoPts,
      neck: neck,
      headZ: headZ,
      headPoints: headPts,
      limbs: limbs,
      hands: hands,
      shoes: shoes,
      muscles: muscles,
      props: props,
    );
  }

  static ExerciseDemoFrame catmullRom(
    ExerciseDemoFrame f0,
    ExerciseDemoFrame f1,
    ExerciseDemoFrame f2,
    ExerciseDemoFrame f3,
    double t, {
    List<MuscleTrackMeta>? muscleMeta,
    Set<String>? activeMuscles,
  }) {
    return ExerciseDemoFrame(
      torsoZ: _lerp(f1.torsoZ, f2.torsoZ, t),
      torsoPoints: [
        for (int i = 0; i < f1.torsoPoints.length; i++)
          _crOffset(
            f0.torsoPoints[i],
            f1.torsoPoints[i],
            f2.torsoPoints[i],
            f3.torsoPoints[i],
            t,
          ),
      ],
      neck: LimbCapsule.catmullRom(f0.neck, f1.neck, f2.neck, f3.neck, t),
      headZ: _lerp(f1.headZ, f2.headZ, t),
      headPoints: [
        for (int i = 0; i < f1.headPoints.length; i++)
          _crOffset(
            f0.headPoints[i],
            f1.headPoints[i],
            f2.headPoints[i],
            f3.headPoints[i],
            t,
          ),
      ],
      limbs: [
        for (int i = 0; i < f1.limbs.length; i++)
          LimbCapsule.catmullRom(
            f0.limbs[i],
            f1.limbs[i],
            f2.limbs[i],
            f3.limbs[i],
            t,
          ),
      ],
      hands: [
        for (int i = 0; i < f1.hands.length; i++)
          HandDisc.catmullRom(
            f0.hands[i],
            f1.hands[i],
            f2.hands[i],
            f3.hands[i],
            t,
          ),
      ],
      shoes: [
        for (int i = 0; i < f1.shoes.length; i++)
          ShoeSegment.catmullRom(
            f0.shoes[i],
            f1.shoes[i],
            f2.shoes[i],
            f3.shoes[i],
            t,
          ),
      ],
      muscles: [
        for (int i = 0; i < f1.muscles.length; i++)
          if (activeMuscles != null &&
              muscleMeta != null &&
              i < muscleMeta.length &&
              !activeMuscles.contains(muscleMeta[i].slug))
            MusclePatchFrame.hidden
          else
            MusclePatchFrame.catmullRom(
              f0.muscles[i],
              f1.muscles[i],
              f2.muscles[i],
              f3.muscles[i],
              t,
            ),
      ],
      props: [
        for (int i = 0; i < f1.props.length; i++)
          DynamicPropFrame.catmullRom(
            f0.props[i],
            f1.props[i],
            f2.props[i],
            f3.props[i],
            t,
          ),
      ],
    );
  }
}

List<Object?>? _optionalList(Object? v, String name) {
  if (v == null || v is List<Object?>) return v as List<Object?>?;
  throw FormatException('Expected a list for "$name"');
}

int _requireInt(Object? v, String name) {
  if (v is num && v.isFinite) return v.toInt();
  throw FormatException('Expected finite int for "$name"');
}

double _requireDouble(Object? v, String name) {
  if (v is num && v.isFinite) return v.toDouble();
  throw FormatException('Expected finite number for "$name"');
}

double _requirePositiveDouble(Object? v, String name) {
  final d = _requireDouble(v, name);
  if (d <= 0.0) throw FormatException('Expected "$name" > 0, got $d');
  return d;
}

List<Offset> _parseOffsets(List<Object?> flat, double invQ) {
  final out = <Offset>[];
  for (int i = 0; i + 1 < flat.length; i += 2) {
    out.add(
      Offset(
        _requireDouble(flat[i], 'pt.x') * invQ,
        _requireDouble(flat[i + 1], 'pt.y') * invQ,
      ),
    );
  }
  return out;
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _cr(double p0, double p1, double p2, double p3, double t) {
  final t2 = t * t;
  final t3 = t2 * t;
  return 0.5 *
      ((2.0 * p1) +
          (-p0 + p2) * t +
          (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 +
          (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3);
}

Offset _crOffset(Offset p0, Offset p1, Offset p2, Offset p3, double t) =>
    Offset(
      _cr(p0.dx, p1.dx, p2.dx, p3.dx, t),
      _cr(p0.dy, p1.dy, p2.dy, p3.dy, t),
    );

double _lerpEllipseAngle(double a, double b, double t) {
  double diff = (b - a) % math.pi;
  if (diff > math.pi * 0.5) diff -= math.pi;
  if (diff < -math.pi * 0.5) diff += math.pi;
  return a + diff * t;
}
