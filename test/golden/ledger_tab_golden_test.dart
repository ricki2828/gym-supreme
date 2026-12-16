import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/notification_access.dart';
import 'package:gym_supreme/screens/progress_model.dart';

import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import '../screens/fixtures.dart' show pushPlan;
import '../screens/flaky_port.dart';
import '../screens/nav_helpers.dart';
import '../screens/progress_fixtures.dart';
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

/// Ledger goldens for the four tab roots (spec section 5): 360 x 800, dark,
/// default / text scale 1.3 / reduce motion. Drawn flags-off, like the other
/// goldens. Names: ledger_tab_{today,history,progress,settings}_{default,
/// 1_3x,reduce}.png.
void main() {
  late GymDeps deps;

  setUp(() {
    progressRunner = buildProgressInline;
    addTearDown(() => progressRunner = (i) => compute(buildProgressFrom, i));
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
    for (var i = 0; i < 8; i++) {
      store.upsertWorkout(
        workout(
          'w$i',
          40 - i * 5,
          [
            set(bench, 1, 40, 8),
            set(bench, 2, 60 + i * 2.5, 5),
            set(bench, 3, 60 + i * 2.5, 5),
          ],
          gym: gym.id,
          type: i.isEven ? 'push' : 'pull',
        ),
      );
    }
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: progressCatalog,
      appVersion: 'test',
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      store: store,
      notifications: _Notifications(),
    );
  });

  Future<void> shot(
    WidgetTester tester,
    String tab,
    String name, {
    double textScale = 1.0,
    bool reduce = false,
    Widget? hero,
    double height = 800,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height);
    await tester.pumpWidget(
      ledgerWrap(
        GymRoot(deps: deps, onOpenDiagnostics: () async {}, todayHero: hero),
        reduceMotion: reduce,
      ),
    );
    await tester.pumpAndSettle();
    if (tab != 'Today') await openTab(tester, tab);
    // Asset art decodes outside fake time; without this it is a blank box.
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

  for (final (tab, slug) in const [
    ('Today', 'today'),
    ('History', 'history'),
    ('Progress', 'progress'),
    ('Settings', 'settings'),
  ]) {
    testWidgets(
      '$tab default',
      (t) => shot(t, tab, 'ledger_tab_${slug}_default'),
    );
    testWidgets(
      '$tab 1.3x',
      (t) => shot(t, tab, 'ledger_tab_${slug}_1_3x', textScale: 1.3),
    );
    testWidgets(
      '$tab reduce motion',
      (t) => shot(t, tab, 'ledger_tab_${slug}_reduce', reduce: true),
    );
  }

  // A new install: nothing logged, so the mascot and the starting weights.
  testWidgets('Today cold', (t) async {
    final store = eng.MemoryStore();
    final engine = eng.GymEngine(
      catalog: progressCatalog,
      store: store,
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      random: Random(5),
    );
    engine.saveGym(engine.gymFromPreset('condo'));
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: progressCatalog,
      appVersion: 'test',
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      store: store,
      notifications: _Notifications(),
    );
    await shot(t, 'Today', 'ledger_tab_today_cold');
  });

  // Ricki's build has rotation on, so his Today leads with the hero. The flag
  // is compile-time (goldens are drawn flags-off), so the hero card is
  // injected, as the today_hero_* goldens do.
  Widget rotationHero() => RotationHeroCard(
    type: WorkoutType.push,
    title: 'Push',
    dayLine: 'ROTATION · DAY 1 OF 3',
    muscleLine: 'Chest · Shoulders · Triceps',
    plan: pushPlan,
    alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
    onStart: () {},
    onAlternative: (_) {},
    onPickMuscles: () {},
    onRotation: () {},
    readyLine: 'Rested: last trained 5 days ago.',
    // The live app always passes these, so the default Today shows the
    // shaping row; not editing.
    minutes: 45,
    onMinutes: (_) {},
    onToggleEdit: () {},
  );

  testWidgets(
    'Today rotation default',
    (t) => shot(
      t,
      'Today',
      'ledger_tab_today_rotation_default',
      hero: rotationHero(),
    ),
  );
  testWidgets(
    'Today rotation 1.3x',
    (t) => shot(
      t,
      'Today',
      'ledger_tab_today_rotation_1_3x',
      textScale: 1.3,
      hero: rotationHero(),
    ),
  );
  testWidgets(
    'Today rotation reduce motion',
    (t) => shot(
      t,
      'Today',
      'ledger_tab_today_rotation_reduce',
      reduce: true,
      hero: rotationHero(),
    ),
  );

  // The everyday Today on a 360 x 640 phone: START must be fully on screen
  // above the tab bar, with the shaping row and the coach chip in the build.
  Widget everydayHero({String? warning}) => RotationHeroCard(
    type: WorkoutType.push,
    title: 'Push',
    dayLine: 'ROTATION · DAY 1 OF 3',
    muscleLine: 'Chest · Shoulders · Triceps',
    plan: pushPlan,
    alternatives: const [('pull', 'Pull'), ('legs', 'Legs')],
    onStart: () {},
    onAlternative: (_) {},
    onPickMuscles: () {},
    onRotation: () {},
    readyLine: 'Rested: last trained 5 days ago.',
    minutes: 45,
    onMinutes: (_) {},
    onToggleEdit: () {},
    warning: warning,
    onWarningAccept: warning == null ? null : () {},
  );
  testWidgets(
    'Today everyday 360x640',
    (t) => shot(
      t,
      'Today',
      'ledger_tab_today_everyday_640',
      hero: everydayHero(),
      height: 640,
    ),
  );
  testWidgets(
    'Today everyday 360x640 at 1.3x',
    (t) => shot(
      t,
      'Today',
      'ledger_tab_today_everyday_640_1_3x',
      textScale: 1.3,
      hero: everydayHero(),
      height: 640,
    ),
  );
  // The warning line sits between the title and START; START must still be
  // fully on screen on a 360 x 640 phone.
  const warn = 'Chest · Triceps trained yesterday — do Pull instead?';
  testWidgets(
    'Today everyday warning 360x640',
    (t) => shot(
      t,
      'Today',
      'ledger_tab_today_warning_640',
      hero: everydayHero(warning: warn),
      height: 640,
    ),
  );
  testWidgets(
    'Today everyday warning 360x640 at 1.3x',
    (t) => shot(
      t,
      'Today',
      'ledger_tab_today_warning_640_1_3x',
      textScale: 1.3,
      hero: everydayHero(warning: warn),
      height: 640,
    ),
  );
}
