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

/// System back (what the Android back button does): asks the top route's
/// PopScope first, exactly like a real press.
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}
