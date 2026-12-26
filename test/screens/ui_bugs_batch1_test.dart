// Neon review batch 1 (B39, B34, B66, B28, B31, B11, B13).
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/app/workout_port.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/import_flow.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/settings_profile.dart';

import '../golden/ledger_fixture.dart';
import 'fixtures.dart';
import 'flaky_port.dart';
import 'nav_helpers.dart';

void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  final now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;

  // The real app theme, as main.dart builds it.
  ThemeData appTheme() => gymAppTheme();

  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late FlakyPort port;
  late GymDeps deps;
  late String gymId;
  var persists = 0;

  setUp(() {
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(11),
    );
    final g = engine.gymFromPreset('condo', name: 'Condo gym');
    engine.saveGym(g);
    gymId = g.id;
    persists = 0;
    port = FlakyPort();
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: catalog,
      appVersion: 'test',
      nowMs: () => now,
      tzOffsetMin: () => 480,
      store: store,
      persist: () => persists++,
    );
  });

  void seed(int n) {
    for (var i = 0; i < n; i++) {
      final start = now - (n - i) * 86400000;
      store.upsertWorkout(
        eng.WorkoutRecord(
          uuid: 'w-$i',
          gymId: gymId,
          typeId: 'push',
          muscles: const ['chest'],
          startedAtMs: start,
          tzOffsetMin: 480,
          endedAtMs: start + 2400000,
          sets: [
            eng.SetRecord(
              setId: 'w-$i:0',
              exerciseId: 'dumbbell-bench-press',
              exerciseName: 'Dumbbell Bench Press',
              exercisePosition: 0,
              setOrdinal: 1,
              loadG: 20000,
              reps: 10,
              completion: eng.Completion.tapUnchanged,
            ),
          ],
        ),
      );
    }
  }

  Future<void> pumpRoot(WidgetTester tester, {ThemeData? theme}) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: GymRoot(deps: deps),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('B39 history paging', () {
    testWidgets('workouts past the first 50 are reachable via Load more', (
      tester,
    ) async {
      seed(60);
      await pumpRoot(tester);
      await openTab(tester, 'History');
      final more = find.byKey(const Key('today.history_more'));
      final oldest = find.byWidgetPredicate(
        (w) => w is HistoryRowTile && w.row.uuid == 'w-0',
      );
      // Oldest (60th newest) is not listed yet.
      await tester.scrollUntilVisible(more, 300, maxScrolls: 200);
      expect(oldest, findsNothing);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(oldest, 300, maxScrolls: 200);
      expect(oldest, findsOneWidget);
      // 60 < 100: everything is shown, so no more button.
      expect(more, findsNothing);
    });

    testWidgets('exactly 50 workouts: no Load more', (tester) async {
      seed(50);
      await pumpRoot(tester);
      await openTab(tester, 'History');
      await tester.scrollUntilVisible(
        find.byWidgetPredicate(
          (w) => w is HistoryRowTile && w.row.uuid == 'w-0',
        ),
        300,
        maxScrolls: 200,
      );
      expect(find.byKey(const Key('today.history_more')), findsNothing);
    });

    testWidgets('51 workouts: Load more reveals the last one', (tester) async {
      seed(51);
      await pumpRoot(tester);
      await openTab(tester, 'History');
      final more = find.byKey(const Key('today.history_more'));
      final oldest = find.byWidgetPredicate(
        (w) => w is HistoryRowTile && w.row.uuid == 'w-0',
      );
      await tester.scrollUntilVisible(more, 300, maxScrolls: 200);
      expect(oldest, findsNothing);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(oldest, 300, maxScrolls: 200);
      expect(oldest, findsOneWidget);
      expect(more, findsNothing);
    });
  });

  group('B34 profile under the real theme', () {
    testWidgets('the Add button lays out in its Row', (tester) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: SettingsProfileScreen(
            initial: const Profile(),
            today: '2026-11-26',
            onSave: (_) => true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('profile.add')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('profile.add'))).width,
        lessThan(300),
      );
    });
  });

  group('B66 import', () {
    testWidgets('a storage error while applying shows a dialog', (
      tester,
    ) async {
      phone(tester);
      const counts = eng.ImportCounts(
        exportFormat: 3,
        workoutsInFile: 1,
        workoutsAdded: 1,
        skippedExisting: 0,
        skippedDeleted: 0,
        gymsAdded: 0,
        gymsKept: 0,
        hrSamplesAdded: 0,
        settingsRestored: false,
        deletedInFile: 0,
      );
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold();
            },
          ),
        ),
      );
      final result = runImport(
        ctx,
        pick: () async => '{}',
        preview: (_) => counts,
        apply: (_) => throw StateError('disk full'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import.confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing imported'), findsOneWidget);
      expect(find.textContaining('disk full'), findsOneWidget);
      await tester.tap(find.byKey(const Key('import.ok')));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });

    test('importLines reports a restored or unreadable program', () {
      const base = eng.ImportCounts(
        exportFormat: 3,
        workoutsInFile: 0,
        workoutsAdded: 0,
        skippedExisting: 0,
        skippedDeleted: 0,
        gymsAdded: 0,
        gymsKept: 0,
        hrSamplesAdded: 0,
        settingsRestored: false,
        deletedInFile: 0,
      );
      expect(
        importLines(base, applied: true).join('\n'),
        isNot(contains('Program')),
      );
      const restored = eng.ImportCounts(
        exportFormat: 3,
        workoutsInFile: 0,
        workoutsAdded: 0,
        skippedExisting: 0,
        skippedDeleted: 0,
        gymsAdded: 0,
        gymsKept: 0,
        hrSamplesAdded: 0,
        settingsRestored: false,
        deletedInFile: 0,
        programRestored: true,
      );
      expect(
        importLines(restored, applied: true).join('\n'),
        contains('Program: restored'),
      );
      const bad = eng.ImportCounts(
        exportFormat: 3,
        workoutsInFile: 0,
        workoutsAdded: 0,
        skippedExisting: 0,
        skippedDeleted: 0,
        gymsAdded: 0,
        gymsKept: 0,
        hrSamplesAdded: 0,
        settingsRestored: false,
        deletedInFile: 0,
        programUnreadable: true,
      );
      expect(
        importLines(bad, applied: false).join('\n'),
        contains('could not be read'),
      );
    });
  });

  group('B28 gym editor guards unsaved edits', () {
    /// Ticks a piece of kit the condo preset lacks; returns its id.
    Future<String> tickNewKit(WidgetTester tester) async {
      final kit = engine.gym(gymId)!.equipmentIds;
      final off = catalog.equipment.firstWhere(
        (e) => !kit.contains(e.id) && e.id != 'bodyweight',
      );
      final tile = find.byKey(Key('kit.${off.id}'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      return off.id;
    }

    testWidgets('backing out with a kit tick asks; Keep editing stays', (
      tester,
    ) async {
      await pumpRoot(tester);
      await openGymsEditor(tester);
      final label = find.textContaining('ON THE FLOOR');
      final before = tester.widget<Text>(label).data;
      final id = await tickNewKit(tester);
      final ticked = tester.widget<Text>(label).data;
      expect(ticked, isNot(before), reason: 'the tick changed the count');

      await systemBack(tester);
      expect(find.byKey(const Key('gym.guard.keep')), findsOneWidget);
      await tester.tap(find.byKey(const Key('gym.guard.keep')));
      await tester.pumpAndSettle();
      // Still in the editor, tick intact, nothing written.
      expect(tester.widget<Text>(label).data, ticked);
      expect(engine.gym(gymId)!.equipmentIds, isNot(contains(id)));
    });

    testWidgets('Discard leaves the editor and keeps the saved kit', (
      tester,
    ) async {
      await pumpRoot(tester);
      await openGymsEditor(tester);
      final id = await tickNewKit(tester);
      await systemBack(tester);
      await tester.tap(find.byKey(const Key('gym.guard.discard')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings.gyms')), findsOneWidget);
      expect(engine.gym(gymId)!.equipmentIds, isNot(contains(id)));
    });

    testWidgets('the back button asks the same way', (tester) async {
      await pumpRoot(tester);
      await openGymsEditor(tester);
      await tickNewKit(tester);
      await tester.tap(find.byKey(const Key('gym.back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gym.guard.keep')), findsOneWidget);
    });

    testWidgets('switching gym with a kit tick asks; Keep stays, Leave '
        'switches', (tester) async {
      engine.saveGym(engine.gymFromPreset('condo', name: 'Basement'));
      await pumpRoot(tester);
      ledgerPhone(tester);
      await openGymsEditor(tester);
      final id = await tickNewKit(tester);
      final label = find.textContaining('ON THE FLOOR');
      final ticked = tester.widget<Text>(label).data;
      await revealGymCard(tester, find.text('BASEMENT'));
      await tester.tap(find.text('BASEMENT'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gym.guard.keep')), findsOneWidget);
      await tester.tap(find.byKey(const Key('gym.guard.keep')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(label).data, ticked, reason: 'ticks kept');

      await revealGymCard(tester, find.text('BASEMENT'));
      await tester.tap(find.text('BASEMENT'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gym.guard.discard')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gym.guard.keep')), findsNothing);
      expect(tester.widget<Text>(label).data, isNot(ticked));
      expect(engine.gym(gymId)!.equipmentIds, isNot(contains(id)));
    });

    testWidgets('adding a gym with a kit tick asks first', (tester) async {
      await pumpRoot(tester);
      ledgerPhone(tester);
      await openGymsEditor(tester);
      await tickNewKit(tester);
      final label = find.textContaining('ON THE FLOOR');
      final ticked = tester.widget<Text>(label).data;
      await revealGymCard(tester, find.bySemanticsLabel('Add a gym'));
      await tester.tap(find.bySemanticsLabel('Add a gym'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gym.guard.keep')), findsOneWidget);
      await tester.tap(find.byKey(const Key('gym.guard.keep')));
      await tester.pumpAndSettle();
      expect(engine.gyms(), hasLength(1), reason: 'nothing added');
      expect(tester.widget<Text>(label).data, ticked, reason: 'ticks kept');
    });

    testWidgets('no edit: back leaves without asking', (tester) async {
      await pumpRoot(tester);
      await openGymsEditor(tester);
      await systemBack(tester);
      expect(find.byKey(const Key('gym.guard.keep')), findsNothing);
      expect(find.byKey(const Key('settings.gyms')), findsOneWidget);
    });
  });

  group('live screen', () {
    /// Leave through Pause so the controller's 1 s ticker is disposed.
    Future<void> leave(WidgetTester tester) async {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    }

    Future<void> startChest(WidgetTester tester) async {
      // With the rotation hero on, the chip is below the tall hero.
      await tester.ensureVisible(find.text(kPickEntry));
      await tester.pumpAndSettle();
      await tester.tap(find.text(kPickEntry));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('START PUSH'));
      await tester.pumpAndSettle();
    }

    testWidgets('B16: swap sheet shows muscle names, not ids', (tester) async {
      await pumpRoot(tester);
      await startChest(tester);
      final swap = find.byKey(const Key('live.swap'));
      await tester.ensureVisible(swap);
      await tester.pumpAndSettle();
      await tester.tap(swap);
      await tester.pumpAndSettle();
      final lines = [
        for (final t in tester.widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('swap.sheet')),
            matching: find.textContaining(RegExp('^(Works|Full match) ?')),
          ),
        ))
          t.data!,
      ];
      expect(lines.length, greaterThan(1), reason: 'the lift and its matches');
      for (final l in lines) {
        expect(l, isNot(matches(RegExp(r'[a-z]-[a-z]'))), reason: l);
      }
      await tester.tap(find.byKey(const Key('swap.cancel')));
      await tester.pumpAndSettle();
      await leave(tester);
    });

    testWidgets('B7: the error banner can be dismissed and stays out of '
        'Pause and Finish', (tester) async {
      await pumpRoot(tester);
      await startChest(tester);
      await tester.tap(find.bySemanticsLabel('More kilograms'));
      await tester.pumpAndSettle();
      port.failNext['submitSnapshot'] = WorkoutPortException('io');
      await tester.tap(find.text('DONE'));
      await tester.pumpAndSettle();
      final banner = find.byKey(const Key('live.error_banner'));
      expect(banner, findsOneWidget);
      final b = tester.getRect(banner);
      final pause = tester.getRect(find.byKey(const Key('live.pause')));
      expect(b.overlaps(pause), isFalse);
      await tester.tap(find.byKey(const Key('live.error_dismiss')));
      await tester.pumpAndSettle();
      expect(banner, findsNothing);
      await leave(tester);
    });
  });

  group('B11 backup persists after save', () {
    testWidgets('saving a gym persists the snapshot', (tester) async {
      await pumpRoot(tester);
      await openGymsEditor(tester);
      persists = 0;
      final save = find.textContaining('ON THE FLOOR');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(persists, isPositive);
    });
  });
}
