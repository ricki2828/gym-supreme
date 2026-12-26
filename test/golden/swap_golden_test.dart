import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/swap_sheet.dart';

import '../screens/swap_fixtures.dart';
import 'ledger_fixture.dart';

/// The swap sheet: default, large text, and a narrow phone with every match
/// open and the guess picked.
void main() {
  Widget sheet() => Scaffold(
    body: SwapSheet(view: swapFixture(), onCancel: () {}, onUse: (_) {}),
  );
  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(SwapSheet),
      matchesGoldenFile('goldens/swap_$name.png'),
    );
  }

  testWidgets('swap default', (tester) async {
    ledgerPhone(tester, height: 1020);
    await tester.pumpWidget(ledgerWrap(sheet()));
    await shot(tester, 'default');
  });

  testWidgets('swap 1.3x', (tester) async {
    ledgerPhone(tester, textScale: 1.3, height: 1350);
    await tester.pumpWidget(ledgerWrap(sheet()));
    await shot(tester, '1_3x');
  });

  testWidgets('swap all, 320', (tester) async {
    ledgerPhone(tester, width: 320, height: 1350);
    await tester.pumpWidget(ledgerWrap(sheet()));
    await tester.tap(find.byKey(const Key('swap.offer.1')));
    await tester.tap(find.byKey(const Key('swap.more')));
    await shot(tester, 'all_320');
  });
}
