import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/ghost_lines.dart';
import 'package:gym_supreme/widgets/cut2/live_extras.dart';
import 'package:gym_supreme/widgets/cut2/timer_panel.dart';
import 'package:gym_supreme/widgets/session_log_sheet.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/live_fixtures.dart';
import '../screens/planner_fixtures.dart';
import '../support/dumbbell_art.dart';
import 'ledger_fixture.dart';

/// Ledger goldens for the live set family (spec section 5): 360 wide, dark,
/// three variants per screen (default, text scale 1.3, reduce motion). Long
/// screens use a taller surface so every section is built and in the picture.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    double textScale = 1.0,
    bool reduce = false,
    double height = 800,
    double width = 360,
    bool settle = true,
    Finder? mustFind,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height, width: width);
    final home = build();
    await tester.pumpWidget(ledgerWrap(home, reduceMotion: reduce, live: true));
    await loadDumbbell(tester);
    // A running TimerPanel ticks forever: pump a frame, don't settle.
    if (reduce) {
      // Reduce motion: one frame is the final state; nothing to settle.
      await tester.pump();
    } else if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    if (mustFind != null) {
      expect(mustFind, findsWidgets, reason: 'the shot shows what it names');
    }
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  /// default / 1.3x / reduce-motion for one screen.
  void variants(
    String name,
    Widget Function() build, {
    required double height,
    required double height13,
    bool settle = true,
  }) {
    testWidgets(
      '$name default',
      (t) => shot(t, '${name}_default', build, height: height, settle: settle),
    );
    testWidgets(
      '$name 1.3x',
      (t) => shot(
        t,
        '${name}_1_3x',
        build,
        textScale: 1.3,
        height: height13,
        settle: settle,
      ),
    );
    testWidgets(
      '$name reduce motion',
      (t) => shot(
        t,
        '${name}_reduce',
        build,
        reduce: true,
        height: height,
        settle: settle,
      ),
    );
  }

  LiveScreen live(
    LiveView v, {
    Widget? planner,
    bool zones = false,
    Widget? extra,
    List<Widget> actions = const [],
  }) => LiveScreen(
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
    onDiscard: () {},
    onUndo: () {},
    onEasier: (_) {},
    onSwap: () {},
    onSwapThen: (_) {},
    onAddSet: () {},
    onSkipSet: () {},
    onOpenLog: () {},
    onRestPlanDelta: (_) {},
    restPlanner: planner,
    zones: zones,
    setExtra: extra,
    actions: actions,
  );

  const ghost = GhostSetLine(
    perHand: true,
    line: SetGhostLine(
      verdict: GhostVerdict.ahead,
      ghostLoadG: 22500,
      ghostReps: 10,
      loadDeltaG: 2500,
      repsDelta: 0,
    ),
  );
  const undo = 'Dumbbell bench press 10 × 22 kg each hand';

  // The classic set screen: hero (reps, load, DONE), the rest card, the
  // set strip across the top, links and the order card.
  variants(
    'ledger_live_set',
    () => live(
      liveView(undoLabel: undo, canSwap: true, doneSets: 2),
      extra: ghost,
    ),
    height: 1100,
    height13: 1400,
  );

  // Over 8 sets the strip has numbers only, no checks.
  variants(
    'ledger_live_set_ten',
    () => live(
      liveView(
        type: WorkoutType.legs,
        name: 'Goblet squat',
        doneSets: 4,
        rail: const [
          SetTile.done,
          SetTile.done,
          SetTile.done,
          SetTile.done,
          SetTile.current,
          SetTile.pending,
          SetTile.pending,
          SetTile.pending,
          SetTile.pending,
          SetTile.pending,
        ],
      ),
    ),
    height: 800,
    height13: 1000,
  );

  // 360x640: the slider goes under DONE, which stays where it was.
  testWidgets(
    'ledger_live_zones 360x640',
    (t) => shot(
      t,
      'ledger_live_zones_360x640',
      () => live(
        liveView(doneSets: 2, canSwap: true, undoLabel: undo),
        zones: true,
      ),
      height: 640,
    ),
  );

  // DONE's lanes part way through. It lives in the overlay, so the shot is
  // of the whole app.
  testWidgets('ledger_live_zones done burst', (tester) async {
    ledgerPhone(tester);
    await tester.pumpWidget(
      ledgerWrap(
        live(liveView(doneSets: 2, canSwap: true), zones: true),
        live: true,
      ),
    );
    await loadDumbbell(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('DONE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ledger_live_zones_done_burst.png'),
    );
    await tester.pumpAndSettle();
  });

  // D1: a dumbbell set says whose weight it is (EACH HAND + the total).
  testWidgets(
    'ledger_live_set_each_hand default',
    (t) => shot(
      t,
      'ledger_live_set_each_hand_default',
      () => live(liveView(doneSets: 2)),
    ),
  );
  testWidgets(
    'ledger_live_set_each_hand 1.3x',
    (t) => shot(
      t,
      'ledger_live_set_each_hand_1_3x',
      () => live(liveView(doneSets: 2)),
      textScale: 1.3,
      height: 1000,
    ),
  );

  // Mixed session (no type colour): same canvas, no type dot.
  variants(
    'ledger_live_set_mixed',
    () =>
        live(liveView(doneSets: 2, type: null, canSwap: true, undoLabel: undo)),
    height: 1100,
    height13: 1400,
  );

  // Rest: the hero holds the clock and the one SKIP REST action; "What's
  // next?" is the card under it.
  variants(
    'ledger_live_rest',
    () => live(
      liveView(
        restLeftS: 75,
        undoLabel: undo,
        doneSets: 2,
        leftSets: 13,
        canSwapThen: true,
        setRows: benchRows(),
      ),
    ),
    height: 1000,
    height13: 1300,
  );
  // Two reps short: the lighter weight offered, then taken.
  variants(
    'ledger_live_rest_easier',
    () => live(easierView()),
    height: 1000,
    height13: 1300,
  );
  variants(
    'ledger_live_rest_easier_used',
    () => live(easierView(using: true), planner: fakePlanner()),
    height: 1000,
    height13: 1300,
  );
  // Bodyweight, a long name, a 320 dp phone.
  testWidgets(
    'ledger_live_rest_bodyweight 320x640',
    (t) => shot(
      t,
      'ledger_live_rest_bodyweight_320x640',
      () => live(
        liveView(
          restLeftS: 75,
          name: 'Single-leg hip thrust with the shoulders on a bench',
          unit: LoadUnit.bodyweight,
          loadG: null,
          targetLoadG: null,
          reps: 12,
          doneSets: 2,
          leftSets: 13,
          undoLabel: undo,
          setRows: const [
            LiveSetRow(ordinal: 1, tile: SetTile.done, reps: 12, loadG: null),
            LiveSetRow(
              ordinal: 2,
              tile: SetTile.done,
              reps: 11,
              loadG: null,
              short: 1,
            ),
            LiveSetRow(
              ordinal: 3,
              tile: SetTile.current,
              reps: 12,
              loadG: null,
            ),
          ],
        ),
      ),
      width: 320,
      height: 640,
    ),
  );
  variants(
    'ledger_live_rest_next',
    () => live(liveView(restLeftS: 75, atExerciseEnd: true)),
    height: 1000,
    height13: 1300,
  );

  // Rest with the planner (Features.planner on).
  variants(
    'ledger_live_rest_planner',
    () => live(
      liveView(
        restLeftS: 75,
        doneSets: 6,
        leftSets: 9,
        canSwapThen: true,
        justDone: 'Dumbbell bench press · set 2 of 3',
        setRows: benchRows(),
      ),
      planner: fakePlanner(nextExerciseId: 'incline-db'),
    ),
    height: 1320,
    height13: 1720,
  );

  // U1/U2: all four groups populated (the Next-card lift is highlighted first
  // in IN YOUR PLAN), and the same on a Mixed session (no type colour).
  variants(
    'ledger_live_rest_groups',
    () => live(
      liveView(
        restLeftS: 75,
        doneSets: 6,
        leftSets: 9,
        justDone: 'Dumbbell bench press · set 2 of 3',
        setRows: benchRows(),
      ),
      planner: fakePlanner(nextExerciseId: 'incline-db'),
    ),
    height: 1320,
    height13: 1720,
  );
  // Narrow phone: the row buttons stack under the text.
  testWidgets(
    'ledger_live_rest_groups 320x640',
    (t) => shot(
      t,
      'ledger_live_rest_groups_320x640',
      () => live(
        liveView(
          restLeftS: 75,
          doneSets: 6,
          leftSets: 9,
          justDone: 'Dumbbell bench press · set 2 of 3',
          setRows: benchRows(),
        ),
        planner: fakePlanner(nextExerciseId: 'incline-db'),
      ),
      width: 320,
      height: 1580,
    ),
  );
  variants(
    'ledger_live_rest_groups_mixed',
    () => live(
      liveView(
        restLeftS: 75,
        doneSets: 6,
        leftSets: 9,
        type: null,
        justDone: 'Dumbbell bench press · set 2 of 3',
        setRows: benchRows(),
      ),
      planner: fakePlanner(nextExerciseId: 'incline-db'),
    ),
    height: 1320,
    height13: 1720,
  );

  // The zones set screen (Features.zones on).
  variants(
    'ledger_live_zones',
    () => live(
      liveView(doneSets: 2, canSwap: true, undoLabel: undo),
      zones: true,
    ),
    height: 800,
    height13: 1000,
  );

  // The session log over the canvas, and the edit sheet.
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

  Widget onCanvas(Widget sheet) => Scaffold(
    backgroundColor: Ledger.bg,
    body: Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            color: Ledger.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: sheet,
          ),
        ),
      ],
    ),
  );

  variants(
    'ledger_live_session_log',
    () => onCanvas(
      SessionLogSheet(
        view: logView,
        accent: Ledger.push,
        onEdit: (_, _) {},
        onAddSet: (_) {},
      ),
    ),
    height: 800,
    height13: 1000,
  );
  variants(
    'ledger_live_session_log_edit',
    () => onCanvas(
      EditSetSheet(
        group: logView.groups.first,
        set: logView.groups.first.sets[2],
        accent: Ledger.push,
        canDelete: true,
        stepLoad: (g, d) => g,
        onSave: (_, _, _) async => true,
        onDelete: (_) async => true,
      ),
    ),
    height: 800,
    height13: 1000,
  );

  // Timer panels: not started, running, done.
  Widget panels() {
    final emom = TimerBlock.emom(rounds: 20, leadInMs: 10000);
    final tabata = TimerBlock.interval(workMs: 20000, restMs: 10000, rounds: 8);
    Widget p(TimerBlock b, int elapsed, {bool running = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TimerPanel(
        block: b,
        elapsedAt: (_) => elapsed,
        running: running,
        nowMs: () => 0, // fixed clock: a stable frame for the golden
        onStart: () {},
        onRound: () {},
        onFinish: () {},
      ),
    );
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            p(emom, 0),
            p(emom, 10000 + 2 * 60000 + 5000, running: true),
            p(tabata, tabata.totalMs),
          ],
        ),
      ),
    );
  }

  variants(
    'ledger_live_timer',
    panels,
    height: 800,
    height13: 1100,
    settle: false,
  );

  // Typed sessions with a running timer block (classic layout): the clock
  // must be readable on every type colour. Fixed clock, one frame pumped.
  void typedTimer(
    String name,
    WorkoutType type,
    String exercise,
    TimerBlock b,
    int elapsed,
    List<PlanItem> queue,
  ) {
    final clock = formatClock(b.stateAt(elapsed).phaseRemainingMs);
    Widget build() => live(
      liveView(
        doneSets: 2,
        type: type,
        name: exercise,
        timerBlock: true,
        queue: queue,
      ),
      extra: liveTimerExtra(
        block: b,
        elapsedAt: (_) => elapsed,
        running: true,
        nowMs: () => 0,
        onStart: () {},
        onRound: () {},
        onFinish: () {},
      ),
    );
    for (final (suffix, scale, height) in [
      ('default', 1.0, 1100.0),
      ('1_3x', 1.3, 1400.0),
    ]) {
      testWidgets(
        '$name $suffix',
        (t) => shot(
          t,
          '${name}_$suffix',
          build,
          textScale: scale,
          height: height,
          settle: false,
          mustFind: find.text(clock),
        ),
      );
    }
  }

  typedTimer(
    'ledger_live_timer_typed_engine_emom',
    WorkoutType.engine,
    'Rowing EMOM',
    TimerBlock.emom(rounds: 20, leadInMs: 10000),
    10000 + 2 * 60000 + 5000,
    const [
      PlanItem(
        exerciseId: 'rowing-emom',
        name: 'Rowing EMOM',
        sets: 1,
        reps: 20,
        loadG: null,
        unit: LoadUnit.bodyweight,
      ),
      PlanItem(
        exerciseId: 'assault-bike',
        name: 'Assault bike intervals',
        sets: 3,
        reps: 30,
        loadG: null,
        unit: LoadUnit.bodyweight,
      ),
      PlanItem(
        exerciseId: 'sled-push',
        name: 'Sled push',
        sets: 4,
        reps: 20,
        loadG: 60000,
        unit: LoadUnit.kg,
      ),
    ],
  );
  typedTimer(
    'ledger_live_timer_typed_legs_amrap',
    WorkoutType.legs,
    'Goblet squat AMRAP',
    TimerBlock.amrap(capMs: 12 * 60000),
    4 * 60000 + 20000,
    const [
      PlanItem(
        exerciseId: 'goblet-squat-amrap',
        name: 'Goblet squat AMRAP',
        sets: 1,
        reps: 12,
        loadG: 20000,
        unit: LoadUnit.kg,
      ),
      PlanItem(
        exerciseId: 'romanian-deadlift',
        name: 'Romanian deadlift',
        sets: 3,
        reps: 10,
        loadG: 60000,
        unit: LoadUnit.kg,
      ),
      PlanItem(
        exerciseId: 'walking-lunge',
        name: 'Walking lunge',
        sets: 3,
        reps: 12,
        loadG: 16000,
        unit: LoadUnit.kgEach,
      ),
    ],
  );

  // Typed (Push) classic set screen with the ADD TIMER action in frame.
  for (final (suffix, scale, height) in [
    ('default', 1.0, 1500.0),
    ('1_3x', 1.3, 1800.0),
  ]) {
    testWidgets(
      'ledger_live_set_add_timer $suffix',
      (t) => shot(
        t,
        'ledger_live_set_add_timer_$suffix',
        () => live(
          liveView(undoLabel: undo, canSwap: true, doneSets: 2),
          actions: [liveAddTimerButton(onTap: () {})],
        ),
        textScale: scale,
        height: height,
        mustFind: find.text('ADD TIMER'),
      ),
    );
  }
}
