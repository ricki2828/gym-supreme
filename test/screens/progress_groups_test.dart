import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/body_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/widgets/body_map.dart';
import 'package:gym_supreme/widgets/recency.dart';

import 'fixtures.dart' show phone;
import 'progress_fixtures.dart';

/// Stats tidy slice B (card b_dd409e3762a9): Progress grouped Push / Pull /
/// Legs / Core, recency on the rows, the map's taps open a group.
void main() {
  // Days since per muscle: hamstrings has waited longest of the big ones.
  final days = <String, int?>{
    for (final m in progressCatalog.muscles) m.id: 2,
    'hamstrings': 25,
    'calves': null, // small muscle, never: not "longest without"
  };

  Future<void> pump(
    WidgetTester t,
    ProgressView v, {
    Map<String, int?> muscleDays = const {},
    Set<String> noKit = const {},
    MuscleFocus? focus,
    Widget? bodySection,
  }) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        home: ProgressScreen(
          view: v,
          onOpenProfile: () {},
          onOpenLift: (_) {},
          onConfirm: (_) {},
          muscleDays: muscleDays,
          noKit: noKit,
          focus: focus,
          bodySection: bodySection,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
  }

  group('model', () {
    test('lifts and bests carry their first main muscle and group', () {
      final v = view(sixWeeks());
      final b = v.cards.firstWhere((c) => c.key == bench);
      expect(b.muscle, 'chest');
      expect(groupOfMuscle(b.muscle), 'Push');
      final pb = v.pbs.firstWhere((p) => p.key == bench);
      expect(pb.muscle, 'chest');
      expect(pb.atMs, greaterThan(0));
      final sq = v.cards.firstWhere((c) => c.key == squat);
      expect(groupOfMuscle(sq.muscle), 'Legs');
    });

    test('group sets include Core; lanes stay Push / Pull / Legs', () {
      final v = view(sixWeeks());
      expect(v.groupSets.map((l) => l.name), progressGroups);
      expect(v.lanes.map((l) => l.name), ['Push', 'Pull', 'Legs']);
    });

    test('every lift keeps its best: no cap at 12', () {
      final ids = [
        for (final e in progressCatalog.exercises)
          if (e.load != 'bodyweight' && e.load != 'timed') e.id,
      ].take(14).toList();
      expect(ids.length, 14);
      final v = view([
        workout('w', 2, [for (final id in ids) set(id, 1, 40, 5)]),
      ]);
      expect(v.pbs.length, 14);
      expect(v.pbs.every((p) => p.key.isNotEmpty), isTrue);
    });

    test('muscle rows carry their taxonomy id', () {
      final rows = [for (final g in view(sixWeeks()).muscleGroups) ...g.rows];
      expect(rows.every((r) => r.id.isNotEmpty), isTrue);
    });
  });

  testWidgets('one row per lift: no Strength, Top movers or PB lists', (
    t,
  ) async {
    await pump(t, view(sixWeeks()));
    for (final gone in ['STRENGTH', 'PERSONAL BESTS', 'VOLUME HISTORY']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.text('TOP MOVERS · ESTIMATED 1RM'), findsNothing);
    expect(find.text('THIS WEEK · HARD SETS'), findsNothing);
    // No recency known: the first group with a lift is open, the bench in it.
    expect(find.byKey(const Key('progress.group.Push')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('progress.group.Push')),
        matching: find.byKey(const Key('progress.lift.$bench')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('opens on arrival the group of the big muscle waiting longest', (
    t,
  ) async {
    await pump(t, view(sixWeeks()), muscleDays: days);
    await reveal(t, find.byKey(const Key('progress.groupHeader.Core')));
    expect(find.byKey(const Key('progress.group.Legs')), findsOneWidget);
    for (final g in ['Push', 'Pull', 'Core']) {
      expect(find.byKey(Key('progress.group.$g')), findsNothing, reason: g);
    }
  });

  testWidgets('no-kit muscles are not "waiting longest"', (t) async {
    await pump(
      t,
      view(sixWeeks()),
      muscleDays: {...days, 'lats': 9},
      noKit: {'hamstrings'},
    );
    await reveal(t, find.byKey(const Key('progress.groupHeader.Core')));
    expect(find.byKey(const Key('progress.group.Legs')), findsNothing);
    // The next longest with kit here (lats, 9 days) opens instead.
    await reveal(t, find.byKey(const Key('progress.groupHeader.Pull')));
    expect(find.byKey(const Key('progress.group.Pull')), findsOneWidget);
  });

  testWidgets('a focused muscle opens its group and scrolls to its row', (
    t,
  ) async {
    final focus = MuscleFocus();
    addTearDown(focus.dispose);
    await pump(t, view(sixWeeks()), muscleDays: days, focus: focus);
    expect(find.byKey(const Key('progress.group.Core')), findsNothing);
    focus.focus('abs');
    await t.pumpAndSettle();
    final group = find.byKey(const Key('progress.group.Core'));
    expect(group, findsOneWidget);
    final row = find.descendant(of: group, matching: find.text('Abs'));
    expect(row, findsOneWidget);
    // On screen, not just built.
    final r = t.getRect(row);
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.bottom, lessThanOrEqualTo(t.view.physicalSize.height / 2.625));
  });

  testWidgets('an opened group stays open after scrolling away and back', (
    t,
  ) async {
    // A tall card above the groups, so scrolling to the top takes them out of
    // the built range (the list builds lazily).
    await pump(
      t,
      view(sixWeeks()),
      muscleDays: days,
      bodySection: const SizedBox(height: 3000),
    );
    final h = find.byKey(const Key('progress.groupHeader.Pull'));
    await reveal(t, h);
    await t.tap(h);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('progress.group.Pull')), findsOneWidget);
    final pos = t
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    pos.jumpTo(pos.minScrollExtent);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('progress.groups')), findsNothing);
    await reveal(t, h);
    expect(find.byKey(const Key('progress.group.Pull')), findsOneWidget);
  });

  testWidgets('a muscle row says how long ago and its sets, in words', (
    t,
  ) async {
    await pump(
      t,
      view(sixWeeks()),
      muscleDays: {...days, 'abs': null},
      focus: MuscleFocus()..focus('abs'),
    );
    final group = find.byKey(const Key('progress.group.Core'));
    expect(
      find.descendant(
        of: group,
        matching: find.textContaining('Not trained yet'),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(of: group, matching: find.textContaining('hard set')),
      findsWidgets,
    );
  });

  group('body card, recency mode', () {
    List<BodyMuscle> muscles(Map<String, int?> d) => [
      for (final m in progressCatalog.muscles)
        BodyMuscle(
          id: m.id,
          name: m.name,
          days: d[m.id],
          resting: d[m.id] == 0,
        ),
    ];

    Future<void> pumpBody(
      WidgetTester t,
      Map<String, int?> d, {
      Set<String> noKit = const {},
      ValueChanged<String>? onTap,
    }) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BodySection(
                muscles: muscles(d),
                recency: true,
                noKit: noKit,
                onTapMuscle: onTap,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('recency fills, no resting hatch, a key, no muscle list', (
      t,
    ) async {
      await pumpBody(t, {...days, 'chest': 0});
      final map = t.widget<BodyMap>(find.byKey(const Key('body.recencyMap')));
      expect(map.resting, isEmpty);
      expect(map.noKit, isEmpty);
      expect(map.fills['chest'], RecencyColours.recent);
      expect(map.fills['hamstrings'], RecencyColours.month);
      expect(map.fills.containsKey('calves'), isFalse);
      // The map reads its colours out as words (colour is not the only cue).
      expect(map.semanticLabel, contains('Trained 0-3 days ago: chest'));
      expect(find.byType(RecencyLegend), findsOneWidget);
      expect(find.byKey(const Key('body.every')), findsNothing);
      expect(find.text('Longest without: hamstrings, 25 days'), findsOneWidget);
    });

    testWidgets('longest without skips no-kit muscles', (t) async {
      await pumpBody(t, {...days, 'chest': 9}, noKit: {'hamstrings'});
      expect(find.text('Longest without: chest, 9 days'), findsOneWidget);
      expect(find.textContaining('hamstrings'), findsNothing);
    });

    testWidgets('a new lifter gets no "longest without" line', (t) async {
      await pumpBody(t, {for (final m in progressCatalog.muscles) m.id: null});
      expect(find.byKey(const Key('body.longest')), findsNothing);
    });

    testWidgets('a tap on a muscle reports its id', (t) async {
      String? tapped;
      await pumpBody(t, days, onTap: (id) => tapped = id);
      final map = find.byKey(const Key('body.recencyMap'));
      // The left chest pill: (49, 69) in the 250 x 326 viewBox
      // (body_map.dart: chest at x 59-79, y 56-82, front figure dx -20).
      final box = t.getRect(map);
      final k = box.width / 250;
      await t.tapAt(box.topLeft + Offset(49 * k, 69 * k));
      expect(tapped, 'chest');
    });
  });
}
