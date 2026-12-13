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
  @override
  Future<Object?> edit(Map<String, Object?> request) async {
    seen.add(request);
    if (failWith != null) throw failWith!;
    return reply;
  }
}

class SlowNl implements eng.NlClient {
  SlowNl(this.answer);
  final Future<Object?> answer;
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
    await t.pumpAndSettle();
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
    await pumpSession(t, 'add core to my rotation');
    final req = fake.seen.single;
    expect(req.keys.toSet(), {'sentence', 'catalog'});
    expect(req['sentence'], 'add core to my rotation');
    final wire = jsonEncode(req);
    expect(wire, contains('Condo gym'));
    expect(wire, isNot(contains('reps')));
    expect(wire, isNot(contains('weights_g')));
    expect(wire, isNot(contains('uuid')));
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

  testWidgets('429 says too many tries and opens the editor path', (t) async {
    fake.failWith = const eng.NlOffline('status 429');
    await pumpSession(t, 'add core');
    expect(find.textContaining('Too many tries'), findsOneWidget);
    expect(find.byKey(const Key('nl.editor')), findsOneWidget);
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
}
