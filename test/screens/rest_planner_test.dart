import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart' show PlanResult;
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';

import 'package:gym_supreme/widgets/rest_planner.dart' show planLast;

/// F2 slice 2: the rest screen with the planner (Features.planner on).
void main() {
  var skipped = 0;
  var later = 0;
  var order = 0;

  Widget host({Widget? planner, int restLeft = 75, bool atEnd = false}) =>
      MaterialApp(
        theme: runSoloTheme().copyWith(scaffoldBackgroundColor: Lit.ground),
        home: LiveScreen(
          view: liveView(restLeftS: restLeft, atExerciseEnd: atEnd),
          onReps: (_) {},
          onLoad: (_) {},
          onDone: () {},
          onRestDelta: (_) {},
          onSkipRest: () => skipped++,
          onReorder: (_, _) {},
          onDoLater: () => later++,
          onPickNext: (_) {},
          onChangeOrder: () => order++,
          onPause: () {},
          onFinish: () {},
          restPlanner: planner,
        ),
      );

  void screen(WidgetTester t, double w, double h, {double scale = 1.0}) {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }

  setUp(() {
    skipped = 0;
    later = 0;
    order = 0;
  });

  group('layout', () {
    testWidgets('planner layout: one skip, one set editor, no duplicates', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      expect(find.text('SKIP REST'), findsOneWidget);
      expect(find.text('START NOW'), findsNothing);
      expect(find.text('CHANGE THE NEXT SET'), findsNothing);
      expect(find.text('UP NEXT · SET 3 OF 3'), findsOneWidget);
      expect(find.text("PLAN NEXT: WHAT'S FREE?"), findsOneWidget);
      // The steppers are behind "Change set".
      expect(find.bySemanticsLabel('More reps'), findsNothing);
      await tester.tap(find.byKey(const Key('rest.change_set')));
      await tester.pump();
      expect(find.bySemanticsLabel('More reps'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      await tester.tap(find.byKey(const Key('rest.change_set')));
      await tester.pump();
      expect(find.bySemanticsLabel('More reps'), findsNothing);
    });

    testWidgets('flag off (no planner) is the classic rest screen', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(host());
      expect(find.text('CHANGE THE NEXT SET'), findsOneWidget);
      expect(find.byKey(const Key('rest.planner')), findsNothing);
      expect(find.text("PLAN NEXT: WHAT'S FREE?"), findsNothing);
    });

    testWidgets('skip, do later and change order still work', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      await tester.tap(find.text('SKIP REST'));
      await tester.tap(find.byKey(const Key('live.do_later')));
      await tester.tap(find.byKey(const Key('live.change_order')));
      expect([skipped, later, order], [1, 1, 1]);
    });

    testWidgets(
      'after an exercise: the card says it starts by itself, no Do later',
      (tester) async {
        phone(tester);
        await tester.pumpWidget(host(planner: fakePlanner(), atEnd: true));
        expect(
          find.text('UP NEXT · STARTS WHEN THE REST ENDS'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('live.do_later')), findsNothing);
        expect(find.byKey(const Key('live.change_order')), findsOneWidget);
      },
    );

    for (final c in [
      (320.0, 580.0, 1.0, '320x580'),
      (360.0, 740.0, 1.3, '1.3x text'),
    ]) {
      testWidgets('${c.$4}: SKIP REST and the first candidate are in view', (
        tester,
      ) async {
        screen(tester, c.$1, c.$2, scale: c.$3);
        await tester.pumpWidget(host(planner: fakePlanner()));
        final finishTop = tester
            .getTopLeft(find.byKey(const Key('live.finish')))
            .dy;
        final skip = tester.getRect(find.text('SKIP REST'));
        expect(skip.top, greaterThanOrEqualTo(0));
        expect(skip.bottom, lessThanOrEqualTo(finishTop));
        final next = tester.getRect(
          find.byKey(const Key('planner.next.incline-db')),
        );
        expect(next.bottom, lessThanOrEqualTo(finishTop));
        expect(next.top, greaterThanOrEqualTo(0));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('planner', () {
    testWidgets('rows: muscle, kit, last time or New, in plan', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      expect(
        find.descendant(
          of: find.byKey(const Key('planner.row.incline-db')),
          matching: find.textContaining(
            'Incline dumbbell press',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('in plan', findRichText: true), findsWidgets);
      expect(
        find.text(
          'Chest · Dumbbells + Adjustable bench · Last 3 sets · 10 × 18 kg ea',
        ),
        findsOneWidget,
      );
      // No history: New. Muscle slugs are words.
      expect(find.text('Chest · Bodyweight · New'), findsOneWidget);
      expect(
        find.textContaining('Front delts', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('front-delts'), findsNothing);
    });

    testWidgets('chips: only equipment the gym has; filters reach the engine', (
      tester,
    ) async {
      phone(tester);
      final calls = <eng.PlanNextFilter>[];
      await tester.pumpWidget(host(planner: fakePlanner(calls: calls)));
      expect(find.byKey(const Key('planner.equip.Dumbbells')), findsOneWidget);
      expect(find.byKey(const Key('planner.equip.Cables')), findsOneWidget);
      expect(find.byKey(const Key('planner.equip.Bench')), findsOneWidget);
      expect(find.byKey(const Key('planner.equip.Bodyweight')), findsOneWidget);
      expect(find.byKey(const Key('planner.equip.Barbell')), findsNothing);
      expect(find.byKey(const Key('planner.equip.Machines')), findsNothing);
      // First load: All, today's muscles, planned lifts listed (flagged).
      expect(calls.single.equipment, isEmpty);
      expect(calls.single.scope, eng.PlanScope.todays);
      expect(calls.single.includePlanned, isTrue);

      await tester.ensureVisible(find.byKey(const Key('planner.equip.Cables')));
      await tester.tap(find.byKey(const Key('planner.equip.Cables')));
      await tester.pump();
      expect(calls.last.equipment, {'cable-stack', 'overhead-cable-bench'});
      await tester.ensureVisible(find.byKey(const Key('planner.scope.rested')));
      await tester.tap(find.byKey(const Key('planner.scope.rested')));
      await tester.pump();
      expect(calls.last.scope, eng.PlanScope.anyRested);
      expect(calls.last.equipment, {'cable-stack', 'overhead-cable-bench'});
      await tester.ensureVisible(find.byKey(const Key('planner.equip.all')));
      await tester.tap(find.byKey(const Key('planner.equip.all')));
      await tester.pump();
      expect(calls.last.equipment, isEmpty);
      expect(calls.last.scope, eng.PlanScope.anyRested);
    });

    testWidgets('the list refreshes on a new session rev, not on every build', (
      tester,
    ) async {
      phone(tester);
      final calls = <eng.PlanNextFilter>[];
      await tester.pumpWidget(host(planner: fakePlanner(calls: calls)));
      await tester.pumpWidget(host(planner: fakePlanner(calls: calls)));
      expect(calls.length, 1, reason: 'same rev: no engine call');
      await tester.pumpWidget(
        host(planner: fakePlanner(calls: calls, revision: 2)),
      );
      expect(calls.length, 2);
    });

    testWidgets('NEXT and + Queue call the controller with the lift id', (
      tester,
    ) async {
      phone(tester);
      final next = <String>[];
      final queue = <String>[];
      await tester.pumpWidget(
        host(
          planner: fakePlanner(
            onNext: (id) async {
              next.add(id);
              return PlanResult.added;
            },
            onQueue: (id) async {
              queue.add(id);
              return PlanResult.added;
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('planner.next.cable-cross')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('planner.queue.cable-cross')));
      await tester.pump();
      expect(next, ['cable-cross']);
      expect(queue, ['cable-cross']);
    });

    final messages = {
      (PlanResult.added, false): 'Cable fly is next.',
      (PlanResult.moved, false): 'Cable fly moved up next.',
      (PlanResult.unchanged, false): 'Cable fly is already next.',
      (PlanResult.added, true): 'Cable fly added to the end.',
      (PlanResult.moved, true): 'Cable fly moved to the end.',
      (PlanResult.unchanged, true): 'Cable fly is already last.',
      (PlanResult.failed, false): 'Could not save. Nothing changed.',
      (PlanResult.failed, true): 'Could not save. Nothing changed.',
    };
    for (final e in messages.entries) {
      testWidgets('result ${e.key.$1.name} (queue ${e.key.$2}) says so', (
        tester,
      ) async {
        phone(tester);
        await tester.pumpWidget(
          host(
            planner: fakePlanner(
              onNext: (_) async => e.key.$1,
              onQueue: (_) async => e.key.$1,
            ),
          ),
        );
        final key = e.key.$2
            ? 'planner.queue.cable-fly'
            : 'planner.next.cable-fly';
        await tester.tap(find.byKey(Key(key)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(e.value), findsOneWidget);
      });
    }

    testWidgets('a throwing save is a failure message, never a crash', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(
        host(planner: fakePlanner(onNext: (_) async => throw StateError('x'))),
      );
      await tester.tap(find.byKey(const Key('planner.next.cable-fly')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Could not save. Nothing changed.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The list is still there.
      expect(find.byKey(const Key('planner.row.cable-fly')), findsOneWidget);
    });

    testWidgets('a second tap while one is saving is ignored', (tester) async {
      phone(tester);
      final gate = Completer<PlanResult>();
      var calls = 0;
      await tester.pumpWidget(
        host(
          planner: fakePlanner(
            onNext: (_) {
              calls++;
              return gate.future;
            },
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('planner.next.cable-fly')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('planner.next.cable-cross')));
      await tester.pump();
      expect(calls, 1);
      gate.complete(PlanResult.added);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('planner.next.cable-cross')));
      await tester.pump();
      expect(calls, 2);
    });

    testWidgets('nothing matches: says so', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner(rows: const [])));
      expect(find.byKey(const Key('planner.empty')), findsOneWidget);
    });
  });

  group('wording and announcements', () {
    test('planLast: same reps, varying reps, bodyweight, none', () {
      expect(planLast(plannerRows[0]), 'Last 3 sets · 10 × 18 kg ea');
      expect(planLast(plannerRows[1]), 'Last 3 sets · 12 × 15 kg');
      expect(planLast(plannerRows[2]), 'New');
      final varied = eng.PlanCandidate(
        exerciseId: 'v',
        name: 'V',
        primary: const ['chest'],
        unit: eng.LoadUnit.ea,
        equipment: 'Dumbbells',
        todaysMuscle: true,
        inPlan: false,
        done: false,
        last: const eng.LastTime(
          workoutUuid: 'w',
          atMs: 0,
          sets: [
            eng.PlannedSet(loadG: 22000, reps: 10),
            eng.PlannedSet(loadG: 22000, reps: 10),
            eng.PlannedSet(loadG: 22000, reps: 8),
          ],
        ),
      );
      expect(planLast(varied), 'Last 10, 10, 8 · 22 kg ea');
      final bw = eng.PlanCandidate(
        exerciseId: 'b',
        name: 'B',
        primary: const ['chest'],
        unit: eng.LoadUnit.bodyweight,
        equipment: 'Bodyweight',
        todaysMuscle: true,
        inPlan: false,
        done: false,
        last: const eng.LastTime(
          workoutUuid: 'w',
          atMs: 0,
          sets: [
            eng.PlannedSet(loadG: null, reps: 12),
            eng.PlannedSet(loadG: null, reps: 12),
          ],
        ),
      );
      expect(planLast(bw), 'Last 2 sets · 12 reps');
    });

    test('restAnnounce only changes at minute and 10 s marks (B17)', () {
      final labels = {for (var l = 125; l >= 0; l--) restAnnounce(l)};
      // 2:00 and 1:00 marks, 10 s marks below a minute, and the in-betweens
      // share the mark's label: far fewer than one per second.
      expect(labels.length, lessThan(20));
      expect(restAnnounce(120), '2:00 rest left');
      expect(restAnnounce(119), 'over 1:00 rest left');
      expect(restAnnounce(61), 'over 1:00 rest left');
      expect(restAnnounce(60), '1:00 rest left');
      expect(restAnnounce(59), 'over 0:50 rest left');
      expect(restAnnounce(50), '0:50 rest left');
      expect(restAnnounce(0), '0:00 rest left');
    });

    testWidgets('Then: line names the lift after the one in progress', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      final then = tester.widget<Text>(find.byKey(const Key('rest.then')));
      expect(then.data, startsWith('Then: '));
      // At an exercise boundary the card is the next lift itself: no line.
      await tester.pumpWidget(host(planner: fakePlanner(), atEnd: true));
      expect(find.byKey(const Key('rest.then')), findsNothing);
    });

    testWidgets(
      '320x580 at 1.3x: SKIP REST on top, the first row by scrolling',
      (tester) async {
        screen(tester, 320, 580, scale: 1.3);
        final tapped = <String>[];
        await tester.pumpWidget(
          host(
            planner: fakePlanner(
              onNext: (id) async {
                tapped.add(id);
                return PlanResult.added;
              },
            ),
          ),
        );
        expect(
          tester.getRect(find.text('SKIP REST')).top,
          greaterThanOrEqualTo(0),
        );
        final next = find.byKey(const Key('planner.next.incline-db'));
        // Scroll the list up under the dock: the row comes into reach.
        await tester.drag(
          find.byKey(const Key('rest.planner')),
          const Offset(0, -250),
        );
        await tester.pumpAndSettle();
        final finishTop = tester
            .getTopLeft(find.byKey(const Key('live.finish')))
            .dy;
        final r = tester.getRect(next);
        expect(r.top, greaterThanOrEqualTo(0));
        expect(r.bottom, lessThanOrEqualTo(finishTop));
        await tester.tap(next);
        await tester.pump();
        expect(tapped, ['incline-db']);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
