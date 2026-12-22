import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/widgets/session_log_sheet.dart';
import 'package:gym_supreme/screens/view_models.dart';

import '../screens/fixtures.dart';
import '../screens/live_fixtures.dart';
import '../screens/planner_fixtures.dart';
import '../support/dumbbell_art.dart';

import 'package:supreme_ui/supreme_ui.dart' show Ledger;

/// Live logging goldens against b-live.png (condo kit: dumbbells, no plate
/// line; plate math is phase 2).
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    LiveView v, {
    double textScale = 1.0,
    Widget? planner,
    bool zones = false,
  }) async {
    phone(tester, textScale: textScale);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: gymAppTheme(),
        home: LiveTheme(
          child: LiveScreen(
            view: v,
            onReps: (_) {},
            onLoad: (_) {},
            onSlideLoad: (_, _) async {},
            onDone: () {},
            onRestDelta: (_) {},
            onSkipRest: () {},
            onReorder: (_, _) {},
            onDoLater: () {},
            onPickNext: (_) {},
            onChangeOrder: () {},
            onPause: () {},
            onFinish: () {},
            restPlanner: planner,
            onDiscard: () {},
            onRestPlanDelta: (_) {},
            // Zones shots show the stage links the app always wires (Swap,
            // Skip, Add a set); classic shots keep their existing images.
            onSwap: zones ? () {} : null,
            onSkipSet: zones ? () {} : null,
            onAddSet: zones ? () {} : null,
            zones: zones,
          ),
        ),
      ),
    );
    await loadDumbbell(tester);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(LiveScreen),
      matchesGoldenFile('goldens/live_$name.png'),
    );
  }

  testWidgets('set, as planned', (t) => shot(t, 'set', liveView(doneSets: 2)));
  testWidgets(
    'cold start',
    (t) => shot(
      t,
      'cold_start',
      liveView(doneSets: 2, loadG: 12000, targetLoadG: null),
    ),
  );
  // 0.3 P1: a barbell lift with plate math on (the line is null with the
  // flag off, which is every golden above).
  testWidgets(
    'set with plate line',
    (t) => shot(
      t,
      'plates',
      liveView(
        doneSets: 2,
        unit: LoadUnit.kg,
        name: 'Barbell bench press',
        loadG: 62500,
        targetLoadG: 62500,
        loadStepsG: [for (var g = 20000; g <= 300000; g += 2500) g],
        plateLine: 'Per side 20 + 1.25',
        platesG: [20000, 1250],
      ),
    ),
  );
  testWidgets(
    'rest',
    (t) => shot(t, 'rest', liveView(doneSets: 2, restLeftS: 75)),
  );
  testWidgets(
    'rest, last seconds, on a bar',
    (t) => shot(
      t,
      'rest_plates',
      liveView(
        doneSets: 2,
        name: 'Barbell bench press',
        unit: LoadUnit.kg,
        loadG: 112500,
        targetLoadG: 112500,
        restLeftS: 4,
        plateLine: 'Per side 25 + 20 + 1.25',
        platesG: [25000, 20000, 1250],
      ),
    ),
  );
  // X1: rest used to be the Pull blue, so on a Pull day it looked like the
  // set screen it follows.
  testWidgets(
    'rest on a Pull day',
    (t) => shot(
      t,
      'rest_pull',
      liveView(
        doneSets: 2,
        restLeftS: 75,
        type: WorkoutType.pull,
        name: 'Lat pulldown',
      ),
    ),
  );
  // Mixed session (no type colour): the dark canvas with light ink.
  testWidgets(
    'set, mixed session',
    (t) =>
        shot(t, 'set_mixed', liveView(doneSets: 2, type: null, canSwap: true)),
  );
  testWidgets(
    'set, mixed session, zones',
    (t) => shot(
      t,
      'set_mixed_zones',
      liveView(doneSets: 2, type: null, canSwap: true),
      zones: true,
    ),
  );
  // F4: the set screen in zones.
  testWidgets(
    'set, zones',
    (t) =>
        shot(t, 'set_zones', liveView(doneSets: 2, canSwap: true), zones: true),
  );
  testWidgets(
    'set, zones, 1.3x text',
    (t) => shot(
      t,
      'set_zones_large_font',
      liveView(doneSets: 2, canSwap: true),
      textScale: 1.3,
      zones: true,
    ),
  );
  testWidgets(
    'all done',
    (t) => shot(
      t,
      'all_done',
      liveView(allDone: true, doneSets: 15, volumeKg: 6420),
    ),
  );
  // F2: the rest screen with the planner (Features.planner on).
  testWidgets(
    'rest, planner',
    (t) => shot(
      t,
      'rest_planner',
      liveView(doneSets: 2, restLeftS: 75),
      planner: fakePlanner(),
    ),
  );
  testWidgets(
    'rest, planner, 1.3x text',
    (t) => shot(
      t,
      'rest_planner_large_font',
      liveView(doneSets: 2, restLeftS: 75),
      textScale: 1.3,
      planner: fakePlanner(),
    ),
  );
  testWidgets(
    'set at 1.3x text',
    (t) => shot(t, 'set_large_font', liveView(doneSets: 2), textScale: 1.3),
  );

  // 0.3.1 R2: "What's next?" after an exercise (rest screen: the default card
  // and the other exercises), the same choice on the set screen, and the
  // Change order sheet.
  testWidgets(
    'rest, what\'s next',
    (t) => shot(
      t,
      'rest_whats_next',
      liveView(restLeftS: 75, atExerciseEnd: true),
    ),
  );
  testWidgets(
    'rest, what\'s next, 1.3x text',
    (t) => shot(
      t,
      'rest_whats_next_large_font',
      liveView(restLeftS: 75, atExerciseEnd: true),
      textScale: 1.3,
    ),
  );
  testWidgets(
    'set, what\'s next (no rest)',
    (t) => shot(t, 'set_whats_next', liveView(atExerciseEnd: true)),
  );

  Future<void> sheet(WidgetTester tester, String name, double scale) async {
    phone(tester, textScale: scale);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: gymAppTheme(),
        home: LiveTheme(
          child: Builder(
            builder: (ctx) => LiveScreen(
              view: liveView(doneSets: 2),
              onDone: () {},
              onChangeOrder: () => showReorderSheet(
                ctx,
                listenable: ValueNotifier(0),
                view: () => liveView(doneSets: 2),
                onMove: (_, _) {},
              ),
              onDoLater: () {},
              onReorder: (_, _) {},
              onFinish: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // At 1.3x the row sits half behind the Finish bar: scroll it clear, and
    // fail if the sheet did not open (the golden once showed the closed screen).
    await tester.ensureVisible(find.byKey(const Key('live.change_order')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('live.change_order')));
    await tester.pumpAndSettle();
    expect(find.byType(ReorderSheet), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/live_$name.png'),
    );
  }

  testWidgets('reorder sheet', (t) => sheet(t, 'reorder_sheet', 1.0));
  testWidgets(
    'reorder sheet, 1.3x text',
    (t) => sheet(t, 'reorder_sheet_large_font', 1.3),
  );

  // F3: "THIS SESSION" over the set screen, and the edit sheet over it.
  Future<void> logShot(WidgetTester tester, String name, Widget sheet) async {
    phone(tester);
    final home = Scaffold(
      backgroundColor: Ledger.bg,
      body: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Material(
              color: Ledger.card,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              child: sheet,
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: gymAppTheme(),
        home: LiveTheme(child: home),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  LogSet done(String id, int n, int reps, int loadG) => LogSet(
    setId: id,
    ordinal: n,
    state: LogSetState.done,
    reps: reps,
    loadG: loadG,
    unit: LoadUnit.kgEach,
  );
  final logView = SessionLogView(
    doneSets: 6,
    totalSets: 8,
    minutes: 21,
    groups: [
      LogGroup(
        exerciseId: 'bench',
        name: 'Dumbbell bench press',
        state: LogGroupState.done,
        sets: [
          done('a', 1, 10, 22000),
          done('b', 2, 10, 22000),
          done('c', 3, 8, 22000),
        ],
      ),
      LogGroup(
        exerciseId: 'incline',
        name: 'Incline dumbbell press',
        state: LogGroupState.done,
        sets: [
          done('d', 1, 10, 18000),
          done('e', 2, 10, 18000),
          done('f', 3, 9, 18000),
        ],
      ),
      const LogGroup(
        exerciseId: 'fly',
        name: 'Cable fly',
        state: LogGroupState.now,
        sets: [
          LogSet(
            setId: 'g',
            ordinal: 1,
            state: LogSetState.current,
            reps: 12,
            loadG: 15000,
            unit: LoadUnit.kg,
          ),
        ],
      ),
    ],
  );
  testWidgets(
    'session log',
    (t) => logShot(
      t,
      'live_session_log',
      SessionLogSheet(
        view: logView,
        accent: WorkoutType.pull.colour,
        onEdit: (_, _) {},
        onAddSet: (_) {},
      ),
    ),
  );
  testWidgets(
    'session log: edit a set',
    (t) => logShot(
      t,
      'live_session_log_edit',
      Container(
        color: Ledger.card,
        child: EditSetSheet(
          group: logView.groups.first,
          set: logView.groups.first.sets[2],
          accent: WorkoutType.pull.colour,
          canDelete: true,
          stepLoad: (g, d) => g,
          onSave: (_, _, _) async => true,
          onDelete: (_) async => true,
        ),
      ),
    ),
  );
}
