import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/session_strain.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';
import 'package:gym_supreme/widgets/strain_chip.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'nav_helpers.dart';

/// Health Supreme's strain through the real flows: History row, detail,
/// repaint on arrival, delete and UNDO, and the "waiting for band" rule.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late FlakyPort port;
  late GymDeps deps;
  late SessionStrainStore strains;
  late String gymId;

  /// Built inside each test body (the fake-async zone), not in setUp: a
  /// store opened in setUp keeps its futures in another zone.
  Future<void> build() async {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(7),
    );
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', [
      for (var kg = 2; kg <= 24; kg += 2) kg * 1000,
    ]);
    engine.saveGym(g);
    gymId = g.id;
    port = FlakyPort();
    strains = await SessionStrainStore.open(
      MemoryStrainStorage(),
      nowSec: () => now ~/ 1000,
    );
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: catalog,
      appVersion: 'test',
      nowMs: () => now,
      tzOffsetMin: () => 480,
      store: store,
      strain: strains,
    );
  }

  /// Each test builds its own deps inside its zone, and may not hang CI for
  /// the default ten minutes.
  void strainTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await build();
      await body(tester);
    }, timeout: const Timeout(Duration(seconds: 90)));
  }

  Future<String> storeWorkout() async {
    final c = LiveController(
      store: store,
      engine: engine,
      port: port,
      nowMs: () => now,
      tzOffsetMin: 480,
      tick: const Duration(days: 1),
    );
    addTearDown(c.dispose);
    await c.start(
      engine.suggest(
        gymId: gymId,
        muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
        typeId: 'push',
      ),
    );
    await c.load(1);
    now += 60000;
    await c.done();
    now += 60000;
    final uuid = await c.finish();
    return uuid!;
  }

  SessionStrain scored(String id, double v, {double covered = 0.99}) =>
      SessionStrain(
        id: id,
        startTs: now ~/ 1000 - 300,
        endTs: now ~/ 1000,
        strain: v,
        covered: covered,
        isFinal: true,
        scoredAt: now ~/ 1000,
      );

  Future<void> pumpHistory(WidgetTester tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await tester.pumpAndSettle();
    await openTab(tester, 'History');
  }

  Future<void> openDetail(WidgetTester tester) async {
    final row = find.byType(HistoryRowTile).first;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutDetailScreen), findsOneWidget);
  }

  strainTest('a value shows on the History row and the detail header', (
    tester,
  ) async {
    final uuid = await storeWorkout();
    await strains.apply(scored(uuid, 11.4));
    await pumpHistory(tester);
    expect(find.byType(StrainChip), findsOneWidget);
    expect(find.text('11.4'), findsOneWidget);
    await openDetail(tester);
    expect(find.text('11.4'), findsWidgets);
    expect(find.text('waiting for band'), findsNothing);
  });

  strainTest('no value: no chip anywhere, and no waiting note without HS', (
    tester,
  ) async {
    await storeWorkout();
    await pumpHistory(tester);
    expect(find.byType(StrainChip), findsNothing);
    await openDetail(tester);
    expect(find.byType(StrainChip), findsNothing);
    expect(find.text('waiting for band'), findsNothing);
  });

  strainTest('waiting for band: HS installed and under 24 h old only', (
    tester,
  ) async {
    await storeWorkout();
    strains.hsInstalled = true;
    await pumpHistory(tester);
    await openDetail(tester);
    expect(find.text('waiting for band'), findsOneWidget);
  });

  strainTest('a day later the waiting note is gone', (tester) async {
    await storeWorkout();
    strains.hsInstalled = true;
    now += 24 * 3600 * 1000;
    await pumpHistory(tester);
    await openDetail(tester);
    expect(find.text('waiting for band'), findsNothing);
  });

  strainTest('a value arriving while the detail is open repaints it', (
    tester,
  ) async {
    final uuid = await storeWorkout();
    strains.hsInstalled = true;
    await pumpHistory(tester);
    await openDetail(tester);
    expect(find.text('waiting for band'), findsOneWidget);
    await tester.runAsync(() => strains.apply(scored(uuid, 9.0, covered: 0.9)));
    await tester.pumpAndSettle();
    expect(find.text('~9.0'), findsWidgets);
    expect(find.text('waiting for band'), findsNothing);
  });

  strainTest('delete drops the value; UNDO puts it back', (tester) async {
    final uuid = await storeWorkout();
    await strains.apply(scored(uuid, 11.4));
    await pumpHistory(tester);
    await openDetail(tester);
    await tester.tap(find.byKey(const Key('detail.menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail.delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete.confirm')));
    await tester.pumpAndSettle();
    expect(strains.of(uuid), isNull);
    expect(find.byType(StrainChip), findsNothing);
    await tester.tap(find.text('UNDO'));
    await tester.pumpAndSettle();
    expect(strains.of(uuid)?.strain, 11.4);
    expect(find.byType(StrainChip), findsOneWidget);
  });
}
