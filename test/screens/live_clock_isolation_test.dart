import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/widgets/live_clock.dart';

import '../support/roll_finder.dart';
import 'flaky_port.dart';

/// P1: the 1 Hz tick moves the clock widgets, not the whole live screen. A
/// tick publishes the new clock and calls no listener; a rest starting or
/// ending is a real change and does.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late LiveController c;
  late eng.GymEngine engine;

  Future<void> start() async {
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
    c = LiveController(
      engine: engine,
      port: FlakyPort(),
      nowMs: () => now,
      tzOffsetMin: 480,
      // The real cadence: the timer runs on the test's fake clock.
      tick: const Duration(seconds: 1),
    );
    final plan = engine.suggest(
      gymId: g.id,
      muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
      typeId: 'push',
    );
    await c.start(plan);
  }

  testWidgets('a tick moves the clock and notifies nobody', (t) async {
    await start();
    var notified = 0;
    c.addListener(() => notified++);
    final before = c.clock.value.elapsedS;
    now += 1000;
    await t.pump(const Duration(seconds: 1));
    now += 1000;
    await t.pump(const Duration(seconds: 1));
    expect(c.clock.value.elapsedS, before + 2);
    expect(notified, 0, reason: 'two ticks, no rebuild of the screen');
    c.dispose();
  });

  testWidgets('a rest starting or ending still rebuilds the screen', (t) async {
    await start();
    await c.load(1);
    var notified = 0;
    c.addListener(() => notified++);
    await c.done(); // starts the rest
    final started = notified;
    expect(started, greaterThan(0));
    expect(c.clock.value.restLeftS, isNotNull);
    // Tick through the rest without it ending: nothing more to rebuild.
    now += 1000;
    await t.pump(const Duration(seconds: 1));
    expect(notified, started);
    final left = c.clock.value.restLeftS!;
    expect(left, lessThan(c.view()!.restTotalS!));
    // The rest runs out: the screen changes shape, so listeners hear it.
    now += (left + 1) * 1000;
    await t.pump(const Duration(seconds: 1));
    expect(c.clock.value.restLeftS, isNull);
    expect(notified, greaterThan(started));
    c.dispose();
  });

  testWidgets('clock widgets rebuild alone; the screen around stays put', (
    t,
  ) async {
    final clock = ValueNotifier(const LiveClock(10, 30));
    addTearDown(clock.dispose);
    var outer = 0;
    await t.pumpWidget(
      MaterialApp(
        home: LiveClockScope(
          clock: clock,
          child: Builder(
            builder: (context) {
              outer++;
              return LiveClockBuilder(
                fallback: const LiveClock(0, null),
                builder: (_, c) => Text('${c.elapsedS}/${c.restLeftS}'),
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('10/30'), findsOneWidget);
    final built = outer;
    clock.value = const LiveClock(11, 29);
    await t.pump();
    expect(find.text('11/29'), findsOneWidget);
    expect(outer, built, reason: 'only the clock builder ran again');
  });

  testWidgets('with no scope the fallback shows', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: LiveClockBuilder(
          fallback: const LiveClock(5, 7),
          builder: (_, c) => Text('${c.elapsedS}/${c.restLeftS}'),
        ),
      ),
    );
    expect(find.text('5/7'), findsOneWidget);
    expect(rollClock('x'), findsNothing);
  });
}
