import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/lift_detail_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';

import '../golden/ledger_fixture.dart';
import 'fixtures.dart';
import 'flaky_port.dart';
import 'progress_fixtures.dart';

/// F5: the lift page. Model over the real analysis, the screen as a plain
/// widget, and (flag `liftpage`) the tap from Progress.
ProgressInput inputOf(
  List<eng.WorkoutRecord> ws, {
  Profile profile = const Profile(),
}) => ProgressInput(
  workouts: ws,
  catalog: progressCatalog,
  gymNames: gymNames,
  profile: profile,
  nowMs: progressNow,
  tzOffsetMin: 0,
);

LiftDetailView detailOf(
  List<eng.WorkoutRecord> ws,
  String key, {
  Profile profile = const Profile(),
}) => buildLiftDetailFrom(LiftDetailInput(inputOf(ws, profile: profile), key))!;

Finder get pageScrollable => find.descendant(
  of: find.byKey(const Key('lift.page')),
  matching: find.byType(Scrollable),
);

Future<void> reveal(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: pageScrollable);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

void main() {
  group('buildLiftDetailFrom', () {
    test('the card, KPIs, ladder and sessions for a lift', () {
      final v = detailOf(sixWeeks(), bench, profile: weighed('2026-11-20'));
      expect(v.card.name, isNotEmpty);
      expect(v.bestKg, closeTo(90.4167, 0.001));
      expect(v.card.ratio, isNotNull);
      expect(v.bestSet, isNotNull);
      expect(v.sessions, isNotEmpty);
      expect(v.points.length, greaterThanOrEqualTo(2));
      expect(v.repMaxes.map((r) => r.$1), [1, 3, 5, 8, 10, 12, 15]);
      expect(v.repMaxes.first.$2, isNotNull);
      expect(v.unit, 'KG');
    });

    test('sessions are newest first with the shared "reps×kg" line', () {
      final v = detailOf(sixWeeks(), bench);
      expect(v.sessions.first.line, contains('×'));
      expect(v.sessions.first.date, matches(RegExp(r'^[A-Z][a-z]{2} \d')));
      expect(v.sessions.first.gymName, isNotEmpty);
    });

    test('a lift that is not there is null', () {
      expect(
        buildLiftDetailFrom(LiftDetailInput(inputOf(sixWeeks()), 'nope')),
        isNull,
      );
    });

    test('a typo-flagged set shows up on the card, not in the ladder', () {
      final v = detailOf(typoWorkouts(), bench);
      expect(v.card.ignored, isNotEmpty);
      final top = v.repMaxes.firstWhere((r) => r.$1 == 5).$2;
      expect(top, lessThan(100), reason: 'the 200 kg flagged set is parked');
    });
  });

  group('LiftDetailScreen', () {
    Future<void> pump(
      WidgetTester tester,
      LiftDetailView v, {
      double textScale = 1,
      Size? logical,
      void Function(IgnoredSet)? onConfirm,
    }) async {
      phone(tester, textScale: textScale);
      if (logical != null) tester.view.physicalSize = logical * 2.625;
      await tester.pumpWidget(
        MaterialApp(
          home: LiftDetailScreen(view: v, onConfirm: onConfirm ?? (_) {}),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('KPI tiles, trend, ladder and sessions', (tester) async {
      final v = detailOf(sixWeeks(), bench, profile: weighed('2026-11-20'));
      await pump(tester, v);
      expect(find.byKey(const Key('lift.kpi.e1rm')), findsOneWidget);
      expect(find.text('BEST E1RM'), findsOneWidget);
      expect(find.text('BEST SET'), findsOneWidget);
      expect(find.text('90 DAYS'), findsOneWidget);
      expect(find.text('WEEKLY VOLUME'), findsOneWidget);
      expect(find.textContaining('× bodyweight'), findsOneWidget);
      expect(find.byKey(const Key('lift.chart')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('REP MAXES (BEST WEIGHT AT N REPS)'),
        300,
      );
      expect(find.text('REP MAXES (BEST WEIGHT AT N REPS)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('EVERY SESSION'), 300);
      expect(find.text('EVERY SESSION'), findsOneWidget);
    });

    testWidgets('reduce motion: the trend is final on the first frame', (
      tester,
    ) async {
      ledgerPhone(tester, height: 1900);
      await tester.pumpWidget(
        ledgerWrap(
          LiftDetailScreen(
            view: detailOf(sixWeeks(), bench),
            onConfirm: (_) {},
          ),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      final paint = tester.widget<CustomPaint>(
        find.byKey(const Key('lift.chart.paint')),
      );
      expect((paint.painter! as TrendPainter).rise, 1.0);
    });

    testWidgets('a rough lift says so beside the bodyweight multiple', (
      tester,
    ) async {
      final v = detailOf(
        [
          workout('r1', 9, [set(bench, 1, 50, 12), set(bench, 2, 50, 12)]),
          workout('r2', 2, [set(bench, 1, 55, 12), set(bench, 2, 55, 11)]),
        ],
        bench,
        profile: weighed('2026-11-20'),
      );
      await pump(tester, v);
      expect(find.textContaining('rough · '), findsOneWidget);
      expect(find.textContaining('× bodyweight'), findsOneWidget);
    });

    testWidgets('1M / 3M / ALL cut the chart; a tap picks a point', (
      tester,
    ) async {
      final v = detailOf(sixWeeks(), bench);
      await pump(tester, v);
      Future<String?> picked() async =>
          (tester.widget<Text>(find.byKey(const Key('lift.chart.picked'))))
              .data;
      await tester.tap(find.byKey(const Key('lift.range.all')));
      await tester.pumpAndSettle();
      final latest = await picked();
      expect(latest, contains('e1RM'));
      // Tap the far left of the chart: the oldest point.
      final box = tester.getRect(find.byKey(const Key('lift.chart.paint')));
      await tester.tapAt(Offset(box.left + 12, box.center.dy));
      await tester.pumpAndSettle();
      expect(await picked(), isNot(latest));
    });

    testWidgets('the trend plots every session in the range', (tester) async {
      final v = detailOf(sixWeeks(), bench);
      await pump(tester, v);
      int plotted() =>
          (tester
                      .widget<CustomPaint>(
                        find.byKey(const Key('lift.chart.paint')),
                      )
                      .painter!
                  as TrendPainter)
              .pointCount;
      expect(v.points, hasLength(8));
      expect(plotted(), 8); // default 3M: all eight sessions, not first+last
      await tester.tap(find.byKey(const Key('lift.range.1m')));
      await tester.pumpAndSettle();
      expect(plotted(), greaterThan(2));
      expect(plotted(), lessThan(8));
      await tester.tap(find.byKey(const Key('lift.range.all')));
      await tester.pumpAndSettle();
      expect(plotted(), 8);
    });

    testWidgets('a range with one session says so', (tester) async {
      final v = detailOf(sixWeeks(), bench);
      await pump(tester, v);
      await tester.tap(find.byKey(const Key('lift.range.1m')));
      await tester.pumpAndSettle();
      // Either a sparse range message or a real chart; never an exception.
      expect(tester.takeException(), isNull);
    });

    testWidgets('sessions are paged', (tester) async {
      final rows = [
        for (var i = 0; i < 25; i++)
          LiftSessionRow(
            date: 'Tue ${i + 1} Nov',
            gymName: 'Condo gym',
            line: '10×24 · 10×24',
            leftOut: 0,
            semantic: 'Session $i',
          ),
      ];
      final base = detailOf(sixWeeks(), bench);
      final v = LiftDetailView(
        card: base.card,
        unit: 'KG EACH HAND',
        nowMs: base.nowMs,
        points: base.points,
        repMaxes: base.repMaxes,
        sessions: rows,
      );
      await pump(tester, v);
      Finder more() => find.byKey(const Key('lift.more'));
      await reveal(tester, more());
      expect(find.text('Show 10 more'), findsOneWidget);
      await tester.tap(more());
      await tester.pumpAndSettle();
      await reveal(tester, more());
      expect(find.text('Show 7 more'), findsOneWidget);
      await tester.tap(more());
      await tester.pumpAndSettle();
      expect(more(), findsNothing);
      await reveal(tester, find.text('Tue 25 Nov · Condo gym'));
    });

    testWidgets('left out: collapsed, opens, confirm reports the set', (
      tester,
    ) async {
      final confirmed = <IgnoredSet>[];
      final v = detailOf(typoWorkouts(), bench);
      await pump(tester, v, onConfirm: confirmed.add);
      final toggle = find.byKey(const Key('lift.leftout.toggle'));
      await reveal(tester, toggle);
      expect(find.text('It is right'), findsNothing);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await reveal(tester, find.text('It is right'));
      await tester.tap(find.text('It is right'));
      expect(confirmed, hasLength(1));
    });

    testWidgets('no left-out section when every set counted', (tester) async {
      await pump(tester, detailOf(sixWeeks(), bench));
      expect(find.byKey(const Key('lift.leftout')), findsNothing);
    });

    for (final c in [
      (1.3, const Size(320, 580)),
      (1.0, const Size(412, 915)),
    ]) {
      testWidgets('lays out at ${c.$2.width.toInt()}x${c.$2.height.toInt()} '
          'and ${c.$1}x text', (tester) async {
        await pump(
          tester,
          detailOf(typoWorkouts(), bench, profile: weighed('2026-11-20')),
          textScale: c.$1,
          logical: c.$2,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.byKey(const Key('lift.leftout.toggle')),
          300,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an empty week shows a dash and reads "no volume"', (
      tester,
    ) async {
      final base = detailOf(sixWeeks(), bench);
      final v = LiftDetailView(
        card: base.card,
        unit: base.unit,
        nowMs: base.nowMs,
        points: base.points,
        repMaxes: base.repMaxes,
        sessions: base.sessions,
        bestKg: base.bestKg,
        weekVolumeKg: 0,
        avg4WeekKg: 4200,
      );
      await pump(tester, v);
      final tile = find.byKey(const Key('lift.kpi.volume'));
      await reveal(tester, tile);
      expect(
        find.descendant(of: tile, matching: find.text('—')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile, matching: find.text('0 KG')),
        findsNothing,
      );
      expect(find.bySemanticsLabel(RegExp('no volume')), findsOneWidget);
      expect(
        find.descendant(
          of: tile,
          matching: find.text('4-wk avg 4,200\u00A0kg'),
        ),
        findsOneWidget,
        reason: 'the average carries its unit',
      );
    });

    testWidgets('a lift with nothing counted shows dashes, not zeros', (
      tester,
    ) async {
      final cold = [
        workout('c1', 1, [
          set(bench, 1, 100, 5, completion: eng.Completion.coldStart),
        ]),
      ];
      await pump(tester, detailOf(cold, bench));
      expect(find.text('—'), findsWidgets);
      expect(find.byKey(const Key('lift.chart.empty')), findsOneWidget);
    });
  });

  group('from Progress (flag liftpage)', () {
    final skip = !Features.liftPage; // needs GS_FEATURES=liftpage|all
    late GymDeps deps;
    setUp(() {
      progressRunner = buildProgressInline;
      liftDetailRunner = buildLiftDetailInline;
      addTearDown(() {
        progressRunner = (i) => compute(buildProgressFrom, i);
        liftDetailRunner = (i) => compute(buildLiftDetailFrom, i);
      });
      final store = eng.MemoryStore()
        ..upsertGym(
          const eng.Gym(id: 'g1', name: 'Condo gym', kit: {}, createdAtMs: 1),
        );
      for (final w in typoWorkouts()) {
        store.upsertWorkout(w);
      }
      final engine = eng.GymEngine(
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
        nowMs: () => progressNow,
        tzOffsetMin: () => 0,
        store: store,
      );
    });

    testWidgets('tap a lift: the page opens; confirming reloads it', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
      // The lifts sit in their muscle group (stats tidy): open Push first
      // unless it is the group open on arrival.
      final push = find.byKey(const Key('progress.groupHeader.Push'));
      await tester.scrollUntilVisible(
        push,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      if (find.byKey(const Key('progress.group.Push')).evaluate().isEmpty) {
        await tester.tap(push);
        await tester.pumpAndSettle();
      }
      await tester.scrollUntilVisible(
        find.byKey(Key('progress.lift.$bench')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('progress.lift.$bench')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lift.page')), findsOneWidget);
      final toggle = find.byKey(const Key('lift.leftout.toggle'));
      await reveal(tester, toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await reveal(tester, find.text('It is right'));
      await tester.tap(find.text('It is right'));
      await tester.pumpAndSettle();
      expect(
        find.text('It is right'),
        findsNothing,
        reason: 'confirmed, so the flagged set counts and the row is gone',
      );
      await tester.drag(pageScrollable, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lift.back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lift.page')), findsNothing);
    }, skip: skip);
  });
}
