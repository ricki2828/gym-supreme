import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/roll_finder.dart';

import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';

void main() {
  Widget app(Widget w) => MaterialApp(home: w);

  testWidgets('as planned: Done says so and fires', (tester) async {
    phone(tester);
    var done = 0;
    await tester.pumpWidget(
      app(LiveScreen(view: liveView(), onDone: () => done++)),
    );
    expect(find.text('LIFT 1 OF 5 · SET 3 OF 3'), findsOneWidget);
    expect(find.text('10 × 22 kg each hand, as planned'), findsOneWidget);
    await tester.tap(find.text('DONE'));
    expect(done, 1);
  });

  testWidgets('a changed load says changed', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(LiveScreen(view: liveView(loadG: 24000))));
    expect(find.text('10 × 24 kg each hand, changed'), findsOneWidget);
  });

  testWidgets('+/- report steps; load buttons respect the gym range', (
    tester,
  ) async {
    phone(tester);
    final reps = <int>[];
    final load = <int>[];
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: LiveView(
            type: WorkoutType.push,
            exerciseName: 'Dumbbell bench press',
            lift: 1,
            lifts: 5,
            set: 1,
            sets: 3,
            rail: const [SetTile.current, SetTile.pending, SetTile.pending],
            reps: 10,
            loadG: 25000,
            unit: LoadUnit.kgEach,
            targetReps: 10,
            targetLoadG: 25000,
            restS: 90,
            upNext: const [],
            elapsedS: 0,
            canLoadUp: false,
          ),
          onReps: reps.add,
          onLoad: load.add,
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('More reps'));
    await tester.tap(find.bySemanticsLabel('Less reps'));
    await tester.tap(find.bySemanticsLabel('More kilograms')); // top: off
    await tester.tap(find.bySemanticsLabel('Less kilograms'));
    expect(reps, [1, -1]);
    expect(load, [-1]);
  });

  testWidgets('starting weight (S1): says so, never "first time"', (
    tester,
  ) async {
    phone(tester);
    var done = 0;
    for (final (unit, label) in [
      (LoadUnit.kgEach, '20 kg each hand'),
      (LoadUnit.kg, '20 kg'),
    ]) {
      await tester.pumpWidget(
        app(
          LiveScreen(
            view: liveView(
              loadG: 20000,
              targetLoadG: null, // still a cold start for the metric
              startingWeightG: 20000,
              unit: unit,
            ),
            onDone: () => done++,
          ),
        ),
      );
      expect(find.text('Starting weight you set: $label.'), findsOneWidget);
      expect(find.textContaining('First time here'), findsNothing);
      expect(find.text('10 × $label, starting weight'), findsOneWidget);
      expect(find.textContaining('first time'), findsNothing);
    }
    await tester.tap(find.text('DONE'));
    expect(done, 1);
  });

  testWidgets('no weight for a lift done before: never "first time"', (
    tester,
  ) async {
    phone(tester);
    const here =
        'Done here before, but there is no weight to go by today. Pick one.';
    const elsewhere = 'Not done at this gym yet. Pick a starting weight';
    for (final zones in [false, true]) {
      for (final (last, says) in [
        ('Last time 10, 10', here),
        (null, elsewhere),
      ]) {
        for (final (load, sub) in [
          (null, 'Set a weight first'),
          (14000, '10 × 14 kg each hand'),
        ]) {
          await tester.pumpWidget(
            app(
              LiveScreen(
                zones: zones,
                view: liveView(
                  loadG: load,
                  targetLoadG: null,
                  lastTime: last,
                  doneElsewhere: last == null,
                ),
                onDone: () {},
              ),
            ),
          );
          expect(find.textContaining(says), findsOneWidget);
          expect(find.text(sub), findsOneWidget);
          expect(
            find.textContaining(RegExp('first time', caseSensitive: false)),
            findsNothing,
          );
        }
      }
    }
  });

  testWidgets('starting weight (S1): a changed load says first time', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(
            loadG: 22000, // he stepped up from his typed 20
            targetLoadG: null,
            startingWeightG: 20000,
          ),
        ),
      ),
    );
    expect(find.text('10 × 22 kg each hand, first time'), findsOneWidget);
    expect(find.textContaining('starting weight,'), findsNothing);
  });

  testWidgets('rest and set are on the paper canvas, never a type colour', (
    tester,
  ) async {
    phone(tester);
    for (final type in WorkoutType.values) {
      for (final rest in [60, null]) {
        await tester.pumpWidget(
          app(
            LiveScreen(
              view: liveView(restLeftS: rest, type: type),
            ),
          ),
        );
        final bg = tester
            .widget<Scaffold>(find.byType(Scaffold))
            .backgroundColor;
        expect(Lit.sessionTypes, isNot(contains(bg)), reason: type.name);
        expect(bg, isNot(Lit.pb));
        expect(bg, Ledger.bg, reason: '${type.name} rest=$rest');
      }
    }
  });

  group('rest screen: edit the next set (X1)', () {
    testWidgets('reps and load steppers act on the next set', (tester) async {
      phone(tester);
      final reps = <int>[];
      final load = <int>[];
      await tester.pumpWidget(
        app(
          LiveScreen(
            view: liveView(restLeftS: 60),
            onReps: reps.add,
            onLoad: load.add,
            onSkipRest: () {},
          ),
        ),
      );
      expect(find.text('NEXT · SET 3 OF 3'), findsOneWidget);
      expect(find.bySemanticsLabel('More reps'), findsNothing);
      await tester.tap(find.byKey(const Key('rest.change_set')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.bySemanticsLabel('More kilograms'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.bySemanticsLabel('More reps'));
      await tester.tap(find.bySemanticsLabel('Less reps'));
      await tester.tap(find.bySemanticsLabel('More kilograms'));
      await tester.tap(find.bySemanticsLabel('Less kilograms'));
      expect(reps, [1, -1]);
      expect(load, [1, -1]);
    });

    testWidgets('not offered for a timer block or without handlers', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(
        app(
          LiveScreen(
            view: liveView(restLeftS: 60, timerBlock: true),
            onReps: (_) {},
            onLoad: (_) {},
          ),
        ),
      );
      expect(find.byKey(const Key('rest.change_set')), findsNothing);
      await tester.pumpWidget(app(LiveScreen(view: liveView(restLeftS: 60))));
      expect(find.byKey(const Key('rest.change_set')), findsNothing);
    });

    testWidgets('fits 320x580 at 1.3x text with no overflow', (tester) async {
      tester.view.physicalSize = const Size(640, 1160);
      tester.view.devicePixelRatio = 2.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        app(
          LiveScreen(
            view: liveView(restLeftS: 60),
            onReps: (_) {},
            onLoad: (_) {},
            onSkipRest: () {},
            onRestDelta: (_) {},
            onFinish: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final edit = find.byKey(const Key('rest.change_set'));
      await tester.scrollUntilVisible(
        edit,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.bySemanticsLabel('More kilograms'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.bySemanticsLabel('More kilograms'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('cold start: Done waits for a weight', (tester) async {
    phone(tester);
    var done = 0;
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(loadG: null, targetLoadG: null),
          onDone: () => done++,
        ),
      ),
    );
    expect(find.textContaining('First time here'), findsOneWidget);
    expect(find.text('Set a weight first'), findsOneWidget);
    await tester.tap(find.text('DONE'));
    expect(done, 0);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(loadG: 12000, targetLoadG: null),
          onDone: () => done++,
        ),
      ),
    );
    expect(find.text('10 × 12 kg each hand, first time'), findsOneWidget);
    await tester.tap(find.text('DONE'));
    expect(done, 1);
  });

  testWidgets('rest: countdown, ±15 and skip', (tester) async {
    phone(tester);
    final deltas = <int>[];
    var skipped = false;
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(restLeftS: 75),
          onRestDelta: deltas.add,
          onSkipRest: () => skipped = true,
        ),
      ),
    );
    expect(rollClock('1:15'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('15 seconds more rest'));
    await tester.tap(find.bySemanticsLabel('15 seconds less rest'));
    await tester.tap(find.text('SKIP REST'));
    expect(deltas, [15, -15]);
    expect(skipped, isTrue);
  });

  testWidgets('set screen: THEN REST +15 / -15 change the shown rest', (
    tester,
  ) async {
    phone(tester);
    var restS = 90;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, set) => LiveScreen(
            view: liveView(restS: restS),
            onRestPlanDelta: (d) => set(() => restS += d),
          ),
        ),
      ),
    );
    expect(find.text('THEN REST 1:30'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('15 seconds more rest'));
    await tester.pump();
    expect(find.text('THEN REST 1:45'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('15 seconds less rest'));
    await tester.tap(find.bySemanticsLabel('15 seconds less rest'));
    await tester.pump();
    expect(find.text('THEN REST 1:15'), findsOneWidget);
  });

  testWidgets('all done shows only Finish', (tester) async {
    phone(tester);
    var finished = false;
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(allDone: true),
          onFinish: () => finished = true,
        ),
      ),
    );
    expect(find.text('DONE'), findsNothing);
    await tester.tap(find.text('FINISH'));
    expect(finished, isTrue);
  });

  testWidgets('pause and finish are reachable mid-session', (tester) async {
    phone(tester);
    final got = <String>[];
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(),
          onPause: () => got.add('pause'),
          onFinish: () => got.add('finish'),
        ),
      ),
    );
    // Both on screen with no scrolling: Pause in the header, Finish pinned.
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.tap(find.byKey(const Key('live.finish')));
    await tester.pumpAndSettle();
    expect(got, ['pause', 'finish'], reason: 'no sets left: no confirm');
  });

  testWidgets('cut-2 slots render', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(),
          setExtra: const Text('ghost'),
          actions: const [Text('timer')],
        ),
      ),
    );
    expect(find.text('ghost'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('timer'), 300);
    expect(find.text('timer'), findsOneWidget);
  });

  testWidgets('timed sets read as time, not reps', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(
            name: 'Plank',
            unit: LoadUnit.timed,
            reps: 45,
            targetReps: 45,
            loadG: null,
            targetLoadG: null,
          ),
        ),
      ),
    );
    expect(find.text('0:45, as planned'), findsOneWidget);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(
            name: 'Plank',
            unit: LoadUnit.timed,
            reps: 45,
            targetReps: 45,
            loadG: null,
            targetLoadG: null,
            restLeftS: 30,
          ),
        ),
      ),
    );
    expect(find.text('0:45'), findsOneWidget);
    expect(find.textContaining('REPS'), findsNothing);
  });

  testWidgets('a timed set of a minute or more reads M:SS with no SEC', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(
            name: 'Plank',
            unit: LoadUnit.timed,
            reps: 90,
            targetReps: 90,
            loadG: null,
            targetLoadG: null,
          ),
        ),
      ),
    );
    expect(find.text('1:30'), findsWidgets);
    expect(find.text('SEC'), findsNothing);
  });

  testWidgets('1.3x text: Done keeps its sub line, nothing overflows', (
    tester,
  ) async {
    phone(tester, textScale: 1.3);
    await tester.pumpWidget(app(LiveScreen(view: liveView())));
    expect(tester.takeException(), isNull);
    expect(find.text('10 × 22 kg each hand, as planned'), findsOneWidget);
  });

  testWidgets(
    'a timer block hides steppers, DONE and rest; setExtra drives it',
    (tester) async {
      phone(tester);
      final base = liveView(
        name: 'Wall balls',
        unit: LoadUnit.timed,
        reps: 0,
        targetReps: 0,
        loadG: null,
        targetLoadG: null,
      );
      final v = LiveView(
        type: base.type,
        exerciseName: base.exerciseName,
        lift: base.lift,
        lifts: base.lifts,
        set: base.set,
        sets: base.sets,
        rail: base.rail,
        reps: base.reps,
        loadG: base.loadG,
        unit: base.unit,
        targetReps: base.targetReps,
        targetLoadG: base.targetLoadG,
        restS: base.restS,
        upNext: base.upNext,
        elapsedS: base.elapsedS,
        timerBlock: true,
      );
      await tester.pumpWidget(
        app(LiveScreen(view: v, setExtra: const Text('timer panel'))),
      );
      expect(find.text('timer panel'), findsOneWidget);
      expect(find.text('DONE'), findsNothing);
      expect(find.text('SEC'), findsNothing);
      expect(find.textContaining('THEN REST'), findsNothing);
      // No timer panel given (a build without cut 2): normal controls.
      await tester.pumpWidget(app(LiveScreen(view: v)));
      expect(find.text('DONE'), findsOneWidget);
      // A plank (timed, no block) keeps its stepper and DONE.
      await tester.pumpWidget(app(LiveScreen(view: base)));
      expect(find.text('DONE'), findsOneWidget);
      expect(find.text('SEC'), findsOneWidget);
    },
  );

  testWidgets('rest before a timer block names the block, not 0:00', (
    tester,
  ) async {
    phone(tester);
    final b = liveView(restLeftS: 40, unit: LoadUnit.timed, reps: 0);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: LiveView(
            type: b.type,
            exerciseName: 'Wall balls',
            lift: b.lift,
            lifts: b.lifts,
            set: b.set,
            sets: b.sets,
            rail: b.rail,
            reps: 0,
            loadG: null,
            unit: LoadUnit.timed,
            targetReps: 0,
            targetLoadG: null,
            restS: b.restS,
            upNext: b.upNext,
            elapsedS: 125, // header clock 2:05, so '0:00' would be the line
            restLeftS: 40,
            timerBlock: true,
            blockTitle: 'EMOM 20 × 1:00',
          ),
        ),
      ),
    );
    expect(find.text('EMOM 20 × 1:00'), findsOneWidget);
    expect(find.text('0:00'), findsNothing);
  });

  testWidgets('hold + to repeat; tap the number to type', (tester) async {
    phone(tester);
    final reps = <int>[];
    final typedReps = <int>[];
    final typedLoad = <int>[];
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(),
          onReps: reps.add,
          onTypeReps: (v, _) => typedReps.add(v),
          onTypeLoad: (g, _) => typedLoad.add(g),
        ),
      ),
    );
    final more = find.bySemanticsLabel('More reps');
    final g = await tester.startGesture(tester.getCenter(more));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 500));
    await g.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(reps.length, greaterThanOrEqualTo(4), reason: 'held ~0.5 s');
    final held = reps.length;
    await tester.pump(const Duration(seconds: 1));
    expect(reps.length, held, reason: 'stops on release');

    await tester.tap(find.bySemanticsLabel(RegExp(r'^22 kilograms')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live.keypad')), '23.75');
    await tester.tap(find.byKey(const Key('live.keypad.set')));
    await tester.pumpAndSettle();
    expect(typedLoad, [23750]);

    await tester.tap(find.bySemanticsLabel(RegExp(r'^10 reps')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live.keypad')), '7');
    await tester.tap(find.byKey(const Key('live.keypad.set')));
    await tester.pumpAndSettle();
    expect(typedReps, [7]);

    // Cancel and nonsense change nothing.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^10 reps')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live.keypad')), 'abc');
    await tester.tap(find.byKey(const Key('live.keypad.set')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(typedReps, [7]);
  });

  LiveView withCounts(
    LiveView b, {
    int done = 2,
    int left = 7,
    String? undo,
    bool canSwap = false,
  }) => LiveView(
    type: b.type,
    exerciseName: b.exerciseName,
    lift: b.lift,
    lifts: b.lifts,
    set: b.set,
    sets: b.sets,
    rail: b.rail,
    reps: b.reps,
    loadG: b.loadG,
    unit: b.unit,
    targetReps: b.targetReps,
    targetLoadG: b.targetLoadG,
    lastTime: b.lastTime,
    restS: b.restS,
    upNext: b.upNext,
    elapsedS: b.elapsedS,
    restLeftS: b.restLeftS,
    doneSets: done,
    leftSets: left,
    undoLabel: undo,
    canSwap: canSwap,
  );

  testWidgets('Finish with sets left asks first; Keep going does nothing', (
    tester,
  ) async {
    phone(tester);
    var finished = 0;
    await tester.pumpWidget(
      app(LiveScreen(view: withCounts(liveView()), onFinish: () => finished++)),
    );
    await tester.tap(find.byKey(const Key('live.finish')));
    await tester.pumpAndSettle();
    expect(find.text('2 sets logged. 7 not done are dropped.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('finish.keep')));
    await tester.pumpAndSettle();
    expect(finished, 0);
    await tester.tap(find.byKey(const Key('live.finish')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finish.confirm')));
    await tester.pumpAndSettle();
    expect(finished, 1);
  });

  testWidgets('Finish is pinned: reachable on a long list and during rest', (
    tester,
  ) async {
    phone(tester, textScale: 1.3);
    await tester.pumpWidget(
      app(LiveScreen(view: withCounts(liveView()), onFinish: () {})),
    );
    // Tappable where it is, with no scrolling (sets left: the confirm).
    await tester.tap(find.byKey(const Key('live.finish')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('finish.confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('finish.keep')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      app(
        LiveScreen(view: withCounts(liveView(restLeftS: 60)), onFinish: () {}),
      ),
    );
    expect(find.byKey(const Key('live.finish')), findsOneWidget);
  });

  testWidgets('undo, swap and add set; swap only while nothing is logged', (
    tester,
  ) async {
    phone(tester);
    final got = <String>[];
    Widget screen(LiveView v) => app(
      LiveScreen(
        view: v,
        onUndo: () => got.add('undo'),
        onSwap: () => got.add('swap'),
        onAddSet: () => got.add('add'),
      ),
    );
    await tester.pumpWidget(
      screen(
        withCounts(
          liveView(),
          undo: 'Dumbbell bench press 10 × 22 kg each hand',
          canSwap: true,
        ),
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('live.undo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live.undo')));
    await tester.tap(find.byKey(const Key('live.swap')));
    await tester.tap(find.byKey(const Key('live.add_set')));
    expect(got, ['undo', 'swap', 'add']);
    expect(
      find.bySemanticsLabel(
        'Undo last set: Dumbbell bench press 10 × 22 kg each hand',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(screen(withCounts(liveView())));
    expect(
      find.byKey(const Key('live.undo')),
      findsNothing,
      reason: 'nothing logged',
    );
    expect(
      find.byKey(const Key('live.swap')),
      findsNothing,
      reason: 'sets logged',
    );
  });

  testWidgets('undo is in the rest screen menu', (tester) async {
    phone(tester);
    var undone = 0;
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: withCounts(
            liveView(restLeftS: 60),
            undo: 'Cable fly 12 × 15 kg',
          ),
          onUndo: () => undone++,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('live.menu')));
    await tester.pumpAndSettle();
    expect(find.text('Undo last set: Cable fly 12 × 15 kg'), findsOneWidget);
    await tester.tap(find.byKey(const Key('live.undo')));
    await tester.pumpAndSettle();
    expect(undone, 1);
  });

  testWidgets('U9 all done: summary card with sets, volume and time', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(allDone: true, doneSets: 15, volumeKg: 6420),
          onFinish: () {},
        ),
      ),
    );
    expect(find.byKey(const Key('live.allDoneSummary')), findsOneWidget);
    expect(find.text('15 sets'), findsOneWidget);
    expect(find.text('6,420 kg'), findsOneWidget);
    expect(find.text('FINISH'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('U9 all done at 1.3x does not overflow', (tester) async {
    phone(tester, textScale: 1.3);
    await tester.pumpWidget(
      app(
        LiveScreen(
          view: liveView(allDone: true, doneSets: 15, volumeKg: 6420),
          onFinish: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('FINISH'), findsOneWidget);
  });

  testWidgets('U1 steppers: space between -/+ and the value at 1.3x', (
    tester,
  ) async {
    phone(tester, textScale: 1.3);
    // 320 dp wide: the value fills its slot, so without the gap it touches.
    tester.view.physicalSize = const Size(320 * 2.625, 640 * 2.625);
    await tester.pumpWidget(app(LiveScreen(view: liveView(loadG: 62500))));
    expect(tester.takeException(), isNull);
    final minus = tester.getRect(find.bySemanticsLabel('Less kilograms'));
    final value = tester.getRect(find.text('62.5').first);
    expect(value.left - minus.right, greaterThanOrEqualTo(11));
  });
}
