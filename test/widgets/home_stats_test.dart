import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/widgets/home_stats.dart';

import '../screens/progress_fixtures.dart';

/// Stats tidy C (card b_dd409e3762a9 D2): Home's stats line and recency card.
void main() {
  group('bests this week (progressNow is Thursday 26 Nov, UTC)', () {
    test('a best on Monday counts; one on the Sunday before does not', () {
      final mon = view([
        workout('a', 10, [set(bench, 1, 60, 5)]),
        workout('b', 3, [set(bench, 1, 70, 5)]), // Mon 23 Nov: new best
      ]);
      expect(mon.bestsThisWeek, 1);
      final sun = view([
        workout('a', 10, [set(bench, 1, 60, 5)]),
        workout('b', 4, [set(bench, 1, 70, 5)]), // Sun 22 Nov
      ]);
      expect(sun.bestsThisWeek, 0);
    });

    test('a lift\'s first-ever set is not a best (a new lifter: 0)', () {
      final v = view([
        workout('a', 1, [set(bench, 1, 60, 5), set(squat, 1, 80, 5)]),
      ]);
      expect(v.pbs, isNotEmpty);
      expect(v.bestsThisWeek, 0);
    });

    test('a lighter set this week is not a best', () {
      final v = view([
        workout('a', 10, [set(bench, 1, 80, 5)]),
        workout('b', 1, [set(bench, 1, 60, 5)]),
      ]);
      expect(v.bestsThisWeek, 0);
    });

    test(
      'the week is the phone\'s: a set late Sunday UTC is Monday at +13',
      () {
        // 22 Nov 23:00 UTC = 23 Nov 12:00 in NZ (+13 h, 780 min).
        final late = DateTime.utc(2026, 11, 22, 23).millisecondsSinceEpoch;
        final v = buildProgress(
          workouts: [
            workout('a', 10, [set(bench, 1, 60, 5)]),
            eng.WorkoutRecord(
              uuid: 'b',
              gymId: 'g1',
              startedAtMs: late,
              tzOffsetMin: 780,
              endedAtMs: late + 3600000,
              sets: [set(bench, 1, 70, 5)],
            ),
          ],
          catalog: progressCatalog,
          gymNames: gymNames,
          profile: const Profile(),
          nowMs: progressNow,
          tzOffsetMin: 780,
        );
        expect(v.bestsThisWeek, 1);
      },
    );
  });

  test('a load that lands after Today is gone is dropped, no throw', () async {
    final c = HomeStatsCache();
    final done = Completer<ProgressView>();
    c.ensure(1, () => done.future);
    c.dispose();
    done.complete(view(const []));
    await Future<void>.delayed(Duration.zero);
  });

  group('strip', () {
    test('nothing before there is history', () {
      expect(HomeStatStrip.partsOf(view(const [])), isEmpty);
    });

    test('sessions always; streak and bests only when real', () {
      final parts = HomeStatStrip.partsOf(view(sixWeeks()));
      expect(parts.first, endsWith('this week'));
      expect(parts.where((p) => p.contains('best')), isEmpty);
    });

    testWidgets('draws nothing until the view is loaded', (t) async {
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: HomeStatStrip(view: null))),
      );
      expect(find.byKey(const Key('today.stats')), findsNothing);
    });
  });

  group('recency card', () {
    const names = {
      'hamstrings': 'Hamstrings',
      'chest': 'Chest',
      'calves': 'Calves',
    };

    Future<void> pump(
      WidgetTester t,
      Map<String, int?> days, {
      ValueChanged<String>? onOpen,
      Set<String> noKit = const {},
    }) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeRecencyCard(
            days: days,
            names: names,
            noKit: noKit,
            onOpenMuscle: onOpen,
          ),
        ),
      ),
    );

    testWidgets('a new lifter gets no card', (t) async {
      await pump(t, {'chest': null, 'hamstrings': null});
      expect(find.byKey(const Key('today.recency')), findsNothing);
    });

    testWidgets('names the big muscle waiting longest; tap opens it', (
      t,
    ) async {
      String? opened;
      await pump(t, {
        'chest': 2,
        'hamstrings': 12,
        'calves': null,
      }, onOpen: (id) => opened = id);
      expect(find.text('Longest without: hamstrings, 12 days'), findsOneWidget);
      final label = t
          .widget<Semantics>(
            find
                .ancestor(
                  of: find.byKey(const Key('today.recency')),
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .label!;
      expect(label, contains('Trained 0-3 days ago: chest.'));
      await t.tap(find.byKey(const Key('today.longest')));
      expect(opened, 'hamstrings');
    });

    String labelOf(WidgetTester t) =>
        t.getSemantics(find.byKey(const Key('today.recency'))).label;

    testWidgets('one day and today read as words', (t) async {
      await pump(t, {'chest': 0, 'hamstrings': 1});
      expect(find.text('Longest without: hamstrings, 1 day'), findsOneWidget);
      await pump(t, {'chest': 0, 'hamstrings': 0});
      expect(find.textContaining('trained today'), findsOneWidget);
    });

    testWidgets('only small muscles trained: no button, no tap target', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      String? opened;
      await pump(t, {'calves': 3}, onOpen: (id) => opened = id);
      expect(find.byKey(const Key('today.recency')), findsOneWidget);
      final node = t.getSemantics(find.byKey(const Key('today.recency')));
      expect(node.label, isNot(contains('Opens Progress')));
      expect(node.flagsCollection.isButton, isFalse);
      await t.tap(find.byKey(const Key('today.recency')));
      expect(opened, isNull);
      handle.dispose();
    });

    testWidgets('the label has no doubled full stops', (t) async {
      final handle = t.ensureSemantics();
      await pump(t, {
        'chest': 2,
        'hamstrings': 12,
        'calves': null,
      }, onOpen: (_) {});
      expect(labelOf(t), isNot(contains('..')));
      expect(labelOf(t), contains('Opens Progress'));
      handle.dispose();
    });

    testWidgets('skips muscles with no kit here', (t) async {
      await pump(t, {'chest': 2, 'hamstrings': 12}, noKit: {'hamstrings'});
      expect(find.text('Longest without: chest, 2 days'), findsOneWidget);
    });
  });
}
