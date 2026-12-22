// UI P3 batch (B25, B29/B30, B32, B38, B54, B61).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_supreme/screens/body_screen.dart';
import 'package:gym_supreme/screens/cut2/timer_picker_screen.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcons;

import '../support/lane_finder.dart';
import 'fixtures.dart';

void main() {
  test('B30: new gym name is the lowest unused suffix', () {
    expect(nextGymName(const []), 'Gym 1');
    expect(nextGymName(const ['Gym 1', 'Gym 3']), 'Gym 2');
    expect(nextGymName(const ['Gym 2', 'Condo']), 'Gym 1');
    expect(nextGymName(const ['Gym 1', 'Gym 2']), 'Gym 3');
  });

  test('B32: relative day by calendar date; the future clamps', () {
    final now = DateTime(2026, 3, 29, 9).millisecondsSinceEpoch;
    int at(int d, int h) => DateTime(2026, 3, d, h).millisecondsSinceEpoch;
    expect(whenLabel(at(29, 7), now), 'today');
    // Yesterday evening, however many hours a DST day has.
    expect(whenLabel(at(28, 23), now), 'yesterday');
    expect(whenLabel(at(30, 9), now), 'just now', reason: 'future clamps');
    expect(whenLabel(now - 30 * 60000, now), '30 minutes ago');
    expect(whenLabel(now + 5 * 60000, now), 'just now');
  });

  test('B54: an impossible date is not parsed', () {
    expect(dateLabel('2026-02-31'), '2026-02-31');
    expect(dateLabel('2026-02-28'), '28 Feb 2026');
  });

  testWidgets('B25: the legend shows the fewest days for a type', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: BodyScreen(
          muscles: [
            BodyMuscle(
              id: 'a',
              name: 'A',
              days: 3,
              resting: false,
              lastType: WorkoutType.push,
            ),
            BodyMuscle(
              id: 'b',
              name: 'B',
              days: 1,
              resting: false,
              lastType: WorkoutType.push,
            ),
          ],
        ),
      ),
    );
    expect(find.text('Push, yesterday'), findsOneWidget);
    expect(find.text('Push, 3 days ago'), findsNothing);
  });

  testWidgets('B38: a BigButton with no onTap is dimmed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: BigButton(
            label: 'GO',
            colour: Colors.black,
            ink: Colors.white,
            onTap: null,
          ),
        ),
      ),
    );
    final o = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(BigButton),
        matching: find.byType(Opacity),
      ),
    );
    expect(o.opacity, lessThan(1));
  });

  testWidgets('B61: steppers disable at their limits', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: TimerPickerScreen(initial: c2.TimerBlock.emom(rounds: 1)),
      ),
    );
    IconButton btn(String tip) => tester.widget<IconButton>(
      find
          .ancestor(
            of: laneIcon(
              tip == 'Less Rounds' ? LaneIcons.minus : LaneIcons.plus,
            ),
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect(btn('Less Rounds').onPressed, isNull, reason: 'rounds at 1');
    expect(btn('More Rounds').onPressed, isNotNull);
  });
}
