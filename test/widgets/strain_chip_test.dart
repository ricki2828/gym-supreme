import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/app/session_strain.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/post_workout_screen.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/session_summary_view.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/strain_chip.dart';

import '../screens/fixtures.dart';
import '../screens/session_summary_fixtures.dart';
import '../screens/summary_fixtures.dart';

SessionStrain strain(double v, {double covered = 0.99}) => SessionStrain(
  id: 'gym-0001-abcd',
  startTs: 1766040000,
  endTs: 1766043600,
  strain: v,
  covered: covered,
  isFinal: true,
  scoredAt: 1766044000,
);

Widget app(Widget w) => MaterialApp(theme: gymAppTheme(), home: w);

SessionSummaryView withStrain(SessionSummaryView v, SessionStrain? s) =>
    SessionSummaryView(
      type: v.type,
      startedAt: v.startedAt,
      gymName: v.gymName,
      durationS: v.durationS,
      volumeKg: v.volumeKg,
      volumeDeltaPct: v.volumeDeltaPct,
      setCount: v.setCount,
      weeklyStreak: v.weeklyStreak,
      weekTypes: v.weekTypes,
      pbs: v.pbs,
      verdict: v.verdict,
      verdictEmphasis: v.verdictEmphasis,
      shares: v.shares,
      otherMuscleIds: v.otherMuscleIds,
      rest: v.rest,
      topSet: v.topSet,
      topSetLiftName: v.topSetLiftName,
      topSetMissing: v.topSetMissing,
      trend: v.trend,
      trendMissing: v.trendMissing,
      earlierSameType: v.earlierSameType,
      mode: v.mode,
      strain: s,
    );

HistoryRowView row({SessionStrain? s}) => HistoryRowView(
  uuid: 'gym-0001-abcd',
  startedAt: DateTime(2026, 11, 24, 7, 5),
  gymName: 'Condo gym',
  type: WorkoutType.push,
  durationS: 2892,
  volumeKg: 7220,
  setCount: 16,
  strain: s,
);

WorkoutDetailView detail({SessionStrain? s, bool waiting = false}) =>
    WorkoutDetailView(
      type: WorkoutType.push,
      startedAt: DateTime(2026, 11, 24, 7, 5),
      gymName: 'Condo gym',
      durationS: 2892,
      volumeKg: 7220,
      lifts: const [],
      strain: s,
      strainWaiting: waiting,
    );

void main() {
  group('StrainChip', () {
    testWidgets('a band-covered value reads 11.4 with the label strain', (
      t,
    ) async {
      await t.pumpWidget(app(Scaffold(body: StrainChip(strain: strain(11.4)))));
      expect(find.text('11.4'), findsOneWidget);
      expect(find.text('strain'), findsOneWidget);
      expect(find.text('~11.4'), findsNothing);
    });

    testWidgets('under 95% covered it reads ~11.4', (t) async {
      await t.pumpWidget(
        app(Scaffold(body: StrainChip(strain: strain(11.4, covered: 0.85)))),
      );
      expect(find.text('~11.4'), findsOneWidget);
      expect(find.text('11.4'), findsNothing);
    });

    testWidgets('waiting note says it is waiting for the band', (t) async {
      await t.pumpWidget(app(const Scaffold(body: StrainWaitingNote())));
      expect(find.text('waiting for band'), findsOneWidget);
    });
  });

  group('opens Health Supreme', () {
    testWidgets('the chip: 48 dp, says so, and calls back', (t) async {
      final h = t.ensureSemantics();
      var taps = 0;
      await t.pumpWidget(
        app(
          Scaffold(
            body: Center(
              child: StrainChip(strain: strain(11.4), onTap: () => taps++),
            ),
          ),
        ),
      );
      final size = t.getSize(find.byType(StrainChip));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(
        find.bySemanticsLabel('Strain 11.4. Opens Health Supreme'),
        findsOneWidget,
      );
      await t.tap(find.byType(StrainChip));
      expect(taps, 1);
      h.dispose();
    });

    testWidgets('post workout passes the tap on', (t) async {
      phone(t);
      t.view.physicalSize = const Size(1081.5, 8000);
      var taps = 0;
      final v = PostWorkoutView(
        type: pushDone.type,
        gymName: pushDone.gymName,
        durationS: pushDone.durationS,
        volumeKg: pushDone.volumeKg,
        setCount: pushDone.setCount,
        musclesLit: pushDone.musclesLit,
        setsPerGroup: pushDone.setsPerGroup,
        weeklyStreak: pushDone.weeklyStreak,
        strain: strain(11.4),
      );
      await t.pumpWidget(
        app(
          PostWorkoutScreen(view: v, onDone: () {}, onOpenStrain: () => taps++),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('11.4'));
      expect(taps, 1);
    });

    testWidgets('session summary: the strain under TIME is the target', (
      t,
    ) async {
      final h = t.ensureSemantics();
      var taps = 0;
      phone(t);
      t.view.physicalSize = const Size(1081.5, 8000);
      await t.pumpWidget(
        app(
          SessionSummaryScreen(
            view: withStrain(fullSummary, strain(11.4)),
            onDone: () {},
            onOpenStrain: () => taps++,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(find.text('strain 11.4')));
      expect(taps, 1);
      await t.tapAt(t.getCenter(find.text('SETS')));
      expect(taps, 1);
      expect(
        t.getSize(find.byKey(const Key('summary.strain.open'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        find.bySemanticsLabel('Strain 11.4. Opens Health Supreme'),
        findsOneWidget,
      );
      h.dispose();
    });
  });

  group('history row', () {
    testWidgets('shows the chip, and says it in the semantics label', (
      t,
    ) async {
      final h = t.ensureSemantics();
      phone(t);
      await t.pumpWidget(
        app(
          Scaffold(
            body: HistoryRowTile(
              row: row(s: strain(11.4)),
              onOpen: (_) {},
            ),
          ),
        ),
      );
      expect(find.text('11.4'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('strain 11.4')), findsOneWidget);
      h.dispose();
    });

    testWidgets('approximate value shows ~ and says about', (t) async {
      final h = t.ensureSemantics();
      phone(t);
      await t.pumpWidget(
        app(
          Scaffold(
            body: HistoryRowTile(
              row: row(s: strain(11.4, covered: 0.9)),
              onOpen: (_) {},
            ),
          ),
        ),
      );
      expect(find.text('~11.4'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('strain about 11.4')),
        findsOneWidget,
      );
      h.dispose();
    });

    testWidgets('no value: nothing about strain, label unchanged', (t) async {
      final h = t.ensureSemantics();
      phone(t);
      await t.pumpWidget(
        app(
          Scaffold(
            body: HistoryRowTile(row: row(), onOpen: (_) {}),
          ),
        ),
      );
      expect(find.byType(StrainChip), findsNothing);
      expect(find.bySemanticsLabel(RegExp('strain')), findsNothing);
      expect(
        find.bySemanticsLabel(
          'Push, Tue 24 Nov, Condo gym, 48 minutes, 16 sets, 7220 kilograms',
        ),
        findsOneWidget,
      );
      h.dispose();
    });
  });

  group('session summary', () {
    Future<void> pumpSummary(WidgetTester t, SessionSummaryView v) async {
      phone(t);
      t.view.physicalSize = const Size(1081.5, 8000);
      await t.pumpWidget(app(SessionSummaryScreen(view: v, onDone: () {})));
      await t.pumpAndSettle();
    }

    testWidgets('strain sits under TIME; still three equal columns', (t) async {
      await pumpSummary(t, withStrain(fullSummary, strain(11.4)));
      expect(find.text('strain 11.4'), findsOneWidget);
      final time = t.getRect(find.text('TIME'));
      final vol = t.getRect(find.text('VOLUME'));
      final sets = t.getRect(find.text('SETS'));
      expect(time.top, vol.top);
      expect(vol.top, sets.top);
      expect(time.left, lessThan(vol.left));
      expect(vol.left, lessThan(sets.left));
      final note = t.getRect(find.text('strain 11.4'));
      expect(note.top, greaterThan(t.getRect(find.text('48:12')).bottom - 1));
      expect(note.left, closeTo(time.left, 1));
      expect(note.right, lessThan(vol.left), reason: 'inside the TIME column');
    });

    testWidgets('approximate reads strain ~11.4', (t) async {
      await pumpSummary(
        t,
        withStrain(fullSummary, strain(11.4, covered: 0.85)),
      );
      expect(find.text('strain ~11.4'), findsOneWidget);
    });

    testWidgets('no value: no strain text, three columns as before', (t) async {
      await pumpSummary(t, withStrain(fullSummary, null));
      expect(find.textContaining('strain'), findsNothing);
      for (final l in ['TIME', 'VOLUME', 'SETS']) {
        expect(find.text(l), findsOneWidget);
      }
    });

    testWidgets('the stats card semantics mention strain', (t) async {
      final h = t.ensureSemantics();
      await pumpSummary(t, withStrain(fullSummary, strain(11.4)));
      expect(find.bySemanticsLabel(RegExp(r'Strain 11\.4')), findsOneWidget);
      h.dispose();
    });
  });

  group('workout detail', () {
    Future<void> pumpDetail(WidgetTester t, WorkoutDetailView v) async {
      phone(t);
      await t.pumpWidget(app(WorkoutDetailScreen(view: v)));
    }

    testWidgets('header shows the value', (t) async {
      await pumpDetail(t, detail(s: strain(11.4)));
      expect(find.text('11.4'), findsOneWidget);
      expect(find.text('waiting for band'), findsNothing);
    });

    testWidgets('waiting for band only when asked', (t) async {
      await pumpDetail(t, detail(waiting: true));
      expect(find.text('waiting for band'), findsOneWidget);
      await pumpDetail(t, detail());
      await t.pump();
      expect(find.text('waiting for band'), findsNothing);
      expect(find.byType(StrainChip), findsNothing);
    });

    testWidgets('a value wins over waiting', (t) async {
      await pumpDetail(t, detail(s: strain(11.4), waiting: true));
      expect(find.text('waiting for band'), findsNothing);
    });
  });

  group('post workout', () {
    testWidgets('shows the value; hidden without one', (t) async {
      phone(t);
      // Tall, so the lazy ListView builds every card.
      t.view.physicalSize = const Size(1081.5, 8000);
      final v = PostWorkoutView(
        type: pushDone.type,
        gymName: pushDone.gymName,
        durationS: pushDone.durationS,
        volumeKg: pushDone.volumeKg,
        setCount: pushDone.setCount,
        musclesLit: pushDone.musclesLit,
        setsPerGroup: pushDone.setsPerGroup,
        weeklyStreak: pushDone.weeklyStreak,
        strain: strain(11.4),
      );
      await t.pumpWidget(app(PostWorkoutScreen(view: v, onDone: () {})));
      expect(find.text('11.4'), findsOneWidget);
      await t.pumpWidget(app(PostWorkoutScreen(view: pushDone, onDone: () {})));
      await t.pump();
      expect(find.byType(StrainChip), findsNothing);
    });
  });
}
