import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Taps a bottom tab by its label (Today, History, Progress, Settings).
/// Scoped to the NavigationBar so a screen's own text never matches.
Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

/// Settings > Gyms: the gym editor, pushed over the tabs.
Future<void> openGymsEditor(WidgetTester tester) async {
  await openTab(tester, 'Settings');
  await tester.tap(find.byKey(const Key('settings.gyms')));
  await tester.pumpAndSettle();
}

/// System back (what the Android back button does): `maybePop` asks the top
/// route's PopScope first, exactly like a real press.
Future<void> systemBack(WidgetTester tester) async {
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(nav.maybePop());
  await tester.pumpAndSettle();
}

/// Scrolls the first list until the keyed widget is built and on screen
/// (with the rotation hero on, Today's lower cards are below the lazy fold).
Future<void> revealKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      f,
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

/// Scrolls the outer list back to the top (a lazy list unbuilds what is
/// scrolled away, so a chip row at the top cannot be tapped until then).
Future<void> scrollToTop(WidgetTester tester) async {
  await tester.drag(find.byType(Scrollable).first, const Offset(0, 5000));
  await tester.pumpAndSettle();
}

/// Brings a card of the gym editor's horizontal row into view (it is a lazy
/// list: a card scrolled off to the side is not built). Scrolls the page up
/// to the heading, so the row exists, then scrolls the row sideways.
Future<void> revealGymCard(WidgetTester tester, Finder card) async {
  final vertical = find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .first;
  final heading = find.text('WHERE ARE YOU TRAINING?');
  if (heading.evaluate().isEmpty) {
    await tester.scrollUntilVisible(heading, -300, scrollable: vertical);
  }
  await tester.ensureVisible(heading);
  await tester.pumpAndSettle();
  if (card.evaluate().isNotEmpty) {
    await _onScreen(tester, card);
    return;
  }
  final horizontal = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
  );
  debugPrint(
    'revealGymCard: horizontal Scrollables=${horizontal.evaluate().length} '
    'gym.cards=${find.byKey(const Key('gym.cards')).evaluate().length}',
  );
  final row = find.descendant(
    of: find.byKey(const Key('gym.cards')),
    matching: find.byType(Scrollable),
  );
  if (row.evaluate().isEmpty) {
    for (final e in find.byType(Scrollable).evaluate()) {
      debugPrint(
        'revealGymCard: Scrollable ${(e.widget as Scrollable).axisDirection}',
      );
    }
    debugPrint(
      'revealGymCard: heading=${heading.evaluate().isNotEmpty} '
      'BASEMENT=${find.text('BASEMENT').evaluate().isNotEmpty}',
    );
  }
  expect(
    row,
    findsWidgets,
    reason: 'the gym cards row is built under the heading',
  );
  await tester.scrollUntilVisible(card, 100, scrollable: row.first);
  await _onScreen(tester, card);
}

/// Built is not on screen: the row builds a card past its edge.
Future<void> _onScreen(WidgetTester tester, Finder card) async {
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
}
