import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/weight_list_screen.dart';

import 'fixtures.dart';

void main() {
  testWidgets('removing a weight offers Undo, which puts it back', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: WeightListScreen(
          row: WeightRow(
            id: 'dumbbells',
            name: 'Dumbbells',
            weightsG: [10000, 12000, 14000],
          ),
        ),
      ),
    );
    expect(find.text('SAVE · 3'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('12 kg'));
    // Let the snackbar finish sliding in, or the tap below misses its action.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('SAVE · 2'), findsOneWidget);
    expect(find.textContaining('Removed 12'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('SAVE · 3'), findsOneWidget);
  });
}
