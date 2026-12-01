// Neon review batch 1 (B39, B34, B66, B28, B31, B11, B13).
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/import_flow.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/settings_profile.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  final now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;

  // The real app theme, as main.dart builds it.
  ThemeData appTheme() =>
      runSoloTheme().copyWith(scaffoldBackgroundColor: Lit.ground);

  late eng.MemoryStore store;
  late eng.GymEngine engine;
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
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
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

    testWidgets('no Load more with 50 or fewer', (tester) async {
      seed(10);
      await pumpRoot(tester);
      expect(find.byKey(const Key('today.history_more')), findsNothing);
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

  group('B28 gym tab keeps unsaved edits', () {
    testWidgets('a kit tick survives a tab switch', (tester) async {
      final mine = engine
          .gymFromPreset('condo')
          .toggle('adjustable-bench')
          .toggle('kettlebells');
      engine.saveGym(mine);
      await pumpRoot(tester);
      await tester.tap(find.text('Gyms'));
      await tester.pumpAndSettle();
      final saveLabel = find.textContaining('ON THE FLOOR');
      final before = tester.widget<Text>(saveLabel).data;
      final preset = find.text('Condo gym');
      await tester.ensureVisible(preset.first);
      await tester.pumpAndSettle();
      await tester.tap(preset.first);
      await tester.pumpAndSettle();
      final ticked = tester.widget<Text>(saveLabel).data;
      expect(ticked, isNot(before), reason: 'the preset changed the kit');

      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('GYM SUPREME'), findsOneWidget);
      await tester.tap(find.text('Gyms'));
      await tester.pumpAndSettle();
      expect(
        find.text(ticked!),
        findsOneWidget,
        reason: 'unsaved preset ticks still there',
      );
    });
  });

  group('B11 backup persists after save', () {
    testWidgets('saving a gym persists the snapshot', (tester) async {
      await pumpRoot(tester);
      await tester.tap(find.text('Gyms'));
      await tester.pumpAndSettle();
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
