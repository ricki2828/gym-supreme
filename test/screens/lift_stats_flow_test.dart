import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_screen.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'lift_stats_fixtures.dart';
import 'nav_helpers.dart';

/// The whole way through the app. The flags are compile-time, so this only
/// runs with `--dart-define=GS_FEATURES=rotation,planner,zones,reststats,...`
/// (its own CI step).
void main() {
  final skip = !(Features.restStats && Features.zones && Features.rotation);
  // The CI step names this, so a dropped flag fails instead of skipping.
  if (const bool.fromEnvironment('REQUIRE_LIFT_STATS')) {
    test('the flags this file needs are on', () => expect(skip, isFalse));
  }
  late int now;
  late eng.GymEngine engine;
  late FlakyPort port;
  late eng.MemoryStore store;
  late GymDeps deps;

  setUp(() {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: liftCatalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(5),
    );
    engine.saveGym(engine.gymFromPreset('condo'));
    port = FlakyPort();
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: liftCatalog,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      store: store,
    );
  });

  final sheet = find.byKey(const Key('liftstats.sheet'));

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('Today, then the workout: look at lifts, nothing moves', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await t.pumpAndSettle();

    // Today: a planned lift, before any workout exists.
    final row = find.byWidgetPredicate(
      (w) => '${w.key}'.contains('today.hero.stats.'),
    );
    expect(row, findsWidgets);
    await tap(t, row.first);
    expect(sheet, findsOneWidget);
    expect(find.text('FIRST TIME'), findsOneWidget);
    expect(port.running, isFalse);
    expect(await port.readPendingJournal(), isNull);
    await tap(t, find.byKey(const Key('liftstats.close')));
    expect(sheet, findsNothing);

    // The first lift, before its first set.
    await tap(t, find.byKey(const Key('today.hero.start')));
    final journal = await port.readPendingJournal();
    final exercises = (jsonDecode(journal!) as Map)['exercises'] as List;
    final names = [for (final e in exercises) (e as Map)['name'] as String];
    final ids = [
      for (final e in exercises) (e as Map)['exercise_id'] as String,
    ];
    final rev = port.rev;
    Finder title(int i) =>
        find.descendant(of: sheet, matching: find.text(names[i].toUpperCase()));
    await tap(t, find.byKey(const Key('live.stats')));
    expect(title(0), findsOneWidget);
    await tap(t, find.byKey(const Key('liftstats.close')));

    // The next one, from the strip.
    await tap(t, find.byKey(const Key('live.next_stats')));
    expect(title(1), findsOneWidget);
    await systemBack(t);
    expect(sheet, findsNothing);

    // The last one, from the order / Edit exercises sheet.
    await tap(t, find.byKey(const Key('live.change_order')));
    await tap(
      t,
      find.byKey(
        Features.flex
            ? Key('exercises.stats.${ids.last}')
            : Key('plan.stats.${names.length - 1}'),
      ),
    );
    expect(title(names.length - 1), findsOneWidget);
    await tap(t, find.byKey(const Key('liftstats.close')));
    await tap(
      t,
      find.byKey(Key(Features.flex ? 'exercises.done' : 'order.close')),
    );

    expect(port.rev, rev);
    expect(await port.readPendingJournal(), journal);
    expect(find.byKey(const Key('live.stats')), findsOneWidget);
    await tap(t, find.byKey(const Key('live.pause')));
  }, skip: skip);

  /// Today, Start, and the running workout.
  Future<eng.SessionSnapshot> begin(WidgetTester t) async {
    phone(t);
    await t.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await t.pumpAndSettle();
    await tap(t, find.byKey(const Key('today.hero.start')));
    return eng.SessionSnapshot.decode((await port.readPendingJournal())!);
  }

  testWidgets('the rest before the last lift still offers its stats', (
    t,
  ) async {
    var s = await begin(t);
    final last = s.exercises.last;
    while (s.exercises[s.current!.exercise].exerciseId != last.exerciseId) {
      final x = s.currentSet!;
      s = eng.Session.done(
        s,
        x.setId,
        nowMs: now += 1000,
        reps: 10,
        loadG: 10000,
      );
      port.foreignWrite(s.encode());
      await t.pumpAndSettle();
    }
    expect(s.rest, isNotNull);
    await tap(t, find.byKey(const Key('rest.next_stats')));
    expect(
      find.descendant(of: sheet, matching: find.text(last.name.toUpperCase())),
      findsOneWidget,
    );
    await tap(t, find.byKey(const Key('liftstats.close')));
    await systemBack(t); // pause: stops the clock
  }, skip: skip);

  testWidgets('pausing from the rest screen leaves cleanly', (t) async {
    var s = await begin(t);
    s = eng.Session.done(
      s,
      s.currentSet!.setId,
      nowMs: now += 1000,
      reps: 10,
      loadG: 10000,
    );
    expect(s.rest, isNotNull);
    port.foreignWrite(s.encode());
    await t.pumpAndSettle();
    // The rest ends with the pause, so the set screen (and its clock) is built
    // again while this route is still sliding away.
    await systemBack(t);
    expect(t.takeException(), isNull);
    expect(find.byType(LiveScreen), findsNothing);
    final kept = eng.SessionSnapshot.decode((await port.readPendingJournal())!);
    expect(kept.state, eng.SessionState.paused);
    expect(
      kept.exercises.expand((e) => e.sets).where((x) => x.endedAtMs != null),
      hasLength(1),
    );
  }, skip: skip);

  testWidgets('a lock-screen Finish under two sheets still leaves', (t) async {
    var s = await begin(t);
    s = eng.Session.done(
      s,
      s.currentSet!.setId,
      nowMs: now += 1000,
      reps: 10,
      loadG: 10000,
    );
    port.foreignWrite(s.encode());
    s = eng.Session.skipRest(s, nowMs: now += 1000);
    port.foreignWrite(s.encode());
    await t.pumpAndSettle();
    await tap(t, find.byKey(const Key('live.change_order')));
    await tap(
      t,
      find.byKey(
        Features.flex
            ? Key('exercises.stats.${s.exercises[1].exerciseId}')
            : const Key('plan.stats.1'),
      ),
    );
    expect(sheet, findsOneWidget);
    port.foreignWrite(eng.Session.finish(s, nowMs: now += 1000).encode());
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.byType(LiveScreen), findsNothing);
    expect(engine.history(), hasLength(1));
  }, skip: skip);

  testWidgets('a lift behind its own timer block keeps EACH HAND', (t) async {
    // Every dumbbell lift was done once, so the sheet has numbers.
    final gym = engine.gyms().single.id;
    var n = 0;
    store.upsertWorkout(
      eng.WorkoutRecord(
        uuid: 'before',
        gymId: gym,
        typeId: 'push',
        startedAtMs: now - 5 * 86400000,
        endedAtMs: now - 5 * 86400000 + 3600000,
        tzOffsetMin: 480,
        sets: [
          for (final e in liftCatalog.exercises)
            if (e.load == 'dumbbell')
              eng.SetRecord(
                setId: 'b${n++}',
                exerciseId: e.id,
                exerciseName: e.name,
                exercisePosition: n,
                setOrdinal: 1,
                loadG: 10000,
                reps: 8,
                completion: eng.Completion.adjusted,
              ),
        ],
      ),
    );
    final s = await begin(t);
    final lift = s.exercises.first;
    expect(lift.loadKind, 'dumbbell');
    await tap(t, find.byKey(const Key('live.menu')));
    await tap(t, find.byKey(const Key('menu.timer')));
    await tap(t, find.textContaining(RegExp(r'^ADD (EMOM|AMRAP|TABATA)')));
    final h = eng.SessionSnapshot.decode((await port.readPendingJournal())!);
    expect(
      h.exercises.where((e) => e.exerciseId == lift.exerciseId),
      hasLength(2),
      reason: 'the block sits under the same id',
    );
    await tap(t, find.byKey(const Key('live.next_stats')));
    expect(
      find.descendant(of: sheet, matching: find.textContaining('EACH HAND')),
      findsWidgets,
    );
    await tap(t, find.byKey(const Key('liftstats.close')));
    await systemBack(t);
  }, skip: skip);
}
