import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';

/// D1: a dumbbell weight is per hand, said in words (never "ea").
void main() {
  Future<void> pump(
    WidgetTester tester,
    LiveView v, {
    bool zones = false,
  }) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveScreen(view: v, onDone: () {}, zones: zones),
      ),
    );
  }

  testWidgets('dumbbell set: EACH HAND tag and the both-hands total', (
    tester,
  ) async {
    await pump(tester, liveView());
    expect(find.text('EACH HAND'), findsOneWidget);
    expect(
      find.text('Weight of one dumbbell · 44 kg both hands together'),
      findsOneWidget,
    );
    expect(find.text('10 × 22 kg each hand, as planned'), findsOneWidget);
  });

  testWidgets('dumbbell set, zones: tag and total too', (tester) async {
    await pump(tester, liveView(), zones: true);
    expect(find.text('EACH HAND'), findsOneWidget);
    expect(find.byKey(const Key('live.both_hands')), findsOneWidget);
  });

  testWidgets('barbell and bodyweight sets have no tag', (tester) async {
    await pump(tester, liveView(unit: LoadUnit.kg));
    expect(find.text('EACH HAND'), findsNothing);
    await pump(tester, liveView(unit: LoadUnit.bodyweight, loadG: null));
    expect(find.text('EACH HAND'), findsNothing);
  });

  test('formatter: per-hand strings say "each hand", never "ea"', () {
    expect(
      eng.formatSet(reps: 10, loadG: 22500, unit: eng.SetUnit.kgEach),
      '10 × 22.5 kg each hand',
    );
    expect(
      eng.formatSet(reps: null, loadG: 2500, unit: eng.SetUnit.kgEach),
      '2.5 kg each hand',
    );
    expect(
      eng.formatSet(reps: 10, loadG: 40000, unit: eng.SetUnit.kg),
      '10 × 40 kg',
    );
    expect(loadLabel(22000, LoadUnit.kgEach), '22 kg each hand');
    expect(loadLabel(null, LoadUnit.kgEach), 'set kg');
  });
}
