import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show CachingAssetBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/lift_detail_screen.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/swap_model.dart';
import 'package:gym_supreme/screens/swap_sheet.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_catalog.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_model.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_painter.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_repository.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_form_sheet.dart';

import '../../test/golden/ledger_fixture.dart';
import '../../test/screens/live_fixtures.dart';
import '../../test/screens/progress_fixtures.dart';
import '../../test/support/dumbbell_art.dart';

/// Real pixel-exact Stage-2 visual generator:
/// 1. Renders start & peak frames for ALL 103 exercises via `ExerciseDemoPainter`.
/// 2. Renders 30fps sequence frames for 8 diverse template families (MP4 showcase).
/// 3. Renders real Flutter widget screenshots of all 3 wired UI surfaces:
///    - Form Sheet (over live set context)
///    - Exercise Detail (`LiftDetailScreen` expanded with Form Guide)
///    - Swap Sheet (`SwapSheet` with compact lazy thumbnails)
///
/// Run via:
///   OUT_DIR=/tmp/stage2_vis flutter test tools/exercise_demos/render_stage2_visuals_test.dart
class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

void main() {
  test('render all 103 exercise frames and 30fps showcase sequence', () async {
    final outDir = Platform.environment['OUT_DIR'];
    if (outDir == null || outDir.isEmpty) return;

    final exJson = jsonDecode(
      File('assets/exercises.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final exList = (exJson['exercises']! as List<Object?>)
        .cast<Map<String, Object?>>();

    Future<void> saveClipFrame(
      ExerciseDemoClip clip,
      Set<String> pri,
      Set<String> sec,
      double u,
      int sizePx,
      String path, {
      bool showProgressBar = true,
    }) async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      ExerciseDemoPainter(
        clip: clip,
        primary: pri,
        secondary: sec,
        cycleU: u,
        showProgressBar: showProgressBar,
      ).paint(canvas, Size(sizePx.toDouble(), sizePx.toDouble()));
      final img = await rec.endRecording().toImage(sizePx, sizePx);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      final f = File(path);
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(png!.buffer.asUint8List());
    }

    // 1. Peak + Start frames for ALL 103 exercises
    for (final ex in exList) {
      final id = ex['id']! as String;
      final pri = Set<String>.from(ex['primary']! as List<Object?>);
      final sec = Set<String>.from(ex['secondary']! as List<Object?>);
      final clip = ExerciseDemoClip.fromJsonString(
        File('assets/exercise_demos/$id.json').readAsStringSync(),
      );
      await saveClipFrame(
        clip,
        pri,
        sec,
        0.0,
        240,
        '$outDir/all103/$id/start.png',
        showProgressBar: false,
      );
      await saveClipFrame(
        clip,
        pri,
        sec,
        clip.peakPhase,
        240,
        '$outDir/all103/$id/peak.png',
        showProgressBar: false,
      );
    }

    // 2. Smooth 30fps MP4 showcase across 8 distinct template families (78 frames = 2.6s)
    const videoIds = [
      'two-arm-kettlebell-military-press', // T01 KB press
      'incline-dumbbell-press', // T02 Incline push
      'face-pull', // T03 Rear-delt rope
      'wide-grip-lat-pulldown', // T04 Vertical pull
      'bent-over-barbell-row', // T05 Horizontal row
      'barbell-squat', // T07 Squat
      'barbell-hip-thrust', // T08 Lower isolation
      'standing-cable-wood-chop', // T11 Rotational core
    ];
    const nFrames = 78;
    const vidSize = 300;
    for (final id in videoIds) {
      final ex = exList.firstWhere((e) => e['id'] == id);
      final pri = Set<String>.from(ex['primary']! as List<Object?>);
      final sec = Set<String>.from(ex['secondary']! as List<Object?>);
      final clip = ExerciseDemoClip.fromJsonString(
        File('assets/exercise_demos/$id.json').readAsStringSync(),
      );
      for (int f = 0; f < nFrames; f++) {
        final u = f / nFrames;
        await saveClipFrame(
          clip,
          pri,
          sec,
          u,
          vidSize,
          '$outDir/video_seq/$id/f_${f.toString().padLeft(3, '0')}.png',
        );
      }
    }
  });

  testWidgets(
    'capture real Flutter screenshots of Form Sheet, Exercise Detail, and Swap Sheet',
    (tester) async {
      final outDir = Platform.environment['OUT_DIR'];
      if (outDir == null || outDir.isEmpty) return;

      final repo = ExerciseDemoRepository(
        maxEntries: 16,
        bundle: _DiskAssetBundle(),
      );

      Future<void> captureBoundary(GlobalKey key, String filename) async {
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await boundary.toImage(pixelRatio: 2.0);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          final f = File('$outDir/ui/$filename');
          f.parent.createSync(recursive: true);
          f.writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      // 1. Live Screen (zones) with `?` Form trigger + Form Sheet
      ledgerPhone(tester, width: 360, height: 780);
      final liveKey = GlobalKey();
      await tester.pumpWidget(
        ledgerWrap(
          RepaintBoundary(
            key: liveKey,
            child: LiveScreen(
              view: liveView(name: 'Arnold Dumbbell Press', canSwap: true),
              zones: true,
              onDone: () {},
              onSwap: () {},
              onForm: () {},
              onSlideLoad: (_, _) async {},
            ),
          ),
          reduceMotion: true,
          live: true,
        ),
      );
      await loadDumbbell(tester);
      await tester.pump();
      await captureBoundary(liveKey, '01_live_form_trigger.png');

      // 2. Form Sheet (Arnold Dumbbell Press at peak with dynamic Primary/Secondary chips & cue)
      final arnoldInfo = exerciseDemoInfoById(
        progressCatalog,
        'arnold-dumbbell-press',
      )!;
      await tester.runAsync(() => repo.load(arnoldInfo.exerciseId));
      ledgerPhone(tester, width: 360, height: 780);
      final formKey = GlobalKey();
      await tester.pumpWidget(
        ledgerWrap(
          RepaintBoundary(
            key: formKey,
            child: Scaffold(
              backgroundColor: Colors.black54,
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  child: ExerciseFormSheet(
                    info: arnoldInfo,
                    repository: repo,
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      await captureBoundary(formKey, '02_form_sheet.png');

      // 3. Exercise Detail (`LiftDetailScreen` with expanded Form Guide card)
      final detailView = buildLiftDetailFrom(
        LiftDetailInput(
          ProgressInput(
            workouts: sixWeeks(),
            catalog: progressCatalog,
            gymNames: gymNames,
            profile: weighed('2026-11-20'),
            nowMs: progressNow,
            tzOffsetMin: 0,
          ),
          bench,
        ),
      )!;
      final benchDemo = exerciseDemoInfoById(progressCatalog, bench)!;
      await tester.runAsync(() => repo.load(benchDemo.exerciseId));
      ledgerPhone(tester, width: 360, height: 900);
      final detailKey = GlobalKey();
      await tester.pumpWidget(
        ledgerWrap(
          RepaintBoundary(
            key: detailKey,
            child: LiftDetailScreen(
              view: detailView,
              demo: benchDemo,
              demoRepository: repo,
            ),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lift.demo.toggle')));
      await tester.pumpAndSettle();
      await captureBoundary(detailKey, '03_exercise_detail.png');

      // 4. Swap Sheet (`SwapSheet` with live catalog offers & compact lazy thumbnails)
      final store = eng.MemoryStore();
      final engine = eng.GymEngine(
        catalog: progressCatalog,
        store: store,
        nowMs: () => progressNow,
        tzOffsetMin: () => 0,
        random: Random(3),
      );
      final gym = engine.gymFromPreset('condo', name: 'Condo gym');
      engine.saveGym(gym);
      final ex = progressCatalog.exercise('incline-dumbbell-press')!;
      final plan = eng.SessionPlan(
        gymId: gym.id,
        typeId: 'push',
        muscles: const ['chest'],
        estimatedMinutes: 20,
        uncovered: const [],
        items: [
          eng.PlannedItem(
            exerciseId: ex.id,
            name: ex.name,
            unit: eng.LoadUnit.ea,
            sets: [
              for (var i = 0; i < 3; i++)
                const eng.PlannedSet(loadG: 18000, reps: 10),
            ],
            repLo: 8,
            repHi: 12,
            restS: 90,
            reason: '',
            primary: ex.primary,
          ),
        ],
      );
      final swapView = swapViewOf(
        engine: engine,
        catalog: progressCatalog,
        s: eng.Session.start(
          plan,
          nowMs: progressNow,
          tzOffsetMin: 0,
          workoutUuid: 'live',
        ),
        index: 0,
        guard: TypoGuard(
          store: store,
          catalog: progressCatalog,
          nowMs: progressNow,
        ),
        nowMs: progressNow,
        tzOffsetMin: 0,
      );
      await tester.runAsync(() async {
        if (swapView.replacingDemo != null) {
          await repo.load(swapView.replacingDemo!.exerciseId);
        }
        for (final o in swapView.offers.take(SwapSheet.first)) {
          if (o.demo != null) await repo.load(o.demo!.exerciseId);
        }
      });
      ledgerPhone(tester, width: 360, height: 860);
      final swapKey = GlobalKey();
      await tester.pumpWidget(
        ledgerWrap(
          RepaintBoundary(
            key: swapKey,
            child: Scaffold(
              body: SwapSheet(
                view: swapView,
                demoRepository: repo,
                onCancel: () {},
                onUse: (_) {},
              ),
            ),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pumpAndSettle();
      await captureBoundary(swapKey, '04_swap_sheet.png');
    },
  );
}
