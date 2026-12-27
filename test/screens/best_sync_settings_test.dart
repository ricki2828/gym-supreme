import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/best_sync.dart';
import 'package:gym_supreme/app/coach_sync.dart';
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/app/nl_http.dart';
import 'package:gym_supreme/app/nl_link.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/settings_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/best_sync_card.dart';
import 'package:gym_supreme/widgets/coach_sync_card.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

class _Http extends NlHttp {
  _Http() : super(baseUrl: 'https://example.invalid');
  final List<String> calls = [];
  int status = 200;
  int? postStatus;
  String? validToken;

  @override
  Future<NlHttpResponse> send(
    String method,
    List<String> path, {
    String? token,
    Object? body,
  }) async {
    calls.add('$method ${path.join('/')}');
    if (validToken != null && token != validToken) {
      return const NlHttpResponse(401, {});
    }
    final code = method == 'POST' && postStatus != null ? postStatus! : status;
    final out = method == 'PUT'
        ? const {'status': 'applied'}
        : const {'status': 'ok', 'applied': 1, 'rejected': 0};
    return NlHttpResponse(code, out);
  }
}

class _Link implements NlLinkApi {
  _Link({this.isLinked = false, this.tokens});
  bool isLinked;
  final NlTokenStore? tokens;
  int unlinks = 0;

  @override
  bool get linked => tokens != null ? tokens!.read() != null : isLinked;
  @override
  Future<NlEnrolStart?> start() async => tokens == null
      ? null
      : NlEnrolStart(
          nonce: 'abc123',
          pollSecret: 'ps',
          link: Uri.parse('https://t.me/bot?start=abc123'),
        );
  @override
  Future<NlEnrolPhase> status(NlEnrolStart e) async =>
      tokens == null ? NlEnrolPhase.pending : NlEnrolPhase.awaitingCode;
  @override
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code) async {
    if (tokens == null) return NlConfirmOutcome.busy;
    tokens!.write('key');
    isLinked = true;
    return NlConfirmOutcome.ok;
  }

  @override
  Future<bool> unlink() async {
    unlinks++;
    tokens?.clear();
    isLinked = false;
    return true;
  }
}

/// Needs `--dart-define=GS_FEATURES=best_sync` (opt-in); without it the first
/// test proves the card is absent. Run with `coach_sync,best_sync` to also
/// check card ordering.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  const uuid = 'aaaaaaaa-0000-4000-8000-000000000001';
  final now = DateTime.utc(2030, 6, 20, 12).millisecondsSinceEpoch;

  eng.WorkoutRecord workout({int reps = 8}) => eng.WorkoutRecord(
    uuid: uuid,
    gymId: 'g',
    startedAtMs: now - 7200000,
    tzOffsetMin: 0,
    endedAtMs: now - 3600000,
    sets: [
      eng.SetRecord(
        setId: 's1',
        exerciseId: BestSync.pullupExerciseId,
        exerciseName: 'Pullups',
        exercisePosition: 0,
        setOrdinal: 1,
        reps: reps,
        completion: eng.Completion.tapUnchanged,
      ),
    ],
  );

  Future<
    ({
      _Http http,
      _Link link,
      MemoryNlTokenStore tokens,
      GymDeps deps,
      CoachSync coach,
      BestSync sync,
      eng.MemoryStore store,
    })
  >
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
    final dir = Directory.systemTemp.createTempSync('best_sync_ui');
    addTearDown(() => dir.deleteSync(recursive: true));
    final http = _Http();
    final tokens = MemoryNlTokenStore();
    if (linked) tokens.write('key');
    final link = _Link(isLinked: linked, tokens: tokens);
    final coach = CoachSync(
      http: http,
      tokens: tokens,
      store: store,
      catalog: catalog,
      file: File('${dir.path}/coach_sync.json'),
      nowMs: () => now,
    );
    final sync = BestSync(
      http: http,
      tokens: tokens,
      store: store,
      file: File('${dir.path}/best_sync.json'),
      nowMs: () => now,
      tzOffsetMin: () => 0,
    );
    final deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlLink: link,
      coachSync: coach,
      bestSync: sync,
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
    return (
      http: http,
      link: link,
      tokens: tokens,
      deps: deps,
      coach: coach,
      sync: sync,
      store: store,
    );
  }

  Future<void> completeLink(WidgetTester t) async {
    await t.tap(find.byKey(const Key('nl.link.start')));
    await t.pump();
    await t.pump();
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('nl.link.code')), '123456');
    await t.tap(find.byKey(const Key('nl.link.confirm')));
    await t.pumpAndSettle();
  }

  String status(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('bestsync.status'))).data!;

  Future<void> reveal(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty) {
      final list = find.byType(Scrollable).first;
      final pos = t.state<ScrollableState>(list).position;
      pos.jumpTo(pos.minScrollExtent);
      await t.pumpAndSettle();
      if (f.evaluate().isEmpty) {
        await t.scrollUntilVisible(f, 300, scrollable: list);
      }
    }
    await t.ensureVisible(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'card is there only with best_sync flag, default off, under coach sync',
    (t) async {
      final r = await pump(t);
      if (!Features.bestSync) {
        final list = find.byType(Scrollable).first;
        final pos = t.state<ScrollableState>(list).position;
        for (var y = pos.minScrollExtent; y < pos.maxScrollExtent; y += 300) {
          pos.jumpTo(y);
          await t.pumpAndSettle();
          expect(find.byKey(const Key('bestsync.card')), findsNothing);
        }
        pos.jumpTo(pos.maxScrollExtent);
        await t.pumpAndSettle();
        expect(find.byKey(const Key('bestsync.card')), findsNothing);
        return;
      }
      expect(find.byKey(const Key('bestsync.card')), findsOneWidget);
      if (Features.coachSync) {
        expect(
          t.getTopLeft(find.byKey(const Key('bestsync.card'))).dy,
          greaterThan(t.getTopLeft(find.byKey(const Key('coachsync.card'))).dy),
        );
        expect(coachSyncText, contains('This switch never sends'));
        expect(coachSyncText, isNot(contains('It never sends')));
      }
      await reveal(t, find.byKey(const Key('bestsync.card')));
      expect(find.text(bestSyncTitle.toUpperCase()), findsOneWidget);
      expect(status(t), 'Off');
      expect(find.text(bestSyncText), findsOneWidget);
      expect(r.http.calls, isEmpty);
    },
  );

  testWidgets('Turn on sends, Stop and remove takes it back', (t) async {
    if (!Features.bestSync) return;
    final r = await pump(t);
    r.store.upsertWorkout(workout());
    await reveal(t, find.byKey(const Key('bestsync.on')));
    await t.tap(find.byKey(const Key('bestsync.on')));
    await t.pumpAndSettle();
    expect(status(t), 'On. Your desk deck is up to date.');
    expect(r.http.calls, ['DELETE v1/gym/bests', 'POST v1/gym/bests']);
    await reveal(t, find.byKey(const Key('bestsync.off')));
    await t.tap(find.byKey(const Key('bestsync.off')));
    await t.pumpAndSettle();
    expect(status(t), 'Off');
    expect(r.http.calls.last, 'DELETE v1/gym/bests');
  });

  testWidgets('404 says nothing: status stays On', (t) async {
    if (!Features.bestSync) return;
    final r = await pump(t);
    r.store.upsertWorkout(workout());
    r.http.postStatus = 404;
    await reveal(t, find.byKey(const Key('bestsync.on')));
    await t.tap(find.byKey(const Key('bestsync.on')));
    await t.pumpAndSettle();
    expect(status(t), 'On');
  });

  testWidgets('says so when what was sent is still there', (t) async {
    if (!Features.bestSync) return;
    final r = await pump(t);
    await reveal(t, find.byKey(const Key('bestsync.on')));
    await t.tap(find.byKey(const Key('bestsync.on')));
    await t.pumpAndSettle();
    r.http.status = 503;
    await reveal(t, find.byKey(const Key('bestsync.off')));
    await t.tap(find.byKey(const Key('bestsync.off')));
    await t.pumpAndSettle();
    expect(status(t), contains('not removed yet'));
  });

  testWidgets('dead key: can link again to remove it', (t) async {
    if (!Features.bestSync) return;
    final r = await pump(t);
    await reveal(t, find.byKey(const Key('bestsync.on')));
    await t.tap(find.byKey(const Key('bestsync.on')));
    await t.pumpAndSettle();
    await reveal(t, find.byKey(const Key('bestsync.card')));
    expect(find.byKey(const Key('bestsync.card')), findsOneWidget);
    expect(find.byKey(const Key('bestsync.relink')), findsNothing);
    r.http.status = 401;
    await reveal(t, find.byKey(const Key('bestsync.off')));
    await t.tap(find.byKey(const Key('bestsync.off')));
    await t.pumpAndSettle();
    expect(status(t), contains('still on your server'));
    expect(find.text('Link and remove'), findsOneWidget);
  });

  testWidgets(
    'not linked: link screen opens with bests wording; backing out stays off',
    (t) async {
      if (!Features.bestSync) return;
      final r = await pump(t, linked: false);
      await reveal(t, find.byKey(const Key('bestsync.on')));
      await t.tap(find.byKey(const Key('bestsync.on')));
      await t.pumpAndSettle();
      expect(find.text(bestSyncLinkText), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(r.sync.on, isFalse);
      expect(r.http.calls, isEmpty);
    },
  );

  testWidgets('finish, edit, delete and undo each sync bests', (t) async {
    final r = await pump(t);
    r.store.upsertWorkout(workout(reps: 8));
    await r.sync.turnOn();
    r.http.calls.clear();

    r.store.upsertWorkout(workout(reps: 10));
    r.deps.siblingEdited(uuid);
    await t.pump();
    expect(r.http.calls, ['POST v1/gym/bests']);

    r.http.calls.clear();
    r.store.deleteWorkout(uuid, now);
    r.deps.siblingDeleted(uuid, null);
    await t.pump();
    expect(r.http.calls, ['POST v1/gym/bests']);

    r.http.calls.clear();
    r.store.restoreWorkout(uuid);
    r.deps.siblingEnded(uuid);
    await t.pump();
    expect(r.http.calls, ['POST v1/gym/bests']);

    final n = r.http.calls.length;
    r.deps.siblingEdited(uuid);
    await t.pump();
    expect(r.http.calls, hasLength(n)); // nothing differs: nothing goes
  });

  testWidgets(
    'unlinking from sentence box removes bests first and blocks when offline',
    (t) async {
      if (!Features.coachNl || !Features.bestSync) return;
      final r = await pump(t);
      await r.sync.turnOn();
      r.http.status = 503;
      await reveal(t, find.byKey(const Key('nl.unlink')));
      await t.tap(find.byKey(const Key('nl.unlink')));
      await t.pumpAndSettle();
      expect(r.link.unlinks, 0);
      expect(r.sync.removing, isTrue);
      expect(
        find.textContaining('your bests could not be removed'),
        findsOneWidget,
      );

      ScaffoldMessenger.of(t.element(find.byType(SettingsTab)))
          .clearSnackBars();
      await t.pumpAndSettle();

      r.http.status = 200;
      await reveal(t, find.byKey(const Key('nl.unlink')));
      await t.tap(find.byKey(const Key('nl.unlink')));
      await t.pumpAndSettle();
      expect(r.link.unlinks, 1);
      expect(r.sync.removing, isFalse);
    },
  );

  testWidgets('relinking from bests card also relinks coach sync', (t) async {
    if (!Features.coachSync || !Features.bestSync) return;
    final r = await pump(t);
    r.store.upsertWorkout(workout());
    r.http.validToken = 'key';
    r.tokens.write('old');

    await reveal(t, find.byKey(const Key('coachsync.on')));
    await t.tap(find.byKey(const Key('coachsync.on')));
    await t.pumpAndSettle();
    await reveal(t, find.byKey(const Key('bestsync.on')));
    await t.tap(find.byKey(const Key('bestsync.on')));
    await t.pumpAndSettle();
    expect(r.coach.needsLink, isTrue);
    expect(r.sync.needsLink, isTrue);

    r.http.calls.clear();
    await reveal(t, find.byKey(const Key('bestsync.relink')));
    await t.tap(find.byKey(const Key('bestsync.relink')));
    await t.pumpAndSettle();
    await completeLink(t);

    expect(r.coach.needsLink, isFalse);
    expect(r.sync.needsLink, isFalse);
    await reveal(t, find.byKey(const Key('bestsync.card')));
    expect(find.byKey(const Key('bestsync.card')), findsOneWidget);
    expect(find.byKey(const Key('bestsync.relink')), findsNothing);
    expect(status(t), 'On. Your desk deck is up to date.');
    await reveal(t, find.byKey(const Key('coachsync.card')));
    expect(find.byKey(const Key('coachsync.card')), findsOneWidget);
    expect(find.byKey(const Key('coachsync.relink')), findsNothing);
    expect(
      t.widget<Text>(find.byKey(const Key('coachsync.status'))).data,
      'On. Your coach is up to date.',
    );
    final wipeAt = r.http.calls.indexOf('DELETE v1/overlay/app');
    final postAt = r.http.calls.indexOf('POST v1/gym/bests');
    expect(wipeAt, isNonNegative);
    expect(postAt, greaterThan(wipeAt));
  });

  testWidgets('relinking from coach card also relinks bests sync', (t) async {
    if (!Features.coachSync || !Features.bestSync) return;
    final r = await pump(t);
    r.store.upsertWorkout(workout());
    r.http.validToken = 'key';
    r.tokens.write('old');

    await reveal(t, find.byKey(const Key('coachsync.on')));
    await t.tap(find.byKey(const Key('coachsync.on')));
    await t.pumpAndSettle();
    await reveal(t, find.byKey(const Key('bestsync.on')));
    await t.tap(find.byKey(const Key('bestsync.on')));
    await t.pumpAndSettle();
    expect(r.coach.needsLink, isTrue);
    expect(r.sync.needsLink, isTrue);

    r.http.calls.clear();
    await reveal(t, find.byKey(const Key('coachsync.relink')));
    await t.tap(find.byKey(const Key('coachsync.relink')));
    await t.pumpAndSettle();
    await completeLink(t);

    expect(r.coach.needsLink, isFalse);
    expect(r.sync.needsLink, isFalse);
    await reveal(t, find.byKey(const Key('coachsync.card')));
    expect(find.byKey(const Key('coachsync.card')), findsOneWidget);
    expect(find.byKey(const Key('coachsync.relink')), findsNothing);
    expect(
      t.widget<Text>(find.byKey(const Key('coachsync.status'))).data,
      'On. Your coach is up to date.',
    );
    await reveal(t, find.byKey(const Key('bestsync.card')));
    expect(find.byKey(const Key('bestsync.card')), findsOneWidget);
    expect(find.byKey(const Key('bestsync.relink')), findsNothing);
    expect(status(t), 'On. Your desk deck is up to date.');
    final wipeAt = r.http.calls.indexOf('DELETE v1/overlay/app');
    final postAt = r.http.calls.indexOf('POST v1/gym/bests');
    expect(wipeAt, isNonNegative);
    expect(postAt, greaterThan(wipeAt));
  });

  testWidgets('linking from sentence box finishes bests removal', (t) async {
    if (!Features.coachNl || !Features.bestSync) return;
    final r = await pump(t);
    r.http.validToken = 'key';
    await reveal(t, find.byKey(const Key('bestsync.on')));
    await t.tap(find.byKey(const Key('bestsync.on')));
    await t.pumpAndSettle();

    // Dead key: unlinking from sentence box leaves bests removing, unlinked.
    r.tokens.write('old');
    await reveal(t, find.byKey(const Key('nl.unlink')));
    await t.tap(find.byKey(const Key('nl.unlink')));
    await t.pumpAndSettle();
    expect(r.sync.removing, isTrue);
    await reveal(t, find.byKey(const Key('nl.link')));
    expect(find.byKey(const Key('nl.link')), findsOneWidget);
    await t.tap(find.byKey(const Key('nl.link')));
    await t.pumpAndSettle();
    await completeLink(t);

    expect(r.sync.removing, isFalse);
    await reveal(t, find.byKey(const Key('bestsync.card')));
    expect(find.byKey(const Key('bestsync.card')), findsOneWidget);
    expect(status(t), 'Off');
    expect(find.byKey(const Key('bestsync.relink')), findsNothing);
  });
}
