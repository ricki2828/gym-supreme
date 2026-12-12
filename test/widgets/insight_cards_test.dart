import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/progress_insights.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/widgets/insight_cards.dart';

import '../golden/ledger_fixture.dart';
import '../screens/visual_fixtures.dart';

ProgressView twoGyms() => ProgressView(
  cards: const [
    LiftCard(
      key: 'leg-press@g1',
      name: 'Leg press',
      gymName: 'Condo gym',
      bestKg: 120,
      trend: [100, 120],
    ),
    LiftCard(
      key: 'leg-press@g2',
      name: 'Leg press',
      gymName: 'Hotel gym',
      bestKg: 120,
      trend: [90, 120],
    ),
  ],
  weeks: const [WeekVolume('a', 1000, 2)],
  muscles: const [],
  pbs: const [],
  flagged: const [],
  profile: const Profile(),
  bodyweight: null,
  today: '2026-11-26',
  sessions: 4,
);

void main() {
  testWidgets('one lift at two gyms: two rows, distinct keys, gym named', (
    t,
  ) async {
    ledgerPhone(t, height: 1400);
    await t.pumpWidget(
      ledgerWrap(
        Scaffold(
          body: ListView(
            children: [
              ProgressInsightsSection(insights: insightsOf(twoGyms())),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('insight.mover.leg-press@g1')), findsOneWidget);
    expect(find.byKey(const Key('insight.mover.leg-press@g2')), findsOneWidget);
    expect(find.text('Condo gym'), findsOneWidget);
    expect(find.text('Hotel gym'), findsOneWidget);
  });

  testWidgets('weekly volume and streak are said once on Progress', (t) async {
    ledgerPhone(t, height: 4200);
    await t.pumpWidget(
      ledgerWrap(
        ProgressScreen(
          view: climbingView(),
          onOpenProfile: () {},
          onOpenLift: (_) {},
          onConfirm: (_) {},
          showDashboard: true,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('WEEKLY VOLUME'), findsOneWidget);
    expect(find.text('STREAK'), findsOneWidget);
    expect(find.byKey(const Key('progress.streak')), findsOneWidget);
    expect(find.byKey(const Key('progress.month')), findsOneWidget);
  });
}
