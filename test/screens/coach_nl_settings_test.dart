import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/settings_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

/// The Settings card. Needs `--dart-define=GS_FEATURES=...,coach_nl` (opt-in;
/// `all` does not turn it on), so the first test also proves it is absent
/// when the flag is off.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );

  Future<GymDeps> pump(WidgetTester t) async {
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => 1000,
      tzOffsetMin: () => 0,
    );
    final gym = engine.gymFromPreset('condo', name: 'Condo gym');
    engine.saveGym(gym);
    final deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
    );
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: SettingsTab(
            deps: deps,
            gym: gym,
            onOpenProfile: () async {},
            onOpenGyms: () async {},
            onOpenStartingWeights: () async {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return deps;
  }

  testWidgets('the card shows only with the coach_nl flag', (t) async {
    await pump(t);
    expect(
      find.byKey(const Key('nl.card')),
      Features.coachNl ? findsOneWidget : findsNothing,
    );
  });

  testWidgets('Send asks consent first; Not now leaves it off', (t) async {
    if (!Features.coachNl) return;
    final deps = await pump(t);
    await t.enterText(find.byKey(const Key('nl.input')), 'add core');
    await t.pump();
    await t.tap(find.byKey(const Key('nl.send')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('nl.consent')), findsOneWidget);
    await t.tap(find.byKey(const Key('nl.notnow')));
    await t.pumpAndSettle();
    expect(eng.loadNlConsent(deps.store!), isFalse);
    expect(find.byKey(const Key('nl.revoke')), findsNothing);
  });
}
