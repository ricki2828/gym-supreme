import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/engine_adapter.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/post_workout_screen.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';

import 'fixtures.dart' show phone;
import 'flaky_port.dart';
import 'progress_fixtures.dart';

/// Wiring of the session summary (flag `summary`): the adapter, the
/// post-workout flow and History detail, over the real engine.
void main() {
  final skipOff = !Features.summary; // needs GS_FEATURES=summary|all
  final skipOn = Features.summary;

  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late GymDeps deps;

  /// 70 Push sessions, one a day: the oldest is far outside the recent 60.
  setUp(() {
    store = eng.MemoryStore()
      ..upsertGym(
        const eng.Gym(id: 'g1', name: 'Condo gym', kit: {}, createdAtMs: 1),
      );
    for (var d = 1; d <= 70; d++) {
      store.upsertWorkout(
        workout('w$d', d, [
          set(bench, 1, 60, 10),
          set(bench, 2, 60, 10),
          set(bench, 3, 60, 8),
        ], type: 'push'),
      );
    }
    engine = eng.GymEngine(
      catalog: progressCatalog,
      store: store,
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      random: Random(5),
    );
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: progressCatalog,
      appVersion: 'test',
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      store: store,
    );
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    phone(tester);
    tester.view.physicalSize = const Size(1081.5, 8000);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  group('adapter', () {
    const summary = eng.WorkoutSummary(
      uuid: 'x',
      volumeKg: 1000,
      volumeDeltaPct: null,
      setCount: 3,
      setsPerMuscle: {},
      musclesLit: [],
      pbs: [],
      weeklyStreak: 1,
      durationMs: 600000,
    );

    SessionSummaryView view(eng.SessionInsights i) => sessionSummaryViewOf(
      i,
      summary,
      type: WorkoutType.push,
      startedAt: DateTime.utc(2026, 11, 26),
      gymName: 'Condo gym',
      weekTypes: const {},
      unitByExercise: const {bench: LoadUnit.kgEach},
    );

    test('every top-set reason maps one to one', () {
      const want = {
        eng.TopSetMissing.noLoadedSets: SummaryTopSetMissing.noLoadedSets,
        eng.TopSetMissing.noE1rm: SummaryTopSetMissing.noE1rm,
        eng.TopSetMissing.noHistory: SummaryTopSetMissing.noHistory,
        eng.TopSetMissing.noEarlierE1rm: SummaryTopSetMissing.noEarlierE1rm,
      };
      expect(want.length, eng.TopSetMissing.values.length);
      for (final e in want.entries) {
        final v = view(
          eng.SessionInsights(
            verdict: 'v',
            verdictEmphasis: null,
            shares: const [],
            rest: null,
            topSet: null,
            trend: null,
            earlierSameType: 0,
            topSetLiftName: 'Bench',
            topSetMissing: e.key,
            trendMissing: eng.TrendMissing.fewSessions,
          ),
        );
        expect(v.topSetMissing, e.value);
        expect(v.topSetLiftName, 'Bench');
      }
    });

    test('every trend reason maps one to one', () {
      const want = {
        eng.TrendMissing.untyped: SummaryTrendMissing.untyped,
        eng.TrendMissing.fewSessions: SummaryTrendMissing.fewSessions,
        eng.TrendMissing.noVolume: SummaryTrendMissing.noVolume,
      };
      expect(want.length, eng.TrendMissing.values.length);
      for (final e in want.entries) {
        final v = view(
          eng.SessionInsights(
            verdict: 'v',
            verdictEmphasis: null,
            shares: const [],
            rest: null,
            topSet: null,
            trend: null,
            earlierSameType: 1,
            topSetMissing: eng.TopSetMissing.noHistory,
            trendMissing: e.key,
          ),
        );
        expect(v.trendMissing, e.value);
      }
    });

    test('present values map: ms to s, e1RM unit from the catalog', () {
      final v = view(
        const eng.SessionInsights(
          verdict: 'v',
          verdictEmphasis: 'v',
          shares: [eng.MuscleShare(muscleId: 'chest', name: 'Chest', pct: 100)],
          rest: eng.RestStat(avgMs: 94400, count: 14),
          topSet: eng.TopSetVsUsual(
            exerciseId: bench,
            exerciseName: 'Bench',
            e1rmKg: 31.9,
            usualKg: 30.2,
            deltaPct: 5.6,
          ),
          trend: eng.TrendStat(
            volumeDeltaPct: -4,
            restDeltaMs: -8400,
            sessions: 3,
          ),
          earlierSameType: 5,
        ),
      );
      expect(v.rest!.avgS, 94);
      expect(v.rest!.count, 14);
      expect(v.trend!.restDeltaS, -8);
      expect(v.topSet!.unit, LoadUnit.kgEach);
      expect(v.topSetMissing, isNull);
      expect(v.trendMissing, isNull);
    });

    test('the null/missing invariant holds for real engine output', () {
      for (final w in store.workouts()) {
        final i = engine.insightsOrNull(w.uuid)!;
        final s = engine.summaryOrNull(w.uuid)!;
        final v = sessionSummaryViewOf(
          i,
          s,
          type: WorkoutType.push,
          startedAt: DateTime.utc(2026, 11, 1),
          gymName: 'Condo gym',
          weekTypes: const {},
          unitByExercise: const {},
        );
        expect(v.topSet == null, v.topSetMissing != null, reason: w.uuid);
        expect(v.trend == null, v.trendMissing != null, reason: w.uuid);
      }
    });

    test('the view model rejects a card with neither data nor a reason', () {
      expect(
        () => SessionSummaryView(
          type: null,
          startedAt: DateTime.utc(2026, 1, 1),
          gymName: 'g',
          durationS: 1,
          volumeKg: 0,
          setCount: 0,
          weeklyStreak: 0,
          verdict: 'v',
          topSetMissing: null,
          trendMissing: SummaryTrendMissing.untyped,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('week types are as of the session: a later one in the week is out', () {
      // Tue 24 Nov Push (early), Thu 26 Nov Legs (later), same Monday week.
      final early = workout('tue', 2, [set(bench, 1, 60, 10)], type: 'push');
      final later = workout('thu', 0, [set(bench, 1, 60, 10)], type: 'legs');
      final ordered = [early, later];
      final tue = DateTime.utc(2026, 11, 24, 9);
      expect(weekTypesAsOf(ordered, 'tue', tue), {WorkoutType.push});
      expect(weekTypesAsOf(ordered, 'thu', DateTime.utc(2026, 11, 26, 9)), {
        WorkoutType.push,
        WorkoutType.legs,
      });
      // Same timestamp: store order decides (the session and those before it).
      final twin = eng.WorkoutRecord(
        uuid: 'twin',
        gymId: 'g1',
        typeId: 'core',
        startedAtMs: early.startedAtMs,
        tzOffsetMin: 0,
        endedAtMs: early.endedAtMs,
        sets: [set(bench, 1, 60, 10)],
      );
      expect(weekTypesAsOf([early, twin], 'tue', tue), {WorkoutType.push});
      expect(weekTypesAsOf([early, twin], 'twin', tue), {
        WorkoutType.push,
        WorkoutType.core,
      });
    });

    test('week types come from the session\'s own week', () {
      final types = weekTypesOfRecords(
        store.workouts(),
        DateTime.utc(2026, 11, 20),
      );
      expect(types, {WorkoutType.push});
      expect(
        weekTypesOfRecords(store.workouts(), DateTime.utc(2026, 1, 5)),
        isEmpty,
      );
    });
  });

  group('flows', () {
    testWidgets('after a workout the summary shows (flag summary)', (
      tester,
    ) async {
      await pump(tester, PostWorkoutFlow(deps: deps, uuid: 'w1'));
      expect(find.byType(SessionSummaryScreen), findsOneWidget);
      expect(find.byType(PostWorkoutScreen), findsNothing);
      expect(find.text('PUSH, DONE'), findsOneWidget);
    }, skip: skipOff);

    testWidgets('flag off: the post-workout screen is unchanged', (
      tester,
    ) async {
      await pump(tester, PostWorkoutFlow(deps: deps, uuid: 'w1'));
      expect(find.byType(PostWorkoutScreen), findsOneWidget);
      expect(find.byType(SessionSummaryScreen), findsNothing);
    }, skip: skipOn);

    testWidgets('History detail opens the summary for a session older than '
        'the 60 most recent (flag summary)', (tester) async {
      expect(engine.history(limit: 60).any((r) => r.uuid == 'w70'), isFalse);
      await pump(tester, WorkoutDetailFlow(deps: deps, uuid: 'w70'));
      expect(find.byKey(const Key('detail.summary')), findsOneWidget);
      await tester.tap(find.byKey(const Key('detail.summary')));
      await tester.pumpAndSettle();
      expect(find.byType(SessionSummaryScreen), findsOneWidget);
      expect(find.text('PUSH'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(SessionSummaryScreen),
          matching: find.text('BACK'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SessionSummaryScreen), findsNothing);
      expect(find.byType(WorkoutDetailScreen), findsOneWidget);
    }, skip: skipOff);

    testWidgets('flag off: no Summary entry on the detail', (tester) async {
      await pump(tester, WorkoutDetailFlow(deps: deps, uuid: 'w3'));
      expect(find.byKey(const Key('detail.summary')), findsNothing);
    }, skip: skipOn);

    testWidgets('a deleted uuid shows the gone screen', (tester) async {
      engine.deleteWorkout('w5');
      await pump(tester, SessionSummaryFlow(deps: deps, uuid: 'w5'));
      expect(
        find.text('This workout is no longer in your history.'),
        findsOneWidget,
      );
      await pump(tester, SessionSummaryFlow(deps: deps, uuid: 'nope'));
      expect(
        find.text('This workout is no longer in your history.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an earlier session does not show a later one as trained', (
      tester,
    ) async {
      // w3 is 3 days before progressNow (Thu 26 Nov): Mon 23 Nov. w1 (Wed 25
      // Nov) is a later Push in the same week, but make it Legs.
      final handle = tester.ensureSemantics();
      store.upsertWorkout(
        workout('late', 1, [set(bench, 1, 60, 10)], type: 'legs'),
      );
      await pump(tester, SessionSummaryFlow(deps: deps, uuid: 'w3'));
      // Only Push (w3 itself) is trained as of w3; w1, w2 and 'late' are
      // later in the same week.
      expect(
        find.bySemanticsLabel('This week: 1 of 5 types trained'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('SessionSummaryFlow works without the flag (history mode)', (
      tester,
    ) async {
      await pump(tester, SessionSummaryFlow(deps: deps, uuid: 'w70'));
      expect(find.byType(SessionSummaryScreen), findsOneWidget);
    });
  });
}
