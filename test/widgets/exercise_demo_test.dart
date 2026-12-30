import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_model.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_painter.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_player.dart';

void main() {
  late ExerciseDemoBundle bundle;
  late Map<String, Map<String, Object?>> exercisesById;

  const gateHardIds = [
    'arnold-dumbbell-press',
    'cable-crossover',
    'standing-cable-wood-chop',
  ];
  const baselineIds = [
    'barbell-bench-press-medium-grip',
    'pullups',
    'romanian-deadlift',
  ];
  const allGateIds = [...gateHardIds, ...baselineIds];

  setUpAll(() {
    final demoJson = File('tools/exercise_demos/demos_gate_bundle.json').readAsStringSync();
    bundle = ExerciseDemoBundle.fromJsonString(demoJson);

    final exJson = jsonDecode(
      File('assets/exercises.json').readAsStringSync(),
    ) as Map<String, Object?>;
    exercisesById = {
      for (final raw in (exJson['exercises']! as List<Object?>).cast<Map<String, Object?>>())
        raw['id']! as String: raw,
    };
  });

  group('ExerciseDemoBundle, lazy per-lift loading & validation', () {
    test('loads all 6 lifts from both combined bundle and standalone per-lift JSONs', () {
      expect(bundle.version, 1);
      for (final id in allGateIds) {
        final fromBundle = bundle[id];
        expect(fromBundle, isNotNull, reason: 'Missing demo clip for $id');
        final standaloneRaw = File('assets/exercise_demos/$id.json').readAsStringSync();
        final fromFile = ExerciseDemoClip.fromJsonString(standaloneRaw);
        expect(fromFile.id, id);
        expect(fromFile.frames.length, fromBundle!.frames.length);
        expect(fromFile.muscleMeta.length, fromBundle.muscleMeta.length);
        expect(fromFile.duration.inMilliseconds, inInclusiveRange(1500, 4000));
      }
    });

    test('smooth 60fps Catmull-Rom sampling maintains continuity on all torso points & limbs', () {
      for (final id in allGateIds) {
        final clip = bundle[id]!;
        List<Offset>? prevTorso;
        List<LimbCapsule>? prevLimbs;
        for (int step = 0; step <= 60; step++) {
          final u = step / 60.0;
          final (phase, effort) = clip.repPhase(u);
          expect(phase, inInclusiveRange(0.0, 1.0));
          expect(effort, inInclusiveRange(0.25, 1.05));

          final frame = clip.samplePhase(phase);
          expect(frame.torsoPoints.length, 18);
          expect(frame.headPoints.length, 12);
          expect(frame.limbs.length, 8);
          expect(frame.hands.length, 2);
          expect(frame.shoes.length, 2);

          for (final pt in [...frame.torsoPoints, ...frame.headPoints]) {
            expect(pt.dx.isFinite && pt.dy.isFinite, isTrue);
            expect(pt.dx, inInclusiveRange(0.0, 1.0));
            expect(pt.dy, inInclusiveRange(0.0, 1.0));
          }
          if (prevTorso != null && prevLimbs != null) {
            for (int i = 0; i < frame.torsoPoints.length; i++) {
              expect((frame.torsoPoints[i] - prevTorso[i]).distance, lessThan(0.06));
            }
            for (int i = 0; i < frame.limbs.length; i++) {
              expect((frame.limbs[i].a - prevLimbs[i].a).distance, lessThan(0.08));
              expect((frame.limbs[i].b - prevLimbs[i].b).distance, lessThan(0.08));
            }
          }
          prevTorso = frame.torsoPoints;
          prevLimbs = frame.limbs;
        }
      }
    });

    test('all primary & secondary muscles from live exercises.json are present in exported tracks', () {
      for (final id in allGateIds) {
        final clip = bundle[id]!;
        final ex = exercisesById[id]!;
        final primary = Set<String>.from(ex['primary']! as List<Object?>);
        final secondary = Set<String>.from(ex['secondary']! as List<Object?>);
        final exportedSlugs = clip.muscleMeta.map((m) => m.slug).toSet();
        for (final slug in [...primary, ...secondary]) {
          expect(
            exportedSlugs.contains(slug),
            isTrue,
            reason: '$id missing muscle "$slug" in exported tracks',
          );
        }
      }
    });

    test('rejects malformed payloads with FormatException', () {
      expect(
        () => ExerciseDemoBundle.fromJsonString('{"v":99,"q":1000,"exercises":{}}'),
        throwsFormatException,
      );
      expect(
        () => ExerciseDemoBundle.fromJsonString('{"v":1,"q":0,"exercises":{}}'),
        throwsFormatException,
      );
      expect(
        () => ExerciseDemoClip.fromJsonString(
          '{"v":1,"q":1000,"id":"bad","dur":2000,"tempo":[0.5,0.5],"peak":0.5,"floorY":900,"gSpan":[200,800],"frames":[]}',
        ),
        throwsFormatException,
      );
      expect(
        () => ExerciseDemoClip.fromJsonString(
          '{"v":1,"q":1000,"id":"bad","dur":2000,"tempo":[0.4,0.1,0.4,0.1],"peak":0.5,"floorY":900,"gSpan":[200,800],"frames":[]}',
        ),
        throwsFormatException,
      );
    });
  });

  group('ExerciseDemoPainter dynamic highlighting, perf & safety', () {
    Future<(int, int)> countPrimarySecondary(
      ExerciseDemoClip clip,
      Set<String> pri,
      Set<String> sec,
      double u,
    ) async {
      const sz = 300;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      ExerciseDemoPainter(
        clip: clip,
        primary: pri,
        secondary: sec,
        cycleU: u,
        showProgressBar: false,
      ).paint(canvas, Size(sz.toDouble(), sz.toDouble()));
      final img = await rec.endRecording().toImage(sz, sz);
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final bytes = data!.buffer.asUint8List();
      int pinkCount = 0;
      int amberCount = 0;
      for (int i = 0; i < bytes.length; i += 4) {
        final r = bytes[i];
        final g = bytes[i + 1];
        final b = bytes[i + 2];
        if (r > 165 && g < 75 && b > 100) pinkCount++;
        if (r > 170 && g > 90 && g < 165 && b < 50) amberCount++;
      }
      img.dispose();
      return (pinkCount, amberCount);
    }

    test('renders primary & secondary pixels on all 6 lifts and supports dynamic muscle swaps', () async {
      // Every single gate & baseline lift must visibly render its live primary AND secondary muscles
      for (final id in allGateIds) {
        final clip = bundle[id]!;
        final ex = exercisesById[id]!;
        final primary = Set<String>.from(ex['primary']! as List<Object?>);
        final secondary = Set<String>.from(ex['secondary']! as List<Object?>);
        int maxPri = 0;
        int maxSec = 0;
        for (final u in [0.05, 0.22, 0.26, clip.peakPhase]) {
          final (priPx, secPx) = await countPrimarySecondary(clip, primary, secondary, u);
          if (priPx > maxPri) maxPri = priPx;
          if (secPx > maxSec) maxSec = secPx;
        }
        expect(maxPri, greaterThan(45), reason: 'Expected visible #C41E83 primary pixels on $id');
        if (secondary.isNotEmpty) {
          expect(maxSec, greaterThan(15), reason: 'Expected visible #C87600 secondary pixels on $id');
        }
      }

      // Truly dynamic swap: highlight chest & quads on Arnold Press without re-exporting!
      final arnold = bundle['arnold-dumbbell-press']!;
      final (priSwapped, secSwapped) = await countPrimarySecondary(
        arnold,
        const {'chest'},
        const {'quads'},
        0.22,
      );
      expect(priSwapped, greaterThan(120), reason: 'Expected dynamic chest highlight on Arnold clip');
      expect(secSwapped, greaterThan(120), reason: 'Expected dynamic quads highlight on Arnold clip');

      // Empty sets draw zero muscle pixels (zero baked colors)
      final (priEmpty, secEmpty) = await countPrimarySecondary(arnold, const {}, const {}, 0.22);
      expect(priEmpty, 0);
      expect(secEmpty, 0);
    });

    test('handles Size.zero safely and skips redundant repaints during hold phases', () {
      final clip = bundle['cable-crossover']!;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      final pZero = ExerciseDemoPainter(
        clip: clip,
        primary: const {'chest'},
        secondary: const {'front-delts'},
        cycleU: 0.45,
      );
      // Must not throw on zero size
      pZero.paint(canvas, Size.zero);
      rec.endRecording().dispose();

      // Peak hold spans [0.40 .. 0.54] for Cable Crossover -> shouldRepaint == false!
      final holdA = ExerciseDemoPainter(
        clip: clip,
        primary: const {'chest'},
        secondary: const {'front-delts'},
        cycleU: 0.42,
      );
      final holdB = ExerciseDemoPainter(
        clip: clip,
        primary: const {'chest'},
        secondary: const {'front-delts'},
        cycleU: 0.50,
      );
      expect(holdB.shouldRepaint(holdA), isFalse);

      // Moving phase must repaint
      final moving = ExerciseDemoPainter(
        clip: clip,
        primary: const {'chest'},
        secondary: const {'front-delts'},
        cycleU: 0.20,
      );
      expect(moving.shouldRepaint(holdA), isTrue);

      // Defensive Set snapshot protects against caller in-place mutation
      final mutablePri = {'chest'};
      final snapA = ExerciseDemoPainter(
        clip: clip,
        primary: mutablePri,
        secondary: const {'front-delts'},
        cycleU: 0.45,
      );
      mutablePri.add('abs');
      final snapB = ExerciseDemoPainter(
        clip: clip,
        primary: mutablePri,
        secondary: const {'front-delts'},
        cycleU: 0.45,
      );
      expect(snapB.shouldRepaint(snapA), isTrue);
    });
  });

  group('ExerciseDemoPlayer widget', () {
    testWidgets('respects MediaQuery.disableAnimationsOf and freezes at peak with no active ticker', (tester) async {
      final clip = bundle['arnold-dumbbell-press']!;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Center(
                child: ExerciseDemoPlayer(
                  clip: clip,
                  primary: const {'front-delts'},
                  secondary: const {'triceps'},
                  size: 240,
                ),
              ),
            ),
          ),
        ),
      );

      final frames = await tester.pumpAndSettle();
      expect(frames, lessThanOrEqualTo(2));
      expect(tester.binding.hasScheduledFrame, isFalse);
      final painter = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(ExerciseDemoPlayer),
          matching: find.byType(CustomPaint),
        ),
      ).painter! as ExerciseDemoPainter;
      expect(painter.cycleU, closeTo(clip.peakPhase, 1e-6));

      await tester.pump(const Duration(milliseconds: 1200));
      final painterAfter = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(ExerciseDemoPlayer),
          matching: find.byType(CustomPaint),
        ),
      ).painter! as ExerciseDemoPainter;
      expect(painterAfter.cycleU, closeTo(clip.peakPhase, 1e-6));
    });

    testWidgets('pausing holds current cycle position and switching/disposing is clean', (tester) async {
      final arnold = bundle['arnold-dumbbell-press']!;
      final crossover = bundle['cable-crossover']!;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseDemoPlayer(
              clip: arnold,
              primary: const {'front-delts'},
              secondary: const {'triceps'},
              size: 260,
              playing: true,
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 560));
      final uBeforePause = (tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(ExerciseDemoPlayer),
          matching: find.byType(CustomPaint),
        ),
      ).painter! as ExerciseDemoPainter).cycleU;
      expect(uBeforePause, closeTo(0.20, 0.03));

      // Pause must freeze in place (NOT snap to peakPhase 0.48!)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseDemoPlayer(
              clip: arnold,
              primary: const {'front-delts'},
              secondary: const {'triceps'},
              size: 260,
              playing: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final uPaused = (tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(ExerciseDemoPlayer),
          matching: find.byType(CustomPaint),
        ),
      ).painter! as ExerciseDemoPainter).cycleU;
      expect(uPaused, closeTo(uBeforePause, 0.02));

      // Switch to Cable Crossover and resume
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseDemoPlayer(
              clip: crossover,
              primary: const {'chest'},
              secondary: const {'front-delts'},
              size: 260,
              playing: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final cp2 = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(ExerciseDemoPlayer),
          matching: find.byType(CustomPaint),
        ),
      );
      expect((cp2.painter! as ExerciseDemoPainter).clip.id, 'cable-crossover');

      // Unmount mid-animation safely
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump();
    });
  });
}
