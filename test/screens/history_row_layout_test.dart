import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';

import '../golden/ledger_fixture.dart';

void main() {
  for (final scale in [1.0, 1.3]) {
    testWidgets('history row: date/gym and sets/time do not overlap '
        '(360 wide, x$scale)', (tester) async {
      ledgerPhone(tester, textScale: scale);
      await tester.pumpWidget(
        ledgerWrap(
          Scaffold(
            body: HistoryRowTile(
              row: HistoryRowView(
                uuid: 'u',
                startedAt: DateTime(2026, 11, 16, 9),
                gymName: 'Condo gym',
                type: WorkoutType.push,
                durationS: 3600,
                volumeKg: 12345,
                setCount: 3,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final where = tester.getRect(find.byKey(const Key('history.row.where')));
      final sets = tester.getRect(find.byKey(const Key('history.row.sets')));
      expect(where.overlaps(sets), isFalse);
      expect(sets.left - where.right, greaterThanOrEqualTo(8));
    });
  }
}
