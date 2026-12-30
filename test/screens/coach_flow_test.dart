import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/widgets/coach_widgets.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'nav_helpers.dart';
import 'progress_fixtures.dart' as pf;

/// A controller that remembers the plan START handed it.
class _SpyLive extends LiveController {
  _SpyLive(
    this.started, {
    required super.engine,
    required super.port,
    required super.nowMs,
    required super.tzOffsetMin,
    super.appVersion,
    super.store,
  });
  final List<eng.SessionPlan> started;

  @override
  Future<void> start(eng.SessionPlan plan) {
    started.add(plan);
    return super.start(plan);
  }
}

class _SpyDeps extends GymDeps {
  _SpyDeps({
    required super.engine,
    required super.port,
    required super.catalog,
    required super.appVersion,
    required super.nowMs,
    required super.tzOffsetMin,
    required super.store,
  });
  final started = <eng.SessionPlan>[];

  @override
  LiveController liveController() => _SpyLive(
    started,
    engine: engine,
    port: port,
    nowMs: nowMs,
    tzOffsetMin: tzOffsetMin(),
    appVersion: appVersion,
    store: store,
  );
}

/// The on-device coach through Today and Progress. Runs only with the opt-in
/// flag: `--dart-define=GS_FEATURES=rotation,coach` (`all` does not turn it
/// on; CI has a step for it). History is synthetic: lifting only, never any
/// core work, on a made-up calendar.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  const day = 86400000;
  late int now;
  late eng.GymEngine engine;
  late eng.MemoryStore store;
  late _SpyDeps deps;

  setUp(() {
    // Tuesday 1 Dec 2026, 09:00 local (UTC+8).
    now = DateTime.utc(2026, 12, 1, 1).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(5),
    );
    engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
    deps = _SpyDeps(
      engine: engine,
      port: FlakyPort(),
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

  /// A fresh app, as after a restart (a plain second pump would keep the
  /// tabs' state).
  Future<void> remount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpRoot(tester);
  }

  /// Taps a coach button on Today. The list runs under the bottom bar, so
  /// scroll the card up clear of it first.
  Future<void> tapCoach(WidgetTester tester, String key) async {
    expect(find.byKey(Key(key)), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  eng.WorkoutRecord lift(
    String id,
    int atMs,
    List<eng.SetRecord> sets, {
    String? type,
  }) => eng.WorkoutRecord(
    uuid: id,
    gymId: engine.gyms().single.id,
    typeId: type,
    startedAtMs: atMs,
    endedAtMs: atMs + 3600000,
    tzOffsetMin: 480,
    sets: sets,
  );

  /// Lifting every third day from [span] days ago to 3 days ago, no core.
  void seedLifting({int span = 30}) {
    for (var d = span; d >= 3; d -= 3) {
      final push = (d ~/ 3).isEven;
      store.upsertWorkout(
        lift('c$d', now - d * day, [
          for (var i = 1; i <= 3; i++)
            pf.set(push ? pf.bench : pf.squat, i, 40, 8),
        ], type: push ? 'push' : 'legs'),
      );
    }
  }

  group('Today chip', () {
    final skip = !(Features.coach && Features.rotation);

    testWidgets('under 3 weeks of history: no chip', (tester) async {
      seedLifting(span: 12);
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.hero')), findsOneWidget);
      expect(find.byKey(const Key('coach.chip')), findsNothing);
    }, skip: skip);

    testWidgets('Accept opens the review; Done keeps it; Undo takes it back', (
      tester,
    ) async {
      seedLifting();
      await pumpRoot(tester);
      expect(find.byKey(const Key('coach.chip')), findsOneWidget);
      expect(find.textContaining('at the end'), findsOneWidget);
      // Nothing is in the plan or the store until he answers.
      expect(eng.loadCoach(store).accepted, isEmpty);

      await tapCoach(tester, 'coach.accept');
      expect(find.text('REVIEW CHANGE'), findsOneWidget);
      expect(find.text(coachPrivacyLine), findsOneWidget);
      expect(find.text('new'), findsOneWidget);
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach.chip')), findsNothing);
      expect(find.byKey(const Key('coach.added')), findsOneWidget);
      expect(eng.loadCoach(store).accepted.single.id, 'core_finisher');

      await tapCoach(tester, 'coach.undo');
      expect(find.byKey(const Key('coach.added')), findsNothing);
      expect(
        find.byKey(const Key('coach.chip')),
        findsNothing,
        reason: 'undone today: not offered again until tomorrow',
      );
      expect(eng.loadCoach(store).accepted, isEmpty);

      await remount(tester);
      expect(find.byKey(const Key('coach.chip')), findsNothing);
      now += day;
      await remount(tester);
      expect(find.byKey(const Key('coach.chip')), findsOneWidget);
    }, skip: skip);

    testWidgets('Undo in the review removes it at once', (tester) async {
      seedLifting();
      await pumpRoot(tester);
      await tapCoach(tester, 'coach.accept');
      await tester.tap(find.byKey(const Key('coach.sheet.undo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach.added')), findsNothing);
      expect(find.byKey(const Key('coach.chip')), findsNothing);
      expect(eng.loadCoach(store).accepted, isEmpty);
    }, skip: skip);

    testWidgets('Skip hides it for the day, then it comes back', (
      tester,
    ) async {
      seedLifting();
      await pumpRoot(tester);
      await tapCoach(tester, 'coach.skip');
      expect(find.byKey(const Key('coach.chip')), findsNothing);
      expect(find.byKey(const Key('coach.added')), findsNothing);
      await remount(tester);
      expect(find.byKey(const Key('coach.chip')), findsNothing);
      now += day;
      await remount(tester);
      expect(find.byKey(const Key('coach.chip')), findsOneWidget);
    }, skip: skip);

    testWidgets('an accepted finisher is used up by the next session', (
      tester,
    ) async {
      seedLifting();
      await pumpRoot(tester);
      await tapCoach(tester, 'coach.accept');
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach.added')), findsOneWidget);
      // A session after he accepted it.
      store.upsertWorkout(
        lift('after', now + 3600000, [
          pf.set(pf.bench, 1, 40, 8),
        ], type: 'push'),
      );
      now += 7200000;
      await remount(tester);
      expect(find.byKey(const Key('coach.added')), findsNothing);
      expect(find.byKey(const Key('coach.chip')), findsNothing);
    }, skip: skip);
  });

  group('Today: his own edits, kit, sessions', () {
    final skip = !(Features.coach && Features.rotation);

    Future<void> leaveLive(WidgetTester tester) async {
      // Leave via Pause: disposes the live 1 s ticker (no pending timer).
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    }

    testWidgets('Skip does not undo his removed lift', (tester) async {
      seedLifting();
      await pumpRoot(tester);
      if (Features.flex) {
        await tester.ensureVisible(find.byKey(const Key('today.hero.edit')));
        await tester.tap(find.byKey(const Key('today.hero.edit')));
        await tester.pumpAndSettle();
        bool isRemove(Widget w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('exercises.remove.');
        final first = find.byWidgetPredicate(isRemove).first;
        final id = (tester.widget(first).key! as ValueKey<String>).value
            .substring('exercises.remove.'.length);
        await tester.tap(first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('exercises.done')));
        await tester.pumpAndSettle();
        final name = catalog.exercise(id)!.name;
        expect(find.text(name), findsNothing);
        await tapCoach(tester, 'coach.skip');
        expect(
          find.text(name),
          findsNothing,
          reason: 'the coach answer must not rebuild the plan he shaped',
        );
        return;
      }
      await tester.tap(find.byKey(const Key('today.hero.shape')));
      await tester.pumpAndSettle();
      bool isRemove(Widget w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('today.hero.remove.');
      final first = find.byWidgetPredicate(isRemove).first;
      final key = tester.widget(first).key!;
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.byKey(key), findsNothing);
      await tapCoach(tester, 'coach.skip');
      expect(
        find.byKey(key),
        findsNothing,
        reason: 'the coach answer must not rebuild the plan he shaped',
      );
    }, skip: skip);

    testWidgets('an accepted finisher is what START hands over', (
      tester,
    ) async {
      seedLifting();
      await pumpRoot(tester);
      await tapCoach(tester, 'coach.accept');
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      final lift = eng.loadCoach(store).accepted.single.exerciseId;
      expect(deps.started, hasLength(1));
      expect(deps.started.single.items.last.exerciseId, lift);
      await leaveLive(tester);
    }, skip: skip);

    testWidgets('a finisher he removes himself is no longer claimed', (
      tester,
    ) async {
      seedLifting();
      await pumpRoot(tester);
      await tapCoach(tester, 'coach.accept');
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach.added')), findsOneWidget);
      final lift = eng.loadCoach(store).accepted.single.exerciseId!;
      if (Features.flex) {
        await tester.ensureVisible(find.byKey(const Key('today.hero.edit')));
        await tester.tap(find.byKey(const Key('today.hero.edit')));
        await tester.pumpAndSettle();
        final rm = find.byKey(Key('exercises.remove.$lift'));
        await tester.ensureVisible(rm);
        await tester.tap(rm);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('exercises.done')));
        await tester.pumpAndSettle();
      } else {
        await tester.tap(find.byKey(const Key('today.hero.shape')));
        await tester.pumpAndSettle();
        final rm = find.byKey(Key('today.hero.remove.$lift'));
        await tester.ensureVisible(rm);
        await tester.tap(rm);
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const Key('coach.added')), findsNothing);
      expect(find.byKey(const Key('coach.chip')), findsNothing);
    }, skip: skip);

    testWidgets('an Engine session does not use up the finisher', (
      tester,
    ) async {
      seedLifting();
      await pumpRoot(tester);
      await tapCoach(tester, 'coach.accept');
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      store.upsertWorkout(
        lift('eng', now + 3600000, [
          pf.set(pf.bench, 1, 40, 8),
        ], type: 'engine'),
      );
      now += 7200000;
      await remount(tester);
      expect(find.byKey(const Key('coach.added')), findsOneWidget);
    }, skip: skip);

    testWidgets('at a gym without the lift: nothing claimed, nothing added', (
      tester,
    ) async {
      seedLifting();
      await pumpRoot(tester);
      await tapCoach(tester, 'coach.accept');
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      final lift = eng.loadCoach(store).accepted.single.exerciseId!;
      final g = engine.gyms().single;
      engine.saveGym(
        g.copyWith(
          kit: {
            for (final e in g.kit.entries)
              if (!e.key.contains('cable')) e.key: e.value,
          },
        ),
      );
      await remount(tester);
      expect(find.byKey(const Key('coach.added')), findsNothing);
      expect(find.byKey(const Key('coach.chip')), findsNothing);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('today.hero.start')));
      await tester.pumpAndSettle();
      expect(
        deps.started.single.items.map((i) => i.exerciseId),
        isNot(contains(lift)),
      );
      await leaveLive(tester);
    }, skip: skip);
  });

  group('Progress row', () {
    final skip = !(Features.coach && Features.rotation);

    setUp(() {
      progressRunner = buildProgressInline;
      addTearDown(() => progressRunner = (i) => compute(buildProgressFrom, i));
    });

    /// Four full weeks (Mon 2 Nov to Sun 29 Nov) of 12 push, 12 pull and 4
    /// leg sets: legs behind every week.
    void seedLegsBehind() {
      for (var w = 0; w < 4; w++) {
        final monday = DateTime.utc(
          2026,
          11,
          2 + 7 * w,
          1,
        ).millisecondsSinceEpoch;
        store.upsertWorkout(
          lift('w$w', monday, [
            for (var i = 1; i <= 12; i++) pf.set(pf.bench, i, 40, 8),
            for (var i = 1; i <= 12; i++)
              pf.set('bent-over-barbell-row', i, 40, 8),
            for (var i = 1; i <= 4; i++) pf.set(pf.squat, i, 60, 8),
          ]),
        );
      }
    }

    testWidgets('under 3 weeks: says how long until it starts', (tester) async {
      store.upsertWorkout(
        lift('one', now - 5 * day, [pf.set(pf.bench, 1, 40, 8)], type: 'push'),
      );
      await pumpRoot(tester);
      await openTab(tester, 'Progress');
      expect(find.byKey(const Key('coach.empty')), findsOneWidget);
      expect(find.byKey(const Key('coach.row')), findsNothing);
    }, skip: skip);

    testWidgets('legs behind: Apply shows before and after, Done keeps it', (
      tester,
    ) async {
      seedLegsBehind();
      await pumpRoot(tester);
      await openTab(tester, 'Progress');
      expect(find.byKey(const Key('coach.row')), findsOneWidget);
      expect(eng.loadCoach(store).accepted, isEmpty);
      await tester.tap(find.byKey(const Key('coach.apply')));
      await tester.pumpAndSettle();
      expect(find.text('REVIEW CHANGE'), findsOneWidget);
      expect(find.text('+1 set'), findsOneWidget);
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach.row')), findsNothing);
      expect(find.byKey(const Key('coach.added')), findsOneWidget);
      expect(eng.loadCoach(store).accepted.single.id, 'extra_set:legs');
    }, skip: skip);

    testWidgets('Not now hides the row for the day', (tester) async {
      seedLegsBehind();
      await pumpRoot(tester);
      await openTab(tester, 'Progress');
      await tester.tap(find.byKey(const Key('coach.notnow')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach.row')), findsNothing);
      expect(eng.loadCoach(store).accepted, isEmpty);
      await remount(tester);
      await openTab(tester, 'Progress');
      expect(find.byKey(const Key('coach.row')), findsNothing);
      now += day;
      await remount(tester);
      await openTab(tester, 'Progress');
      expect(find.byKey(const Key('coach.row')), findsOneWidget);
    }, skip: skip);

    testWidgets('an extra set accepted here is on Today\'s legs plan', (
      tester,
    ) async {
      seedLegsBehind();
      await pumpRoot(tester);
      await openTab(tester, 'Progress');
      await tester.tap(find.byKey(const Key('coach.apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      await openTab(tester, 'Today');
      final alt = find.byKey(const Key('today.hero.alt.legs'));
      if (alt.evaluate().isNotEmpty) {
        await tester.ensureVisible(alt);
        // The scroll lands before the tap: the pill starts under the tab bar.
        await tester.pumpAndSettle();
        await tester.tap(alt);
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const Key('coach.added')), findsOneWidget);
      expect(find.textContaining('one extra set'), findsOneWidget);
    }, skip: skip);

    testWidgets('an extra set nobody used lapses after 14 days', (
      tester,
    ) async {
      seedLegsBehind();
      await pumpRoot(tester);
      await openTab(tester, 'Progress');
      await tester.tap(find.byKey(const Key('coach.apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('coach.done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('coach.added')), findsOneWidget);
      now += 15 * day;
      await remount(tester);
      await openTab(tester, 'Progress');
      expect(find.byKey(const Key('coach.added')), findsNothing);
    }, skip: skip);

    testWidgets('Undo in the review leaves the plan alone', (tester) async {
      seedLegsBehind();
      await pumpRoot(tester);
      await openTab(tester, 'Progress');
      await tester.tap(find.byKey(const Key('coach.apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('coach.sheet.undo')));
      await tester.pumpAndSettle();
      expect(eng.loadCoach(store).accepted, isEmpty);
      expect(find.byKey(const Key('coach.added')), findsNothing);
    }, skip: skip);
  });
}
