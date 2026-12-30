import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/app/services.dart';
import 'package:gym_supreme/main.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/picker_screen.dart';
import 'package:gym_supreme/screens/post_workout_screen.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:integration_test/integration_test.dart';

/// Widget-driven e2e on a CI emulator (t3x, before 0.2): the real app
/// (bootstrap: SQLite store, Pigeon port, WorkoutService) driven by taps,
/// covering the picker tap path and the post-workout screen that the
/// headless driver (lib/app/e2e_driver.dart) does not touch.
///
/// Steps that end on a platform call (journal read, service start, submit,
/// finish + fsync + save + delete) schedule no frames while they run, so
/// every such step waits for the widget it expects, not for "settled".
///
/// Each step prints `GymSupreme/ui-e2e {json}` for the CI log.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  void step(String name, [Map<String, Object?> extra = const {}]) =>
      // ignore: avoid_print
      print('GymSupreme/ui-e2e ${jsonEncode({'step': name, ...extra})}');

  testWidgets('pick → start → log → finish → post-workout → history', (
    tester,
  ) async {
    final services = await bootstrap();
    expect(
      services.restorePending,
      isFalse,
      reason: 'booted on a temporary store: nothing here would be kept',
    );
    await tester.pumpWidget(GymSupremeApp(services: services));

    // Boot: recovery reads the journal over Pigeon before Today shows.
    final today = find.text('GYM SUPREME');
    final setup = find.text('WHERE ARE YOU TRAINING?');
    await _waitFor(
      tester,
      'boot',
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            (w.data == 'GYM SUPREME' || w.data == 'WHERE ARE YOU TRAINING?'),
      ),
    );
    step('boot', {'gyms': services.engine.gyms().length});

    // Item 1, first run only (the headless e2e may have made its gym).
    if (setup.evaluate().isNotEmpty) {
      await _tap(tester, find.textContaining('ON THE FLOOR'));
      await _waitFor(tester, 'gym_saved', today);
      step('gym_saved');
    }
    if (find.text('Resume').evaluate().isNotEmpty) {
      fail('pending journal from a previous run: Start is disabled');
    }
    final before = services.engine.history(limit: 1);

    // Items 2-3: the picker, by tapping a row.
    await _tap(
      tester,
      find.text(Features.rotation ? 'Pick muscles' : 'LIGHT SOMETHING UP'),
    );
    await _waitFor(tester, 'picker', find.byType(PickerScreen));
    final chest = find.bySemanticsLabel(RegExp(r'^Chest, '));
    expect(chest, findsOneWidget);
    expect(
      tester.getSemantics(chest).label.contains('no kit'),
      isFalse,
      reason: 'chest must be trainable at this gym',
    );
    await _tap(tester, chest);
    await _waitFor(tester, 'plan', find.textContaining('LIFTS ·'));
    step('picked');
    await _tap(tester, find.text('START PUSH'));

    // Item 4: live logging through the real WorkoutService.
    await _waitFor(tester, 'live', find.byType(LiveScreen));
    if (find.text('Set a weight first').evaluate().isNotEmpty) {
      await _tap(tester, find.bySemanticsLabel('More kilograms'));
      await _waitFor(tester, 'weight', find.textContaining('first time'));
    }
    await _tap(tester, find.text('DONE'));
    await _waitFor(tester, 'rest', find.text('SKIP REST'));
    step('set_logged');
    await _tap(tester, find.text('SKIP REST'));
    // Back on the set (DONE), or all sets logged (FINISH screen).
    await _waitFor(
      tester,
      'after_rest',
      find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'DONE' || w.data == 'FINISH'),
      ),
    );

    // R2: finish exercise 1 through the real UI; its last set puts "What's
    // next?" on the rest screen. Tap a DO NOW row, and the picked exercise is
    // the default (and, after Start now, the current one).
    var logged = 1;
    var guard = 0;
    while (guard++ < 10) {
      await _tap(tester, find.text('DONE'));
      logged++;
      await _waitFor(tester, 'rest_$logged', find.text('SKIP REST'));
      if (find.text("WHAT'S NEXT?").evaluate().isNotEmpty) break;
      // F2 planner layout (Features.planner): no "What's next?" card; the
      // exercise boundary shows "NEXT · STARTS WHEN THE REST ENDS".
      if (find.text('NEXT · STARTS WHEN THE REST ENDS').evaluate().isNotEmpty) {
        break;
      }
      await _tap(tester, find.text('SKIP REST'));
      await _waitFor(tester, 'after_rest_$logged', find.text('DONE'));
    }
    if (Features.flex) {
      // Unified Edit exercises (Features.flex): Rest drops "Everything else"
      // and opens the shared Edit exercises sheet from the bottom dock.
      final planner = find
          .descendant(
            of: find.byKey(const Key('rest.planner')),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<String> upNextName() async {
        final f = find.byKey(const Key('rest.up_next_name'));
        if (f.evaluate().isEmpty) {
          await tester.scrollUntilVisible(f, -200, scrollable: planner);
          await _settle(tester);
        }
        return tester.widget<Text>(f).data!;
      }

      final before = await upNextName();
      await _tap(tester, find.byKey(const Key('live.change_order')));
      await _waitFor(
        tester,
        'edit_exercises_sheet',
        find.byKey(const Key('exercises.done')),
      );
      await _tap(tester, find.byKey(const Key('exercises.move.1')));
      await _waitFor(
        tester,
        'edit_exercises_move_up',
        find.byKey(const Key('exercises.up.1')),
      );
      await _tap(tester, find.byKey(const Key('exercises.up.1')));
      await _tap(tester, find.byKey(const Key('exercises.done')));
      await _waitFor(
        tester,
        'reordered_up_next',
        find.byWidgetPredicate(
          (w) =>
              w.key == const Key('rest.up_next_name') &&
              w is Text &&
              w.data != before,
        ),
      );
      final upNext = await upNextName();
      expect(
        upNext,
        isNot(before),
        reason: 'Edit exercises moved lift up next',
      );
      if (find.text('SKIP REST').evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          find.text('SKIP REST'),
          -200,
          scrollable: planner,
        );
      }
      await _tap(tester, find.text('SKIP REST'));
      await _waitFor(tester, 'picked_current', find.text('DONE'));
      expect(find.text(upNext), findsWidgets);
      step('edit_exercises_picked', {'picked': upNext, 'sets_logged': logged});
    } else if (find.byKey(const Key('rest.planner')).evaluate().isNotEmpty) {
      // Planner: NEXT on the first candidate makes it the up-next lift.
      final next = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('planner.next.'),
      );
      // The NEXT card sits at the top of the lazy rest.planner list: after
      // scrolling down to a candidate it is no longer built, so scroll back.
      final planner = find
          .descendant(
            of: find.byKey(const Key('rest.planner')),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<String> upNextName() async {
        final f = find.byKey(const Key('rest.up_next_name'));
        if (f.evaluate().isEmpty) {
          await tester.scrollUntilVisible(f, -200, scrollable: planner);
          await _settle(tester);
        }
        return tester.widget<Text>(f).data!;
      }

      final before = await upNextName();
      // _tap scrolls the lazy list and takes .first itself.
      await _tap(tester, next);
      // Candidates built now, before scrolling back up to read the name.
      final built = next
          .evaluate()
          .map((e) => e.widget.key! as ValueKey<String>)
          .toList();
      var upNext = await upNextName();
      if (upNext == before) {
        // The first candidate was the planned up-next lift (a no-op): take
        // the next candidate so the pick is proven.
        expect(built.length, greaterThan(1), reason: 'a second candidate');
        await _tap(tester, find.byKey(built[1]));
        upNext = await upNextName();
      }
      expect(upNext, isNot(before), reason: 'NEXT made another lift up next');
      // SKIP REST is child 0 of the lazy list; _tap only scrolls down.
      await tester.scrollUntilVisible(
        find.text('SKIP REST'),
        -200,
        scrollable: planner,
      );
      await _tap(tester, find.text('SKIP REST'));
      await _waitFor(tester, 'picked_current', find.text('DONE'));
      expect(find.text(upNext), findsWidgets);
      step('planner_picked', {'picked': upNext, 'sets_logged': logged});
    } else {
      expect(find.text("WHAT'S NEXT?"), findsOneWidget);
      final pickRow = find.byKey(const Key('whatsnext.pick.1'));
      if (pickRow.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          pickRow,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      final pickedName = tester
          .widget<Text>(
            find.descendant(of: pickRow, matching: find.byType(Text)).first,
          )
          .data!;
      await _tap(tester, pickRow);
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, 1500),
        3000,
      );
      await _settle(tester);
      expect(
        find.descendant(
          of: find.byKey(const Key('whatsnext.default')),
          matching: find.text(pickedName.toUpperCase()),
        ),
        findsOneWidget,
        reason: 'the tapped exercise is now the default',
      );
      await _tap(tester, find.byKey(const Key('whatsnext.start')));
      await _waitFor(tester, 'picked_current', find.text('DONE'));
      expect(find.text(pickedName.toUpperCase()), findsWidgets);
      step('whatsnext_picked', {'picked': pickedName, 'sets_logged': logged});
    }

    // Item 6: finish → post-workout (B1 order inside the controller).
    // Finish is pinned under the list (item 2); with sets left it asks.
    final allDone = find.text('FINISH').evaluate().isNotEmpty;
    // With the zones layout (Features.zones) Finish is in the top bar's menu.
    if (!allDone &&
        find.byKey(const Key('live.finish')).evaluate().isEmpty &&
        find.byKey(const Key('live.menu')).evaluate().isNotEmpty) {
      await _tap(tester, find.byKey(const Key('live.menu')));
    }
    await _tap(
      tester,
      allDone ? find.text('FINISH') : find.byKey(const Key('live.finish')),
    );
    if (!allDone) {
      await _waitFor(
        tester,
        'confirm',
        find.byKey(const Key('finish.confirm')),
      );
      await _tap(tester, find.byKey(const Key('finish.confirm')));
    }
    // Whichever post-workout screen the `summary` flag selects.
    await _waitFor(
      tester,
      'post',
      Features.summary
          ? find.byType(SessionSummaryScreen)
          : find.byType(PostWorkoutScreen),
    );
    expect(find.text('PUSH, DONE'), findsOneWidget);

    final top = services.engine.history(limit: 1);
    final journal = await services.port.readPendingJournal();
    expect(top, isNotEmpty);
    final row = top.first;
    final summary = services.engine.summary(row.uuid);
    step('post_workout', {
      'uuid': row.uuid,
      'new_row': before.isEmpty || row.uuid != before.first.uuid,
      'type': row.typeId,
      'sets': row.setCount,
      'lit': summary.musclesLit,
      'journal_gone': journal == null,
    });
    expect(journal, isNull, reason: 'journal deleted after the save');
    if (before.isNotEmpty) expect(row.uuid, isNot(before.first.uuid));
    expect(row.typeId, 'push');
    expect(row.setCount, logged);
    expect(summary.musclesLit, contains('chest'));

    // Back on Today.
    await _tap(tester, find.text('DONE'));
    await _waitFor(tester, 'today', today);

    // The workout list is the History tab now (Today keeps a Last workout
    // card): the workout just saved is listed there.
    await _tap(
      tester,
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('History'),
      ),
    );
    await _waitFor(tester, 'history', find.byType(HistoryRowTile));
    step('history');
    step('ok');
  });
}

/// Pumps every 100 ms until [f] matches, or fails naming [stepName].
Future<void> _waitFor(
  WidgetTester tester,
  String stepName,
  Finder f, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (f.evaluate().isNotEmpty) return;
  }
  fail(
    'ui-e2e: step $stepName did not show $f within ${timeout.inSeconds} s; '
    'on screen: ${_texts()}',
  );
}

/// The visible texts, for a failure message.
String _texts() => find
    .byType(Text)
    .evaluate()
    .map((e) => (e.widget as Text).data ?? '')
    .where((t) => t.isNotEmpty)
    .take(40)
    .join(' | ');

/// Real time on a device: settle animations, never hang on the 1 s ticker.
Future<void> _settle(WidgetTester tester) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 15),
    );
  } on FlutterError {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await _settle(tester);
  // Not built yet (low in a lazy list): scroll it in first. Check the plain
  // finder: `.first` on an empty finder throws instead of matching nothing.
  if (f.evaluate().isEmpty) {
    // By hand: scrollUntilVisible throws when one scroll builds several matches at once.
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 50 && f.evaluate().isEmpty; i++) {
      await tester.drag(list, const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (f.evaluate().isEmpty) {
      fail('ui-e2e: nothing matches $f; on screen: ${_texts()}');
    }
  }
  final target = f.first;
  await tester.ensureVisible(target);
  await _settle(tester);
  await tester.tap(target);
  await _settle(tester);
}
