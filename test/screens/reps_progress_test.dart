import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/lift_detail_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';

import 'fixtures.dart';
import 'progress_fixtures.dart';

/// Reps-only lifts on Progress (`repsLifts`, flag `flex`): best set and all
/// the reps of a session, in place of an e1RM they cannot have.
void main() {
  List<eng.WorkoutRecord> pullups() => [
    workout('a', 20, [set('pullups', 0, 0, 5), set('pullups', 1, 0, 4)]),
    workout('b', 10, [
      set('pullups', 0, 0, 7),
      set('pullups', 1, 0, 5),
      set('pullups', 2, 0, 3),
    ]),
    workout('c', 2, [set('pullups', 0, 0, 6), set('pullups', 1, 0, 6)]),
  ];
  ProgressInput input({bool on = true}) => ProgressInput(
    workouts: pullups(),
    catalog: progressCatalog,
    gymNames: gymNames,
    profile: const Profile(),
    nowMs: progressNow,
    tzOffsetMin: 0,
    repsLifts: on,
  );

  test('best set and most in a session', () {
    final card = buildProgressFrom(input()).cards.single;
    expect(card.reps!.sessions, hasLength(3));
    expect((card.reps!.top.best, card.reps!.most.total), (7, 15));
    expect(
      buildProgressFrom(input(on: false)).cards.every((c) => c.reps == null),
      isTrue,
    );
  });

  testWidgets('the lift page says both, with a line for each', (tester) async {
    phone(tester);
    final key = buildProgressFrom(input()).cards.single.key;
    final v = buildLiftDetailFrom(LiftDetailInput(input(), key))!;
    await tester.pumpWidget(MaterialApp(home: LiftDetailScreen(view: v)));
    await tester.pumpAndSettle();
    expect(find.text('BEST SET'), findsOneWidget);
    expect(find.text('7 REPS'), findsOneWidget);
    expect(find.textContaining('Most in a session: 15 reps'), findsOneWidget);
    expect(find.text('BEST E1RM'), findsNothing);
    for (final k in ['lift.reps.best.paint', 'lift.reps.total.paint']) {
      await tester.scrollUntilVisible(
        find.byKey(Key(k)),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('lift.page')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    // SHOT
  });

  testWidgets('the Progress list shows the best set', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressScreen(
          view: buildProgressFrom(input()),
          onOpenProfile: () {},
          onOpenLift: (_) {},
          onConfirm: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.textContaining('Best set · ');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
  });
}
