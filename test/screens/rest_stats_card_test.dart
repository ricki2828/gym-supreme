import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/view_models.dart';

import '../golden/ledger_fixture.dart';
import 'rest_stats_fixtures.dart';

void main() {
  testWidgets('no last session here: no "last time" line', (t) async {
    ledgerPhone(t);
    await t.pumpWidget(
      ledgerWrap(
        Scaffold(
          body: statsCard(
            eng.RestStats(
              exerciseId: 'db-bench',
              points: statsNormal.points,
              seenBefore: true,
              todaySets: statsNormal.todaySets,
            ),
          ),
        ),
        live: true,
      ),
    );
    expect(find.textContaining('last time'), findsNothing);
    expect(find.textContaining('Set 2: '), findsOneWidget);
  });

  Future<void> pump(
    WidgetTester tester,
    Widget card, {
    double textScale = 1,
  }) async {
    ledgerPhone(tester, textScale: textScale);
    await tester.pumpWidget(
      ledgerWrap(Scaffold(body: ListView(children: [card])), live: true),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('trend, change since the first point and set vs last', (t) async {
    await pump(t, statsCard(statsNormal));
    expect(find.text('EST. 1RM PER SESSION · EACH HAND'), findsOneWidget);
    expect(find.text('29.3'), findsOneWidget);
    expect(find.textContaining('10% since 26 Nov'), findsOneWidget);
    expect(
      find.textContaining('Set 2: 10×22 kg · last time 9×22 kg (+1 rep)'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('reststats.chart')), findsOneWidget);
    expect(find.text('NEW BEST EST. 1RM'), findsNothing);
  });

  testWidgets('a new best says so, with the value it beat', (t) async {
    await pump(t, statsCard(statsBest));
    expect(find.text('NEW BEST EST. 1RM'), findsOneWidget);
    expect(find.text('31.2'), findsOneWidget);
    expect(find.textContaining('was 29.3 kg'), findsOneWidget);
    expect(find.textContaining('(+2 kg)'), findsOneWidget);
  });

  testWidgets('first time: no chart, says when a trend starts', (t) async {
    await pump(t, statsCard(statsFirst));
    expect(find.text('DUMBBELL BENCH PRESS · FIRST TIME'), findsOneWidget);
    expect(find.text('Today: 10×20 kg each hand.'), findsOneWidget);
    expect(
      find.text('A trend starts after your 2nd session of this lift.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('reststats.chart')), findsNothing);
  });

  testWidgets('no est. 1RM: reps against last time only', (t) async {
    await pump(
      t,
      statsCard(statsNoEstimate, name: 'Push-up', unit: LoadUnit.bodyweight),
    );
    expect(
      find.textContaining('Set 1: 14 reps · last time 12 reps (+2 reps)'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('reststats.chart')), findsNothing);
  });

  testWidgets('the same card again does not repaint the chart', (t) async {
    await pump(t, statsCard(statsNormal));
    CustomPainter painter() => t
        .widget<CustomPaint>(find.byKey(const Key('reststats.chart')))
        .painter!;
    final before = painter();
    await pump(t, statsCard(statsNormal));
    expect(painter().shouldRepaint(before), isFalse);
  });

  testWidgets('1.3x text: the headline is not shrunk away', (t) async {
    await pump(t, statsCard(statsBest), textScale: 1.3);
    expect(t.getSize(find.text('31.2')).height, greaterThan(36));
  });

  testWidgets('after an exercise change the card names its lift', (t) async {
    await pump(t, statsCard(statsBest, named: true));
    expect(find.text('DUMBBELL BENCH PRESS'), findsOneWidget);
    expect(find.text('was 29.3 kg each hand'), findsOneWidget);
  });

  testWidgets('sets pair by their number, not their count', (t) async {
    await pump(
      t,
      statsCard(
        const eng.RestStats(
          exerciseId: 'db-bench',
          seenBefore: true,
          todaySets: [eng.RestSet(reps: 9, loadG: 22000, no: 2)],
          lastSets: [
            eng.RestSet(reps: 10, loadG: 22000, no: 1),
            eng.RestSet(reps: 8, loadG: 22000, no: 2),
          ],
        ),
      ),
    );
    expect(
      find.textContaining('Set 2: 9×22 kg · last time 8×22 kg (+1 rep)'),
      findsOneWidget,
    );
  });

  testWidgets('done elsewhere before is not a first time', (t) async {
    await pump(
      t,
      statsCard(
        const eng.RestStats(
          exerciseId: 'push-up',
          seenBefore: true,
          todaySets: [eng.RestSet(reps: 14)],
        ),
        name: 'Push-up',
        unit: LoadUnit.bodyweight,
      ),
    );
    expect(find.textContaining('FIRST TIME'), findsNothing);
  });
}
