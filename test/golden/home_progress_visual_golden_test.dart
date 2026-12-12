import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/notification_access.dart';
import 'package:gym_supreme/screens/progress_insights.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';
import 'package:gym_supreme/widgets/gym_home_hero.dart';
import 'package:gym_supreme/widgets/insight_cards.dart';

import '../screens/fixtures.dart' show pushPlan;
import '../screens/flaky_port.dart';
import '../screens/progress_fixtures.dart';
import '../screens/visual_fixtures.dart';
import 'ledger_fixture.dart';

class _Notifications implements NotificationAccess {
  @override
  Future<bool> enabled() async => true;
  @override
  Future<bool> request() async => true;
  @override
  Future<void> openSettings() async {}
  @override
  Future<bool> askedBefore() async => true;
  @override
  Future<void> markAsked() async {}
}

/// Gym Home hero and the insight-first Progress (Neon review 12-Dec): 360
/// wide at text scale 1.0 and 1.3, plus reduced motion. Synthetic data only:
/// four steady weeks of push / pull / legs, then a Thursday with push twice,
/// pull once and legs not yet. Names: visual_*.png.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    double textScale = 1.0,
    bool reduce = false,
    double height = 800,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height);
    final home = build();
    await tester.pumpWidget(ledgerWrap(home, reduceMotion: reduce));
    if (reduce) {
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    if (!reduce) await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  void variants(
    String name,
    Widget Function() build, {
    required double height,
    required double height13,
  }) {
    testWidgets(
      '$name default',
      (t) => shot(t, '${name}_default', build, height: height),
    );
    testWidgets(
      '$name 1.3x',
      (t) => shot(t, '${name}_1_3x', build, textScale: 1.3, height: height13),
    );
    testWidgets(
      '$name reduce motion',
      (t) => shot(t, '${name}_reduce', build, reduce: true, height: height),
    );
  }

  Widget page(Widget child) => Scaffold(
    backgroundColor: const Color(0xFFF6F6F2),
    body: SafeArea(
      child: ListView(padding: const EdgeInsets.all(16), children: [child]),
    ),
  );

  // Progress: the insight cards on their own (the lists below them are the
  // old goldens' business).
  variants(
    'visual_progress_insights',
    () => page(ProgressInsightsSection(insights: insightsOf(climbingView()))),
    height: 1500,
    height13: 1900,
  );
  variants(
    'visual_progress_first_week',
    () => page(ProgressInsightsSection(insights: insightsOf(firstData()))),
    height: 1000,
    height13: 1300,
  );
  testWidgets(
    'progress screen',
    (t) => shot(
      t,
      'visual_progress_screen_default',
      () => ProgressScreen(
        view: climbingView(),
        onOpenProfile: () {},
        onOpenLift: (_) {},
        onConfirm: (_) {},
        showDashboard: true,
      ),
      height: 3400,
    ),
  );

  // The home hero, each page first (reduced motion: no turn, final frame).
  List<HomePage> rotated(int by) {
    final p = homePagesOf(climbingView());
    return [...p.skip(by), ...p.take(by)];
  }

  for (var i = 0; i < 3; i++) {
    final id = ['week', 'lanes', 'streak'][i];
    for (final (suffix, scale) in const [('default', 1.0), ('1_3x', 1.3)]) {
      testWidgets(
        'hero $id $suffix',
        (t) => shot(
          t,
          'visual_home_hero_${id}_$suffix',
          () => page(GymHomeHero(pages: rotated(i))),
          textScale: scale,
          reduce: true,
          height: 520,
        ),
      );
    }
  }

  // Today in his build: the rotation hero injected (the flag is compile time),
  // then the week against his usual, then the last workout.
  Widget rotationHero() => RotationHeroCard(
    type: WorkoutType.push,
    title: 'Push',
    dayLine: 'ROTATION · DAY 1 OF 3',
    muscleLine: 'Chest · Shoulders · Triceps',
    plan: pushPlan,
    gymName: 'Condo gym',
    alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
    onStart: () {},
    onAlternative: (_) {},
    onPickMuscles: () {},
    onGymTap: () {},
    onRotation: () {},
    readyLine: 'Rested: last trained 5 days ago.',
  );

  GymDeps richDeps() {
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: progressCatalog,
      store: store,
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      random: Random(5),
    );
    final gym = engine.gymFromPreset('condo');
    engine.saveGym(gym);
    for (final w in climbingPush(gym: gym.id)) {
      store.upsertWorkout(w);
    }
    return GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: progressCatalog,
      appVersion: 'test',
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      store: store,
      notifications: _Notifications(),
    );
  }

  Future<void> today(
    WidgetTester tester,
    String name, {
    double textScale = 1.0,
    bool reduce = false,
  }) async {
    progressRunner = buildProgressInline;
    addTearDown(() => progressRunner = (i) => compute(buildProgressFrom, i));
    ledgerPhone(
      tester,
      textScale: textScale,
      height: textScale > 1 ? 2000 : 1500,
    );
    await tester.pumpWidget(
      ledgerWrap(
        GymRoot(
          deps: richDeps(),
          onOpenDiagnostics: () async {},
          todayHero: rotationHero(),
        ),
        reduceMotion: reduce,
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    if (!reduce) await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('home.hero')), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets(
    'today with hero default',
    (t) => today(t, 'visual_today_default', reduce: true),
  );
  testWidgets(
    'today with hero 1.3x',
    (t) => today(t, 'visual_today_1_3x', textScale: 1.3, reduce: true),
  );
}
