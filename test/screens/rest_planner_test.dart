import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart' show PlanResult;
import 'package:gym_supreme/screens/live_screen.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';

import 'package:gym_supreme/widgets/rest_planner.dart' show planLast;

/// F2 slice 2: the rest screen with the planner (Features.planner on).
void main() {
  var skipped = 0;
  var later = 0;
  var order = 0;

  Widget host({
    Widget? planner,
    int restLeft = 75,
    bool atEnd = false,
    int doneSets = 0,
    int leftSets = 0,
  }) => MaterialApp(
    theme: gymLiveTheme(),
    home: LiveScreen(
      view: liveView(
        restLeftS: restLeft,
        atExerciseEnd: atEnd,
        doneSets: doneSets,
        leftSets: leftSets,
      ),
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
      expect(find.byKey(const Key('whatsnext.start')), findsNothing);
      expect(find.text('NEXT · SET 3 OF 3'), findsOneWidget);
      expect(find.text('EVERYTHING ELSE'), findsOneWidget);
      // The steppers are behind Edit.
      expect(find.bySemanticsLabel('More reps'), findsNothing);
      expect(find.byKey(const Key('rest.change_set')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('rest.change_set')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rest.change_set')));
      await tester.pump();
      expect(find.bySemanticsLabel('More reps'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.byKey(const Key('rest.change_set')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('rest.change_set')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rest.change_set')));
      await tester.pump();
      expect(find.bySemanticsLabel('More reps'), findsNothing);
    });

    testWidgets('flag off (no planner) is the classic rest screen', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(host());
      expect(find.text('NEXT · SET 3 OF 3'), findsOneWidget);
      expect(find.byKey(const Key('rest.planner')), findsNothing);
      expect(find.text('EVERYTHING ELSE'), findsNothing);
    });

    testWidgets('skip, do later and change order still work', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      await tester.tap(find.text('SKIP REST'));
      expect(find.byKey(const Key('live.do_later')), findsNothing);
      await tester.tap(find.byKey(const Key('live.menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.do_later')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.change_order')));
      expect([skipped, later, order], [1, 1, 1]);
    });

    testWidgets(
      'after an exercise: the card says it starts by itself, no Do later',
      (tester) async {
        phone(tester);
        await tester.pumpWidget(host(planner: fakePlanner(), atEnd: true));
        expect(find.text('NEXT · STARTS WHEN THE REST ENDS'), findsOneWidget);
        // Nothing to undo and no Do later: no menu at all.
        expect(find.byKey(const Key('live.menu')), findsNothing);
        expect(find.byKey(const Key('live.change_order')), findsOneWidget);
      },
    );

    for (final c in [
      (320.0, 580.0, 1.0, '320x580'),
      (360.0, 740.0, 1.3, '1.3x text'),
    ]) {
      testWidgets('${c.$4}: SKIP REST in view, the first candidate in reach', (
        tester,
      ) async {
        screen(tester, c.$1, c.$2, scale: c.$3);
        await tester.pumpWidget(
          host(planner: fakePlanner(), doneSets: 6, leftSets: 9),
        );
        final finishTop = tester
            .getTopLeft(find.byKey(const Key('live.finish')))
            .dy;
        final skip = tester.getRect(find.text('SKIP REST'));
        expect(skip.top, greaterThanOrEqualTo(0));
        expect(skip.bottom, lessThanOrEqualTo(finishTop));
        // This lift's count is on the hero; the workout's is further down.
        final sets = tester.getRect(find.byKey(const Key('rest.lift_sets')));
        expect(sets.bottom, lessThanOrEqualTo(finishTop));
        expect(sets.right, lessThanOrEqualTo(c.$1));
        // The first candidate is a scroll away at the worst case, never
        // hidden behind the Finish bar.
        final nextBtn = find.byKey(const Key('planner.next.incline-db'));
        await tester.scrollUntilVisible(
          nextBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(nextBtn);
        await tester.pump();
        final next = tester.getRect(nextBtn);
        expect(next.bottom, lessThanOrEqualTo(finishTop));
        expect(next.top, greaterThanOrEqualTo(0));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the workout count is named as the workout', (tester) async {
      phone(tester);
      final sem = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          host(planner: fakePlanner(), doneSets: 6, leftSets: 9),
        );
        expect(find.byKey(const Key('rest.sets_progress')), findsOneWidget);
        expect(find.text('WORKOUT · 6 OF 15 SETS DONE'), findsOneWidget);
        expect(find.text('2 OF 3 SETS DONE'), findsOneWidget);
        expect(find.text('9 left'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Workout: 6 of 15 sets done, 9 left'),
          findsOneWidget,
        );

        // Omitted when no total sets are supplied.
        await tester.pumpWidget(host(planner: fakePlanner()));
        expect(find.byKey(const Key('rest.sets_progress')), findsNothing);
      } finally {
        sem.dispose();
      }
    });
  });

  group('planner', () {
    testWidgets('groups: in plan, good swaps, not today, more', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      expect(find.text('IN YOUR PLAN · 2'), findsOneWidget);
      expect(find.text('GOOD SWAPS · 2'), findsOneWidget);
      expect(find.text('NOT TODAY · 1'), findsOneWidget);
      expect(find.text('1 more lift'), findsOneWidget);
      expect(
        find.text('Chest · Last 3 sets · 10 × 18 kg each hand'),
        findsOneWidget,
      );
      expect(find.text('Chest · instead of Cable fly'), findsOneWidget);
      expect(
        find.text('Front delts already did 6 hard sets today'),
        findsOneWidget,
      );
      expect(find.textContaining('front-delts'), findsNothing);
      // The in-plan lift is never labelled inline ("in plan" is the group).
      expect(
        find.textContaining('  in plan', findRichText: true),
        findsNothing,
      );
    });

    testWidgets('up-next lift sits first in IN YOUR PLAN and is highlighted', (
      tester,
    ) async {
      phone(tester);
      // Even when cable-fly is second in the raw list, nextExerciseId pins it
      // to the top of IN YOUR PLAN with an UP NEXT badge and no Next button.
      await tester.pumpWidget(
        host(planner: fakePlanner(nextExerciseId: 'cable-fly')),
      );
      expect(find.text('IN YOUR PLAN · 2'), findsOneWidget);
      final upRow = find.byKey(const Key('planner.row.cable-fly'));
      final otherRow = find.byKey(const Key('planner.row.incline-db'));
      expect(upRow, findsOneWidget);
      expect(otherRow, findsOneWidget);
      expect(
        tester.getTopLeft(upRow).dy,
        lessThan(tester.getTopLeft(otherRow).dy),
        reason: 'up-next lift is placed at the top of IN YOUR PLAN',
      );
      expect(
        find.byKey(const Key('planner.up_next.cable-fly')),
        findsOneWidget,
      );
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.byKey(const Key('planner.next.cable-fly')), findsNothing);
      expect(find.byKey(const Key('planner.queue.cable-fly')), findsNothing);
      expect(find.byKey(const Key('planner.next.incline-db')), findsOneWidget);
      expect(
        find.descendant(of: otherRow, matching: find.text('2')),
        findsOneWidget,
      );
    });

    testWidgets(
      'good swaps are grouped by target exercise in IN YOUR PLAN order',
      (tester) async {
        phone(tester);
        // plannerRows has incline-db first and cable-fly second in IN YOUR
        // PLAN, while the raw swaps list has cable-fly's swap before
        // incline-db's swap. GOOD SWAPS must group and reorder to match IN
        // YOUR PLAN.
        await tester.pumpWidget(
          host(planner: fakePlanner(nextExerciseId: 'incline-db')),
        );
        final forIncline = find.byKey(const Key('planner.swap_for.incline-db'));
        final forCable = find.byKey(const Key('planner.swap_for.cable-fly'));
        final machineRow = find.byKey(const Key('planner.row.machine-press'));
        final pushupRow = find.byKey(const Key('planner.row.pushup-w'));
        expect(forIncline, findsOneWidget);
        expect(forCable, findsOneWidget);
        expect(
          find.descendant(
            of: forIncline,
            matching: find.text('SWAP FOR · UP NEXT'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: forIncline,
            matching: find.text('Incline dumbbell press'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: forCable, matching: find.text('SWAP FOR')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: forCable, matching: find.text('Cable fly')),
          findsOneWidget,
        );
        // Order: header(incline) < machine-press < header(cable) < pushup-w.
        expect(
          tester.getTopLeft(forIncline).dy,
          lessThan(tester.getTopLeft(machineRow).dy),
        );
        expect(
          tester.getTopLeft(machineRow).dy,
          lessThan(tester.getTopLeft(forCable).dy),
        );
        expect(
          tester.getTopLeft(forCable).dy,
          lessThan(tester.getTopLeft(pushupRow).dy),
        );
      },
    );

    testWidgets('Just done: the check is an Icon, never the character', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: gymLiveTheme(),
          home: LiveScreen(
            view: liveView(
              restLeftS: 75,
              justDone: 'Dumbbell bench press · set 3 of 3',
            ),
            onSkipRest: () {},
            onFinish: () {},
            restPlanner: fakePlanner(),
          ),
        ),
      );
      final line = find.byKey(const Key('rest.just_done'));
      expect(line, findsOneWidget);
      final text = tester.widget<Text>(line).textSpan!.toPlainText();
      expect(text, startsWith('Just done: Dumbbell bench press · set 3 of 3'));
      for (final glyph in ['\u2713', '\u2714', '\u2192']) {
        expect(text, isNot(contains(glyph)), reason: 'font has no $glyph');
      }
      expect(
        find.descendant(
          of: line,
          matching: find.byWidgetPredicate(
            (w) => w is LaneIcon && w.icon == LaneIcons.check,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('swap and not-today reasons wrap in full at 1.3x', (
      tester,
    ) async {
      screen(tester, 360, 900, scale: 1.3);
      await tester.pumpWidget(host(planner: fakePlanner()));
      for (final id in ['pushup-w', 'bb-ohp']) {
        final f = find.descendant(
          of: find.byKey(Key('planner.row.$id')),
          matching: find.byType(Text),
        );
        final reason = tester
            .widgetList<Text>(f)
            .firstWhere(
              (t) =>
                  (t.data ?? '').contains('instead of') ||
                  (t.data ?? '').contains('already did'),
            );
        expect(reason.maxLines, isNull, reason: id);
        expect(reason.overflow, isNot(TextOverflow.ellipsis), reason: id);
      }
    });

    testWidgets('more is one collapsed line; a tap opens it', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      final more = find.byKey(const Key('planner.more'));
      final row = find.byKey(const Key('planner.row.cable-cross'));
      expect(row, findsNothing);
      final before = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('planner.row.'),
      );
      final collapsed = before.evaluate().length;
      // It sits below the fold on this surface: scroll to it and settle first.
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
      expect(before.evaluate().length, collapsed + 1, reason: 'one more row');
      expect(find.byKey(const Key('planner.next.cable-cross')), findsOneWidget);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      expect(before.evaluate().length, collapsed);
    });

    testWidgets('only one group present: no empty cards', (tester) async {
      phone(tester);
      await tester.pumpWidget(
        host(planner: fakePlanner(rows: [plannerRows[0]])),
      );
      expect(find.text('IN YOUR PLAN · 1'), findsOneWidget);
      expect(find.textContaining('GOOD SWAPS'), findsNothing);
      expect(find.textContaining('NOT TODAY'), findsNothing);
      expect(find.textContaining('more lift'), findsNothing);
      expect(find.byKey(const Key('planner.empty')), findsNothing);
    });

    testWidgets('long lift names wrap to two lines, then ellipsis', (
      tester,
    ) async {
      screen(tester, 360, 800, scale: 1.3);
      const long =
          'Barbell Bench Press - Medium Grip With A Very Long Name Here Indeed';
      await tester.pumpWidget(
        host(
          planner: fakePlanner(
            rows: [
              cand('long', long, inPlan: true, group: eng.PlanGroup.inPlan),
            ],
          ),
        ),
      );
      final t = tester.widget<Text>(find.text(long));
      expect(t.maxLines, 2);
      expect(t.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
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
      // First load: all kit, every scope (resting lifts are grouped, not
      // hidden), planned lifts listed.
      expect(calls.single.equipment, isEmpty);
      expect(calls.single.scope, eng.PlanScope.all);
      expect(calls.single.includePlanned, isTrue);
      expect(find.byKey(const Key('planner.scope.todays')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('planner.equip.Cables')));
      await tester.tap(find.byKey(const Key('planner.equip.Cables')));
      await tester.pump();
      expect(calls.last.equipment, {'cable-stack', 'overhead-cable-bench'});
      expect(calls.last.scope, eng.PlanScope.all);
      await tester.ensureVisible(find.byKey(const Key('planner.equip.all')));
      await tester.tap(find.byKey(const Key('planner.equip.all')));
      await tester.pump();
      expect(calls.last.equipment, isEmpty);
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

    testWidgets('1.3x: buttons under the text; name on one line, subline '
        'not cut', (tester) async {
      screen(tester, 360, 800, scale: 1.3);
      await tester.pumpWidget(host(planner: fakePlanner()));
      final row = find.byKey(const Key('planner.row.cable-fly'));
      await tester.ensureVisible(row);
      await tester.pump();
      RenderParagraph para(Finder f) => tester.renderObject<RenderParagraph>(f);
      final name = find.descendant(of: row, matching: find.text('Cable fly'));
      final p = para(name);
      expect(
        p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: 9)),
        hasLength(1),
        reason: 'name on one line',
      );
      final sub = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (w) => w is Text && (w.data ?? '').startsWith('Chest'),
        ),
      );
      expect(para(sub).didExceedMaxLines, isFalse, reason: 'subline not cut');
      // The buttons sit below the text, right-aligned.
      final next = find.descendant(
        of: row,
        matching: find.byKey(const Key('planner.next.cable-fly')),
      );
      expect(
        tester.getTopLeft(next).dy,
        greaterThan(tester.getBottomLeft(sub).dy),
      );
      expect(
        tester.getTopRight(next).dx,
        lessThanOrEqualTo(tester.getTopRight(row).dx),
      );
    });

    testWidgets('320 wide: buttons under the text; name on one line, subline '
        'not cut', (tester) async {
      screen(tester, 320, 800);
      await tester.pumpWidget(host(planner: fakePlanner()));
      final row = find.byKey(const Key('planner.row.cable-fly'));
      await tester.ensureVisible(row);
      await tester.pump();
      RenderParagraph para(Finder f) => tester.renderObject<RenderParagraph>(f);
      final name = find.descendant(of: row, matching: find.text('Cable fly'));
      final p = para(name);
      expect(
        p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: 9)),
        hasLength(1),
        reason: 'name on one line',
      );
      final sub = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (w) => w is Text && (w.data ?? '').startsWith('Chest'),
        ),
      );
      expect(para(sub).didExceedMaxLines, isFalse, reason: 'subline not cut');
      // The buttons sit below the text, right-aligned.
      final next = find.descendant(
        of: row,
        matching: find.byKey(const Key('planner.next.cable-fly')),
      );
      expect(
        tester.getTopLeft(next).dy,
        greaterThan(tester.getBottomLeft(sub).dy),
      );
      expect(
        tester.getTopRight(next).dx,
        lessThanOrEqualTo(tester.getTopRight(row).dx),
      );
    });

    testWidgets('360 @1.0: a two-button good-swap row stacks; name not cut, '
        'subline <= 2 lines, buttons below the text', (tester) async {
      screen(tester, 360, 900);
      await tester.pumpWidget(host(planner: fakePlanner()));
      final row = find.byKey(const Key('planner.row.machine-press'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      RenderParagraph para(Finder f) => tester.renderObject<RenderParagraph>(f);
      final name = find.descendant(
        of: row,
        matching: find.text('Machine chest press'),
      );
      expect(para(name).didExceedMaxLines, isFalse, reason: 'name not cut');
      final sub = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Text &&
              (w.data ?? '') == 'Chest · instead of Incline dumbbell press',
        ),
      );
      // RenderParagraph has no line metrics: lay the same text out at the
      // paragraph's width and count lines.
      final rp = para(sub);
      final tp = TextPainter(
        text: rp.text,
        textDirection: rp.textDirection,
        textScaler: rp.textScaler,
      )..layout(maxWidth: rp.size.width);
      expect(tp.computeLineMetrics().length, lessThanOrEqualTo(2));
      tp.dispose();
      final swap = find.byKey(const Key('planner.swap.machine-press'));
      expect(
        tester.getTopLeft(swap).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(sub).dy),
        reason: 'the buttons sit under the text, not beside it',
      );
    });

    testWidgets('+ Queue on a good swap queues it and does not swap', (
      tester,
    ) async {
      phone(tester);
      final queue = <String>[];
      final swap = <(String, String)>[];
      await tester.pumpWidget(
        host(
          planner: fakePlanner(
            onQueue: (id) async {
              queue.add(id);
              return PlanResult.added;
            },
            onSwap: (a, b) async {
              swap.add((a, b));
              return PlanResult.added;
            },
          ),
        ),
      );
      final q = find.byKey(const Key('planner.queue.pushup-w'));
      expect(q, findsOneWidget);
      expect(find.byKey(const Key('planner.swap.pushup-w')), findsOneWidget);
      expect(find.bySemanticsLabel('Queue Push-up, weighted'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Swap in Push-up, weighted instead of Cable fly'),
        findsOneWidget,
      );
      await tester.ensureVisible(q);
      await tester.pumpAndSettle();
      await tester.tap(q); // one tap
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(queue, ['pushup-w']);
      expect(swap, isEmpty, reason: 'the in-plan lift stays');
      expect(find.text('Push-up, weighted added to the end.'), findsOneWidget);
    });

    testWidgets('Next, Add anyway and Swap in call the controller by id', (
      tester,
    ) async {
      phone(tester);
      final next = <String>[];
      final queue = <String>[];
      final swap = <(String, String)>[];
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
            onSwap: (a, b) async {
              swap.add((a, b));
              return PlanResult.added;
            },
          ),
        ),
      );
      Future<void> tap(String key) async {
        final f = find.byKey(Key(key));
        await tester.ensureVisible(f);
        await tester.pump();
        await tester.tap(f);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      await tap('planner.next.incline-db');
      await tap('planner.add.bb-ohp');
      await tap('planner.swap.pushup-w');
      await tap('planner.queue.incline-db');
      expect(next, ['incline-db']);
      expect(queue, ['bb-ohp', 'incline-db']);
      expect(swap, [('cable-fly', 'pushup-w')]);
    });

    testWidgets('swap says what it replaced; a swap that did nothing says so', (
      tester,
    ) async {
      phone(tester);
      Future<void> swapWith(PlanResult r, {String? weight}) async {
        await tester.pumpWidget(
          host(
            planner: fakePlanner(
              onSwap: (_, _) async => r,
              swapWeight: (_, _) => weight,
            ),
          ),
        );
        final f = find.byKey(const Key('planner.swap.pushup-w'));
        await tester.ensureVisible(f);
        await tester.pump();
        await tester.tap(f);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      await swapWith(PlanResult.added);
      expect(
        find.text('Push-up, weighted swapped in for Cable fly.'),
        findsOneWidget,
      );
      await swapWith(
        PlanResult.added,
        weight: ': 14 kg each hand, an estimate.',
      );
      expect(
        find.text(
          'Push-up, weighted swapped in for Cable fly: '
          '14 kg each hand, an estimate.',
        ),
        findsOneWidget,
      );
      await swapWith(PlanResult.unchanged);
      expect(
        find.text('Nothing changed. That swap is not possible now.'),
        findsOneWidget,
      );
      await swapWith(PlanResult.failed);
      expect(find.text('Could not save. Nothing changed.'), findsOneWidget);
    });

    final messages = {
      (PlanResult.added, false): 'Cable fly is next.',
      (PlanResult.moved, false): 'Cable fly moved up next.',
      (PlanResult.unchanged, false): 'Cable fly is already next.',
      (PlanResult.added, true): 'Barbell overhead press added to the end.',
      (PlanResult.moved, true): 'Barbell overhead press moved to the end.',
      (PlanResult.unchanged, true): 'Barbell overhead press is already last.',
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
        final key = e.key.$2 ? 'planner.add.bb-ohp' : 'planner.next.cable-fly';
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pump();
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
      await tester.ensureVisible(
        find.byKey(const Key('planner.next.cable-fly')),
      );
      await tester.pumpAndSettle();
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
      await tester.ensureVisible(
        find.byKey(const Key('planner.next.cable-fly')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('planner.next.incline-db')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('planner.next.cable-fly')));
      await tester.pump();
      expect(calls, 1);
      gate.complete(PlanResult.added);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('planner.next.cable-fly')));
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
      expect(planLast(plannerRows[0]), 'Last 3 sets · 10 × 18 kg each hand');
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
      expect(planLast(varied), 'Last 10, 10, 8 · 22 kg each hand');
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

    testWidgets('After this lift names the lift that follows', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(planner: fakePlanner()));
      final then = tester.widget<Text>(find.byKey(const Key('rest.then')));
      expect(then.data, pushPlan.items[1].name);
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
        await tester.scrollUntilVisible(
          next,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(next);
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
