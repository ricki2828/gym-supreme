import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/flows/flows.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'lift_stats_fixtures.dart';
import 'nav_helpers.dart';

/// The whole way through the app. The flags are compile-time, so this only
/// runs with `--dart-define=GS_FEATURES=rotation,planner,zones,reststats,...`
/// (its own CI step).
void main() {
  final skip = !(Features.restStats && Features.zones && Features.rotation);
  late int now;
  late eng.GymEngine engine;
  late FlakyPort port;
  late GymDeps deps;

  setUp(() {
    now = DateTime.utc(2026, 11, 24, 1).millisecondsSinceEpoch;
    final store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: liftCatalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      random: Random(5),
    );
    engine.saveGym(engine.gymFromPreset('condo'));
    port = FlakyPort();
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: liftCatalog,
      nowMs: () => now,
      tzOffsetMin: () => 480,
      store: store,
    );
  });

  final sheet = find.byKey(const Key('liftstats.sheet'));

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('Today, then the workout: look at lifts, nothing moves', (
    t,
  ) async {
    phone(t);
    await t.pumpWidget(MaterialApp(home: GymRoot(deps: deps)));
    await t.pumpAndSettle();

    // Today: a planned lift, before any workout exists.
    final row = find.byWidgetPredicate(
      (w) => '${w.key}'.contains('today.hero.stats.'),
    );
    expect(row, findsWidgets);
    await tap(t, row.first);
    expect(sheet, findsOneWidget);
    expect(find.text('FIRST TIME'), findsOneWidget);
    expect(port.running, isFalse);
    expect(await port.readPendingJournal(), isNull);
    await tap(t, find.byKey(const Key('liftstats.close')));
    expect(sheet, findsNothing);

    // The first lift, before its first set.
    await tap(t, find.byKey(const Key('today.hero.start')));
    final journal = await port.readPendingJournal();
    final names = [
      for (final e in (jsonDecode(journal!) as Map)['exercises'] as List)
        (e as Map)['name'] as String,
    ];
    final rev = port.rev;
    Finder title(int i) =>
        find.descendant(of: sheet, matching: find.text(names[i].toUpperCase()));
    await tap(t, find.byKey(const Key('live.stats')));
    expect(title(0), findsOneWidget);
    await tap(t, find.byKey(const Key('liftstats.close')));

    // The next one, from the strip.
    await tap(t, find.byKey(const Key('live.next_stats')));
    expect(title(1), findsOneWidget);
    await systemBack(t);
    expect(sheet, findsNothing);

    // The last one, from the order sheet.
    await tap(t, find.byKey(const Key('live.change_order')));
    await tap(t, find.byKey(Key('plan.stats.${names.length - 1}')));
    expect(title(names.length - 1), findsOneWidget);
    await tap(t, find.byKey(const Key('liftstats.close')));
    await tap(t, find.byKey(const Key('order.close')));

    expect(port.rev, rev);
    expect(await port.readPendingJournal(), journal);
    expect(find.byKey(const Key('live.stats')), findsOneWidget);
    await tap(t, find.byKey(const Key('live.pause')));
  }, skip: skip);
}
