import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/app/workout_port.dart';
import 'package:gym_supreme/screens/cut2/timer_picker_screen.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/picker_screen.dart';
import 'package:gym_supreme/screens/swap_model.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'nav_helpers.dart';

/// The cut-1 loop end to end in widgets: real engine (MemoryStore), t5t's
/// stub port. Items 1-6: setup, pick, suggest, log, resume, post-workout.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.GymEngine engine;
  late FlakyPort port;
  late GymDeps deps;
  late eng.MemoryStore store;

  setUp(() {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(5),
    );
    port = FlakyPort();
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: catalog,
      appVersion: 'test',
      nowMs: () => now,
      tzOffsetMin: () => 480,
      store: store,
    );
  });

  Future<void> pumpRoot(WidgetTester tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.text(text);
    // With cut-2 flags on, LiveScreen's lazy ListView may not have built
    // Pause/Finish yet (ADD TIMER pushes them down): scroll them in.
    if (f.evaluate().isEmpty && find.byType(Scrollable).evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(f.first);
    await tester.pumpAndSettle();
    await tester.tap(f.first);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'the timer picker opened mid-workout keeps the live theme',
    // ADD TIMER exists only in the GS_FEATURES=all run.
    skip: !Features.timers,
    (tester) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: GymRoot(deps: deps),
        ),
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'SAVE · 5 ON THE FLOOR');
      await tapText(tester, kPickEntry);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
      await tester.pumpAndSettle();
      await tapText(tester, 'START PUSH');
      // The zones layout keeps "Add timer" in the header menu.
      if (Features.zones) {
        await tester.tap(find.byKey(const Key('live.menu')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('menu.timer')));
        await tester.pumpAndSettle();
      } else {
        await tapText(tester, 'ADD TIMER');
      }
      final picker = tester.element(find.byType(TimerPickerScreen));
      // Both themes are in the Supreme system now, so tell them apart by the
      // live route's wrapper and its kept 64 dp filled button (app: 56).
      expect(
        find.ancestor(
          of: find.byType(TimerPickerScreen),
          matching: find.byType(LiveTheme),
        ),
        findsWidgets,
      );
      expect(
        Theme.of(picker).filledButtonTheme.style!.minimumSize!.resolve({}),
        const Size.fromHeight(64),
      );
      // Leave the workout so its clock is stopped before the test ends.
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      if (!Features.zones) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('first run → pick → log a set → finish → history', (
    tester,
  ) async {
    await pumpRoot(tester);
    // Item 1: first run lands on gym setup with the condo preset ticked.
    expect(find.text('WHERE ARE YOU TRAINING?'), findsOneWidget);
    await tapText(tester, 'SAVE · 5 ON THE FLOOR');
    expect(engine.gyms(), hasLength(1));
    expect(find.text('GYM SUPREME'), findsOneWidget);

    // Item 2-3: pick chest, a suggestion appears.
    await tapText(tester, kPickEntry);
    expect(find.byType(PickerScreen), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    expect(find.textContaining('LIFTS ·'), findsOneWidget);
    await tapText(tester, 'START PUSH');

    // Item 4: live logging, cold start → pick a weight → Done.
    expect(find.byType(LiveScreen), findsOneWidget);
    // The live workout is outside the app theme.
    expect(
      find.ancestor(
        of: find.byType(LiveFlow),
        matching: find.byType(LiveTheme),
      ),
      findsOneWidget,
    );
    expect(port.rev, 0);
    expect(find.text('Set a weight first'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('More kilograms'));
    await tester.pumpAndSettle();
    await tapText(tester, 'DONE');
    expect(port.rev, 2);
    expect(find.text('SKIP REST'), findsOneWidget, reason: 'auto rest');
    await tapText(tester, 'SKIP REST');

    // Finish: B1 order, then post-workout.
    now += 20 * 60000;
    await tapLiveFinish(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finish.confirm')));
    await tester.pumpAndSettle();
    expect(postWorkoutFinder(), findsOneWidget);
    expect(find.text('PUSH, DONE'), findsOneWidget);
    expect(await port.readPendingJournal(), isNull);
    expect(engine.history(), hasLength(1));
    await tapText(tester, 'DONE');

    // Back on Today at the top (no kept scroll offset after a workout).
    expect(find.text('GYM SUPREME'), findsOneWidget);
    // Today shows the last workout; the list is on the History tab.
    await tester.scrollUntilVisible(
      find.byKey(const Key('today.last_workout')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('today.last_workout')),
        matching: find.text('PUSH'),
      ),
      findsOneWidget,
    );
    await openTab(tester, 'History');
    expect(find.byType(HistoryRowTile), findsOneWidget);
  });

  testWidgets('review P1-3: Chest + Shoulders + Triceps through the real '
      'picker is a Push session', (tester) async {
    await pumpRoot(tester);
    await tapText(tester, 'SAVE · 5 ON THE FLOOR');
    await tapText(tester, kPickEntry);
    for (final row in ['Chest', 'Shoulders', 'Triceps']) {
      final f = find.bySemanticsLabel(RegExp('^$row, '));
      await tester.ensureVisible(f.first);
      // The sheet grows after a pick: settle the scroll before tapping.
      await tester.pumpAndSettle();
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }
    expect(find.text('START PUSH'), findsOneWidget);
  });

  testWidgets('review P1-3: Back + Biceps is a Pull session', (tester) async {
    await pumpRoot(tester);
    await tapText(tester, 'SAVE · 5 ON THE FLOOR');
    await tapText(tester, kPickEntry);
    for (final row in ['Back', 'Biceps, forearms']) {
      final f = find.bySemanticsLabel(RegExp('^${RegExp.escape(row)}, '));
      await tester.ensureVisible(f.first);
      // The sheet grows after a pick: settle the scroll before tapping.
      await tester.pumpAndSettle();
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }
    expect(find.text('START PULL'), findsOneWidget);
  });

  testWidgets('item 5: pause, then resume from the journal on next open', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await tapText(tester, kPickEntry);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    await tapText(tester, 'START PUSH');
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paused'), findsOneWidget);

    // A fresh app open (Flutter restarted): the journal is offered as Resume.
    await tester.pumpWidget(const SizedBox());
    await pumpRoot(tester);
    expect(find.textContaining('LIFT 1 OF'), findsOneWidget);
    await tapText(tester, 'Resume');
    expect(find.byType(LiveScreen), findsOneWidget);
    expect(find.text('Set a weight first'), findsOneWidget, reason: 'same set');
    // Leave again: the controller and its 1 s ticker are disposed.
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paused'), findsOneWidget);
  });

  testWidgets('a finished-but-unsaved journal is saved, then deleted', (
    tester,
  ) async {
    final gym = engine.gymFromPreset('condo');
    engine.saveGym(gym);
    final plan = engine.suggest(gymId: gym.id, muscleIds: const ['chest']);
    var s = eng.Session.start(plan, nowMs: now, tzOffsetMin: 480);
    await port.startSession(s.encode());
    final set = s.currentSet!;
    final done = eng.Session.done(s, set.setId, nowMs: now + 1, loadG: 10000);
    await port.submitSnapshot(done.encode(), s.rev);
    s = eng.Session.finish(done, nowMs: now + 2);
    await port.submitSnapshot(s.encode(), done.rev);
    await port.finishSession(); // e.g. finished from the lock screen

    await pumpRoot(tester);
    expect(engine.isStored(s.workoutUuid), isTrue);
    expect(await port.readPendingJournal(), isNull);
    expect(find.textContaining('Paused'), findsNothing);
  });

  Future<void> startChest(WidgetTester tester) async {
    await tapText(tester, kPickEntry);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    await tapText(tester, 'START PUSH');
  }

  testWidgets('double back from the live screen never pops the home route', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await startChest(tester);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(nav.maybePop());
    unawaited(nav.maybePop());
    await tester.pumpAndSettle();
    unawaited(nav.maybePop());
    await tester.pumpAndSettle();
    expect(find.byType(GymRoot), findsOneWidget);
    expect(find.text('GYM SUPREME'), findsOneWidget);
    expect(find.textContaining('Paused'), findsOneWidget);
  });

  testWidgets('a recovery that throws still opens the app, journal kept', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    port.failNext['readPendingJournal'] = StateError('disk');
    await pumpRoot(tester);
    expect(find.text('GYM SUPREME'), findsOneWidget);
    expect(find.textContaining('could not be restored'), findsOneWidget);
  });

  testWidgets('a preset adds its kit and keeps his dumbbell pairs', (
    tester,
  ) async {
    final mine = engine
        .gymFromPreset('condo')
        .toggle('adjustable-bench') // he has no bench
        .toggle('kettlebells')
        .withWeights('dumbbells', const [3000, 9000, 26000]);
    engine.saveGym(mine);
    await pumpRoot(tester);
    await openGymsEditor(tester);
    await tapText(tester, 'Condo gym');
    await tapText(tester, 'SAVE · 6 ON THE FLOOR');
    final g = engine.gym(mine.id)!;
    expect(g.kit['dumbbells']!.weightsG, const [3000, 9000, 26000]);
    expect(g.has('kettlebells'), isTrue, reason: 'his own tick kept');
    expect(g.has('adjustable-bench'), isTrue, reason: 'preset pre-ticks');
  });

  testWidgets('picker minutes feed the suggestion', (tester) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await tapText(tester, kPickEntry);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    final at30 = engine.suggest(
      gymId: engine.gyms().single.id,
      muscleIds: const ['chest'],
      minutes: 30,
    );
    await tester.tap(find.byKey(const Key('picker.minutes.30')));
    await tester.pumpAndSettle();
    expect(
      find.text('${at30.items.length} LIFTS · ${at30.estimatedMinutes} MIN'),
      findsOneWidget,
      reason: 'the sheet shows the 30-minute plan',
    );
    expect(at30.estimatedMinutes, lessThanOrEqualTo(30));
  });

  testWidgets('the picker passes a fixed seed: same list across taps', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await tapText(tester, kPickEntry);
    final chest = find.bySemanticsLabel(RegExp(r'^Chest, '));
    await tester.tap(chest);
    await tester.pumpAndSettle();
    String sheet() => find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data ?? '')
        .join('|');
    final first = sheet();
    await tester.tap(chest); // off
    await tester.pumpAndSettle();
    await tester.tap(chest); // on again
    await tester.pumpAndSettle();
    expect(sheet(), first);
    final expected = engine.suggest(
      gymId: engine.gyms().single.id,
      muscleIds: const ['chest'],
      minutes: 45,
      seed: engine.counters().sessionsTotal + 1,
    );
    expect(find.text(expected.items.first.name), findsOneWidget);
  });

  testWidgets('weights editor: drop a pair, add one, save to the gym', (
    tester,
  ) async {
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', const [
      2000,
      4000,
      24000,
    ]);
    engine.saveGym(g);
    await pumpRoot(tester);
    await openGymsEditor(tester);
    final row = find.bySemanticsLabel(RegExp(r'^Dumbbells, 2–24 kg each hand'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.runAsync(
      () => Scrollable.ensureVisible(tester.element(row), alignment: 0.5),
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('4 kg each hand'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add one'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('live.keypad')), '13.5');
    await tester.tap(find.byKey(const Key('live.keypad.set')));
    await tester.pumpAndSettle();
    await tapText(tester, 'SAVE · 3');
    // Stored by the editor's Save alone: leaving for Today keeps it.
    expect(engine.gym(g.id)!.kit['dumbbells']!.weightsG, const [
      2000,
      13500,
      24000,
    ]);
    await systemBack(tester);
    await openTab(tester, 'Today');
    expect(engine.gym(g.id)!.kit['dumbbells']!.weightsG, contains(13500));
  });

  testWidgets('weights editor: fill a range for the cable stack', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await openGymsEditor(tester);
    final row = find.bySemanticsLabel(RegExp(r'^Cable stack, .*app guesses'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.runAsync(
      () => Scrollable.ensureVisible(tester.element(row), alignment: 0.5),
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tapText(tester, 'Clear all');
    await tester.tap(find.text('Fill a range'));
    await tester.pumpAndSettle();
    for (final v in ['4.5', '9', '2.25']) {
      await tester.enterText(find.byKey(const Key('live.keypad')), v);
      await tester.tap(find.byKey(const Key('live.keypad.set')));
      await tester.pumpAndSettle();
    }
    await tapText(tester, 'SAVE · 3');
    await tapText(tester, 'SAVE · 5 ON THE FLOOR');
    final gym = engine.gyms().single;
    expect(gym.kit['cable-stack']!.weightsG, const [4500, 6750, 9000]);
    expect(
      engine
          .loadSteps(gymId: gym.id, exerciseId: 'cable-crossover')
          .loadsG
          .contains(6750),
      isTrue,
      reason: 'the engine steps along his list now',
    );
  });

  testWidgets('fill a range refuses a zero step with a message', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await openGymsEditor(tester);
    final row = find.bySemanticsLabel(RegExp(r'^Cable stack, \d'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.runAsync(
      () => Scrollable.ensureVisible(tester.element(row), alignment: 0.5),
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Fill a range'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Fill a range'));
    await tester.pumpAndSettle();
    for (final v in ['5', '10', '0.0001']) {
      await tester.enterText(find.byKey(const Key('live.keypad')), v);
      await tester.tap(find.byKey(const Key('live.keypad.set')));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('That range does not work'), findsOneWidget);
  });

  testWidgets('weights rows only for loaded kit; pairs only on dumbbells', (
    tester,
  ) async {
    // Kettlebells and the condo's bench with overhead cable now have
    // exercises (B78), so both get a weights row; only dumbbells count pairs.
    final g = engine.gymFromPreset('condo').toggle('kettlebells');
    engine.saveGym(g);
    await pumpRoot(tester);
    await openGymsEditor(tester);
    final dumb = find.bySemanticsLabel(RegExp(r'^Dumbbells, \d'));
    await tester.scrollUntilVisible(
      dumb,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.getSemantics(dumb).label, contains('pairs'));
    final kb = find.bySemanticsLabel(RegExp(r'^Kettlebells, \d'));
    await tester.scrollUntilVisible(
      kb,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.getSemantics(kb).label, isNot(contains('pair')));
    expect(tester.getSemantics(kb).label, contains('7'));
    final cable = find.bySemanticsLabel(
      RegExp(r'^Bench with overhead cable, \d'),
    );
    await tester.scrollUntilVisible(
      cable,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(cable, findsOneWidget);
  });

  testWidgets('swap from the live screen picks a same-muscle lift', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await tapText(tester, kPickEntry);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    await tapText(tester, 'START PUSH');
    final before = port.rev;
    await tester.ensureVisible(find.byKey(const Key('live.swap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live.swap')));
    await tester.pumpAndSettle();
    expect(find.text('SWAP EXERCISE'), findsOneWidget);
    Future<eng.SessionSnapshot> head() async =>
        eng.SessionSnapshot.decode((await port.readPendingJournal())!);
    final was = await head();
    final best = swapViewOf(
      engine: engine,
      catalog: catalog,
      s: was,
      index: 0,
      guard: TypoGuard(store: store, catalog: catalog, nowMs: now),
      nowMs: now,
      tzOffsetMin: 480,
    ).offers.first.item;
    await tester.tap(find.byKey(const Key('swap.use')));
    await tester.pumpAndSettle();
    expect(port.rev, before + 1, reason: 'one submit for the swap');
    final got = await head();
    expect(got.exercises.map((e) => e.exerciseId), [
      best.exerciseId,
      for (final e in was.exercises.skip(1)) e.exerciseId,
    ]);
    expect(
      got.exercises.first.sets.map((x) => (x.targetLoadG, x.targetReps)),
      best.sets.map((x) => (x.loadG, x.reps)),
    );
    // Pause is in the header, which scrolled up with the list: back to top.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();
  });
  testWidgets('swapped to a lift held back as a typo: not a first time', (
    tester,
  ) async {
    final gym = engine.gymFromPreset('condo');
    engine.saveGym(gym);
    // Every loaded chest lift: 14 kg, then the same with 140 kg typed once.
    final lifts = [
      for (final e in catalog.exercises)
        if (const {'dumbbell', 'stack', 'barbell'}.contains(e.load) &&
            e.primary.contains('chest'))
          e,
    ];
    for (final (id, daysAgo, loads) in [
      ('real', 9, [14000, 14000]),
      ('slip', 5, [14000, 140000]),
    ]) {
      final start = now - daysAgo * 86400000;
      store.upsertWorkout(
        eng.WorkoutRecord(
          uuid: id,
          gymId: gym.id,
          startedAtMs: start,
          tzOffsetMin: 480,
          endedAtMs: start + 3600000,
          sets: [
            for (final (i, e) in lifts.indexed)
              for (final (n, g) in loads.indexed)
                eng.SetRecord(
                  setId: '$id$i-$n',
                  exerciseId: e.id,
                  exerciseName: e.name,
                  exercisePosition: i,
                  setOrdinal: n + 1,
                  loadG: g,
                  reps: 10,
                  completion: eng.Completion.adjusted,
                ),
          ],
        ),
      );
    }
    await pumpRoot(tester);
    await tapText(tester, kPickEntry);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    await tapText(tester, 'START PUSH');
    // The classic layout builds its list lazily; plates and stats push Swap
    // below what is built.
    final swap = find.byKey(const Key('live.swap'));
    if (swap.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        swap,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(swap);
    await tester.pumpAndSettle();
    await tester.tap(swap);
    await tester.pumpAndSettle();
    Future<eng.SessionSnapshot> head() async =>
        eng.SessionSnapshot.decode((await port.readPendingJournal())!);
    final offers = swapViewOf(
      engine: engine,
      catalog: catalog,
      s: await head(),
      index: 0,
      guard: TypoGuard(store: store, catalog: catalog, nowMs: now),
      nowMs: now,
      tzOffsetMin: 480,
    ).offers;
    // One of the three on show.
    final at = offers.indexWhere((o) => o.basis == SwapBasis.held);
    expect(at, inInclusiveRange(0, 2));
    final offer = offers[at];
    final row = find.byKey(Key('swap.offer.$at'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('swap.use')));
    await tester.pumpAndSettle();
    final got = (await head()).exercises.first;
    expect(got.exerciseId, offer.item.exerciseId);
    expect(got.sets.map((x) => x.targetLoadG), everyElement(isNull));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Done here before, but there is no weight to go by today. Pick one.',
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('First time', skipOffstage: false),
      findsNothing,
    );
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();
  });

  testWidgets('a swap of the next lift that loses a race says so', (
    tester,
  ) async {
    engine.saveGym(engine.gymFromPreset('condo'));
    await pumpRoot(tester);
    await tapText(tester, kPickEntry);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    await tapText(tester, 'START PUSH');
    if (find.text('Set a weight first').evaluate().isNotEmpty) {
      await tester.tap(find.bySemanticsLabel('More kilograms'));
      await tester.pumpAndSettle();
    }
    await tapText(tester, 'DONE');
    if (Features.flex) {
      await tester.tap(find.byKey(const Key('live.change_order')));
      await tester.pumpAndSettle();
      final s = eng.SessionSnapshot.decode((await port.readPendingJournal())!);
      final swap = find.byKey(
        Key('exercises.swap.${s.exercises[1].exerciseId}'),
      );
      await tester.ensureVisible(swap);
      await tester.pumpAndSettle();
      await tester.tap(swap);
      await tester.pumpAndSettle();
    } else {
      final swap = find.byKey(const Key('rest.then.swap'));
      await tester.ensureVisible(swap);
      await tester.pumpAndSettle();
      await tester.tap(swap);
      await tester.pumpAndSettle();
    }
    port.failNext['submitSnapshot'] = StaleRevException('lock screen won');
    await tester.tap(find.byKey(const Key('swap.use')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.text('Not swapped: the workout changed. Try again.'),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    if (Features.flex &&
        find.byKey(const Key('exercises.done')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('exercises.done')));
      await tester.pumpAndSettle();
    }
    // The clock is above the lift that follows: back to the top first.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 5000));
    await tester.pumpAndSettle();
    await tapText(tester, 'SKIP REST');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();
  });

  testWidgets('a history row opens the workout with its sets (5a)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await tapText(tester, 'SAVE · 5 ON THE FLOOR');
    await tapText(tester, kPickEntry);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    await tapText(tester, 'START PUSH');
    await tester.tap(find.bySemanticsLabel('More kilograms'));
    await tester.pumpAndSettle();
    await tapText(tester, 'DONE');
    await tapText(tester, 'SKIP REST');
    now += 600000;
    await tapLiveFinish(tester);
    await tester.pumpAndSettle();
    if (find.byKey(const Key('finish.confirm')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('finish.confirm')));
      await tester.pumpAndSettle();
    }
    await tapText(tester, 'DONE');
    // The workout list lives on the History tab.
    await openTab(tester, 'History');
    await tester.ensureVisible(find.byType(HistoryRowTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(HistoryRowTile).first);
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutDetailScreen), findsOneWidget);
    final w = store.workout(engine.history().first.uuid)!;
    final logged = w.doneSets.single;
    expect(find.text(logged.exerciseName), findsOneWidget);
    // 'KG EACH HAND' for dumbbells, 'KG' for a stack (#42 may lead with one).
    expect(
      find.textContaining('${logged.reps} × ${kg(logged.loadG!)} KG'),
      findsOneWidget,
    );
  });

  for (final typo in [false, true]) {
    testWidgets(
      'rest planner: "Swap in" gives and says '
      '${typo ? 'why there is no weight' : 'the weight of the swap screen'}',
      (tester) async {
        engine.saveGym(engine.gymFromPreset('condo'));
        // Every chest dumbbell lift logged at another gym only.
        final hotel = engine.gymFromPreset('condo', name: 'Hotel gym');
        engine.saveGym(hotel);
        final lifts = catalog.exercises
            .where((e) => e.load == 'dumbbell' && e.primary.contains('chest'))
            .toList();
        // With [typo] the newest session there has 100 kg typed for 10.
        for (final (id, daysAgo, loadG) in [
          ('hotel', 6, 10000),
          if (typo) ('slip', 4, 100000),
        ]) {
          final start = now - daysAgo * 86400000;
          store.upsertWorkout(
            eng.WorkoutRecord(
              uuid: id,
              gymId: hotel.id,
              startedAtMs: start,
              tzOffsetMin: 480,
              endedAtMs: start + 3600000,
              sets: [
                for (final (i, e) in lifts.indexed)
                  eng.SetRecord(
                    setId: '$id$i',
                    exerciseId: e.id,
                    exerciseName: e.name,
                    exercisePosition: i,
                    setOrdinal: 1,
                    loadG: loadG,
                    reps: 7,
                    completion: eng.Completion.adjusted,
                  ),
              ],
            ),
          );
        }
        await pumpRoot(tester);
        await tapText(tester, kPickEntry);
        await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
        await tester.pumpAndSettle();
        await tapText(tester, 'START PUSH');
        if (find.text('Set a weight first').evaluate().isNotEmpty) {
          await tester.tap(find.bySemanticsLabel('More kilograms'));
          await tester.pumpAndSettle();
        }
        await tapText(tester, 'DONE');

        final swaps = [
          for (final e in lifts)
            if (find
                .byKey(Key('planner.swap.${e.id}'), skipOffstage: false)
                .evaluate()
                .isNotEmpty)
              e.id,
        ];
        expect(swaps, isNotEmpty);
        final button = find.byKey(
          Key('planner.swap.${swaps.first}'),
          skipOffstage: false,
        );
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        final s = eng.SessionSnapshot.decode(
          (await port.readPendingJournal())!,
        );
        final got = s.exercises.firstWhere((e) => e.exerciseId == swaps.first);
        expect(
          got.sets.map((x) => (x.targetLoadG, typo ? 0 : x.targetReps)),
          everyElement(typo ? (null, 0) : (10000, 7)),
        );
        final said = tester
            .widget<Text>(find.textContaining(' swapped in for '))
            .data!;
        expect(said, startsWith('${got.name} swapped in for '));
        expect(
          said,
          typo
              ? matches(
                  r'\. No weight: a set at Hotel gym on .+ is left out as a '
                  r'likely typo\. Check it on Progress\.$',
                )
              : endsWith(': 10 kg each hand, an estimate.'),
        );
        await tester.drag(
          find.byKey(const Key('rest.planner')),
          const Offset(0, 5000),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('SKIP REST'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('live.pause')));
        await tester.pumpAndSettle();
      },
      skip:
          !Features.planner ||
          Features.flex, // flex removes EVERYTHING ELSE from Rest
    );
  }

  // F2: the real flow, controller and engine (not the fake planner). Runs in
  // the GS_FEATURES=all pass (the flag is compile-time).
  testWidgets(
    'rest planner: NEXT between exercises makes that lift the next set',
    (tester) async {
      engine.saveGym(engine.gymFromPreset('condo'));
      await pumpRoot(tester);
      await tapText(tester, kPickEntry);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
      await tester.pumpAndSettle();
      await tapText(tester, 'START PUSH');

      Future<eng.SessionSnapshot> head() async =>
          eng.SessionSnapshot.decode((await port.readPendingJournal())!);
      // Finish the first lift: the rest that follows is between exercises.
      final n = (await head()).exercises.first.sets.length;
      for (var i = 0; i < n; i++) {
        if (find.text('Set a weight first').evaluate().isNotEmpty) {
          await tester.tap(find.bySemanticsLabel('More kilograms'));
          await tester.pumpAndSettle();
        }
        await tapText(tester, 'DONE');
        if (i < n - 1) await tapText(tester, 'SKIP REST');
      }
      final s0 = await head();
      final up = s0.exercises[s0.current!.exercise];
      expect(up.anyLogged, isFalse, reason: 'between exercises');
      Text name() =>
          tester.widget<Text>(find.byKey(const Key('rest.up_next_name')));
      expect(name().data, up.name.toUpperCase());

      // The planner lists the plan in workout order under "In your plan",
      // with the up-next lift highlighted at the top: NEXT on another lift
      // moves it up next.
      final x = engine
          .planNextCandidates(
            gymId: s0.gymId,
            session: s0,
            filter: const eng.PlanNextFilter(
              scope: eng.PlanScope.all,
              includePlanned: true,
              limit: 1000,
            ),
          )
          .firstWhere(
            (c) =>
                c.group == eng.PlanGroup.inPlan &&
                c.exerciseId != up.exerciseId,
          );
      final upBadge = find.byKey(Key('planner.up_next.${up.exerciseId}'));
      await tester.ensureVisible(upBadge);
      await tester.pumpAndSettle();
      expect(upBadge, findsOneWidget);
      final nextBtn = find.byKey(Key('planner.next.${x.exerciseId}'));
      await tester.ensureVisible(nextBtn);
      await tester.pumpAndSettle();
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(Key('planner.up_next.${x.exerciseId}')),
        findsOneWidget,
      );
      // ensureVisible scrolled the lazy list down to the row; the up-next
      // card sits above it and is not built while far off screen. Scroll
      // back to the top before reading it.
      await tester.drag(
        find.byKey(const Key('rest.planner')),
        const Offset(0, 5000),
      );
      await tester.pumpAndSettle();
      expect(name().data, x.name.toUpperCase(), reason: 'X is the up-next');

      final s1 = await head();
      final xEx = s1.exercises.firstWhere((e) => e.exerciseId == x.exerciseId);
      final bEx = s1.exercises.firstWhere((e) => e.exerciseId == up.exerciseId);
      final xReps = xEx.sets.first.targetReps!;
      final bReps = bEx.sets.first.targetReps;
      final change = find.byKey(const Key('rest.change_set'));
      expect(change, findsOneWidget);
      await tester.ensureVisible(change);
      await tester.pumpAndSettle();
      await tester.tap(change);
      await tester.pumpAndSettle();
      final more = find.bySemanticsLabel('More reps');
      expect(more, findsOneWidget);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      final s2 = await head();
      expect(
        s2.exercises
            .firstWhere((e) => e.exerciseId == x.exerciseId)
            .sets
            .first
            .targetReps,
        xReps + 1,
      );
      expect(
        s2.exercises
            .firstWhere((e) => e.exerciseId == up.exerciseId)
            .sets
            .first
            .targetReps,
        bReps,
      );
      // A lock-screen Done after NEXT lands on X (fresh set ids from the
      // insert), not on the old default B (review P2: the skipped classic
      // whats_next case covered this for the reorder path only).
      final h = await head();
      expect(h.exercises[h.current!.exercise].exerciseId, x.exerciseId);
      final locked = eng.Session.done(
        h,
        h.currentSet!.setId,
        nowMs: now += 30000,
        source: eng.SetSource.lockscreen,
      );
      port.foreignWrite(locked.encode());
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      final s3 = await head();
      int doneOf(String id) => s3.exercises
          .firstWhere((e) => e.exerciseId == id)
          .sets
          .where((s) => s.state == eng.SetState.done)
          .length;
      expect(doneOf(x.exerciseId), 1, reason: 'lock-screen Done hit X');
      expect(doneOf(up.exerciseId), 0, reason: 'not the old default');
      // Leave the way the other flow tests do (the session clock is a timer).
      await tester.drag(
        find.byKey(const Key('rest.planner')),
        const Offset(0, 3000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('SKIP REST'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    },
    skip:
        !Features.planner ||
        Features.flex, // flex removes EVERYTHING ELSE from Rest
  );
}
