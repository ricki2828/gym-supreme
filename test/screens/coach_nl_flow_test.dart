import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/coach_nl_flow.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import 'fixtures.dart';
import 'flaky_port.dart';

/// The sentence box through consent, ask, preview, apply and Undo, against a
/// fake client. Synthetic data only; no network.
class FakeNl implements eng.NlClient {
  Object? reply;
  Object? failWith;
  final List<Map<String, Object?>> seen = [];
  int aborts = 0;
  @override
  void abort() => aborts++;
  @override
  Future<Object?> edit(Map<String, Object?> request) async {
    seen.add(request);
    if (failWith != null) throw failWith!;
    return reply;
  }
}

class FlakyStore extends eng.MemoryStore {
  int failOn = -1;
  int n = 0;
  @override
  void upsertGym(eng.Gym gym) {
    n++;
    if (n == failOn) throw StateError('disk full');
    super.upsertGym(gym);
  }
}

class SlowNl implements eng.NlClient {
  SlowNl(this.answer);
  final Future<Object?> answer;
  int aborts = 0;
  @override
  void abort() => aborts++;
  @override
  Future<Object?> edit(Map<String, Object?> request) => answer;
}

void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late FakeNl fake;
  late GymDeps deps;
  var persisted = 0;

  setUp(() {
    persisted = 0;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => 1000,
      tzOffsetMin: () => 0,
    );
    engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
    fake = FakeNl();
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlClient: fake,
      persist: () => persisted++,
    );
  });

  Future<void> pumpSession(
    WidgetTester t,
    String sentence, {
    bool editor = false,
    bool settle = true,
  }) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: NlSessionScreen(
          deps: deps,
          sentence: sentence,
          startInEditor: editor,
        ),
      ),
    );
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump();
    }
  }

  const good = {
    'edits': [
      {'op': 'add_block', 'block': 'core', 'day': null, 'minutes': 15},
      {'op': 'add_equipment', 'gym': 'Condo gym', 'item': 'rower'},
      {
        'op': 'add_gym',
        'name': 'Garage gym',
        'equipment': ['dumbbells'],
      },
      {'op': 'rm_rf', 'x': 1},
    ],
    'note': null,
  };

  testWidgets('request is the sentence and names only', (t) async {
    fake.reply = good;
    final gymId = engine.gyms().single.id;
    store.upsertWorkout(
      eng.WorkoutRecord(
        uuid: 'secret-workout-uuid',
        gymId: gymId,
        startedAtMs: 1700000000000,
        tzOffsetMin: 0,
        endedAtMs: 1700003600000,
        sets: const [
          eng.SetRecord(
            setId: 'set-secret',
            exerciseId: 'secret-exercise',
            exerciseName: 'Secret Squat',
            exercisePosition: 0,
            setOrdinal: 1,
            completion: eng.Completion.adjusted,
            skipped: false,
            kind: eng.SetKind.reps,
            loadG: 123456,
            reps: 7,
          ),
        ],
      ),
    );
    await pumpSession(t, 'add core to my rotation');
    final req = fake.seen.single;
    expect(req.keys.toSet(), {'sentence', 'catalog'});
    expect(req['sentence'], 'add core to my rotation');
    final wire = jsonEncode(req);
    expect(wire, contains('Condo gym'));
    expect(wire, isNot(contains('reps')));
    expect(wire, isNot(contains('weights_g')));
    expect(wire, isNot(contains('uuid')));
    expect(wire, isNot(contains('secret')));
    expect(wire, isNot(contains('Secret')));
    expect(wire, isNot(contains('123456')));
    expect(wire, isNot(contains('1700000')));
  });

  testWidgets('preview drops the unknown op; apply makes the edits; undo', (
    t,
  ) async {
    fake.reply = good;
    await pumpSession(t, 'do it');
    expect(find.byKey(const Key('nl.toggle.2')), findsOneWidget);
    expect(find.byKey(const Key('nl.toggle.3')), findsNothing);
    expect(find.byKey(const Key('nl.dropped')), findsOneWidget);
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(c2.loadRotation(store).order, contains('core'));
    expect(engine.gyms().map((g) => g.name), contains('Garage gym'));
    expect(
      engine.gyms().firstWhere((g) => g.name == 'Condo gym').has('rower'),
      isTrue,
    );
    expect(persisted, greaterThan(0));
    await t.tap(find.byKey(const Key('nl.undo')));
    await t.pumpAndSettle();
    expect(c2.loadRotation(store).order, isNot(contains('core')));
    expect(engine.gyms().map((g) => g.name), ['Condo gym']);
    expect(engine.gyms().single.has('rower'), isFalse);
  });

  testWidgets('a switched-off edit is not applied', (t) async {
    fake.reply = good;
    await pumpSession(t, 'do it');
    await t.tap(find.byKey(const Key('nl.toggle.2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(engine.gyms().map((g) => g.name), ['Condo gym']);
    expect(c2.loadRotation(store).order, contains('core'));
  });

  testWidgets('Cancel changes nothing', (t) async {
    fake.reply = good;
    await pumpSession(t, 'do it');
    final before = c2.loadRotation(store).order;
    await t.tap(find.byKey(const Key('nl.cancel')));
    await t.pumpAndSettle();
    expect(c2.loadRotation(store).order, before);
    expect(engine.gyms(), hasLength(1));
  });

  testWidgets('an answer with nothing valid opens the editor path', (t) async {
    fake.reply = {
      'edits': [
        {'op': 'add_block', 'block': 'plyo'},
      ],
      'note': 'I do not know plyo',
    };
    await pumpSession(t, 'add plyos');
    expect(find.text('Nothing to change'), findsOneWidget);
    expect(find.textContaining("Can't add plyo yet."), findsOneWidget);
    expect(find.textContaining('I do not know plyo'), findsOneWidget);
    expect(find.byKey(const Key('nl.editor')), findsOneWidget);
  });

  for (final c in <(String, Object)>[
    ('offline', eng.NlOffline('x')),
    ('a crash', StateError('boom')),
  ]) {
    testWidgets('${c.$1}: the offline card, then the editor', (t) async {
      fake.failWith = c.$2;
      await pumpSession(t, 'add core');
      expect(find.byKey(const Key('nl.offline')), findsOneWidget);
      await t.tap(find.byKey(const Key('nl.editor')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('nl.ed.block')), findsOneWidget);
      expect(find.byKey(const Key('nl.ed.equip')), findsOneWidget);
      expect(find.byKey(const Key('nl.ed.gym')), findsOneWidget);
    });
  }

  testWidgets('a mixed answer lists the unsupported block without a switch', (
    t,
  ) async {
    fake.reply = {
      'edits': [
        {'op': 'add_block', 'block': 'plyometrics', 'day': 'Thursday'},
        {'op': 'add_block', 'block': 'core'},
      ],
    };
    await pumpSession(t, 'add plyos and core');
    expect(find.text("Can't add plyometrics yet"), findsOneWidget);
    expect(find.byKey(const Key('nl.toggle.0')), findsNothing);
    expect(find.byKey(const Key('nl.toggle.1')), findsOneWidget);
    expect(find.text('Apply all'), findsOneWidget);
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(c2.loadRotation(store).order, contains('core'));
    expect(c2.loadRotation(store).order, isNot(contains('plyometrics')));
  });

  testWidgets('waiting shows progress and Cancel leaves without applying', (
    t,
  ) async {
    final gate = Completer<Object?>();
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlClient: SlowNl(gate.future),
    );
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Builder(
          builder: (ctx) => TextButton(
            key: const Key('open'),
            onPressed: () => Navigator.of(ctx).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    NlSessionScreen(deps: deps, sentence: 'add core'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('nl.loading')), findsOneWidget);
    await t.tap(find.byKey(const Key('nl.cancel.loading')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('nl.loading')), findsNothing);
    gate.complete(good); // a late answer after Cancel changes nothing
    await t.pumpAndSettle();
    expect(c2.loadRotation(store).order, isNot(contains('core')));
  });

  for (final c in <(String, String, String)>[
    ('status 429', 'Coach is busy', 'nl.offline'),
    ('status 503', 'Coach is busy', 'nl.offline'),
    ('timeout', 'Coach is busy', 'nl.offline'),
    ('status 404', 'Coach is not available', 'nl.offline'),
    ('status 401', 'Coach is not available', 'nl.offline'),
    ('unlinked', 'Coach is not available', 'nl.offline'),
    ('status 422', 'Coach could not answer', 'nl.offline'),
    ('status 302', 'Coach could not answer', 'nl.offline'),
    ('SocketException', 'Coach is offline', 'nl.offline'),
  ]) {
    testWidgets('${c.$1}: "${c.$2}" and the editor path', (t) async {
      fake.failWith = eng.NlOffline(c.$1);
      await pumpSession(t, 'add core');
      expect(find.text(c.$2), findsOneWidget);
      expect(find.byKey(Key(c.$3)), findsOneWidget);
      expect(find.byKey(const Key('nl.editor')), findsOneWidget);
    });
  }

  testWidgets('Apply twice quickly applies once', (t) async {
    fake.reply = good;
    await pumpSession(t, 'do it');
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(persisted, 1);
    expect(engine.gyms().where((g) => g.name == 'Garage gym'), hasLength(1));
  });

  testWidgets('the done card lists only what changed', (t) async {
    fake.reply = {
      'edits': [
        {'op': 'add_block', 'block': 'core'},
        {'op': 'add_equipment', 'gym': 'Condo gym', 'item': 'dumbbells'},
      ],
    };
    await pumpSession(t, 'do it');
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(find.textContaining('Core block'), findsOneWidget);
    expect(find.textContaining('Equipment at Condo gym'), findsNothing);
    expect(find.textContaining('already there'), findsOneWidget);
  });

  testWidgets('a failing apply changes nothing and can be retried', (t) async {
    final flaky = FlakyStore();
    store = flaky;
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => 1000,
      tzOffsetMin: () => 0,
    );
    engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlClient: fake,
    );
    fake.reply = good;
    await pumpSession(t, 'do it');
    flaky.failOn = flaky.n + 2; // the equipment save succeeds, the gym throws
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(
      find.byKey(const Key('nl.apply')),
      findsOneWidget,
      reason: 'still on the preview',
    );
    expect(c2.loadRotation(store).order, isNot(contains('core')));
    expect(engine.gyms().map((g) => g.name), ['Condo gym']);
    expect(engine.gyms().single.has('rower'), isFalse);
    flaky.failOn = -1;
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(c2.loadRotation(store).order, contains('core'));
  });

  testWidgets('Cancel while waiting aborts the request', (t) async {
    final gate = Completer<Object?>();
    final slow = SlowNl(gate.future);
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlClient: slow,
    );
    await pumpSession(t, 'add core', settle: false);
    await t.tap(find.byKey(const Key('nl.cancel.loading')));
    await t.pumpAndSettle();
    expect(slow.aborts, 1);
  });

  testWidgets('leaving the screen while waiting aborts the request', (t) async {
    final gate = Completer<Object?>();
    final slow = SlowNl(gate.future);
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
      nlClient: slow,
    );
    await pumpSession(t, 'add core', settle: false);
    await t.pumpWidget(const SizedBox.shrink());
    expect(slow.aborts, 1);
  });

  testWidgets('no client at all is offline', (t) async {
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      store: store,
    );
    await pumpSession(t, 'add core');
    expect(find.text('Coach is offline'), findsOneWidget);
  });

  testWidgets('retry asks again', (t) async {
    fake.failWith = const eng.NlOffline();
    await pumpSession(t, 'add core');
    fake
      ..failWith = null
      ..reply = good;
    await t.tap(find.byKey(const Key('nl.retry')));
    await t.pumpAndSettle();
    expect(fake.seen, hasLength(2));
    expect(find.byKey(const Key('nl.apply')), findsOneWidget);
  });

  testWidgets('editor: add block, then review and apply the same ops', (
    t,
  ) async {
    await pumpSession(t, '', editor: true);
    await t.tap(find.byKey(const Key('nl.ed.block')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.block.core')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.ed.review')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(c2.loadRotation(store).order, contains('core'));
    expect(fake.seen, isEmpty, reason: 'the editor never calls the network');
  });

  testWidgets('editor: gym equipment ticks become add_equipment', (t) async {
    await pumpSession(t, '', editor: true);
    await t.tap(find.byKey(const Key('nl.ed.equip')));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Condo gym'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('nl.item.rower')));
    await t.tap(find.byKey(const Key('nl.item.rower')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('nl.save')));
    await t.tap(find.byKey(const Key('nl.save')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.ed.review')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    expect(engine.gyms().single.has('rower'), isTrue);
  });

  testWidgets('editor: add gym needs a new name', (t) async {
    await pumpSession(t, '', editor: true);
    await t.tap(find.byKey(const Key('nl.ed.gym')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('nl.gym.name')), 'condo GYM');
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('nl.save')));
    await t.tap(find.byKey(const Key('nl.save')));
    await t.pumpAndSettle();
    expect(
      find.byKey(const Key('nl.ed.review')),
      findsNothing,
      reason: 'a name already taken saves nothing',
    );
    await t.enterText(find.byKey(const Key('nl.gym.name')), 'Garage gym');
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('nl.item.dumbbells')));
    await t.tap(find.byKey(const Key('nl.item.dumbbells')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('nl.save')));
    await t.tap(find.byKey(const Key('nl.save')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.ed.review')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.apply')));
    await t.pumpAndSettle();
    final g = engine.gyms().firstWhere((g) => g.name == 'Garage gym');
    expect(g.equipmentIds, {'dumbbells'});
  });

  group('consent', () {
    Future<void> pumpButton(WidgetTester t) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                key: const Key('go'),
                onPressed: () => openCoachNl(ctx, deps, 'add core'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('Not now sends nothing and stays off', (t) async {
      fake.reply = good;
      await pumpButton(t);
      await t.tap(find.byKey(const Key('go')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('nl.consent')), findsOneWidget);
      await t.tap(find.byKey(const Key('nl.notnow')));
      await t.pumpAndSettle();
      expect(fake.seen, isEmpty);
      expect(eng.loadNlConsent(store), isFalse);
    });

    testWidgets('Allow is remembered; revoke turns it off again', (t) async {
      fake.reply = good;
      await pumpButton(t);
      await t.tap(find.byKey(const Key('go')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('nl.allow')));
      await t.pumpAndSettle();
      expect(fake.seen, hasLength(1));
      expect(eng.loadNlConsent(store), isTrue);
      revokeNlConsent(deps);
      expect(eng.loadNlConsent(store), isFalse);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('go')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('nl.consent')), findsOneWidget);
      expect(
        fake.seen,
        hasLength(1),
        reason: 'revoked: asks again, sends nothing',
      );
    });
  });

  testWidgets('new gym: no bodyweight tick, and its name field is let go', (
    t,
  ) async {
    await pumpSession(t, 'add a gym', editor: true);
    await t.tap(find.byKey(const Key('nl.ed.gym')));
    await t.pumpAndSettle();
    final name = t
        .widget<TextField>(find.byKey(const Key('nl.gym.name')))
        .controller!;
    final bodyweight = find.byKey(const Key('nl.item.bodyweight'));
    final offered = bodyweight.evaluate().length;
    await t.ensureVisible(find.byKey(const Key('nl.checklist.cancel')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nl.checklist.cancel')));
    await t.pumpAndSettle();
    expect(offered, 0);
    expect(() => name.addListener(() {}), throwsFlutterError);
  });
}
