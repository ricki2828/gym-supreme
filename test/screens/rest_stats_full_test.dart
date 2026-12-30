import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart' show BigButton;
import 'package:gym_supreme/widgets/rest_stats_card.dart';
import 'package:gym_supreme/widgets/rest_stats_full.dart';
import 'package:supreme_ui/supreme_ui.dart' show Ledger;

import '../golden/ledger_fixture.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';
import 'rest_stats_fixtures.dart';

/// PLAN | STATS on the rest screen.
class _Host extends StatefulWidget {
  const _Host({this.calls});

  final List<eng.PlanNextFilter>? calls;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool open = false;

  void _set(bool v) => setState(() => open = v);

  @override
  Widget build(BuildContext context) => LiveScreen(
    view: liveView(restLeftS: 75, doneSets: 5, leftSets: 10),
    onReps: (_) {},
    onLoad: (_) {},
    onRestDelta: (_) {},
    onSkipRest: () {},
    onFinish: () {},
    restPlanner: fakePlanner(calls: widget.calls),
    restStats: RestStatsCard(
      stats: statsNormal,
      name: 'Dumbbell bench press',
      unit: LoadUnit.kgEach,
      nowMs: statsNow,
      tzOffsetMin: 0,
      onTap: () => _set(true),
    ),
    restStatsFull: statsFull(statsNormal),
    restStatsOpen: open,
    onRestStatsOpen: _set,
  );
}

RestStatsFull statsFull(
  dynamic stats, {
  String name = 'Dumbbell bench press',
  LoadUnit unit = LoadUnit.kgEach,
}) => RestStatsFull(
  stats: stats,
  name: name,
  unit: unit,
  nowMs: statsNow,
  tzOffsetMin: 0,
);

void main() {
  Future<void> pump(WidgetTester tester) async {
    ledgerPhone(tester);
    await tester.pumpWidget(ledgerWrap(const _Host(), live: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  final full = find.byType(RestStatsFull);
  final card = find.byType(RestStatsCard);

  /// The card is under the next set, below the fold on this phone.
  Future<void> toCard(WidgetTester t) async {
    await t.scrollUntilVisible(
      card,
      150,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('rest.planner')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.ensureVisible(card);
    await t.pumpAndSettle();
  }

  testWidgets('STATS shows the full view, PLAN goes back', (t) async {
    await pump(t);
    expect(full, findsNothing);
    await t.tap(find.byKey(const Key('reststats.stats')));
    await t.pumpAndSettle();
    expect(full, findsOneWidget);
    expect(card, findsNothing);
    expect(find.byKey(const Key('rest.change_set')), findsNothing);
    expect(find.text('SKIP REST'), findsOneWidget);
    expect(find.text('LAST TIME · 10 Dec'), findsOneWidget);
    expect(find.text('HEAVIEST FOR AT LEAST · EACH HAND'), findsOneWidget);
    await t.tap(find.byKey(const Key('reststats.plan')));
    await t.pumpAndSettle();
    expect(full, findsNothing);
    await toCard(t);
    expect(card, findsOneWidget);
  });

  // P1-7: at 1.3x "LAST TIME · 10" ran into "TODAY".
  testWidgets('1.3x: LAST and TODAY keep a gap, SKIP REST its margins', (
    t,
  ) async {
    ledgerPhone(t);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(ledgerWrap(const _Host(), live: true));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('reststats.stats')));
    await t.pumpAndSettle();
    final last = find.text('LAST · 10 Dec', skipOffstage: false);
    final today = find.text('TODAY', skipOffstage: false);
    expect(
      t.getRect(today).left - t.getRect(last).right,
      greaterThanOrEqualTo(12),
    );
    expect(t.getSize(last).height, t.getSize(today).height, reason: 'one line');
    final label = t.getRect(find.text('SKIP REST'));
    final pill = t.getRect(find.byType(BigButton));
    expect(label.left - pill.left, greaterThanOrEqualTo(20));
    expect(pill.right - label.right, greaterThanOrEqualTo(20));
  });

  // P0-3: rows were cut in half by a dock with no edge.
  testWidgets('the dock is solid with a hairline; the last row clears it', (
    t,
  ) async {
    await pump(t);
    final dock = find.byKey(const Key('live.dock'));
    final look = t.widget<DecoratedBox>(dock).decoration as BoxDecoration;
    expect(look.color, Ledger.bg);
    expect(look.border!.top.color, Ledger.divider);
    expect(look.border!.top.width, 1);
    final list = find.byKey(const Key('rest.planner'));
    expect(
      (t.widget<ListView>(list).padding! as EdgeInsets).bottom,
      greaterThanOrEqualTo(24),
    );
    expect(t.getRect(list).bottom, lessThanOrEqualTo(t.getRect(dock).top));
  });

  testWidgets('a tap on the card opens it', (t) async {
    await pump(t);
    await toCard(t);
    await t.tap(find.text('Tap for all stats'));
    await t.pumpAndSettle();
    expect(full, findsOneWidget);
  });

  testWidgets('a swipe moves between the sides', (t) async {
    await pump(t);
    await toCard(t);
    await t.fling(card, const Offset(-250, 0), 1000);
    await t.pumpAndSettle();
    expect(full, findsOneWidget);
    await t.fling(full, const Offset(250, 0), 1000);
    await t.pumpAndSettle();
    expect(full, findsNothing);
  });

  testWidgets('no swipe while the next set is being edited', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('rest.change_set')));
    await t.pumpAndSettle();
    await toCard(t);
    await t.fling(card, const Offset(-250, 0), 1000);
    await t.pumpAndSettle();
    expect(full, findsNothing);
    // The switch itself still works.
    await t.tap(find.byKey(const Key('reststats.stats')));
    await t.pumpAndSettle();
    expect(full, findsOneWidget);
  });

  testWidgets('switching sides does not rebuild the planner', (t) async {
    final calls = <eng.PlanNextFilter>[];
    ledgerPhone(t);
    await t.pumpWidget(ledgerWrap(_Host(calls: calls), live: true));
    await t.pumpAndSettle();
    final reads = calls.length;
    await t.tap(find.byKey(const Key('reststats.stats')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('reststats.plan')));
    await t.pumpAndSettle();
    expect(calls.length, reads);
  });

  testWidgets('the open set editor survives a long scroll', (t) async {
    ledgerPhone(t, height: 500);
    await t.pumpWidget(ledgerWrap(const _Host(), live: true));
    await t.pumpAndSettle();
    final list = find.byKey(const Key('rest.planner'));
    final change = find.byKey(const Key('rest.change_set'));
    // The card is below the fold on a short screen, so not built yet.
    await t.scrollUntilVisible(
      change,
      100,
      scrollable: find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first,
    );
    await t.pumpAndSettle();
    await t.tap(change);
    await t.pumpAndSettle();
    await t.drag(list, const Offset(0, -3000));
    await t.pumpAndSettle();
    await t.drag(list, const Offset(0, 3000));
    await t.pumpAndSettle();
    expect(find.text('Done', skipOffstage: false), findsOneWidget);
  });

  testWidgets('first time and no-estimate lifts', (t) async {
    ledgerPhone(t);
    await t.pumpWidget(
      ledgerWrap(
        Scaffold(body: ListView(children: [statsFull(statsFirst)])),
        live: true,
      ),
    );
    expect(find.text('FIRST TIME'), findsOneWidget);
    expect(find.byKey(const Key('reststats.full.chart')), findsNothing);
    await t.pumpWidget(
      ledgerWrap(
        Scaffold(
          body: ListView(
            children: [
              statsFull(
                statsNoEstimate,
                name: 'Push-up',
                unit: LoadUnit.bodyweight,
              ),
            ],
          ),
        ),
        live: true,
      ),
    );
    expect(find.text('No est. 1RM for this lift.'), findsOneWidget);
    expect(find.text('14 reps'), findsOneWidget);
    expect(find.textContaining('HEAVIEST'), findsNothing);
  });
}
