import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';

/// The lighter next set after missed reps, on the rest screen and through the
/// controller.
void main() {
  group('screen', () {
    final chosen = <bool>[];
    setUp(chosen.clear);

    Widget host(LiveView v, {bool planner = false, bool wired = true}) =>
        MaterialApp(
          theme: gymLiveTheme(),
          home: LiveScreen(
            view: v,
            onReps: (_) {},
            onLoad: (_) {},
            onRestDelta: (_) {},
            onSkipRest: () {},
            onUndo: () {},
            onFinish: () {},
            onEasier: wired ? chosen.add : null,
            restPlanner: planner ? fakePlanner() : null,
          ),
        );

    for (final planner in [false, true]) {
      testWidgets('offers both weights and the reason, planner $planner', (
        tester,
      ) async {
        phone(tester);
        final sem = tester.ensureSemantics();
        await tester.pumpWidget(host(easierView(), planner: planner));
        expect(
          find.text(
            'Set 2 was 2 reps short of 10. At 20 kg you can aim for 10.',
          ),
          findsOneWidget,
        );
        expect(find.text('\u22122 reps'), findsOneWidget);
        // Nothing is changed for him: Keep is on until he taps.
        expect(find.text('\u22122 KG'), findsNothing);
        expect(
          tester.getSemantics(find.byKey(const Key('rest.easier.keep'))),
          isSemantics(isSelected: true),
        );
        final use = find.byKey(const Key('rest.easier.use'));
        await tester.ensureVisible(use);
        await tester.pumpAndSettle();
        await tester.tap(use);
        await tester.tap(find.byKey(const Key('rest.easier.keep')));
        expect(chosen, [true, false]);
        await tester.pumpWidget(
          host(easierView(using: true), planner: planner),
        );
        expect(find.text('\u22122 KG'), findsOneWidget);
        sem.dispose();
      });
    }

    testWidgets('nothing to suggest: no reason, no choice', (tester) async {
      phone(tester);
      await tester.pumpWidget(
        host(liveView(restLeftS: 60, setRows: benchRows())),
      );
      expect(find.byKey(const Key('rest.set_table')), findsOneWidget);
      expect(find.byKey(const Key('rest.easier.reason')), findsNothing);
      expect(find.byKey(const Key('rest.easier.use')), findsNothing);
      await tester.pumpWidget(host(easierView(), wired: false));
      expect(find.byKey(const Key('rest.easier.use')), findsNothing);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('fits 320x580 at ${scale}x', (tester) async {
        tester.view.physicalSize = const Size(320, 580);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(host(easierView(using: true)));
        final use = find.byKey(const Key('rest.easier.use'));
        await tester.scrollUntilVisible(
          use,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(use).height, greaterThanOrEqualTo(48));
      });
    }
  });

  group('controller', () {
    final catalog = eng.Catalog.fromJson(
      File('assets/exercises_taxonomy.json').readAsStringSync(),
      File('assets/exercises.json').readAsStringSync(),
    );
    late int now;
    late FlakyPort port;
    late LiveController c;

    /// Three sets of 10 at 22 kg, two of them logged: 10, then 8.
    setUp(() async {
      now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
      final engine = eng.GymEngine(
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
      c = LiveController(
        engine: engine,
        port: port,
        nowMs: () => now,
        tzOffsetMin: 480,
        tick: const Duration(days: 1),
      );
      final press = engine
          .suggest(gymId: g.id, muscleIds: const ['chest'], typeId: 'push')
          .items
          .firstWhere((i) => i.unit == eng.LoadUnit.ea);
      await c.start(
        eng.SessionPlan(
          gymId: g.id,
          muscles: const ['chest'],
          estimatedMinutes: 20,
          uncovered: const [],
          items: [
            eng.PlannedItem(
              exerciseId: press.exerciseId,
              name: press.name,
              unit: press.unit,
              sets: [
                for (var i = 0; i < 3; i++)
                  const eng.PlannedSet(loadG: 22000, reps: 10),
              ],
              repLo: 8,
              repHi: 12,
              restS: 90,
              reason: '',
              primary: press.primary,
            ),
          ],
        ),
      );
      await c.done();
      now += 60000;
      await c.reps(-1);
      await c.reps(-1);
      await c.done();
    });
    tearDown(() => c.dispose());

    eng.SnapshotSet set(int i) => c.snapshot!.exercises.first.sets[i];

    test('offered on the rest, not applied by itself', () {
      final v = c.view()!;
      expect(v.restLeftS, isNotNull);
      expect(v.easier, isNotNull);
      expect(v.easier!.using, isFalse);
      expect((v.loadG, v.reps), (22000, 8));
      expect([for (final r in v.setRows) r.short], [0, 2, 0]);
    });

    test(
      'taken: one step, the journal holds it, a lock-screen Done logs it',
      () async {
        final rev = port.rev;
        final rest = c.snapshot!.rest!.endsAtWallMs;
        expect(await c.easierNext(true, setId: set(2).setId), isTrue);
        expect(port.rev, rev + 1);
        expect((c.view()!.loadG, c.view()!.reps), (20000, 10));
        expect(
          c.snapshot!.rest!.endsAtWallMs,
          rest,
          reason: 'the rest runs on',
        );
        final kept = eng.SessionSnapshot.decode(
          (await port.readPendingJournal())!,
        );
        final locked = eng.Session.done(
          kept,
          kept.currentSet!.setId,
          nowMs: now += 30000,
          source: eng.SetSource.lockscreen,
        );
        final last = locked.exercises.first.sets.last;
        expect((last.loadG, last.reps), (20000, 10));
      },
    );

    test('a choice for a set that is no longer next does nothing', () async {
      final rev = port.rev;
      await c.easierNext(true, setId: set(1).setId);
      expect(port.rev, rev);
      expect(c.view()!.loadG, 22000);
    });

    test('undo after taking it: one step, back to his weight', () async {
      await c.easierNext(true);
      final rev = port.rev;
      await c.undoLast();
      expect(port.rev, rev + 1);
      for (final i in [1, 2]) {
        expect(set(i).state, eng.SetState.pending);
        // 8 reps: an undone set keeps his own minus taps, as before.
        expect((set(i).targetLoadG, set(i).targetReps), (22000, 8));
      }
    });

    test('undo after taking it and one rep more keeps his own set', () async {
      await c.easierNext(true);
      await c.reps(1);
      expect(c.view()!.easier, isNull);
      await c.undoLast();
      expect(set(1).state, eng.SetState.pending);
      expect((set(2).targetLoadG, set(2).targetReps), (20000, 11));
    });

    test('undo after taking it and "Do this lift later"', () async {
      final other = catalog.exercises.firstWhere(
        (e) => e.load == 'dumbbell' && e.primary.contains('biceps'),
      );
      expect(await c.queueEnd(other.id), PlanResult.added);
      final missed = set(1).setId, next = set(2).setId;
      await c.easierNext(true);
      await c.doLater();
      final s = c.snapshot!;
      expect(s.exercises[s.current!.exercise].exerciseId, other.id);
      final rev = port.rev;
      await c.undoLast();
      expect(port.rev, rev + 1);
      final sets = [for (final e in c.snapshot!.exercises) ...e.sets];
      expect(
        sets.firstWhere((x) => x.setId == missed).state,
        eng.SetState.pending,
      );
      expect(sets.firstWhere((x) => x.setId == next).targetLoadG, 22000);
    });

    test('correcting or deleting the missed set drops it', () async {
      await c.easierNext(true);
      var rev = port.rev;
      expect(await c.editDoneSet(set(1).setId, reps: 10), isTrue);
      expect(port.rev, rev + 1);
      expect(set(2).targetLoadG, 22000);
      expect(c.view()!.easier, isNull);
      // Short again, taken again, then deleted.
      await c.editDoneSet(set(1).setId, reps: 8);
      await c.easierNext(true);
      rev = port.rev;
      await c.deleteDoneSet(set(1).setId);
      expect(port.rev, rev + 1);
      expect(c.snapshot!.currentSet!.targetLoadG, 22000);
    });
  });
}
