import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/platform/hs_brief.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/cut2/rotation_hero.dart';

import '../screens/fixtures.dart' show pushPlan;
import '../screens/flaky_port.dart';
import '../support/hs_brief_fakes.dart';
import 'ledger_fixture.dart';

/// Today with Health Supreme's row: a score, a dash, "Take it easy" and no
/// row at all. Synthetic data only.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  final now = DateTime(2026, 12, 1, 9);

  Future<void> shot(
    WidgetTester tester,
    String name,
    Map<String, Object?>? reply, {
    double textScale = 1.0,
  }) async {
    final engine = eng.GymEngine(
      catalog: catalog,
      store: eng.MemoryStore(),
      nowMs: () => now.millisecondsSinceEpoch,
      tzOffsetMin: () => 0,
      random: Random(5),
    );
    engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
    ledgerPhone(tester, textScale: textScale, height: 1300);
    await tester.pumpWidget(
      ledgerWrap(
        GymRoot(
          deps: GymDeps(
            engine: engine,
            port: FlakyPort(),
            catalog: catalog,
            appVersion: 'test',
            nowMs: () => now.millisecondsSinceEpoch,
            tzOffsetMin: () => 0,
            healthBrief: HsBriefReader(
              transport: FakeBriefTransport(reply),
              now: () => now,
            ),
          ),
          todayHero: RotationHeroCard(
            type: WorkoutType.push,
            title: 'Push',
            dayLine: 'ROTATION · DAY 1 OF 3',
            muscleLine: 'Chest · Shoulders · Triceps',
            plan: pushPlan,
            alternatives: const [('pull', 'Pull')],
            onStart: () {},
            onAlternative: (_) {},
            onPickMuscles: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets('score', (t) => shot(t, 'health_row_score', briefReply(now)));
  testWidgets(
    'score at 1.3',
    (t) => shot(t, 'health_row_score_13', briefReply(now), textScale: 1.3),
  );
  testWidgets(
    'dash',
    (t) => shot(
      t,
      'health_row_dash',
      briefReply(now, extra: {'score_day': '2026-11-30'}),
    ),
  );
  testWidgets(
    'take it easy',
    (t) => shot(
      t,
      'health_row_easy',
      briefReply(
        now,
        extra: {'recovery_pct': 31, 'hrv_delta_pct': -18.0, 'sleep_min': 312},
      ),
    ),
  );
  testWidgets('absent', (t) => shot(t, 'health_row_absent', null));
}
