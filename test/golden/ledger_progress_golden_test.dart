import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/body_screen.dart';
import 'package:gym_supreme/screens/lift_detail_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';

import '../screens/progress_fixtures.dart';
import '../screens/summary_fixtures.dart';
import 'ledger_fixture.dart';

/// Ledger goldens for the Progress family (spec section 5): 360 wide, dark,
/// three variants per screen (default, text scale 1.3, reduce motion), plus
/// the states the old Progress goldens covered at default. Long screens use
/// a taller surface so every section is built and in the picture.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    double textScale = 1.0,
    bool reduce = false,
    double height = 800,
  }) async {
    // The insight cards open every Progress screen (about 1000 dp, 1500 at
    // 1.3x), so the lists below them need that much more surface; a screen
    // with no history has no cards.
    final hasCards =
        (name.startsWith('ledger_progress') ||
            name.startsWith('ledger_dashboard')) &&
        !name.contains('new_user');
    final extra = !hasCards ? 0.0 : (textScale > 1 ? 1500.0 : 1000.0);
    ledgerPhone(tester, textScale: textScale, height: height + extra);
    final home = build();
    await tester.pumpWidget(ledgerWrap(home, reduceMotion: reduce));
    // Reduce motion must already be final on the first frame, so it is
    // pumped once: settling would hide a bar that only reaches height late.
    if (reduce) {
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
    // Asset art decodes outside fake time; without this it is a blank box.
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    if (!reduce) await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  /// default / 1.3x / reduce-motion for one screen.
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

  ProgressScreen progress(ProgressView v, {bool dashboard = false}) =>
      ProgressScreen(
        view: v,
        onOpenProfile: () {},
        onOpenLift: (_) {},
        onConfirm: (_) {},
        onEditFlag: (_) {},
        onIgnoreFlag: (_) {},
        showDashboard: dashboard,
      );

  variants(
    'ledger_progress',
    () => progress(view(sixWeeks(), profile: weighed('2026-11-20'))),
    height: 1650,
    height13: 1850,
  );
  variants(
    'ledger_dashboard',
    () => progress(
      view(typedWeeks(), profile: weighed('2026-11-20')),
      dashboard: true,
    ),
    height: 2720,
    height13: 3500,
  );

  LiftDetailScreen lift() => LiftDetailScreen(
    view: buildLiftDetailFrom(
      LiftDetailInput(
        ProgressInput(
          workouts: sixWeeks(),
          catalog: progressCatalog,
          gymNames: gymNames,
          profile: weighed('2026-11-20'),
          nowMs: progressNow,
          tzOffsetMin: 0,
        ),
        bench,
      ),
    )!,
    onConfirm: (_) {},
  );
  variants('ledger_lift', lift, height: 1780, height13: 2400);

  variants(
    'ledger_body',
    () => const BodyScreen(muscles: bodyMuscles, weeklyStreak: 6),
    height: 1400,
    height13: 1800,
  );

  // A long lift name in a strength row at text scale 1.3: two lines, readable.
  testWidgets(
    'long lift name 1.3x',
    (t) => shot(
      t,
      'ledger_progress_long_name_1_3x',
      () => progress(view(typoWorkouts(), profile: weighed('2026-11-20'))),
      textScale: 1.3,
      height: 1900,
    ),
  );

  // The tab as it is in his build: body map and verdict first, dashboard on.
  ProgressScreen tab(
    ProgressView v, {
    List<BodyMuscle> muscles = bodyMuscles,
    bool verdict = true,
  }) => ProgressScreen(
    view: v,
    onOpenProfile: () {},
    onOpenLift: (_) {},
    onConfirm: (_) {},
    showDashboard: true,
    // As flows wires it (stats tidy): recency map, days on the group rows.
    muscleDays: {for (final m in muscles) m.id: m.days},
    bodySection: BodySection(
      muscles: muscles,
      verdict: verdict
          ? const Readiness('Ready for Push', 'Last trained 5 days ago.')
          : null,
      collapseList: true,
      showStreak: false,
      recency: true,
    ),
  );
  testWidgets(
    'tab with body map',
    (t) => shot(
      t,
      'ledger_progress_tab_body',
      () => tab(view(typedWeeks(), profile: weighed('2026-11-20'))),
      height: 2400,
    ),
  );
  testWidgets(
    'new user',
    (t) => shot(
      t,
      'ledger_progress_new_user',
      () => tab(
        view(const []),
        muscles: [
          for (final m in bodyMuscles)
            BodyMuscle(id: m.id, name: m.name, days: null, resting: false),
        ],
        verdict: false,
      ),
      height: 1000,
    ),
  );

  // States the old goldens covered, at default.
  testWidgets(
    'no profile',
    (t) => shot(
      t,
      'ledger_progress_no_profile',
      () => progress(noProfile()),
      height: 1750,
    ),
  );
  testWidgets(
    'stale bodyweight',
    (t) => shot(
      t,
      'ledger_progress_stale_bodyweight',
      () => progress(staleBodyweight()),
      height: 1750,
    ),
  );
  testWidgets(
    'stale bodyweight 1.3x',
    (t) => shot(
      t,
      'ledger_progress_stale_bodyweight_1_3x',
      () => progress(staleBodyweight()),
      textScale: 1.3,
      height: 2000,
    ),
  );
  testWidgets(
    'rough e1RM',
    (t) => shot(
      t,
      'ledger_progress_rough',
      () => progress(roughE1rm()),
      height: 1400,
    ),
  );
  testWidgets(
    'first data',
    (t) => shot(
      t,
      'ledger_progress_first_data',
      () => progress(firstData()),
      height: 1700,
    ),
  );
  testWidgets(
    'big number to confirm',
    (t) => shot(
      t,
      'ledger_progress_flagged',
      () => progress(view(typoWorkouts(), profile: weighed('2026-11-20'))),
      height: 1500,
    ),
  );
}
