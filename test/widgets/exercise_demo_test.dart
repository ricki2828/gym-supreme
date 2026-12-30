import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_model.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_painter.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_player.dart';

void main() {
  late Map<String, Map<String, Object?>> exercisesById;
  late List<String> allCatalogIds;

  setUpAll(() {
    final exJson = jsonDecode(
      File('assets/exercises.json').readAsStringSync(),
    ) as Map<String, Object?>;
    exercisesById = {
      for (final raw
          in (exJson['exercises']! as List<Object?>)
              .cast<Map<String, Object?>>())
        raw['id']! as String: raw,
    };
    allCatalogIds = exercisesById.keys.toList()..sort();
  });

  group('All 103 standalone lazy per-lift assets & validation', () {
    test(
      'exact 103/103 catalog coverage with zero missing and zero orphan JSONs',
      () {
        expect(allCatalogIds.length, 103);
        final dir = Directory('assets/exercise_demos');
        final diskIds = dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .map((f) => f.uri.pathSegments.last.replaceAll('.json', ''))
            .toSet();
        final catalogSet = allCatalogIds.toSet();

        expect(
          catalogSet.difference(diskIds),
          isEmpty,
          reason: 'Missing demo JSONs',
        );
        expect(
          diskIds.difference(catalogSet),
          isEmpty,
          reason: 'Orphan demo JSONs',
        );
      },
    );

    test('every single one of the 103 clips parses cleanly, interpolates smoothly, and covers all live muscles', () {
      for (final id in allCatalogIds) {
        final raw = File('assets/exercise_demos/$id.json').readAsStringSync();
        final clip = ExerciseDemoClip.fromJsonString(raw);
        expect(clip.id, id);
        expect(clip.frames.length, 11);
        expect(clip.duration.inMilliseconds, inInclusiveRange(1500, 4000));

        // Verify all primary & secondary muscles from live exercises.json exist in exported tracks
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

        // Verify smooth 60fps Catmull-Rom continuity & finite coordinates
        List<Offset>? prevTorso;
        for (int step = 0; step <= 20; step++) {
          final u = step / 20.0;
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
            expect(pt.dx, inInclusiveRange(-0.02, 1.02));
            expect(pt.dy, inInclusiveRange(-0.02, 1.02));
          }
          if (prevTorso != null) {
            for (int i = 0; i < frame.torsoPoints.length; i++) {
              expect(
                (frame.torsoPoints[i] - prevTorso[i]).distance,
                lessThan(0.14),
                reason: 'Discontinuity in torso on $id at step $step',
              );
            }
          }
          prevTorso = frame.torsoPoints;
        }
      }
    });

    test('rejects malformed payloads and short sub-arrays with FormatException (never RangeError)', () {
      expect(
        () => ExerciseDemoBundle.fromJsonString(
          '{"v":99,"q":1000,"exercises":{}}',
        ),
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
      // Malformed short guide point & short static prop beam -> FormatException, not RangeError!
      expect(
        () => ExerciseDemoClip.fromJsonString(
          '{"v":1,"q":1000,"id":"bad","dur":2000,"tempo":[0.4,0.1,0.4,0.1],"peak":0.5,"floorY":900,"gSpan":[200,800],"guides":[[[100]]],"frames":[]}',
        ),
        throwsFormatException,
      );
      expect(
        () => ExerciseDemoClip.fromJsonString(
          '{"v":1,"q":1000,"id":"bad","dur":2000,"tempo":[0.4,0.1,0.4,0.1],"peak":0.5,"floorY":900,"gSpan":[200,800],"sProps":[{"t":"beam","d":[1,2]}],"frames":[]}',
        ),
        throwsFormatException,
      );
    });

    // One real clip, damaged one field at a time.
    Map<String, Object?> clipJson(String id) =>
        jsonDecode(File('assets/exercise_demos/$id.json').readAsStringSync())
            as Map<String, Object?>;
    List<Object?> framesOf(Map<String, Object?> j) =>
        j['frames']! as List<Object?>;
    Map<String, Object?> frame(Map<String, Object?> j, int i) =>
        framesOf(j)[i]! as Map<String, Object?>;

    test('a wrong JSON type in any field is a FormatException', () {
      expect(
        ExerciseDemoClip.fromJsonString(jsonEncode(clipJson('pullups'))).id,
        'pullups',
      );
      for (final wrong in <Object>['x', 7, true, <String, Object?>{}]) {
        for (final key in [
          'tempo', 'gSpan', 'guides', 'sProps', 'mMeta', 'frames', //
        ]) {
          final j = clipJson('pullups')..[key] = wrong;
          expect(
            () => ExerciseDemoClip.fromJsonString(jsonEncode(j)),
            throwsFormatException,
            reason: '$key = $wrong',
          );
        }
        for (final key in ['t', 'n', 'h', 'l', 'hd', 'sh', 'm', 'pr']) {
          final j = clipJson('barbell-squat');
          frame(j, 3)[key] = wrong;
          expect(
            () => ExerciseDemoClip.fromJsonString(jsonEncode(j)),
            throwsFormatException,
            reason: 'frame.$key = $wrong',
          );
        }
      }
      final j = clipJson('pullups');
      ((j['sProps']! as List<Object?>).first! as Map<String, Object?>)['tone'] =
          4;
      expect(
        () => ExerciseDemoClip.fromJsonString(jsonEncode(j)),
        throwsFormatException,
      );
    });

    test('a prop that changes type or size between frames is refused', () {
      for (final other in <Map<String, Object?>>[
        {
          't': 'cable',
          'd': [1, 2, 3, 4, 5],
        },
        {
          't': 'unknown',
          'd': [1],
        },
      ]) {
        final j = clipJson('barbell-squat');
        (frame(j, 5)['pr']! as List<Object?>)[0] = other;
        expect(
          () => ExerciseDemoClip.fromJsonString(jsonEncode(j)),
          throwsFormatException,
        );
      }
    });

    test('a prop that only changes size between frames is refused', () {
      // Known types are cut to a fixed length, so use one the app does not know.
      Map<String, Object?> withSizes(int Function(int frame) sizeOf) {
        final j = clipJson('barbell-squat');
        for (var i = 0; i < framesOf(j).length; i++) {
          (frame(j, i)['pr']! as List<Object?>)[0] = {
            't': 'future',
            'd': List.filled(sizeOf(i), 1),
          };
        }
        return j;
      }

      ExerciseDemoClip.fromJsonString(jsonEncode(withSizes((_) => 3)));
      expect(
        () => ExerciseDemoClip.fromJsonString(
          jsonEncode(withSizes((i) => i == 5 ? 2 : 3)),
        ),
        throwsFormatException,
      );
    });

    test('tempo values must be positive and fit in one cycle', () {
      for (final tempo in [
        [0.5, 0.4, 0.4, 0.1],
        [-0.1, 0.4, 0.4, 0.3],
      ]) {
        final j = clipJson('pullups')..['tempo'] = tempo;
        expect(
          () => ExerciseDemoClip.fromJsonString(jsonEncode(j)),
          throwsFormatException,
        );
      }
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

    test('renders primary & secondary pixels across ALL 103 exercises + dynamic muscle swaps', () async {
      final failures = <String>[];
      for (final id in allCatalogIds) {
        final clip = ExerciseDemoClip.fromJsonString(
          File('assets/exercise_demos/$id.json').readAsStringSync(),
        );
        final ex = exercisesById[id]!;
        final primary = Set<String>.from(ex['primary']! as List<Object?>);
        final secondary = Set<String>.from(ex['secondary']! as List<Object?>);
        int maxPri = 0;
        int maxSec = 0;
        for (final u in [0.05, 0.22, 0.26, clip.peakPhase]) {
          final (priPx, secPx) = await countPrimarySecondary(
            clip,
            primary,
            secondary,
            u,
          );
          if (priPx > maxPri) maxPri = priPx;
          if (secPx > maxSec) maxSec = secPx;
        }
        if (maxPri <= 20) {
          failures.add('$id primary=$primary got $maxPri px (<=20)');
        }
        if (secondary.isNotEmpty && maxSec <= 8) {
          failures.add('$id secondary=$secondary got $maxSec px (<=8)');
        }
      }
      expect(
        failures,
        isEmpty,
        reason: 'Pixel visibility failures:\n${failures.join('\n')}',
      );

      // Dynamic muscle swap without re-exporting!
      final arnold = ExerciseDemoClip.fromJsonString(
        File('assets/exercise_demos/arnold-dumbbell-press.json')
            .readAsStringSync(),
      );
      final (priSwapped, secSwapped) = await countPrimarySecondary(
        arnold,
        const {'chest'},
        const {'quads'},
        0.22,
      );
      expect(priSwapped, greaterThan(80));
      expect(secSwapped, greaterThan(80));

      final (priEmpty, secEmpty) = await countPrimarySecondary(
        arnold,
        const {},
        const {},
        0.22,
      );
      expect(priEmpty, 0);
      expect(secEmpty, 0);
    });

    test('handles Size.zero safely and skips redundant repaints during hold phases', () {
      final clip = ExerciseDemoClip.fromJsonString(
        File('assets/exercise_demos/cable-crossover.json').readAsStringSync(),
      );
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      ExerciseDemoPainter(
        clip: clip,
        primary: const {'chest'},
        secondary: const {'front-delts'},
        cycleU: 0.45,
      ).paint(canvas, Size.zero);
      rec.endRecording().dispose();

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

      final moving = ExerciseDemoPainter(
        clip: clip,
        primary: const {'chest'},
        secondary: const {'front-delts'},
        cycleU: 0.20,
      );
      expect(moving.shouldRepaint(holdA), isTrue);
    });
  });

  group('ExerciseDemoPlayer widget', () {
    testWidgets(
      'respects MediaQuery.disableAnimationsOf and freezes at peak with no active ticker',
      (tester) async {
        final clip = ExerciseDemoClip.fromJsonString(
          File('assets/exercise_demos/arnold-dumbbell-press.json')
              .readAsStringSync(),
        );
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
        final painter =
            tester
                    .widget<CustomPaint>(
                      find.descendant(
                        of: find.byType(ExerciseDemoPlayer),
                        matching: find.byType(CustomPaint),
                      ),
                    )
                    .painter!
                as ExerciseDemoPainter;
        expect(painter.cycleU, closeTo(clip.peakPhase, 1e-6));
      },
    );

    testWidgets(
      'pausing holds current cycle position and switching/disposing is clean',
      (tester) async {
        final arnold = ExerciseDemoClip.fromJsonString(
          File('assets/exercise_demos/arnold-dumbbell-press.json')
              .readAsStringSync(),
        );
        final crossover = ExerciseDemoClip.fromJsonString(
          File('assets/exercise_demos/cable-crossover.json').readAsStringSync(),
        );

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
        final uBeforePause =
            (tester
                        .widget<CustomPaint>(
                          find.descendant(
                            of: find.byType(ExerciseDemoPlayer),
                            matching: find.byType(CustomPaint),
                          ),
                        )
                        .painter!
                    as ExerciseDemoPainter)
                .cycleU;
        expect(uBeforePause, closeTo(0.20, 0.03));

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
        final uPaused =
            (tester
                        .widget<CustomPaint>(
                          find.descendant(
                            of: find.byType(ExerciseDemoPlayer),
                            matching: find.byType(CustomPaint),
                          ),
                        )
                        .painter!
                    as ExerciseDemoPainter)
                .cycleU;
        expect(uPaused, closeTo(uBeforePause, 0.02));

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
        expect(
          (cp2.painter! as ExerciseDemoPainter).clip.id,
          'cable-crossover',
        );

        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pump();
      },
    );
  });
}
