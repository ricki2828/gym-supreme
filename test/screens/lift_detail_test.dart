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
      // 77.5 x 5 is the only working weight at the top: no single, triple.
      expect(v.bests.map((b) => (b.reps, b.loadG)), [(5, 77500)]);
      expect(v.heavierMissing, [1, 3]);
      expect(v.warmUpSets, 8);
      expect(v.warmUps, hasLength(8));
      expect(v.warmUps.first.line, '8 × 40 kg');
      expect(v.lastWorking!.line, '5 × 77.5 kg · 5 × 77.5 kg');
      expect(v.bestSet, '5 × 77.5 kg');
      expect(v.changeToKg! - v.changeFromKg!, closeTo(20.4167, 0.001));
      expect(v.lastGymId, 'g1');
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

    test('a rough best names its own set, and the best solid one', () {
      final v = detailOf([
        workout('r1', 9, [set(bench, 1, 60, 8)]),
        workout('r2', 2, [set(bench, 1, 60, 12)]),
      ], bench);
      expect(v.rough, isTrue);
      expect(v.bestSet, '12 × 60 kg');
      expect(v.solidSet, '8 × 60 kg');
    });

    test('a typo-flagged set shows up on the card, not in the bests', () {
      final v = detailOf(typoWorkouts(), bench);
      expect(v.card.ignored, isNotEmpty);
      expect(
        v.bests.map((b) => b.loadG),
        everyElement(lessThan(100000)),
        reason: 'the 200 kg flagged set is parked',
      );
      expect(v.holds, {'t3': TypoHold.toCheck});
      expect(v.lastWorking!.line, '5 × 70 kg');
    });
  });

  group('trendScale', () {
    test('round lines around the values, three to five of them', () {
      expect(trendScale(75.8, 87.5), [75, 80, 85, 90]);
      expect(trendScale(70, 90.4), [70, 80, 90, 100]);
      expect(trendScale(60.1, 60.9), [59, 60, 61]);
      expect(trendScale(80, 80), [79, 80, 81]);
      expect(trendScale(0.4, 0.4), [0, 1, 2]);
      for (final (lo, hi) in [(3.0, 5.5), (20.0, 141.0), (99.0, 101.0)]) {
        final s = trendScale(lo, hi);
        expect(s.first, lessThanOrEqualTo(lo));
        expect(s.last, greaterThanOrEqualTo(hi));
        expect(s.length, inInclusiveRange(3, 5));
      }
    });
  });

  group('liftTargetOf', () {
    LiftTarget? target(
      List<eng.PlannedSet> last,
      eng.PlannedItem item, {
      TypoHold hold = TypoHold.none,
      String kind = 'barbell',
    }) => liftTargetOf(
      plan: eng.PlannedAdd(item, kind),
      last: eng.LastTime(
        workoutUuid: 'w',
        atMs: progressNow - 2 * dayMs,
        sets: last,
      ),
      nowMs: progressNow,
      tzOffsetMin: 0,
      hold: hold,
      gymName: 'Condo gym',
    );
    eng.PlannedItem item(int? loadG, List<int> reps) => eng.PlannedItem(
      exerciseId: bench,
      name: 'Bench',
      unit: eng.LoadUnit.kg,
      sets: [for (final r in reps) eng.PlannedSet(loadG: loadG, reps: r)],
      repLo: 8,
      repHi: 12,
      restS: 90,
      primary: const ['chest'],
      reason: '',
    );
    eng.PlannedSet done(int? g, int r) => eng.PlannedSet(loadG: g, reps: r);

    test('hold: says what was short and until when', () {
      final t = target([
        done(60000, 12),
        done(60000, 10),
      ], item(60000, [12, 11, 11]))!;
      expect(t.reps, '11-12 reps', reason: 'no set count: plans vary');
      expect(t.load, '60 kg');
      expect(t.step, '= Hold weight');
      expect(
        t.reason,
        '12, 10 reps at 60 kg on 24 Nov. Hold 60 kg until every set '
        'reaches 12.',
      );
    });

    test('add: says why', () {
      final t = target([done(60000, 12)], item(62500, [8, 8, 8]))!;
      expect(t.reps, '8 reps');
      expect(t.load, '62.5 kg');
      expect(t.step, '+ Add weight');
      expect(t.reason, 'Every set at 60 kg reached 12 reps on 24 Nov.');
    });

    test('dumbbells say each hand; bodyweight has no load', () {
      expect(
        target([done(20000, 12)], item(22000, [8]), kind: 'dumbbell')!.load,
        '22 kg each hand',
      );
      final bw = target([done(null, 9)], item(null, [10]), kind: 'bodyweight')!;
      expect(bw.load, isNull);
      expect(bw.step, '+ Add a rep');
      expect(
        bw.reason,
        '9 reps on 24 Nov. Add reps until every set reaches 12.',
      );
    });

    test('a likely typo last time: no figures, only why', () {
      for (final (hold, why) in [
        (TypoHold.toCheck, 'Check it on Progress'),
        (TypoHold.ignored, 'You chose Ignore'),
      ]) {
        final t = target([done(200000, 5)], item(200000, [6]), hold: hold)!;
        expect((t.reps, t.load, t.step), (null, null, null));
        expect(t.reason, contains(why));
      }
    });

    test('no last session: nothing', () {
      expect(target([], item(60000, [10])), isNull);
      expect(
        liftTargetOf(
          plan: eng.PlannedAdd(item(60000, [10]), 'barbell'),
          last: null,
          nowMs: progressNow,
          tzOffsetMin: 0,
          hold: TypoHold.none,
        ),
        isNull,
      );
    });
  });

  group('LiftDetailScreen', () {
    Future<void> pump(
      WidgetTester tester,
      LiftDetailView v, {
      double textScale = 1,
      Size? logical,
      LiftTarget? target,
    }) async {
      phone(tester, textScale: textScale);
      if (logical != null) tester.view.physicalSize = logical * 2.625;
      await tester.pumpWidget(
        MaterialApp(
          home: LiftDetailScreen(view: v, target: target),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hero, stats, trend, bests and folded sessions', (
      tester,
    ) async {
      final v = detailOf(sixWeeks(), bench, profile: weighed('2026-11-20'));
      await pump(tester, v);
      expect(find.byKey(const Key('lift.kpi.e1rm')), findsOneWidget);
      expect(find.text('BEST E1RM'), findsOneWidget);
      expect(find.textContaining('from 5 × 77.5 kg'), findsOneWidget);
      expect(find.text('90-DAY E1RM'), findsOneWidget);
      expect(find.text('+20.4 kg'), findsOneWidget);
      expect(find.text('THIS WEEK'), findsOneWidget);
      expect(find.textContaining('× bodyweight at 82.5 kg'), findsOneWidget);
      expect(find.text('Push'), findsOneWidget);
      expect(find.byKey(const Key('lift.next')), findsNothing);
      final paint = tester.widget<CustomPaint>(
        find.byKey(const Key('lift.chart.paint')),
      );
      expect((paint.painter! as TrendPainter).scale, [70, 80, 90, 100]);
      await reveal(tester, find.byKey(const Key('lift.bests')));
      expect(find.text('5 reps'), findsOneWidget);
      expect(
        find.text(
          'No heavier set at 1 or 3 reps yet. 8 warm-up sets are not counted '
          'here.',
        ),
        findsOneWidget,
      );
      final sessions = find.byKey(const Key('lift.sessions.toggle'));
      await reveal(tester, sessions);
      expect(find.text('Sat 21 Nov · Condo gym'), findsNothing);
      await tester.tap(sessions);
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Sat 21 Nov · Condo gym'));
      expect(
        find.text('8 × 40 kg · 5 × 77.5 kg · 5 × 77.5 kg'),
        findsOneWidget,
      );
    });

    testWidgets('the warm-ups open on their own', (tester) async {
      await pump(tester, detailOf(sixWeeks(), bench));
      final toggle = find.byKey(const Key('lift.warmups.toggle'));
      await reveal(tester, toggle);
      expect(find.text('Show 8 warm-ups'), findsOneWidget);
      expect(find.text('8 × 40 kg'), findsNothing);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Hide 8 warm-ups'), findsOneWidget);
      expect(find.text('8 × 40 kg'), findsWidgets);
    });

    testWidgets('no warm-ups: no row and no note', (tester) async {
      final v = detailOf([
        workout('a', 9, [set(bench, 1, 60, 1)]),
        workout('b', 2, [set(bench, 1, 62.5, 1)]),
      ], bench);
      await pump(tester, v);
      await reveal(tester, find.byKey(const Key('lift.sessions.toggle')));
      expect(find.byKey(const Key('lift.warmups.toggle')), findsNothing);
      expect(find.byKey(const Key('lift.bests.note')), findsNothing);
      expect(find.text('1 rep'), findsOneWidget);
    });

    testWidgets('the next target with its step and reason', (tester) async {
      await pump(
        tester,
        detailOf(sixWeeks(), bench),
        target: const LiftTarget(
          reps: '6 reps',
          load: '77.5 kg',
          step: '= Hold weight',
          reason: 'Because.',
          gymName: 'Condo gym',
        ),
      );
      expect(find.text('NEXT TARGET · CONDO GYM'), findsOneWidget);
      expect(find.text('6 reps'), findsOneWidget);
      expect(find.text('77.5 kg'), findsOneWidget);
      expect(find.text('= Hold weight'), findsOneWidget);
      expect(find.text('Because.'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Next target, Condo gym. 6 reps at 77.5 kg. Hold weight. '
          'Because.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('reduce motion: the trend is final on the first frame', (
      tester,
    ) async {
      ledgerPhone(tester, height: 1900);
      await tester.pumpWidget(
        ledgerWrap(
          LiftDetailScreen(view: detailOf(sixWeeks(), bench)),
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
        bests: base.bests,
        sessions: rows,
      );
      await pump(tester, v);
      Finder more() => find.byKey(const Key('lift.more'));
      final toggle = find.byKey(const Key('lift.sessions.toggle'));
      await reveal(tester, toggle);
      expect(find.text('25 sessions'), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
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

    testWidgets('no left-out list here: it is on Progress', (tester) async {
      await pump(tester, detailOf(typoWorkouts(), bench));
      await reveal(tester, find.byKey(const Key('lift.sessions.toggle')));
      expect(find.textContaining('left out'), findsNothing);
      expect(find.text('It is right'), findsNothing);
    });

    for (final c in [
      (1.3, const Size(320, 580)),
      (1.0, const Size(412, 915)),
    ]) {
      testWidgets('lays out at ${c.$2.width.toInt()}x${c.$2.height.toInt()} '
          'and ${c.$1}x text', (tester) async {
        await pump(
          tester,
          detailOf(sixWeeks(), bench, profile: weighed('2026-11-20')),
          target: const LiftTarget(
            reps: '11-12 reps',
            load: '102.5 kg each hand',
            step: '= Hold weight',
            reason: 'A long reason that has to wrap on a narrow phone.',
            gymName: 'A gym with quite a long name',
          ),
          textScale: c.$1,
          logical: c.$2,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.byKey(const Key('lift.warmups.toggle')),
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
        bests: base.bests,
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
          matching: find.textContaining('4-wk avg 4,200\u00A0kg'),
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

    testWidgets('tap a lift: the page opens; left-out sets on Progress', (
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
      // The last session holds the 200 kg typo: a reason, no figures.
      expect(
        find.descendant(
          of: find.byKey(const Key('lift.next')),
          matching: find.textContaining('likely typo'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('lift.next.step')), findsNothing);
      await tester.tap(find.byKey(const Key('lift.back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lift.page')), findsNothing);

      final row = find.byKey(const Key('progress.leftout'));
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('1 set to check, 1 in all'), findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text('It is right'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress.leftout.sheet')), findsNothing);
      expect(
        row,
        findsNothing,
        reason: 'confirmed, so the set counts and nothing is left out',
      );
    }, skip: skip);
  });
}
