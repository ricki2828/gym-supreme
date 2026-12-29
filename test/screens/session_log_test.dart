import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/engine_adapter.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/session_log_sheet.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'live_fixtures.dart';

/// F3: "THIS SESSION". The sheet and the edit sheet are plain widgets here;
/// the flow tests (LOG pill over a real controller) need GS_FEATURES to
/// include `sessionlog` (CI runs the suite with it and without).
LogSet logSet(
  String id,
  int n, {
  LogSetState state = LogSetState.done,
  int reps = 10,
  int loadG = 22000,
  LoadUnit unit = LoadUnit.kgEach,
}) => LogSet(
  setId: id,
  ordinal: n,
  state: state,
  reps: reps,
  loadG: loadG,
  unit: unit,
);

final sampleView = SessionLogView(
  doneSets: 6,
  totalSets: 8,
  minutes: 21,
  groups: [
    LogGroup(
      exerciseId: 'bench',
      name: 'Dumbbell bench press',
      state: LogGroupState.done,
      sets: [logSet('s0', 1), logSet('s1', 2), logSet('s2', 3, reps: 8)],
    ),
    LogGroup(
      exerciseId: 'incline',
      name: 'Incline dumbbell press',
      state: LogGroupState.done,
      sets: [
        logSet('s3', 1, loadG: 18000),
        logSet('s4', 2, loadG: 18000),
        logSet('s5', 3, loadG: 18000, reps: 9),
      ],
    ),
    LogGroup(
      exerciseId: 'fly',
      name: 'Cable fly',
      state: LogGroupState.now,
      sets: [
        logSet(
          's6',
          1,
          state: LogSetState.current,
          reps: 12,
          loadG: 15000,
          unit: LoadUnit.kg,
        ),
        logSet(
          's7',
          2,
          state: LogSetState.pending,
          reps: 12,
          loadG: 15000,
          unit: LoadUnit.kg,
        ),
      ],
    ),
  ],
);

void main() {
  Future<void> pumpSheet(
    WidgetTester tester, {
    double textScale = 1,
    Size? logical,
    void Function(LogGroup, LogSet)? onEdit,
    void Function(LogGroup)? onAdd,
  }) async {
    phone(tester, textScale: textScale);
    if (logical != null) {
      tester.view.physicalSize = logical * 2.625;
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SessionLogSheet(
            view: sampleView,
            accent: const Color(0xFFFF6FB5),
            onEdit: onEdit ?? (_, _) {},
            onAddSet: onAdd ?? (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('SessionLogSheet', () {
    testWidgets('lists every lift with its sets; Edit only on done sets', (
      tester,
    ) async {
      await pumpSheet(tester);
      expect(find.text('THIS SESSION'), findsOneWidget);
      expect(find.text('6 OF 8 SETS · 21 MIN'), findsOneWidget);
      expect(find.text('Dumbbell bench press'), findsOneWidget);
      expect(find.text('10 × 22 KG EACH HAND'), findsWidgets);
      expect(find.text('8 × 22 KG EACH HAND'), findsOneWidget);
      expect(find.text('12 × 15 KG · NEXT'), findsOneWidget);
      expect(find.byKey(const Key('log.edit.s2')), findsOneWidget);
      expect(find.byKey(const Key('log.edit.s6')), findsNothing);
      expect(find.byKey(const Key('log.edit.s7')), findsNothing);
      expect(find.text('NOW'), findsOneWidget);
    });

    testWidgets('a note shows under the subtitle', (tester) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SessionLogSheet(
              view: sampleView,
              accent: const Color(0xFFFF6FB5),
              note: 'Dumbbell bench press: 1 more set after Cable fly',
              onEdit: (_, _) {},
              onAddSet: (_) {},
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('log.note')), findsOneWidget);
    });

    testWidgets('Edit and + Add a set report which one', (tester) async {
      LogSet? edited;
      LogGroup? added;
      await pumpSheet(
        tester,
        onEdit: (_, s) => edited = s,
        onAdd: (g) => added = g,
      );
      await tester.tap(find.byKey(const Key('log.edit.s2')));
      await tester.tap(find.byKey(const Key('log.add.incline')));
      expect(edited?.setId, 's2');
      expect(added?.exerciseId, 'incline');
    });

    for (final c in [
      (1.3, const Size(320, 580)),
      (1.0, const Size(412, 915)),
    ]) {
      testWidgets('fits ${c.$2.width.toInt()}x${c.$2.height.toInt()} at '
          '${c.$1}x text', (tester) async {
        await pumpSheet(tester, textScale: c.$1, logical: c.$2);
        expect(tester.takeException(), isNull);
        final list = find.byKey(const Key('log.list'));
        await tester.scrollUntilVisible(
          find.byKey(const Key('log.add.fly')),
          200,
          scrollable: find.descendant(
            of: list,
            matching: find.byType(Scrollable),
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('EditSetSheet', () {
    Future<void> pumpEdit(
      WidgetTester tester, {
      required Future<bool> Function(String, int, int?) onSave,
      Future<bool> Function(String)? onDelete,
      bool canDelete = true,
      double textScale = 1,
      Size? logical,
      LogSet? set,
    }) async {
      phone(tester, textScale: textScale);
      if (logical != null) tester.view.physicalSize = logical * 2.625;
      final g = sampleView.groups.first;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.grey,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: EditSetSheet(
                group: g,
                set: set ?? g.sets[2],
                accent: const Color(0xFFFF6FB5),
                canDelete: canDelete,
                stepLoad: (cur, d) => (cur ?? 0) + d * 2500,
                onSave: onSave,
                onDelete: onDelete ?? (_) async => true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('reps and weight step; Save sends both', (tester) async {
      (String, int, int?)? saved;
      await pumpEdit(
        tester,
        onSave: (id, r, l) async {
          saved = (id, r, l);
          return true;
        },
      );
      expect(find.text('EDIT SET 3 · DUMBBELL BENCH PRESS'), findsOneWidget);
      await tester.tap(find.byKey(const Key('log.edit.reps.plus')));
      await tester.tap(find.byKey(const Key('log.edit.load.minus')));
      await tester.pump();
      expect(find.text('9'), findsOneWidget);
      expect(find.text('19.5'), findsOneWidget);
      await tester.tap(find.byKey(const Key('log.edit.save')));
      await tester.pumpAndSettle();
      expect(saved, ('s2', 9, 19500));
    });

    testWidgets('Save with nothing changed does not call onSave', (
      tester,
    ) async {
      var calls = 0;
      await pumpEdit(
        tester,
        onSave: (_, _, _) async {
          calls++;
          return true;
        },
      );
      await tester.tap(find.byKey(const Key('log.edit.save')));
      await tester.pumpAndSettle();
      expect(calls, 0);
    });

    testWidgets('reps never go below 1', (tester) async {
      await pumpEdit(
        tester,
        onSave: (_, _, _) async => true,
        set: logSet('s9', 1, reps: 1),
      );
      final minus = tester.widget<IconButton>(
        find.byKey(const Key('log.edit.reps.minus')),
      );
      expect(minus.onPressed, isNull);
    });

    testWidgets('a refused save stays open and says so', (tester) async {
      await pumpEdit(tester, onSave: (_, _, _) async => false);
      await tester.tap(find.byKey(const Key('log.edit.reps.plus')));
      await tester.tap(find.byKey(const Key('log.edit.save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('log.edit.error')), findsOneWidget);
      expect(find.byKey(const Key('log.edit.save')), findsOneWidget);
    });

    testWidgets('Delete asks first, then deletes', (tester) async {
      final deleted = <String>[];
      await pumpEdit(
        tester,
        onSave: (_, _, _) async => true,
        onDelete: (id) async {
          deleted.add(id);
          return true;
        },
      );
      await tester.tap(find.byKey(const Key('log.edit.delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('log.delete.keep')));
      await tester.pumpAndSettle();
      expect(deleted, isEmpty);
      await tester.tap(find.byKey(const Key('log.edit.delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('log.delete.confirm')));
      await tester.pumpAndSettle();
      expect(deleted, ['s2']);
    });

    testWidgets('no Delete for a lift\'s only set', (tester) async {
      await pumpEdit(tester, onSave: (_, _, _) async => true, canDelete: false);
      expect(find.byKey(const Key('log.edit.delete')), findsNothing);
    });

    testWidgets('fits 320x580 at 1.3x text', (tester) async {
      await pumpEdit(
        tester,
        onSave: (_, _, _) async => true,
        textScale: 1.3,
        logical: const Size(320, 580),
      );
      expect(tester.takeException(), isNull);
      final save = tester.getRect(find.byKey(const Key('log.edit.save')));
      expect(save.bottom, lessThanOrEqualTo(580));
      expect(save.right, lessThanOrEqualTo(320));
    });

    testWidgets('a bodyweight set has reps only', (tester) async {
      await pumpEdit(
        tester,
        onSave: (_, _, _) async => true,
        set: logSet('s9', 1, unit: LoadUnit.bodyweight),
      );
      expect(find.byKey(const Key('log.edit.load.plus')), findsNothing);
    });
  });

  group('header pill and rail', () {
    testWidgets('LOG pill and rail open the log; 320x580 at 1.3x fits', (
      tester,
    ) async {
      phone(tester, textScale: 1.3);
      tester.view.physicalSize = const Size(320 * 2.625, 580 * 2.625);
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: LiveScreen(
            view: liveView(doneSets: 7),
            onDone: () {},
            onPause: () {},
            onFinish: () {},
            onOpenLog: () => opened++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('LOG 7'), findsOneWidget);
      await tester.tap(find.byKey(const Key('live.log')));
      await tester.tap(find.byKey(const Key('live.rail')));
      expect(opened, 2);
    });

    testWidgets('narrow header: Pause gives way to the menu, which has it', (
      tester,
    ) async {
      var paused = 0;
      phone(tester, textScale: 1.3);
      tester.view.physicalSize = const Size(320 * 2.625, 580 * 2.625);
      await tester.pumpWidget(
        MaterialApp(
          home: LiveScreen(
            view: liveView(doneSets: 7),
            onPause: () => paused++,
            onOpenLog: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live.pause')), findsNothing);
      await tester.tap(find.byKey(const Key('live.menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menu.pause')));
      await tester.pumpAndSettle();
      expect(paused, 1);
    });

    testWidgets('the rail and the pill say the same thing', (tester) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: LiveScreen(
            view: liveView(doneSets: 7),
            onPause: () {},
            onOpenLog: () {},
          ),
        ),
      );
      final h = tester.ensureSemantics();
      final pill = tester.getSemantics(find.byKey(const Key('live.log')));
      final rail = tester.getSemantics(find.byKey(const Key('live.rail')));
      // (The pill reads inside the header's merged node.)
      expect(pill.label, contains('Session log, 7 sets logged'));
      expect(rail.label, 'Session log, 7 sets logged');
      h.dispose();
    });

    testWidgets('without onOpenLog there is no pill and no rail button', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(home: LiveScreen(view: liveView(doneSets: 7))),
      );
      expect(find.byKey(const Key('live.log')), findsNothing);
      expect(find.byKey(const Key('live.rail')), findsNothing);
    });
  });

  group('over a real session', () {
    final catalog = eng.Catalog.fromJson(
      File('assets/exercises_taxonomy.json').readAsStringSync(),
      File('assets/exercises.json').readAsStringSync(),
    );
    late int now;
    late eng.GymEngine engine;
    late FlakyPort port;
    late LiveController c;
    late String gymId;

    setUp(() {
      now = DateTime.utc(2026, 12, 2, 1).millisecondsSinceEpoch;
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
      gymId = g.id;
      port = FlakyPort();
      c = LiveController(
        engine: engine,
        port: port,
        nowMs: () => now,
        tzOffsetMin: 480,
        tick: const Duration(days: 1),
      );
    });
    tearDown(() => c.dispose());

    Future<void> logTwo() async {
      await c.start(
        engine.suggest(
          gymId: gymId,
          muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
          typeId: 'push',
        ),
      );
      await c.load(1);
      await c.done();
      await c.skipRest();
      await c.done();
    }

    test('sessionLogViewOf: groups in order, counts, states', () async {
      await logTwo();
      final v = sessionLogViewOf(c.snapshot!, elapsedS: 21 * 60);
      expect(v.doneSets, 2);
      expect(v.totalSets, greaterThan(2));
      expect(v.minutes, 21);
      expect(v.groups.first.state, LogGroupState.now);
      final now = v.groups.first.sets;
      expect(now[0].state, LogSetState.done);
      expect(now[1].state, LogSetState.done);
      expect(now[2].state, LogSetState.current);
      expect(now[0].canEdit, isTrue);
      expect(now[2].canEdit, isFalse);
      expect(
        v.groups.skip(1).every((g) => g.state == LogGroupState.next),
        isTrue,
      );
    });

    testWidgets('LOG pill -> Edit -> Save changes the snapshot', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await logTwo();
        await c.skipRest(); // the set screen, where the pill lives
      });
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: LiveFlow(controller: c, catalog: catalog),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.log')));
      await tester.pumpAndSettle();
      expect(find.text('THIS SESSION'), findsOneWidget);
      final id = c.snapshot!.exercises.first.sets.first.setId;
      final reps = c.snapshot!.exercises.first.sets.first.reps!;
      await tester.tap(find.byKey(Key('log.edit.$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('log.edit.reps.plus')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('log.edit.save')));
      // The controller's save is real async (the port), not fake-async.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(c.snapshot!.exercises.first.sets.first.reps, reps + 1);
      expect(find.text('THIS SESSION'), findsOneWidget, reason: 'back on log');
      // Leave via Pause so the live ticker is disposed.
      Navigator.of(tester.element(find.byType(SessionLogSheet))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    }, skip: !Features.sessionLog);
  });
}
