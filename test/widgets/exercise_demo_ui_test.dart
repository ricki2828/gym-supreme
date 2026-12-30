import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show CachingAssetBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/lift_detail_screen.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/swap_model.dart';
import 'package:gym_supreme/screens/swap_sheet.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/boundary_morph.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_catalog.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_painter.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_player.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_demo_repository.dart';
import 'package:gym_supreme/widgets/exercise_demo/exercise_form_sheet.dart';

import '../screens/live_fixtures.dart';
import '../screens/progress_fixtures.dart';

/// Test AssetBundle backed directly by `assets/exercise_demos/<id>.json` on disk,
/// tracking exact load counts and supporting delayed futures for disposal tests.
class _CountingDiskBundle extends CachingAssetBundle {
  _CountingDiskBundle({this.delay});

  final Duration? delay;
  final List<String> loadedKeys = <String>[];
  final Map<String, Completer<String>> _pending = <String, Completer<String>>{};

  void completePending(String key, String value) {
    _pending.remove(key)?.complete(value);
  }

  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    loadedKeys.add(key);
    if (delay != null) {
      final c = Completer<String>();
      _pending[key] = c;
      return c.future;
    }
    final f = File(key);
    if (!f.existsSync()) {
      throw FlutterError('Missing asset: $key');
    }
    return f.readAsStringSync();
  }
}

void main() {
  group('ExerciseDemoRepository lazy LRU cache', () {
    test(
      'loads lazily on demand, deduplicates concurrent calls, and evicts LRU',
      () async {
        final bundle = _CountingDiskBundle();
        final repo = ExerciseDemoRepository(maxEntries: 3, bundle: bundle);

        final ids = [
          'arnold-dumbbell-press',
          'cable-crossover',
          'standing-cable-wood-chop',
          'pullups',
        ];
        // Concurrent loads of the same ID only read once
        final both = await Future.wait([repo.load(ids[0]), repo.load(ids[0])]);
        expect(both[0], isNotNull);
        expect(both[0], same(both[1]));
        expect(bundle.loadedKeys, ['assets/exercise_demos/${ids[0]}.json']);

        await repo.load(ids[1]);
        await repo.load(ids[2]);
        expect(repo.cacheLength, 3);

        // Touch ids[0] so ids[1] becomes the LRU entry
        expect(repo.peek(ids[0]), isNotNull);
        await repo.load(ids[3]);
        expect(repo.cacheLength, 3);
        expect(repo.peek(ids[0]), isNotNull);
        expect(repo.peek(ids[1]), isNull);
        expect(repo.peek(ids[2]), isNotNull);
        expect(repo.peek(ids[3]), isNotNull);

        // Missing asset returns null gracefully without throwing
        expect(await repo.load('does-not-exist-xyz'), isNull);
      },
    );
  });

  group('Form Sheet & LiveScreen trigger', () {
    testWidgets(
      'LiveScreen zones & classic show Form trigger and open Form Sheet',
      (tester) async {
        final bundle = _CountingDiskBundle();
        final repo = ExerciseDemoRepository(bundle: bundle);
        final info = exerciseDemoInfoById(
          progressCatalog,
          'arnold-dumbbell-press',
        )!;

        for (final zones in [true, false]) {
          var opened = 0;
          tester.view.physicalSize = const Size(360, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              theme: gymLiveTheme(),
              home: LiveScreen(
                view: liveView(name: info.name, canSwap: true),
                zones: zones,
                onDone: () {},
                onSwap: () {},
                onForm: () => opened++,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final btn = find.byKey(const Key('live.form'));
          await tester.ensureVisible(btn);
          await tester.tap(btn);
          expect(opened, 1, reason: 'zones=$zones');
        }

        // Render Form Sheet at narrow 320x580 + 1.3x text scale (zero overflow!)
        tester.view.physicalSize = const Size(320, 580);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        var closed = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: gymAppTheme(),
            home: Scaffold(
              body: ExerciseFormSheet(
                info: info,
                repository: repo,
                onClose: () => closed = true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('form.title')), findsOneWidget);
        expect(find.byKey(const Key('form.muscles')), findsOneWidget);
        expect(find.byKey(const Key('form.cue')), findsOneWidget);
        expect(find.byType(ExerciseDemoPlayer), findsOneWidget);

        // Pause/Play toggle works cleanly
        await tester.tap(find.byKey(const Key('form.toggle_play')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('form.close')));
        expect(closed, isTrue);
      },
    );

    testWidgets('Form Sheet respects Reduce Motion and safe mid-load unmount', (
      tester,
    ) async {
      final info = exerciseDemoInfoById(progressCatalog, 'pullups')!;

      // 1. Reduce Motion: freezes at peak with zero active ticker & hides Play/Pause
      final repo = ExerciseDemoRepository(bundle: _CountingDiskBundle());
      await repo.load(info.exerciseId);
      await tester.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: ExerciseFormSheet(
              info: info,
              repository: repo,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byKey(const Key('form.toggle_play')), findsNothing);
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
      expect(
        painter.cycleU,
        closeTo(repo.peek(info.exerciseId)!.peakPhase, 1e-6),
      );

      // 2. Unmounting while asset load is still pending never throws setState-after-dispose
      final slowBundle = _CountingDiskBundle(delay: const Duration(seconds: 5));
      final slowRepo = ExerciseDemoRepository(bundle: slowBundle);
      await tester.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: Scaffold(
            body: ExerciseFormSheet(
              info: info,
              repository: slowRepo,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      final raw = File('assets/exercise_demos/${info.exerciseId}.json')
          .readAsStringSync();
      slowBundle.completePending(
        'assets/exercise_demos/${info.exerciseId}.json',
        raw,
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a lift without a demo says so and shows no play control', (
    tester,
  ) async {
    const info = ExerciseDemoInfo(
      exerciseId: 'not-in-the-catalog',
      name: 'Garage lift',
      primary: [],
      secondary: [],
      cue: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: ExerciseFormSheet(
            info: info,
            repository: ExerciseDemoRepository(bundle: _CountingDiskBundle()),
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No demo for this lift'), findsOneWidget);
    expect(find.bySemanticsLabel('No demo for Garage lift'), findsOneWidget);
    expect(find.byKey(const Key('form.toggle_play')), findsNothing);
  });

  testWidgets('an already loaded demo brings the play control back', (
    tester,
  ) async {
    final repo = ExerciseDemoRepository(bundle: _CountingDiskBundle());
    final known = exerciseDemoInfoById(progressCatalog, 'pullups')!;
    await repo.load(known.exerciseId);
    const missing = ExerciseDemoInfo(
      exerciseId: 'not-in-the-catalog',
      name: 'Garage lift',
      primary: [],
      secondary: [],
      cue: '',
    );
    Future<void> show(ExerciseDemoInfo info) => tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: ExerciseFormSheet(info: info, repository: repo, onClose: () {}),
        ),
      ),
    );
    await show(missing);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('form.toggle_play')), findsNothing);
    await show(known);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('form.toggle_play')), findsOneWidget);
  });

  group('Exercise Detail collapsible demo card', () {
    testWidgets(
      'starts collapsed (zero ticker), expands to live player, fits 320dp 1.3x',
      (tester) async {
        final bundle = _CountingDiskBundle();
        final repo = ExerciseDemoRepository(bundle: bundle);
        final view = buildLiftDetailFrom(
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
        final demo = exerciseDemoInfoById(progressCatalog, bench)!;

        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await tester.pumpWidget(
          MaterialApp(
            theme: gymAppTheme(),
            home: LiftDetailScreen(
              view: view,
              demo: demo,
              demoRepository: repo,
            ),
          ),
        );
        // Collapsed thumbnail uses staticAtPeak=true -> pumpAndSettle completes immediately!
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('lift.demo')), findsOneWidget);
        expect(find.byKey(const Key('lift.demo.play')), findsNothing);
        expect(bundle.loadedKeys, ['assets/exercise_demos/$bench.json']);

        // Expand to animated demo + pause button + muscle chips
        await tester.tap(find.byKey(const Key('lift.demo.toggle')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('lift.demo.play')), findsOneWidget);
        expect(find.byType(ExerciseMuscleChips), findsOneWidget);

        // Pause then collapse cleanly
        await tester.tap(find.byKey(const Key('lift.demo.play')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('lift.demo.toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('lift.demo.play')), findsNothing);
      },
    );
  });

  group('Swap Sheet compact lazy thumbnails & Form Sheet preview', () {
    testWidgets(
      'lazy loads only visible rows (never all 103), zero tickers, opens Form Sheet',
      (tester) async {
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
        final view = swapViewOf(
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

        final bundle = _CountingDiskBundle();
        final repo = ExerciseDemoRepository(maxEntries: 8, bundle: bundle);

        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: gymAppTheme(),
            home: Scaffold(
              body: SwapSheet(
                view: view,
                demoRepository: repo,
                onCancel: () {},
                onUse: (_) {},
              ),
            ),
          ),
        );
        // Thumbnails are static-peak -> zero running tickers -> pumpAndSettle completes!
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Strictly lazy: at most replacing + SwapSheet.first (3) = 4 assets loaded!
        expect(bundle.loadedKeys.length, lessThanOrEqualTo(4));
        expect(repo.cacheLength, lessThanOrEqualTo(4));

        // Tap thumbnail on first offer -> opens full Form Sheet over Swap Sheet!
        final thumb0 = find.byKey(const Key('swap.offer.0.demo'));
        expect(thumb0, findsOneWidget);
        await tester.ensureVisible(thumb0);
        await tester.tap(thumb0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('form.sheet')), findsOneWidget);

        // Dismiss Form Sheet via GOT IT
        await tester.tap(find.byKey(const Key('form.close')));
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('form.sheet')), findsNothing);
        expect(find.byKey(const Key('swap.sheet')), findsOneWidget);
      },
    );
  });

  group('All 103 lifts on the real screens', () {
    testWidgets('every demo is packed in the app bundle and loads from it', (
      tester,
    ) async {
      final repo = ExerciseDemoRepository(maxEntries: 4);
      final failed = <String>[];
      await tester.runAsync(() async {
        for (final e in progressCatalog.exercises) {
          if (await repo.load(e.id) == null) failed.add(e.id);
        }
      });
      expect(progressCatalog.exercises.length, 103);
      expect(failed, isEmpty);
      expect(repo.cacheLength, 4);
    });

    for (final (width, scale) in [(360.0, 1.0), (360.0, 2.0), (320.0, 1.3)]) {
      testWidgets('Form Sheet fits every lift at $width dp, text x$scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 780);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final repo = ExerciseDemoRepository(bundle: _CountingDiskBundle());
        final broken = <String>[];
        for (final e in progressCatalog.exercises) {
          await tester.pumpWidget(
            MaterialApp(
              theme: gymAppTheme(),
              home: Scaffold(
                body: ExerciseFormSheet(
                  key: ValueKey(e.id),
                  info: exerciseDemoInfoOf(progressCatalog, e),
                  repository: repo,
                  onClose: () {},
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 20));
          final err = tester.takeException();
          if (err != null) broken.add('${e.id}: $err'.split('\n').first);
          expect(find.byType(ExerciseDemoPlayer), findsOneWidget);
        }
        expect(broken, isEmpty);
      });
    }

    testWidgets('the Form button never cuts a word of a lift name in two', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cut = <String>[];
      for (final e in progressCatalog.exercises) {
        await tester.pumpWidget(
          MaterialApp(
            theme: gymLiveTheme(),
            home: LiveScreen(
              view: liveView(name: e.name, canSwap: true),
              zones: true,
              onDone: () {},
              onSwap: () {},
              onForm: () {},
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: e.id);
        final upper = e.name.toUpperCase();
        final p = tester.renderObject<RenderParagraph>(
          find
              .descendant(
                of: find.widgetWithText(BoundaryMorphTarget, upper),
                matching: find.byType(RichText),
              )
              .first,
        );
        for (final m in RegExp(r'[^\s-]+').allMatches(upper)) {
          final boxes = p.getBoxesForSelection(
            TextSelection(baseOffset: m.start, extentOffset: m.end),
          );
          if (boxes.map((b) => b.top.round()).toSet().length > 1) {
            cut.add('${e.id}: ${m[0]}');
          }
        }
      }
      // This one word is wider than the space next to Swap, with or without
      // the Form button (measured without it: the only cut name).
      expect(cut, [
        'hyperextensions-with-no-hyperextension-bench: HYPEREXTENSIONS',
      ]);
    });
  });
}
