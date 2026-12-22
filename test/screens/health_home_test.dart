import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/session_strain.dart';
import 'package:gym_supreme/platform/hs_brief.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/live_controller.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';

import '../support/hs_brief_fakes.dart';
import 'fixtures.dart';
import 'flaky_port.dart';
import 'nav_helpers.dart';

/// Health Supreme on Today, the strain tap into Health Supreme and the
/// `gymsupreme://` links, through the real flows. Synthetic data only.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  const row = Key('today.health');
  const score = Key('today.health.score');

  late int now;
  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late FlakyPort port;
  late String gymId;
  late FakeBriefTransport transport;
  late List<String?> opened;

  setUp(() {
    // 10:00 on the phone.
    now = DateTime(2026, 11, 24, 10).millisecondsSinceEpoch;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(7),
    );
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', [
      for (var kg = 2; kg <= 24; kg += 2) kg * 1000,
    ]);
    engine.saveGym(g);
    gymId = g.id;
    port = FlakyPort();
    transport = FakeBriefTransport(null);
    opened = [];
  });

  DateTime clock() => DateTime.fromMillisecondsSinceEpoch(now);

  GymDeps deps({FakeLinks? links, SessionStrainStore? strain}) => GymDeps(
    engine: engine,
    port: port,
    catalog: catalog,
    appVersion: 'test',
    nowMs: () => now,
    tzOffsetMin: () => 480,
    store: store,
    strain: strain,
    links: links,
    healthBrief: HsBriefReader(transport: transport, now: clock),
    openHealth: (link) async => opened.add(link),
  );

  Future<void> pump(WidgetTester tester, GymDeps d) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: GymRoot(deps: d, todayHero: const SizedBox(height: 40)),
      ),
    );
    await tester.pumpAndSettle();
  }

  LiveController controller() => LiveController(
    store: store,
    engine: engine,
    port: port,
    nowMs: () => now,
    tzOffsetMin: 480,
    tick: const Duration(days: 1),
  );

  Future<LiveController> oneSet() async {
    final c = controller();
    await c.start(
      engine.suggest(
        gymId: gymId,
        muscleIds: const ['chest', 'front-delts', 'side-delts', 'triceps'],
        typeId: 'push',
      ),
    );
    await c.load(1);
    now += 60000;
    await c.done();
    now += 60000;
    return c;
  }

  Future<String> stored() async {
    final c = await oneSet();
    final uuid = (await c.finish())!;
    c.dispose();
    return uuid;
  }

  Text scoreText(WidgetTester t) => t.widget<Text>(find.byKey(score));

  group('Health row', () {
    testWidgets('absent app: no row', (tester) async {
      await pump(tester, deps());
      expect(transport.fetches, greaterThan(0));
      expect(find.byKey(row), findsNothing);
    });

    testWidgets('a stale brief: no row', (tester) async {
      transport.reply = briefReply(
        clock(),
        extra: {'as_of': now ~/ 1000 - 19 * 3600},
      );
      await pump(tester, deps());
      expect(find.byKey(row), findsNothing);
    });

    testWidgets('today: score, change and line; a tap opens Health', (
      tester,
    ) async {
      final h = tester.ensureSemantics();
      transport.reply = briefReply(clock());
      await pump(tester, deps());
      expect(scoreText(tester).data, '71');
      expect(find.text('+4 vs last week'), findsOneWidget);
      expect(
        find.text('Recovery 84%, HRV up 9%, slept 7h 42m'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('Health score 71.*Opens Health Supreme')),
        findsOneWidget,
      );
      expect(tester.getSize(find.byKey(row)).height, greaterThanOrEqualTo(48));
      await tester.tap(find.byKey(row));
      expect(opened, ['healthsupreme://today']);
      h.dispose();
    });

    testWidgets("another day's score is a dash, never the number", (
      tester,
    ) async {
      transport.reply = briefReply(clock(), extra: {'score_day': '2026-11-23'});
      await pump(tester, deps());
      expect(scoreText(tester).data, '\u2013');
      expect(find.text('71'), findsNothing);
      expect(find.textContaining('last week'), findsNothing);
    });

    testWidgets('no score_day: the line without a score', (tester) async {
      transport.reply = briefReply(clock())
        ..remove('score_day')
        ..remove('score')
        ..remove('score_delta');
      await pump(tester, deps());
      expect(find.byKey(row), findsOneWidget);
      expect(find.byKey(score), findsNothing);
      expect(find.text('HEALTH'), findsOneWidget);
    });

    testWidgets('midnight turns the number into a dash', (tester) async {
      now = DateTime(2026, 11, 24, 23, 59).millisecondsSinceEpoch;
      transport.reply = briefReply(clock());
      await pump(tester, deps());
      expect(scoreText(tester).data, '71');
      now += 2 * 60000;
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(scoreText(tester).data, '\u2013');
    });

    testWidgets("yesterday's recovery is never shown as today's", (
      tester,
    ) async {
      transport.reply = briefReply(
        clock(),
        extra: {'readiness_day': '2026-11-23', 'recovery_pct': 20},
      );
      await pump(tester, deps());
      expect(find.textContaining('ecovery'), findsNothing);
      expect(find.textContaining('Take it easy'), findsNothing);
      expect(scoreText(tester).data, '71');
    });

    testWidgets('midnight drops the line while the app stays open', (
      tester,
    ) async {
      now = DateTime(2026, 11, 24, 23, 59).millisecondsSinceEpoch;
      transport.reply = briefReply(clock());
      await pump(tester, deps());
      expect(find.byKey(const Key('today.health.line')), findsOneWidget);
      now += 2 * 60000;
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('today.health.line')), findsNothing);
    });

    testWidgets('resume reads it again', (tester) async {
      await pump(tester, deps());
      expect(find.byKey(row), findsNothing);
      transport.reply = briefReply(clock());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(row), findsOneWidget);
    });
  });

  testWidgets('strain on the workout page opens that session', (tester) async {
    final strains = await SessionStrainStore.open(
      MemoryStrainStorage(),
      nowSec: () => now ~/ 1000,
    );
    final uuid = await stored();
    await strains.apply(
      SessionStrain(
        id: uuid,
        startTs: now ~/ 1000 - 300,
        endTs: now ~/ 1000,
        strain: 11.4,
        covered: 0.99,
        isFinal: true,
        scoredAt: now ~/ 1000,
      ),
    );
    final links = FakeLinks();
    await pump(tester, deps(links: links, strain: strains));
    links.send('gymsupreme://workout/$uuid');
    await tester.pumpAndSettle();
    await tester.tap(find.text('11.4'));
    expect(opened, ['healthsupreme://session/$uuid']);
  });

  group('links', () {
    testWidgets('the link that opened the app shows that workout', (
      tester,
    ) async {
      final uuid = await stored();
      await pump(tester, deps(links: FakeLinks('gymsupreme://workout/$uuid')));
      expect(find.byType(WorkoutDetailScreen), findsOneWidget);
      await systemBack(tester);
      expect(find.byType(WorkoutDetailScreen), findsNothing);
    });

    testWidgets('a repeat does not stack; today goes home', (tester) async {
      final uuid = await stored();
      final links = FakeLinks();
      await pump(tester, deps(links: links));
      await openTab(tester, 'History');
      expect(find.byType(HistoryRowTile), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        links.send('gymsupreme://workout/$uuid');
        await tester.pumpAndSettle();
      }
      expect(find.byType(WorkoutDetailScreen), findsOneWidget);
      await systemBack(tester);
      expect(find.byType(WorkoutDetailScreen), findsNothing);
      links.send('gymsupreme://workout/$uuid');
      await tester.pumpAndSettle();
      links.send('gymsupreme://today');
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutDetailScreen), findsNothing);
      expect(find.text('GYM SUPREME'), findsOneWidget);
    });

    testWidgets('unknown or malformed: nothing opens', (tester) async {
      await stored();
      final links = FakeLinks('gymsupreme://workout/nothing-here-1');
      await pump(tester, deps(links: links));
      links.send('gymsupreme://workout/../../x');
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutDetailScreen), findsNothing);
      expect(find.text('GYM SUPREME'), findsOneWidget);
    });

    testWidgets('a live workout is never interrupted', (tester) async {
      final uuid = await stored();
      // A second, unfinished session on its first set: Today offers Resume.
      final s = eng.Session.start(
        engine.suggest(gymId: gymId, muscleIds: const ['chest']),
        nowMs: now,
        tzOffsetMin: 480,
      );
      await port.startSession(s.encode());
      await port.submitSnapshot(eng.Session.pause(s, nowMs: now).encode(), 0);
      final links = FakeLinks();
      await pump(tester, deps(links: links));
      await tester.tap(find.text('Resume'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final live = find.byType(LiveFlow);
      expect(live, findsOneWidget);
      for (final l in ['gymsupreme://today', 'gymsupreme://workout/$uuid']) {
        links.send(l);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(live, findsOneWidget, reason: l);
        expect(find.byType(WorkoutDetailScreen), findsNothing, reason: l);
      }
      // Pause and leave, so the live clock stops.
      await tester.tap(find.byKey(const Key('live.pause')));
      await tester.pumpAndSettle();
    });
  });
}
