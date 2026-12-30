import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/app/self_checks.dart';
import 'package:gym_supreme/screens/diagnostics_panel.dart';

import 'diagnostics_fixtures.dart';
import 'fixtures.dart';

void main() {
  Widget app({
    VoidCallback? onSpike,
    VoidCallback? onNotif,
    VoidCallback? onJson,
  }) => MaterialApp(
    home: Scaffold(
      body: DiagnosticsPanel(
        appVersion: '0.1.0+12 (abc1234)',
        gate: gate,
        native: native,
        device: device,
        onOpenSpike: onSpike,
        onOpenNotificationSettings: onNotif,
        onExportJson: onJson,
      ),
    ),
  );

  Future<void> see(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(f, 200);
    expect(f, findsOneWidget);
  }

  testWidgets('gate numbers with pass/miss marks', (tester) async {
    phone(tester);
    await tester.pumpWidget(app());
    expect(find.text('day 9 of 14'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Sessions, last 14 days, 3 of 4, miss'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('One-tap rate, 89%, ok, cold starts left out'),
      findsOneWidget,
    );
    expect(find.text('67%'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Median swaps per session, 1.5, miss'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Lost workouts, 0, ok'), findsOneWidget);
  });

  testWidgets('every native counter shows, unknown keys raw', (tester) async {
    phone(tester);
    await tester.pumpWidget(app());
    await see(tester, find.text('Rest alerts late (>1 s)'));
    await see(tester, find.text('Torn tails (crash, expected)'));
    await see(tester, find.text('new_key_from_native'));
    await see(tester, find.text('15 (API 35)'));
  });

  testWidgets('notifications off: banner opens settings', (tester) async {
    phone(tester);
    var opened = false;
    await tester.pumpWidget(app(onNotif: () => opened = true));
    expect(find.textContaining('Notifications are off'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    expect(opened, isTrue);
  });

  testWidgets('spike entry only when given; export fires', (tester) async {
    phone(tester);
    await tester.pumpWidget(app());
    await tester.scrollUntilVisible(find.text('JSON'), 200);
    expect(find.textContaining('checklist'), findsNothing);
    var spike = false;
    var json = false;
    await tester.pumpWidget(
      app(onSpike: () => spike = true, onJson: () => json = true),
    );
    final entry = find.textContaining('checklist');
    await tester.scrollUntilVisible(entry, 200);
    await tester.tap(entry);
    await tester.ensureVisible(find.text('JSON'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('JSON'));
    expect(spike && json, isTrue);
  });

  testWidgets('a 0/0 rate shows a dash, not a crash', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DiagnosticsPanel(
            appVersion: 'x',
            gate: GateView(
              sessionsTotal: 0,
              sessionsLast14Days: 0,
              dayOfWindow: null,
              doneSets: 0,
              tapUnchangedSets: 0,
              coldStartSets: 0,
              oneTapRate: double.nan,
              oneTapRateInclCold: double.nan,
              medianSwapsPerSession: double.nan,
            ),
            native: {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('starts at the first session'), findsOneWidget);
    expect(find.text('NaN'), findsNothing);
  });

  testWidgets('journal delete failures show as a miss', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DiagnosticsPanel(
            appVersion: 'x',
            gate: gate,
            native: {'journal_delete_failed': 3},
          ),
        ),
      ),
    );
    final row = find.bySemanticsLabel(
      'Journal deletes refused (stuck on open), 3, miss',
    );
    await tester.scrollUntilVisible(row, 200);
    expect(row, findsOneWidget);
  });

  testWidgets('self-checks section shows verdicts; sc_ keys stay out of the '
      'counter list', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DiagnosticsPanel(
            appVersion: 'x',
            gate: gate,
            native: {'sc_cue_01_late': 5, 'sc_cue_01_seq': 1},
            selfChecks: [
              SelfCheckVerdict(
                'cues',
                'Timer cues and rest alerts',
                CheckState.good,
                'All good: 20 of 20 on time, worst 40 ms late.',
              ),
              SelfCheckVerdict(
                'health',
                'Health Connect',
                CheckState.off,
                "Something's off: last write failed",
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('SELF-CHECKS'), findsOneWidget);
    expect(find.textContaining('All good: 20 of 20'), findsOneWidget);
    expect(find.textContaining("Something's off"), findsOneWidget);
    expect(find.text('sc_cue_01_late'), findsNothing);
  });

  testWidgets('a row is at least 48 dp tall', (tester) async {
    phone(tester);
    await tester.pumpWidget(app());
    final row = find.bySemanticsLabel('Lost workouts, 0, ok');
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
  });
}
