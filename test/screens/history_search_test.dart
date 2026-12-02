import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/history_search_screen.dart';

import 'fixtures.dart';
import 'history_search_fixtures.dart';

/// F19: History search, filter chips, date range and paging.
void main() {
  const now = 1795000000000;

  Future<FakeHistory> pump(
    WidgetTester tester, {
    int rows = 70,
    double textScale = 1,
    Size? logical,
    List<({String id, String name})> gyms = historyGyms,
    Future<void> Function(String)? onOpen,
  }) async {
    phone(tester, textScale: textScale);
    if (logical != null) tester.view.physicalSize = logical * 2.625;
    final fake = FakeHistory(historyRowsOf(rows));
    await tester.pumpWidget(
      MaterialApp(
        home: HistorySearchScreen(
          fetch: fake.call,
          gyms: gyms,
          nowMs: now,
          onOpen: onOpen,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return fake;
  }

  // The ListView builds only what is on screen, and the search field holds a
  // Scrollable of its own: always scroll the list's.
  final listScrollable = find
      .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
      .first;

  /// Scrolls until [key] is built, then until it is really on screen (the
  /// list builds a margin beyond the viewport, so "built" is not "tappable").
  Future<void> reveal(WidgetTester tester, String key, double delta) async {
    final f = find.byKey(Key(key));
    await tester.scrollUntilVisible(f, delta, scrollable: listScrollable);
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    expect(f.hitTestable(), findsOneWidget);
  }

  Future<void> loadMore(WidgetTester tester) async {
    await reveal(tester, 'history.more', 400);
    await tester.tap(find.byKey(const Key('history.more')));
    await tester.pumpAndSettle();
  }

  testWidgets('first page is 30 rows, Load more adds 30 until the end', (
    tester,
  ) async {
    final fake = await pump(tester);
    // One extra row is fetched to know whether more lies beyond the page.
    expect(fake.lastLimit, historySearchPage + 1);
    await loadMore(tester);
    expect(fake.lastLimit, 2 * historySearchPage + 1);
    await loadMore(tester);
    expect(fake.lastLimit, 3 * historySearchPage + 1);
    // 70 rows: all shown, so no more button, even at the very end.
    await tester.drag(listScrollable, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history.more')), findsNothing);
  });

  testWidgets('typing searches; a filter resets the paging', (tester) async {
    final fake = await pump(tester);
    await tester.enterText(find.byKey(const Key('history.search')), 'incline');
    await tester.pumpAndSettle();
    expect(fake.queries.last.text, 'incline');
    expect(fake.lastLimit, historySearchPage + 1);
    await loadMore(tester);
    expect(fake.lastLimit, 2 * historySearchPage + 1);
    await reveal(tester, 'history.type.push', -400);
    await tester.tap(find.byKey(const Key('history.type.push')));
    await tester.pumpAndSettle();
    expect(fake.queries.last.typeId, 'push');
    expect(fake.queries.last.text, 'incline', reason: 'filters combine');
    expect(fake.lastLimit, historySearchPage + 1);
  });

  testWidgets('type, mixed, gym and range chips build the query', (
    tester,
  ) async {
    final fake = await pump(tester);
    Future<void> tap(String k) async {
      await tester.tap(find.byKey(Key(k)));
      await tester.pumpAndSettle();
    }

    await tap('history.type.legs');
    expect(fake.queries.last.typeId, 'legs');
    await tap('history.type.mixed');
    expect(fake.queries.last.mixedOnly, isTrue);
    expect(fake.queries.last.typeId, isNull);
    await tap('history.type.all');
    expect(fake.queries.last.typeId, isNull);
    expect(fake.queries.last.mixedOnly, isFalse);
    await tap('history.gym.basement');
    expect(fake.queries.last.gymId, 'basement');
    await tap('history.range.30d');
    expect(fake.queries.last.sinceMs, now - 30 * 86400000);
    await tap('history.range.3m');
    expect(fake.queries.last.sinceMs, now - 91 * 86400000);
    await tap('history.range.all');
    expect(fake.queries.last.sinceMs, isNull);
  });

  testWidgets('one gym: no gym chips', (tester) async {
    await pump(tester, gyms: [historyGyms.first]);
    expect(find.byKey(const Key('history.gym.all')), findsNothing);
  });

  testWidgets('no match says so; nothing logged says that', (tester) async {
    await pump(tester, rows: 0);
    expect(find.text('Nothing logged yet.', findRichText: false), findsNothing);
    expect(find.textContaining('Nothing logged yet'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('history.search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No workout matches'), findsOneWidget);
  });

  testWidgets('a row opens the workout', (tester) async {
    final opened = <String>[];
    await pump(tester, onOpen: (u) async => opened.add(u));
    await tester.tap(find.byType(HistoryRowTile).first);
    await tester.pumpAndSettle();
    expect(opened, ['h0']);
  });

  for (final c in [(1.3, const Size(320, 640)), (1.0, const Size(412, 915))]) {
    testWidgets('lays out at ${c.$2.width.toInt()}dp and ${c.$1}x text', (
      tester,
    ) async {
      await pump(tester, textScale: c.$1, logical: c.$2);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('history.search')), 'bench');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
