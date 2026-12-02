import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/history_search_screen.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/fixtures.dart';
import '../screens/history_search_fixtures.dart';

/// F19 golden: the History search screen with the Push chip and a 3-month range on (rows are filtered by the fake).
/// New: red on the first CI run by design.
void main() {
  testWidgets('history search', (t) async {
    phone(t);
    t.view.physicalSize = const Size(412 * 2.625, 900 * 2.625);
    final fake = FakeHistory(historyRowsOf(30), filter: true);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: runSoloTheme().copyWith(scaffoldBackgroundColor: Lit.ground),
        home: HistorySearchScreen(
          fetch: fake.call,
          gyms: historyGyms,
          nowMs: DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
          onOpen: (_) async {},
        ),
      ),
    );
    await t.tap(find.byKey(const Key('history.type.push')));
    await t.tap(find.byKey(const Key('history.range.3m')));
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/history_search.png'),
    );
  });
}
