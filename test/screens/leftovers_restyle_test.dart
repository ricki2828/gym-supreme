import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/starting_weights_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';

import 'summary_fixtures.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    double scale = 1,
  }) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('resume card is a soft tint of its type, not a flood', (t) async {
    await pump(
      t,
      const Scaffold(
        body: ResumeCard(
          type: WorkoutType.legs,
          lift: 3,
          lifts: 6,
          set: 2,
          pausedWhen: 'Sunday',
        ),
      ),
    );
    final fills = t
        .widgetList<Container>(
          find.ancestor(
            of: find.text('LEGS, LIFT 3 OF 6'),
            matching: find.byType(Container),
          ),
        )
        .map((c) => c.decoration)
        .whereType<BoxDecoration>();
    expect(fills.first.color, SupremeColors.wash(WorkoutType.legs.colour));
  });

  testWidgets('a long set is not shrunk at large text', (t) async {
    final long = WorkoutDetailView(
      uuid: 'u1',
      type: pushDetail.type,
      startedAt: pushDetail.startedAt,
      gymName: pushDetail.gymName,
      durationS: pushDetail.durationS,
      volumeKg: pushDetail.volumeKg,
      lifts: const [
        DetailLift(
          name: 'Dumbbell bench press',
          unit: LoadUnit.kgEach,
          sets: [DetailSet(setId: 'a', loadG: 102500, reps: 12)],
        ),
      ],
    );
    await pump(t, WorkoutDetailScreen(view: long), scale: 1.3);
    final set = find.textContaining('102.5');
    // The painted height equals the laid-out height: nothing scaled it down.
    expect(t.getRect(set).height, moreOrLessEquals(t.getSize(set).height));
  });

  testWidgets('a starting weight row ripples to the card edge', (t) async {
    await pump(
      t,
      StartingWeightsScreen(
        rows: const [
          StartingWeightRow(
            exerciseId: 'a',
            name: 'Cable fly',
            unit: LoadUnit.kg,
            section: 'Push',
          ),
        ],
        onEdit: (_) {},
      ),
    );
    final ink = find.byKey(const Key('start.row.a'));
    final card = find.ancestor(of: ink, matching: find.byType(Container)).first;
    expect(t.getRect(ink).left - t.getRect(card).left, lessThanOrEqualTo(1));
  });
}
