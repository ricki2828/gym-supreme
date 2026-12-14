import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/app/nl_link.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/settings_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

class FakeLink implements NlLinkApi {
  FakeLink({this.isLinked = true, this.revoked = true});
  bool isLinked;
  final bool revoked;
  int unlinks = 0;
  @override
  bool get linked => isLinked;
  @override
  Future<NlEnrolStart?> start() async => null;
  @override
  Future<NlEnrolPhase> status(NlEnrolStart e) async => NlEnrolPhase.pending;
  @override
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code) async =>
      NlConfirmOutcome.busy;
  @override
  Future<bool> unlink() async {
    unlinks++;
    isLinked = false;
    return revoked;
  }
}

/// The Settings card. Needs `--dart-define=GS_FEATURES=...,coach_nl` (opt-in;
/// `all` does not turn it on), so the first test also proves it is absent
/// when the flag is off.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );

  Future<({GymDeps deps, eng.GymEngine engine})> pump(
    WidgetTester t, {
    NlLinkApi? link,
    bool consent = false,
  }) async {
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => 1000,
      tzOffsetMin: () => 0,
    );
    final gym = engine.gymFromPreset('condo', name: 'Condo gym');
    engine.saveGym(gym);
    if (consent) eng.saveNlConsent(store, granted: true);
    final deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlLink: link,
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
    return (deps: deps, engine: engine);
  }

  testWidgets('the card shows only with the coach_nl flag and a link api', (
    t,
  ) async {
    await pump(t, link: FakeLink());
    expect(
      find.byKey(const Key('nl.card')),
      Features.coachNl ? findsOneWidget : findsNothing,
    );
  });

  testWidgets('no server wired: no card, no send-to-AI copy', (t) async {
    await pump(t);
    expect(find.byKey(const Key('nl.card')), findsNothing);
  });

  testWidgets('unlinked: Link coach instead of Send', (t) async {
    if (!Features.coachNl) return;
    await pump(t, link: FakeLink(isLinked: false));
    expect(find.byKey(const Key('nl.send')), findsNothing);
    expect(find.byKey(const Key('nl.link')), findsOneWidget);
  });

  testWidgets('Send asks consent first; Not now leaves it off', (t) async {
    if (!Features.coachNl) return;
    final r = await pump(t, link: FakeLink());
    await t.enterText(find.byKey(const Key('nl.input')), 'add core');
    await t.pump();
    await t.tap(find.byKey(const Key('nl.send')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('nl.consent')), findsOneWidget);
    await t.tap(find.byKey(const Key('nl.notnow')));
    await t.pumpAndSettle();
    expect(eng.loadNlConsent(r.deps.store!), isFalse);
    expect(find.byKey(const Key('nl.revoke')), findsNothing);
  });

  testWidgets('Stop sending sentences revokes consent', (t) async {
    if (!Features.coachNl) return;
    final r = await pump(t, link: FakeLink(), consent: true);
    expect(eng.loadNlConsent(r.deps.store!), isTrue);
    await t.ensureVisible(find.byKey(const Key('nl.revoke')));
    await t.tap(find.byKey(const Key('nl.revoke')));
    await t.pumpAndSettle();
    expect(eng.loadNlConsent(r.deps.store!), isFalse);
    expect(find.byKey(const Key('nl.revoke')), findsNothing);
  });

  testWidgets('Unlink coach forgets the key', (t) async {
    if (!Features.coachNl) return;
    final link = FakeLink();
    await pump(t, link: link);
    await t.ensureVisible(find.byKey(const Key('nl.unlink')));
    await t.tap(find.byKey(const Key('nl.unlink')));
    await t.pumpAndSettle();
    expect(link.unlinks, 1);
    expect(find.byKey(const Key('nl.link')), findsOneWidget);
  });

  testWidgets('Unlink says so when the server could not cancel the key', (
    t,
  ) async {
    if (!Features.coachNl) return;
    final link = FakeLink(revoked: false);
    await pump(t, link: link);
    await t.ensureVisible(find.byKey(const Key('nl.unlink')));
    await t.tap(find.byKey(const Key('nl.unlink')));
    await t.pumpAndSettle();
    expect(link.unlinks, 1);
    expect(find.textContaining('could not reach the coach'), findsOneWidget);
  });

  testWidgets('Undo last coach change works from Settings after a restart', (
    t,
  ) async {
    if (!Features.coachNl) return;
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => 1000,
      tzOffsetMin: () => 0,
    );
    final gym = engine.gymFromPreset('condo', name: 'Condo gym');
    engine.saveGym(gym);
    // An Apply in a previous run of the app...
    eng.applyNlEdits(engine, store, const [eng.NlAddGym('Garage gym', [])]);
    final deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlLink: FakeLink(),
    );
    phone(t);
    // ...and a fresh Settings tab on the same store.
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
    expect(engine.gyms(), hasLength(2));
    await t.ensureVisible(find.byKey(const Key('nl.undo.last')));
    await t.tap(find.byKey(const Key('nl.undo.last')));
    await t.pumpAndSettle();
    expect(engine.gyms(), hasLength(1));
    expect(find.textContaining('Undone: 1 change'), findsOneWidget);
    expect(find.byKey(const Key('nl.undo.last')), findsNothing);
  });

  testWidgets('Undo from Settings spares the gym he is on and says so', (
    t,
  ) async {
    if (!Features.coachNl) return;
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => 1000,
      tzOffsetMin: () => 0,
    );
    engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
    eng.applyNlEdits(engine, store, const [eng.NlAddGym('Garage gym', [])]);
    final garage = engine.gyms().firstWhere((g) => g.name == 'Garage gym');
    final deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlLink: FakeLink(),
    );
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: SettingsTab(
            deps: deps,
            gym: garage, // he is on the coach's gym
            onOpenProfile: () async {},
            onOpenGyms: () async {},
            onOpenStartingWeights: () async {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('nl.undo.last')));
    await t.tap(find.byKey(const Key('nl.undo.last')));
    await t.pumpAndSettle();
    expect(engine.gym(garage.id), isNotNull, reason: 'current gym kept');
    expect(find.textContaining('kept Garage gym'), findsOneWidget);
  });
}
