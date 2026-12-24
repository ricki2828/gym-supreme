import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/coach_sync.dart';
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/app/nl_http.dart';
import 'package:gym_supreme/app/nl_link.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/settings_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/coach_sync_card.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

class _Http extends NlHttp {
  _Http() : super(baseUrl: 'https://example.invalid');
  final List<String> calls = [];
  int status = 200;

  @override
  Future<NlHttpResponse> send(
    String method,
    List<String> path, {
    String? token,
    Object? body,
  }) async {
    calls.add('$method ${path.join('/')}');
    return NlHttpResponse(status, {'status': 'applied'});
  }
}

class _Link implements NlLinkApi {
  @override
  bool get linked => false;
  @override
  Future<NlEnrolStart?> start() async => null;
  @override
  Future<NlEnrolPhase> status(NlEnrolStart e) async => NlEnrolPhase.pending;
  @override
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code) async =>
      NlConfirmOutcome.busy;
  @override
  Future<bool> unlink() async => true;
}

/// Needs `--dart-define=GS_FEATURES=coach_sync` (opt-in); without it the
/// first test proves the card is absent.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  const uuid = 'aaaaaaaa-0000-4000-8000-000000000001';
  final now = DateTime.utc(2026, 11, 25, 12).millisecondsSinceEpoch;

  Future<({_Http http, GymDeps deps, CoachSync sync, eng.MemoryStore store})>
  pump(WidgetTester t, {bool linked = true}) async {
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 0,
    );
    final gym = engine.gymFromPreset('condo', name: 'Condo gym');
    engine.saveGym(gym);
    final dir = Directory.systemTemp.createTempSync('coach_sync_ui');
    addTearDown(() => dir.deleteSync(recursive: true));
    final http = _Http();
    final tokens = MemoryNlTokenStore();
    if (linked) tokens.write('key');
    final sync = CoachSync(
      http: http,
      tokens: tokens,
      store: store,
      catalog: catalog,
      file: File('${dir.path}/coach_sync.json'),
      nowMs: () => now,
    );
    final deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlLink: _Link(),
      coachSync: sync,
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
    return (http: http, deps: deps, sync: sync, store: store);
  }

  String status(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('coachsync.status'))).data!;

  testWidgets('the card is there only with the flag, and off', (t) async {
    final r = await pump(t);
    expect(
      find.byKey(const Key('coachsync.card')),
      Features.coachSync ? findsOneWidget : findsNothing,
    );
    if (!Features.coachSync) return;
    expect(status(t), 'Off');
    expect(find.text(coachSyncText), findsOneWidget);
    expect(r.http.calls, isEmpty);
  });

  testWidgets('Turn on sends, Stop and remove takes it back', (t) async {
    if (!Features.coachSync) return;
    final r = await pump(t);
    r.store.upsertWorkout(
      eng.WorkoutRecord(
        uuid: uuid,
        gymId: 'g',
        startedAtMs: now - 7200000,
        tzOffsetMin: 0,
        endedAtMs: now - 3600000,
        sets: const [],
      ),
    );
    await t.tap(find.byKey(const Key('coachsync.on')));
    await t.pumpAndSettle();
    expect(status(t), 'On. Your coach is up to date.');
    expect(r.http.calls, [
      'DELETE v1/overlay/app',
      'PUT v1/gym/session/$uuid-0',
    ]);
    await t.tap(find.byKey(const Key('coachsync.off')));
    await t.pumpAndSettle();
    expect(status(t), 'Off');
    expect(r.http.calls.last, 'DELETE v1/overlay/app');
  });

  testWidgets('it says so when what was sent is still there', (t) async {
    if (!Features.coachSync) return;
    final r = await pump(t);
    await t.tap(find.byKey(const Key('coachsync.on')));
    await t.pumpAndSettle();
    r.http.status = 503;
    await t.tap(find.byKey(const Key('coachsync.off')));
    await t.pumpAndSettle();
    expect(status(t), contains('not removed yet'));
  });

  testWidgets('a dead key: he can link again to remove it', (t) async {
    if (!Features.coachSync) return;
    final r = await pump(t);
    await t.tap(find.byKey(const Key('coachsync.on')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('coachsync.relink')), findsNothing);
    r.http.status = 401;
    await t.tap(find.byKey(const Key('coachsync.off')));
    await t.pumpAndSettle();
    expect(status(t), contains('still with your coach'));
    expect(find.text('Link and remove'), findsOneWidget);
  });

  testWidgets('not linked: the link screen first, and its own words', (
    t,
  ) async {
    if (!Features.coachSync) return;
    final r = await pump(t, linked: false);
    await t.tap(find.byKey(const Key('coachsync.on')));
    await t.pumpAndSettle();
    expect(find.text(coachSyncLinkText), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(r.sync.on, isFalse); // backing out is not a yes
    expect(r.http.calls, isEmpty);
  });

  testWidgets('finish, edit and delete each tell the coach', (t) async {
    final r = await pump(t);
    r.store.upsertWorkout(
      eng.WorkoutRecord(
        uuid: uuid,
        gymId: 'g',
        startedAtMs: now - 7200000,
        tzOffsetMin: 0,
        endedAtMs: now - 3600000,
        sets: const [],
      ),
    );
    await r.sync.turnOn();
    r.http.calls.clear();
    r.store.deleteWorkout(uuid, now);
    r.deps.siblingDeleted(uuid, null);
    await t.pump();
    expect(r.http.calls, ['DELETE v1/gym/session/$uuid-0']);
    r.store.restoreWorkout(uuid);
    r.deps.siblingEnded(uuid);
    await t.pump();
    expect(r.http.calls.last, startsWith('PUT'));
    final n = r.http.calls.length;
    r.deps.siblingEdited(uuid);
    await t.pump();
    expect(r.http.calls, hasLength(n)); // nothing differs: nothing goes
  });
}
