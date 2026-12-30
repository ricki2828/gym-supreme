import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/engine_adapter.dart';
import 'package:gym_supreme/screens/live_screen.dart';

import 'fixtures.dart';
import 'planner_fixtures.dart';

/// "3 of 3 sets done" with set 3 still to come (seen in a test picture): the
/// rest screen over a real session, never a hand-made view.
void main() {
  const t0 = 1795400000000;

  eng.PlannedItem lift(String id, int sets) => eng.PlannedItem(
    exerciseId: id,
    name: 'Lift $id',
    unit: eng.LoadUnit.ea,
    sets: [
      for (var i = 0; i < sets; i++)
        const eng.PlannedSet(loadG: 22000, reps: 10),
    ],
    repLo: 8,
    repHi: 12,
    restS: 90,
    reason: '',
    primary: const ['chest'],
  );

  for (final planner in [false, true]) {
    for (final lifts in [1, 2]) {
      testWidgets('the count never says all done while a set waits: '
          '$lifts lifts, planner $planner', (tester) async {
        phone(tester);
        final sem = tester.ensureSemantics();
        var s = eng.Session.start(
          eng.SessionPlan(
            gymId: 'g',
            muscles: const ['chest'],
            estimatedMinutes: 20,
            uncovered: const [],
            items: [for (var i = 0; i < lifts; i++) lift('$i', 3)],
          ),
          nowMs: t0,
          tzOffsetMin: 0,
          workoutUuid: 'u',
        );
        final total = lifts * 3;
        for (var done = 1; done < total; done++) {
          final at = t0 + done * 60000;
          s = eng.Session.done(s, s.currentSet!.setId, nowMs: at);
          await tester.pumpWidget(
            MaterialApp(
              home: LiveScreen(
                view: liveViewOf(s, nowMs: at + 5000)!,
                onSkipRest: () {},
                onFinish: () {},
                restPlanner: planner ? fakePlanner() : null,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.bySemanticsLabel(
              'Workout: $done of $total sets done, ${total - done} left',
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('$total OF $total SETS DONE'),
            findsNothing,
          );
          // The lift's own count agrees with "SET n OF 3" beside it; between
          // lifts there is none.
          final here = done % 3;
          expect(
            find.text('$here OF 3 SETS DONE'),
            here == 0 ? findsNothing : findsOneWidget,
          );
          if (here > 0) {
            expect(find.text('NEXT · SET ${here + 1} OF 3'), findsOneWidget);
          }
        }
        sem.dispose();
      });
    }
  }
}
