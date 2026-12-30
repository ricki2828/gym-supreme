import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_model.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_painter.dart';

/// Pixel-exact Flutter CustomPainter frame exporter for Stage-1 Gate visuals.
///
/// Renders directly from the production `ExerciseDemoPainter` (zero mirror
/// renderer drift!) into PNG frames used for MP4 videos and contact sheets.
///
/// Run via:
///   OUT_DIR=/tmp/demo_frames flutter test tools/exercise_demos/render_flutter_frames_test.dart
void main() {
  test('render pixel-exact Flutter ExerciseDemoPainter frames', () async {
    final outDir = Platform.environment['OUT_DIR'];
    if (outDir == null || outDir.isEmpty) {
      return;
    }

    final sizePx = int.tryParse(Platform.environment['SIZE_PX'] ?? '') ?? 480;
    final fps = int.tryParse(Platform.environment['FPS'] ?? '') ?? 30;
    final demoJson = File('tools/exercise_demos/demos_gate_bundle.json').readAsStringSync();
    final bundle = ExerciseDemoBundle.fromJsonString(demoJson);
    final exJson = jsonDecode(
      File('assets/exercises.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final exById = <String, Map<String, Object?>>{
      for (final raw in (exJson['exercises']! as List<Object?>))
        (raw! as Map<String, Object?>)['id']! as String: raw as Map<String, Object?>,
    };

    Future<void> saveFrame(
      ExerciseDemoClip clip,
      Set<String> primary,
      Set<String> secondary,
      double u,
      String path,
    ) async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      ExerciseDemoPainter(
        clip: clip,
        primary: primary,
        secondary: secondary,
        cycleU: u,
      ).paint(canvas, Size(sizePx.toDouble(), sizePx.toDouble()));
      final img = await rec.endRecording().toImage(sizePx, sizePx);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(png!.buffer.asUint8List());
    }

    for (final entry in bundle.exercises.entries) {
      final id = entry.key;
      final clip = entry.value;
      final ex = exById[id]!;
      final primary = Set<String>.from(ex['primary']! as List<Object?>);
      final secondary = Set<String>.from(ex['secondary']! as List<Object?>);

      // 1. Render 4 canonical key phase frames for contact sheets
      final t1 = clip.tempo[0];
      final h1 = clip.tempo[1];
      final t2 = clip.tempo[2];
      final keyUs = [
        0.0, // Start
        t1 * 0.50, // Mid-motion / Rotation
        t1 + h1 * 0.50, // Peak contraction
        t1 + h1 + t2 * 0.55, // Controlled return
      ];
      for (int k = 0; k < keyUs.length; k++) {
        await saveFrame(
          clip,
          primary,
          secondary,
          keyUs[k],
          '$outDir/strips/$id/phase_$k.png',
        );
      }

      // 2. Render smooth animation sequence for MP4 (1 full cycle at FPS)
      final nFrames = ((clip.duration.inMilliseconds / 1000.0) * fps).round();
      for (int f = 0; f < nFrames; f++) {
        final u = f / nFrames;
        await saveFrame(
          clip,
          primary,
          secondary,
          u,
          '$outDir/seq/$id/frame_${f.toString().padLeft(3, '0')}.png',
        );
      }
    }
  });
}
