import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/app/workout_port.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/voice_hold.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon;

import '../support/fake_voice_api.dart';
import 'fixtures.dart';
import 'flaky_port.dart';

import 'package:supreme_ui/supreme_ui.dart' show Ledger;

/// The real permission dialog sends inactive (and the app may go paused and
/// back) while it is up; this fake does the same inside the ask.
class _DialogApi extends FakeVoiceApi {
  _DialogApi(this.binding);
  final TestWidgetsFlutterBinding binding;

  /// The dialog is up on this ask (first ask only, in the tests).
  bool asksDialog = true;

  @override
  Future<bool> requestMicPermission() async {
    if (asksDialog) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    return super.requestMicPermission();
  }
}

/// V-ui: HOLD TO SAY on the live set screen, through the real LiveFlow, the
/// real LiveController and engine (MemoryStore) and a FakeVoiceApi.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.GymEngine engine;
  late FlakyPort port;
  late LiveController c;
  late FakeVoiceApi api;
  late String gymId;

  /// What the first set shows once a weight is picked.
  late int shownLoad;
  late int shownReps;
  late LoadUnit shownUnit;

  String kgs(int g) => (g / 1000).toString().replaceFirst(RegExp(r'\.0$'), '');

  setUp(() async {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    engine = eng.GymEngine(
      catalog: catalog,
      store: eng.MemoryStore(),
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(7),
    );
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', [
      for (var kg = 2; kg <= 24; kg += 2) kg * 1000,
    ]);
    engine.saveGym(g);
    port = FlakyPort();
    api = FakeVoiceApi();
    gymId = g.id;
  });

  /// The controller is made INSIDE the test body: one made in setUp lives in
  /// another zone whose microtasks never flush under testWidgets (the cause of
  /// the hangs on `await c.done()`; see reorder_test pumpLive).
  Future<void> begin() async {
    c = LiveController(
      engine: engine,
      port: port,
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
    );
    await c.start(
      engine.suggest(
        gymId: gymId,
        muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
        typeId: 'push',
      ),
    );
    // A weight on the first set (the lift and its list are the engine's).
    await c.load(1);
    final v = c.view()!;
    shownLoad = v.loadG!;
    shownReps = v.reps;
    shownUnit = v.unit;
  }

  void widgets(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await begin();
        await body(tester);
      });

  Future<void> mount(
    WidgetTester tester, {
    bool withVoice = true,
    double scale = 1.0,
    double? width,
    LiveController? controller,
    bool settle = true,
  }) async {
    phone(tester, textScale: scale);
    if (width != null) {
      tester.view.physicalSize = Size(width * 2.625, 2401.875);
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: gymLiveTheme(),
        home: LiveFlow(
          controller: controller ?? c,
          catalog: catalog,
          voice: withVoice
              ? VoiceLink(api: api, events: api.events.stream)
              : null,
        ),
      ),
    );
    // A timer block ticks for ever: never settle on it.
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  }

  final button = find.byKey(const Key('voice.button'));
  final banner = find.byKey(const Key('voice.banner'));

  eng.SnapshotSet first() => c.snapshot!.exercises.first.sets.first;

  /// Hold, wait for the recogniser to start, let go.
  Future<void> holdAndRelease(WidgetTester tester) async {
    expect(button, findsOneWidget, reason: 'HOLD TO SAY is on screen');
    final g = await tester.startGesture(tester.getCenter(button));
    await tester.pump();
    await tester.pump();
    await g.up();
    await tester.pump();
  }

  Future<void> say(WidgetTester tester, List<String> words) async {
    api.say(words);
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  group('visibility', () {
    test('the voice factory is called only with the flag on', () {
      var calls = 0;
      final deps = GymDeps(
        engine: engine,
        port: port,
        catalog: catalog,
        voiceLink: () {
          calls++;
          return VoiceLink(api: api, events: api.events.stream);
        },
      );
      final link = voiceLinkFor(deps);
      expect(calls, Features.voice ? 1 : 0, reason: 'flag voice');
      expect(link == null, !Features.voice);
    });

    widgets('on the set screen when voice works', (tester) async {
      await mount(tester);
      expect(button, findsOneWidget);
      expect(find.bySemanticsLabel(voiceSemIdle), findsOneWidget);
      expect(find.text(voiceLabelIdle), findsOneWidget);
      await end(tester);
    });

    widgets('flag off (no link): no button, nothing asked', (tester) async {
      await mount(tester, withVoice: false);
      expect(button, findsNothing);
      expect(api.micAsks, 0);
      await end(tester);
    });

    widgets('no on-device pack: no button', (tester) async {
      api.onDevice = false;
      await mount(tester);
      expect(button, findsNothing);
      await end(tester);
    });

    widgets('timed set: no button', (tester) async {
      await c.addTimer(c2.TimerBlock.emom(rounds: 2));
      await mount(tester, settle: false);
      expect(button, findsNothing);
      await end(tester);
    });

    widgets('rest screen: no button', (tester) async {
      await c.done();
      await mount(tester);
      expect(find.text('SKIP REST'), findsOneWidget);
      expect(button, findsNothing);
      await end(tester);
    });
  });

  group('mic permission', () {
    widgets('never asked on open; asked once by the first press', (
      tester,
    ) async {
      await mount(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(api.micAsks, 0, reason: 'mounting the set screen asks nothing');
      expect(api.starts, isEmpty);
      await holdAndRelease(tester);
      expect(api.micAsks, 1, reason: 'the first press asks once');
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('TalkBack: a double tap toggles; the 2nd tap logs via Done', (
      tester,
    ) async {
      final h = tester.ensureSemantics();
      await mount(tester);
      expect(api.micAsks, 0, reason: 'nothing asked before the first tap');
      tester.semantics.tap(find.semantics.byLabel(voiceSemIdle));
      await tester.pump();
      await tester.pump();
      expect(api.micAsks, 1, reason: 'asked on the first activation');
      expect(api.listening, isTrue);
      expect(find.bySemanticsLabel(voiceSemListening), findsOneWidget);
      tester.semantics.tap(find.semantics.byLabel(voiceSemListening));
      await tester.pump();
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().state, eng.SetState.done);
      expect(first().via, eng.SetVia.voice);
      expect(api.micAsks, 1, reason: 'asked once');
      await tester.pump(const Duration(seconds: 11));
      h.dispose();
      await end(tester);
    });

    widgets('TalkBack: pause while toggled on cancels, nothing logged', (
      tester,
    ) async {
      final h = tester.ensureSemantics();
      await mount(tester);
      tester.semantics.tap(find.semantics.byLabel(voiceSemIdle));
      await tester.pump();
      await tester.pump();
      expect(api.listening, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(api.listening, isFalse, reason: 'cancel() reached the recogniser');
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().state, eng.SetState.pending);
      expect(api.logged, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(find.bySemanticsLabel(voiceSemIdle), findsOneWidget);
      h.dispose();
      await end(tester);
    });

    widgets('after the dialog: note shown, mic NOT opened, UI idle', (
      tester,
    ) async {
      api = _DialogApi(tester.binding);
      await mount(tester);
      final g = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await g.up();
      await tester.pump();
      expect(api.micAsks, 1);
      expect(api.starts, isEmpty, reason: 'startListening never called');
      expect(api.listening, isFalse);
      expect(find.text(voiceMicOnText), findsOneWidget);
      expect(find.text(voiceLabelIdle), findsOneWidget, reason: 'idle');
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('the NEXT press after the dialog listens and its final logs', (
      tester,
    ) async {
      final dialog = _DialogApi(tester.binding);
      api = dialog;
      await mount(tester);
      await holdAndRelease(tester);
      expect(api.starts, isEmpty);
      dialog.asksDialog = false; // permission is granted now: no dialog
      await holdAndRelease(tester);
      expect(api.starts, hasLength(1), reason: 'the next press started');
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().state, eng.SetState.done, reason: 'the final logged');
      expect(first().via, eng.SetVia.voice);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('mic denied after the dialog: no start, the denied message', (
      tester,
    ) async {
      final dialog = _DialogApi(tester.binding)..micGranted = false;
      api = dialog;
      await mount(tester);
      await holdAndRelease(tester);
      expect(api.starts, isEmpty);
      expect(find.text(voiceNoMicText), findsOneWidget);
      expect(find.text(voiceMicOnText), findsNothing);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('app pause and resume ask nothing either', (tester) async {
      await mount(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(api.micAsks, 0);
      await end(tester);
    });
  });

  group('what he says', () {
    widgets('a set: logged by voice through the Done path', (tester) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      final s = first();
      expect(s.state, eng.SetState.done);
      expect(s.reps, shownReps + 1);
      expect(s.loadG, shownLoad);
      expect(s.via, eng.SetVia.voice);
      expect(api.logged, 1);
      expect(
        find.text('Logged ${setText(shownReps + 1, shownLoad, shownUnit)}'),
        findsOneWidget,
      );
      expect(find.text('SKIP REST'), findsOneWidget, reason: 'rest started');
      expect(api.starts.single.started, isTrue);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('same: logged as shown, via voice', (tester) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['same']);
      expect(first().state, eng.SetState.done);
      expect(first().via, eng.SetVia.voice);
      expect(first().loadG, shownLoad);
      expect(first().reps, shownReps);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('same with no weight shown (cold start): refused', (tester) async {
      final cold = LiveController(
        engine: engine,
        port: FlakyPort(),
        nowMs: () => now,
        tzOffsetMin: 480,
        tick: const Duration(days: 1),
      );
      await cold.start(
        engine.suggest(
          gymId: engine.gyms().first.id,
          muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
          typeId: 'push',
        ),
      );
      expect(cold.view()!.loadG, isNull, reason: 'a cold start');
      await mount(tester, controller: cold);
      await holdAndRelease(tester);
      await say(tester, ['same']);
      expect(find.text('Say the weight first'), findsOneWidget);
      final s = cold.snapshot!.exercises.first.sets.first;
      expect(s.state, eng.SetState.pending, reason: 'never logged');
      expect(api.missed, 1);
      expect(api.logged, 0);
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpWidget(const SizedBox());
      cold.dispose();
      c.dispose();
    });

    widgets('same with a shown load of 0: refused, never logged as 0', (
      tester,
    ) async {
      // A typed 0 is refused now; an old plan can still carry one.
      await c.loadTo(0);
      expect(c.view()!.loadG, 0);
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['same']);
      expect(find.text('Say the weight first'), findsOneWidget);
      expect(first().state, eng.SetState.pending);
      expect(api.missed, 1);
      expect(api.logged, 0);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('the lift\'s own rack decides: 22 refused, 22.5 logged', (
      tester,
    ) async {
      final g = engine.gyms().first.withWeights('dumbbells', [
        for (var kg = 2; kg <= 20; kg += 2) kg * 1000,
        22500,
      ]);
      engine.saveGym(g);
      final rack = LiveController(
        engine: engine,
        port: FlakyPort(),
        nowMs: () => now,
        tzOffsetMin: 480,
        tick: const Duration(days: 1),
      );
      // Never rely on suggest's order: put a dumbbell lift (unit ea) first.
      final plan = engine.suggest(
        gymId: g.id,
        muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
        typeId: 'push',
      );
      final at = plan.items.indexWhere((x) => x.unit == eng.LoadUnit.ea);
      expect(
        at,
        greaterThanOrEqualTo(0),
        reason: 'a dumbbell lift in ${plan.items.map((x) => x.name).toList()}',
      );
      await rack.start(
        eng.SessionPlan(
          gymId: plan.gymId,
          typeId: plan.typeId,
          muscles: plan.muscles,
          uncovered: plan.uncovered,
          estimatedMinutes: plan.estimatedMinutes,
          items: [
            plan.items[at],
            ...plan.items.where((x) => x != plan.items[at]),
          ],
        ),
      );
      await rack.load(1);
      // Near the target: the 30% jump guard must not be what decides here.
      await rack.setLoad(22500);
      final id = rack.snapshot!.currentSet!.setId;
      eng.SnapshotSet cur() => rack.snapshot!.exercises
          .expand((e) => e.sets)
          .firstWhere((x) => x.setId == id);
      String why() {
        final t = rack.voiceTarget();
        final x = t?.ctx;
        final bannerText = banner.evaluate().isEmpty
            ? 'no banner'
            : find
                  .descendant(of: banner, matching: find.byType(Text))
                  .evaluate()
                  .map((e) => (e.widget as Text).data)
                  .join(' | ');
        return 'lift=${rack.view()!.exerciseName} unit=${rack.view()!.unit} '
            'ctx(unit=${x?.unit} grid=${x?.allowedLoadsG} '
            'shown=${x?.shownLoadG} reps=${x?.shownReps} '
            'last=${x?.lastLoadG}/${x?.lastReps}) '
            'set(state=${cur().state} load=${cur().loadG}) '
            'banner=[$bannerText] missed=${api.missed} logged=${api.logged}';
      }

      expect(rack.view()!.unit, LoadUnit.kgEach, reason: why());
      expect(rack.view()!.loadG, 22500, reason: why());
      final repsNow = rack.view()!.reps;
      await mount(tester, controller: rack);
      await holdAndRelease(tester);
      await say(tester, ['$repsNow at 22']);
      expect(cur().state, eng.SetState.pending, reason: '22: ${why()}');
      expect(api.missed, 1, reason: '22: ${why()}');
      await tester.pump(const Duration(seconds: 11));
      await holdAndRelease(tester);
      await say(tester, ['$repsNow at 22.5']);
      expect(cur().state, eng.SetState.done, reason: '22.5: ${why()}');
      expect(cur().loadG, 22500, reason: '22.5: ${why()}');
      expect(api.logged, 1, reason: '22.5: ${why()}');
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpWidget(const SizedBox());
      rack.dispose();
      c.dispose();
    });

    widgets('voice advances exactly like DONE: same next set, same rest', (
      tester,
    ) async {
      String look() {
        final v = c.view()!;
        return '${v.set}/${v.sets} ${v.reps} ${v.loadG} rest ${v.restLeftS} '
            'end ${v.atExerciseEnd} ${v.exerciseName} ${v.doneSets}';
      }

      final ok = await c.doneVoice(c.voiceTarget()!.setId);
      expect(ok, isTrue);
      final byVoice = look();
      await c.undoLast();
      await c.done();
      expect(look(), byVoice);
      c.dispose();
    });

    widgets('reps only with no weight shown: refused too', (tester) async {
      // A typed 0 is refused now; an old plan can still carry one.
      await c.loadTo(0);
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['${shownReps + 1} reps']);
      expect(find.text('Say the weight first'), findsOneWidget);
      expect(first().state, eng.SetState.pending);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('skip: the existing skip path, undoable', (tester) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['skip']);
      expect(first().state, eng.SetState.skipped);
      expect(find.text('Skipped this set'), findsOneWidget);
      await tester.tap(find.byKey(const Key('voice.undo')));
      await tester.pump();
      await tester.pump();
      expect(first().state, eng.SetState.pending);
      await end(tester);
    });

    widgets('undo: puts the last set back', (tester) async {
      await c.done();
      await c.skipRest();
      await mount(tester);
      final before = c.snapshot!.exercises.first.sets.first.state;
      expect(before, eng.SetState.done);
      await holdAndRelease(tester);
      await say(tester, ['undo']);
      expect(first().state, eng.SetState.pending);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('a skip that does not save: no "logged" buzz', (tester) async {
      await mount(tester);
      port.failNext['submitSnapshot'] = WorkoutPortException('io');
      await holdAndRelease(tester);
      await say(tester, ['skip']);
      expect(first().state, eng.SetState.pending);
      expect(api.logged, 0);
      expect(find.textContaining('Skipped this set'), findsNothing);
      await end(tester);
    });

    widgets('an undo that does not save: no "logged" buzz', (tester) async {
      await c.done();
      await c.skipRest();
      await mount(tester);
      port.failNext['submitSnapshot'] = WorkoutPortException('io');
      await holdAndRelease(tester);
      await say(tester, ['undo']);
      expect(first().state, eng.SetState.done);
      expect(api.logged, 0);
      expect(find.textContaining('Undid'), findsNothing);
      await end(tester);
    });

    widgets('undo with nothing to undo: missed, nothing changes', (
      tester,
    ) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['undo']);
      expect(find.text('Nothing to undo'), findsOneWidget);
      expect(api.missed, 1);
      expect(api.logged, 0);
      expect(first().state, eng.SetState.pending);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    // Every refusal has its own banner and logs nothing.
    const miss = "Didn't catch that. Hold and say it again";
    final refusals = <String, (List<String> Function(), String)>{
      'words': (() => ['banana'], miss),
      'nothing': (() => <String>[], miss),
      'ambiguous': (() => ['24 8'], 'Say kilos or reps'),
      'jump': (
        () => ['50 reps'],
        "That's a big change. Say it again or use the plus and minus buttons",
      ),
      'unit': (() => ['22 pounds'], 'Kilos only'),
      'step': (() => ['8 at 23.3'], 'Say a weight on your plates'),
      // Off the lift's own rack, so the step banner (a bare 'load' refusal
      // needs a lift with no load list).
      'huge': (() => ['2000 kilos'], 'Say a weight on your plates'),
      'reps': (() => ['0 reps'], 'Say a rep count'),
    };
    for (final e in refusals.entries) {
      widgets('refused: ${e.key}', (tester) async {
        await mount(tester);
        await holdAndRelease(tester);
        await say(tester, e.value.$1());
        expect(find.text(e.value.$2), findsOneWidget, reason: e.key);
        expect(first().state, eng.SetState.pending, reason: 'nothing logged');
        expect(api.missed, 1);
        expect(api.logged, 0);
        await tester.pump(const Duration(seconds: 11));
        await end(tester);
      });
    }

    widgets('a recogniser error: missed, nothing logged', (tester) async {
      await mount(tester);
      final g = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump();
      api.fail('audio');
      await tester.pump();
      await tester.pump();
      await g.up();
      await tester.pump();
      expect(find.text("Voice isn't working right now"), findsOneWidget);
      expect(api.missed, 1);
      expect(first().state, eng.SetState.pending);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('a route over the screen mid-hold: cancel, nothing logged', (
      tester,
    ) async {
      await mount(tester);
      final g = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump();
      expect(api.listening, isTrue);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(
        nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.listening, isFalse, reason: 'cancel() reached the recogniser');
      await g.up();
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().state, eng.SetState.pending);
      expect(api.logged, 0);
      nav.pop();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text(voiceLabelIdle), findsOneWidget, reason: 'idle again');
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets(
      'release, then no final for 6 s: idle, missed buzz, nothing logged',
      (tester) async {
        await mount(tester);
        await holdAndRelease(tester);
        expect(find.text(voiceLabelIdle), findsOneWidget);
        await tester.pump(const Duration(seconds: 7));
        await tester.pump();
        expect(find.text(voiceLabelIdle), findsOneWidget);
        expect(api.missed, 1, reason: 'the missed buzz');
        expect(api.logged, 0);
        expect(first().state, eng.SetState.pending);
        await say(tester, ['same']);
        expect(first().state, eng.SetState.pending, reason: 'a late final');
        await tester.pump(const Duration(seconds: 11));
        await end(tester);
      },
    );

    widgets('no mic permission: banner, nothing listens', (tester) async {
      api.micGranted = false;
      await mount(tester);
      await holdAndRelease(tester);
      expect(find.text(voiceNoMicText), findsOneWidget);
      expect(api.starts, isEmpty);
      expect(button, findsOneWidget, reason: 'the button stays');
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('readback only through speakIfHeadset', (tester) async {
      api.headset = true;
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(api.spoken, [
        eng.voiceReadback(
          eng.VoiceSet(reps: shownReps + 1, loadG: shownLoad),
          shownUnit == LoadUnit.kgEach ? eng.SetUnit.kgEach : eng.SetUnit.kg,
        ),
      ]);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });
  });

  group('Undo', () {
    widgets('a stale Undo (another set logged since) does nothing', (
      tester,
    ) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['same']);
      final firstId = first().setId;
      expect(first().state, eng.SetState.done);
      await tester.tap(find.text('SKIP REST'));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('DONE'));
      await tester.pump();
      await tester.pump();
      final second = c.snapshot!.exercises.first.sets
          .where((x) => x.state == eng.SetState.done)
          .length;
      expect(second, 2, reason: 'the next set was logged by DONE');
      await tester.tap(find.byKey(const Key('voice.undo')));
      await tester.pump();
      await tester.pump();
      final doneNow = c.snapshot!.exercises.first.sets
          .where((x) => x.state == eng.SetState.done)
          .length;
      expect(doneNow, 2, reason: 'nothing undone');
      expect(
        c.snapshot!.exercises.first.sets
            .firstWhere((x) => x.setId == firstId)
            .state,
        eng.SetState.done,
      );
      expect(find.byKey(const Key('voice.undo')), findsNothing);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    widgets('within 10 s restores the set; the banner leaves', (tester) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().via, eng.SetVia.voice);
      await tester.pump(const Duration(seconds: 9));
      expect(find.byKey(const Key('voice.undo')), findsOneWidget);
      await tester.tap(find.byKey(const Key('voice.undo')));
      await tester.pump();
      await tester.pump();
      expect(first().state, eng.SetState.pending);
      expect(first().via, isNull);
      expect(banner, findsNothing);
      await end(tester);
    });

    widgets('after 10 s the banner and Undo are gone', (tester) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      await tester.pump(const Duration(seconds: 11));
      expect(banner, findsNothing);
      expect(find.byKey(const Key('voice.undo')), findsNothing);
      await end(tester);
    });
  });

  group('cancel', () {
    widgets('app pause mid-hold: cancel, state reset, late final ignored', (
      tester,
    ) async {
      await mount(tester);
      final g = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump();
      expect(find.text(voiceLabelListening), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(api.listening, isFalse, reason: 'cancel() reached the recogniser');
      await g.up();
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().state, eng.SetState.pending);
      expect(api.logged, 0);
      expect(banner, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(find.text(voiceLabelIdle), findsOneWidget, reason: 'idle again');
      await end(tester);
    });

    widgets('release then pause: a late final logs nothing', (tester) async {
      await mount(tester);
      await holdAndRelease(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().state, eng.SetState.pending);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await end(tester);
    });

    widgets('the set changed before the final: it logs nothing', (
      tester,
    ) async {
      await mount(tester);
      await holdAndRelease(tester);
      // He taps DONE himself before the words arrive.
      await tester.tap(find.text('DONE'));
      await tester.pump();
      await tester.pump();
      expect(first().via, isNull);
      final done = c.snapshot!.exercises.first.sets
          .where((s) => s.state == eng.SetState.done)
          .length;
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(
        c.snapshot!.exercises.first.sets
            .where((s) => s.state == eng.SetState.done)
            .length,
        done,
        reason: 'the late final did not log the next set',
      );
      expect(api.logged, 0);
      await end(tester);
    });

    widgets('leaving the screen cancels a hold in flight', (tester) async {
      await mount(tester);
      final g = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump();
      expect(api.listening, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(api.listening, isFalse);
      await g.up();
      c.dispose();
    });

    widgets('a result with no hold in flight is ignored', (tester) async {
      await mount(tester);
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(first().state, eng.SetState.pending);
      expect(api.logged, 0);
      await end(tester);
    });
  });

  group('layout and contrast', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance() + 0.05, lb = b.computeLuminance() + 0.05;
      return la > lb ? la / lb : lb / la;
    }

    Color behind(Element e) {
      final fills = <Color>[];
      e.visitAncestorElements((a) {
        final w = a.widget;
        Color? col;
        if (w is Material && w.type != MaterialType.transparency) col = w.color;
        if (w is ColoredBox) col = w.color;
        if (w is DecoratedBox) {
          final d = w.decoration;
          if (d is BoxDecoration) col = d.color;
        }
        if (col != null && col.a > 0) {
          fills.add(col);
          if (col.a >= 1) return false;
        }
        return true;
      });
      var bg = Ledger.bg;
      for (final f in fills.reversed) {
        bg = Color.alphaBlend(f, bg);
      }
      return bg;
    }

    List<String> unreadable(Finder under) {
      final bad = <String>[];
      var n = 0;
      for (final el
          in find
              .descendant(of: under, matching: find.byType(RichText))
              .evaluate()) {
        final rt = el.widget as RichText;
        final col = rt.text.style?.color;
        if (col == null || col.a < 1) continue;
        final txt = rt.text.toPlainText().trim();
        if (txt.isEmpty) continue;
        n++;
        final r = contrast(col, behind(el));
        if (r < 4.5) bad.add('"$txt" ${r.toStringAsFixed(2)}:1');
      }
      final icons = find.descendant(of: under, matching: find.byType(LaneIcon));
      for (final el in icons.evaluate()) {
        final icon = el.widget as LaneIcon;
        final r = contrast(icon.color ?? IconTheme.of(el).color!, behind(el));
        if (r < 3) bad.add('${icon.icon.name} ${r.toStringAsFixed(2)}:1');
      }
      expect(n, greaterThan(0), reason: 'measured something');
      return bad;
    }

    widgets('the button, idle and listening, is readable and 48 dp', (
      tester,
    ) async {
      await mount(tester);
      expect(unreadable(button), isEmpty);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
      final g = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump();
      expect(find.text(voiceLabelListening), findsOneWidget);
      expect(unreadable(button), isEmpty);
      await g.up();
      await tester.pump();
      await end(tester);
    });

    widgets('the logged banner and the refusal banner are readable', (
      tester,
    ) async {
      await mount(tester);
      await holdAndRelease(tester);
      await say(tester, ['${shownReps + 1} at ${kgs(shownLoad)}']);
      expect(banner, findsOneWidget, reason: 'built before measuring');
      expect(unreadable(banner), isEmpty);
      await tester.tap(find.byKey(const Key('voice.undo')));
      await tester.pump();
      await tester.pump();
      await holdAndRelease(tester);
      await say(tester, ['banana']);
      expect(banner, findsOneWidget, reason: 'built before measuring');
      expect(unreadable(banner), isEmpty);
      await tester.pump(const Duration(seconds: 11));
      await end(tester);
    });

    for (final cfg in [(1.3, 360.0), (1.0, 320.0)]) {
      widgets('stacks under DONE at ${cfg.$1}x / ${cfg.$2} dp', (tester) async {
        await mount(tester, scale: cfg.$1, width: cfg.$2);
        expect(button, findsOneWidget);
        final doneBottom = tester.getBottomLeft(find.text('DONE')).dy;
        expect(
          tester.getTopLeft(button).dy,
          greaterThanOrEqualTo(doneBottom),
          reason: 'under DONE, not beside it',
        );
        await end(tester);
      });
    }

    widgets('360 @1.0: beside DONE', (tester) async {
      await mount(tester, width: 412);
      final done = find.text('DONE');
      expect(
        tester.getTopLeft(button).dx,
        greaterThan(tester.getTopRight(done).dx),
        reason: 'to the right of DONE',
      );
      await end(tester);
    });
  });
}
