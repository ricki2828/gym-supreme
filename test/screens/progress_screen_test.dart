import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/body_screen.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/progress_insights.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/screens/settings_profile.dart';
import 'package:gym_supreme/widgets/ledger/ledger_widgets.dart';

import 'fixtures.dart';
import '../golden/ledger_fixture.dart';
import 'flaky_port.dart';
import 'progress_fixtures.dart';

Future<void> pumpScreen(
  WidgetTester tester,
  ProgressView v, {
  void Function(IgnoredSet)? onConfirm,
  void Function(IgnoredSet)? onEditFlag,
  void Function(IgnoredSet)? onIgnoreFlag,
  void Function(LiftCard)? onOpen,
  VoidCallback? onProfile,
  VoidCallback? onReviewLeftOut,
  double textScale = 1,
}) async {
  phone(tester);
  // The insight cards open the tab, so the lists these tests look at sit
  // lower: a tall surface keeps every section built, as the goldens do.
  tester.view.physicalSize = const Size(1081.5, 2.625 * 3000);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: ProgressScreen(
        view: v,
        onOpenProfile: onProfile ?? () {},
        onOpenLift: onOpen ?? (_) {},
        onConfirm: onConfirm ?? (_) {},
        onEditFlag: onEditFlag,
        onIgnoreFlag: onIgnoreFlag,
        onReviewLeftOut: onReviewLeftOut,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await openAllGroups(tester);
}

/// Opens every muscle group on Progress (stats tidy: lifts and bests sit
/// inside them, one open on arrival).
Future<void> openAllGroups(WidgetTester tester) async {
  // Empty history: no groups at all.
  if (find.text('NOTHING TO SHOW YET').evaluate().isNotEmpty) return;
  for (final g in progressGroups) {
    final h = find.byKey(Key('progress.groupHeader.$g'));
    // The list builds lazily: scroll to a header below the fold.
    await tester.scrollUntilVisible(
      h,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // An open group's body follows its header, so it is built (cache
    // extent) once the header is on screen; tap only a closed one.
    if (find.byKey(Key('progress.group.$g')).evaluate().isNotEmpty) continue;
    await tester.tap(h);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('progress.group.$g')), findsOneWidget, reason: g);
  }
  // Back to the top, so later scrolls (downwards) find what they look for.
  final list = find.byType(Scrollable).first;
  final pos = tester.state<ScrollableState>(list).position;
  pos.jumpTo(pos.minScrollExtent);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('no profile: nudge, no × bodyweight', (tester) async {
    await pumpScreen(tester, noProfile());
    expect(find.byKey(const Key('progress.noProfile')), findsOneWidget);
    expect(find.textContaining('× bodyweight'), findsNothing);
  });

  testWidgets('stale bodyweight: says from when', (tester) async {
    await pumpScreen(tester, staleBodyweight());
    expect(find.textContaining('Bodyweight from 20 Aug'), findsOneWidget);
    expect(find.textContaining('× bodyweight'), findsWidgets);
  });

  testWidgets('personal bests: one row per lift, set + e1RM + age (U29)', (
    tester,
  ) async {
    final v = firstData();
    await pumpScreen(tester, v);
    expect(v.pbs.map((p) => p.lift).toSet().length, v.pbs.length);
    // Folded into each lift's row (card b_dd409e3762a9 D4): no PB list.
    expect(find.text('PERSONAL BESTS'), findsNothing);
    for (final p in v.pbs) {
      final best = find.textContaining('Best set ${p.setText} · ${p.ago}');
      await tester.scrollUntilVisible(best.first, 300);
      expect(best, findsOneWidget, reason: p.lift);
    }
    expect(find.textContaining('e1RM'), findsWidgets);
  });

  testWidgets('rough e1RM is labelled', (tester) async {
    await pumpScreen(tester, roughE1rm());
    expect(find.byKey(const Key('progress.rough')), findsOneWidget);
    expect(find.textContaining('needs a heavier set'), findsOneWidget);
  });

  testWidgets('first data: cold start line, no filler notes', (tester) async {
    await pumpScreen(tester, firstData());
    expect(find.byKey(const Key('progress.firstData')), findsNothing);
    expect(find.textContaining('First session at Hotel gym'), findsOneWidget);
    expect(find.text('No counted set yet'), findsOneWidget);
    expect(find.textContaining('Trend shows after a second'), findsNothing);
  });

  /// Every lift-name Text is maxLines 2 + ellipsis, and the long bench name
  /// is not ellipsized.
  void expectNamesWrapNotEllipsize(WidgetTester tester) {
    final names = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('progress.liftName.'),
    );
    expect(names, findsWidgets);
    for (final e in names.evaluate()) {
      final t = e.widget as Text;
      expect(t.maxLines, 2);
      expect(t.overflow, TextOverflow.ellipsis);
    }
    final bench = names.evaluate().firstWhere(
      (e) => (e.widget as Text).data!.contains('Medium Grip'),
    );
    final para = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byElementPredicate((x) => x == bench),
        matching: find.byType(RichText),
      ),
    );
    expect(para.didExceedMaxLines, isFalse);
  }

  testWidgets('lift names wrap to two lines before any ellipsis (412, 1.3x)', (
    tester,
  ) async {
    await pumpScreen(tester, view(sixWeeks()), textScale: 1.3);
    expectNamesWrapNotEllipsize(tester);
  });

  testWidgets('lift names wrap to two lines before any ellipsis (360, 1.3x)', (
    tester,
  ) async {
    ledgerPhone(tester, textScale: 1.3, height: 1900);
    await tester.pumpWidget(
      ledgerWrap(
        ProgressScreen(
          view: view(sixWeeks()),
          onOpenProfile: () {},
          onOpenLift: (_) {},
          onConfirm: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectNamesWrapNotEllipsize(tester);
  });

  testWidgets('no second hero: the strength list is the lift summary', (
    tester,
  ) async {
    await pumpScreen(tester, view(sixWeeks()));
    expect(find.byKey(const Key('progress.hero')), findsNothing);
    expect(find.byKey(Key('progress.lift.$bench')), findsOneWidget);
  });

  testWidgets('muscle sets and the working-out sit behind a tap', (
    tester,
  ) async {
    await pumpScreen(tester, view(sixWeeks()));
    expect(find.text('THIS WK'), findsNothing);
    final how = find.byKey(const Key('progress.how'));
    await tester.scrollUntilVisible(how, 300);
    await tester.tap(how);
    await tester.pumpAndSettle();
    expect(find.textContaining('Epley'), findsOneWidget);
  });

  group('rise on load', () {
    Future<List<double>> barHeights(
      WidgetTester tester, {
      required bool reduce,
    }) async {
      ledgerPhone(tester, height: 1900);
      await tester.pumpWidget(
        ledgerWrap(
          ProgressScreen(
            view: view(sixWeeks(), profile: weighed('2026-11-20')),
            onOpenProfile: () {},
            onOpenLift: (_) {},
            onConfirm: (_) {},
          ),
          reduceMotion: reduce,
        ),
      );
      await tester.pump(); // one frame, no settle
      return [
        for (final c in tester.widgetList<Container>(
          find.descendant(
            of: find.byKey(const Key('progress.volume')),
            matching: find.byType(Container),
          ),
        ))
          ?c.constraints?.maxHeight,
      ];
    }

    Iterable<double> sparkRises(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<LedgerSparklinePainter>()
        .map((p) => p.rise);

    testWidgets('reduce motion: the first frame is the final state', (
      tester,
    ) async {
      await barHeights(tester, reduce: true);
      expect(sparkRises(tester), isNotEmpty);
      expect(sparkRises(tester).every((r) => r == 1.0), isTrue);
    });

    testWidgets(
      'motion on: the first frame is flat (so the test above bites)',
      (tester) async {
        await barHeights(tester, reduce: false);
        expect(sparkRises(tester), isNotEmpty);
        expect(sparkRises(tester).every((r) => r == 0.0), isTrue);
        await tester.pumpAndSettle();
      },
    );
  });

  testWidgets('empty history', (tester) async {
    await pumpScreen(tester, view(const []));
    expect(find.byKey(const Key('progress.empty')), findsOneWidget);
  });

  testWidgets('typo flag: nudge confirms; sheet lists reasons', (tester) async {
    final confirmed = <IgnoredSet>[];
    LiftCard? opened;
    final v = view(typoWorkouts());
    await pumpScreen(
      tester,
      v,
      onConfirm: confirmed.add,
      onOpen: (c) => opened = c,
    );
    expect(find.text('Confirm big number?'), findsOneWidget);
    await tester.tap(find.textContaining('Yes'));
    expect(confirmed.single.setId, v.flagged.single.$2.setId);

    await tester.tap(find.byKey(Key('progress.lift.$bench')));
    expect(opened, isNotNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiftSheet(card: opened!, onConfirm: confirmed.add),
        ),
      ),
    );
    expect(find.textContaining('Big jump'), findsOneWidget);
    expect(find.textContaining('Warm-up'), findsNothing);
    await tester.tap(find.text('It is right'));
    expect(confirmed.length, 2);
  });

  testWidgets('left-out list: by lift, without the warm-ups', (tester) async {
    final v = view([
      workout('a', 20, [set(bench, 1, 40, 8), set(bench, 2, 70, 5)]),
      workout('b', 5, [set(bench, 1, 70, 5), set(bench, 2, 200, 5)]),
      workout('c', 1, [set(squat, 1, 60, 8), set(squat, 2, 120, 5)]),
    ]);
    final lists = leftOutForReview(v.cards);
    expect(lists.single.$1.key, bench, reason: 'squat only has a warm-up');
    expect(lists.single.$2.map((s) => s.what), ['5 × 200 kg']);
    final confirmed = <IgnoredSet>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LeftOutSheet(cards: v.cards, onConfirm: confirmed.add),
        ),
      ),
    );
    expect(find.textContaining('40 kg'), findsNothing);
    await tester.tap(find.text('It is right'));
    expect(confirmed.single.what, '5 × 200 kg');
  });

  testWidgets('left-out list on a normal month: the typo first and open, the '
      'rest closed', (tester) async {
    final v = view(leftOutWorkouts());
    final lists = leftOutForReview(v.cards);
    expect(lists.first.$1.key, bench);
    expect(lists.first.$2.map((s) => s.what), ['5 × 200 kg']);
    expect(
      {for (final (c, sets) in lists.skip(1)) c.key: sets.length},
      {'pushups': 36, 'dumbbell-flyes': 36, '$legPress@g1': 1},
    );
    tester.view.physicalSize = const Size(400, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LeftOutSheet(cards: v.cards, onConfirm: (_) {}),
        ),
      ),
    );
    expect(find.text('It is right'), findsOneWidget);
    expect(find.text('No weight logged'), findsNothing);
    await tester.tap(find.byKey(const Key('progress.leftout.lift.pushups')));
    await tester.pumpAndSettle();
    expect(find.text('No weight logged'), findsNWidgets(30));
    expect(find.text('and 6 older sets'), findsOneWidget);
  });

  testWidgets('an ignored set is no longer "to check", and says so', (
    tester,
  ) async {
    final ws = leftOutWorkouts();
    final typo = ws.last.sets.first;
    final v = view(
      ws,
      ignoredFlags: [Confirmation(typo.setId, typo.loadG!, typo.reps!)],
    );
    await pumpScreen(tester, v, onReviewLeftOut: () {});
    final row = find.byKey(const Key('progress.leftout'));
    await tester.scrollUntilVisible(
      row,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('to check'), findsNothing);
    expect(find.text('74 sets not used for strength, and why'), findsOneWidget);

    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LeftOutSheet(cards: v.cards, onConfirm: (_) {}),
        ),
      ),
    );
    expect(find.text('It is right'), findsNothing, reason: 'nothing is open');
    await tester.tap(find.byKey(Key('progress.leftout.lift.$bench')));
    await tester.pumpAndSettle();
    expect(find.text(ignoredReason), findsOneWidget);
    expect(find.textContaining('is it right?'), findsNothing);
    expect(find.text('It is right'), findsOneWidget, reason: 'can still say');
  });

  testWidgets('U27 flagged row offers Edit and Ignore', (tester) async {
    final edited = <IgnoredSet>[];
    final ignored = <IgnoredSet>[];
    final v = view(typoWorkouts());
    await pumpScreen(
      tester,
      v,
      onEditFlag: edited.add,
      onIgnoreFlag: ignored.add,
    );
    final id = v.flagged.single.$2.setId;
    await tester.tap(find.byKey(Key('progress.edit.$id')));
    await tester.tap(find.byKey(Key('progress.ignore.$id')));
    expect(edited.single.setId, id);
    expect(ignored.single.setId, id);
  });

  testWidgets('group headers and muscle rows lay out at 1.3x', (tester) async {
    await pumpScreen(tester, view(sixWeeks()), textScale: 1.3);
    expect(tester.takeException(), isNull);
    for (final g in progressGroups) {
      expect(find.byKey(Key('progress.groupHeader.$g')), findsOneWidget);
      expect(find.byKey(Key('progress.group.$g')), findsOneWidget);
    }
    // One line per group: hard sets this week, each set once.
    expect(find.textContaining('hard sets this week'), findsWidgets);
    // Layout: every header's words sit inside the header, on screen, and
    // none overlap (the old collision check, now per group header).
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    for (final g in progressGroups) {
      final header = find.byKey(Key('progress.groupHeader.$g'));
      await tester.ensureVisible(header);
      await tester.pumpAndSettle();
      final box = tester.getRect(header);
      expect(box.right, lessThanOrEqualTo(width), reason: g);
      final texts = [
        for (final e
            in find
                .descendant(of: header, matching: find.byType(Text))
                .evaluate())
          tester.getRect(find.byWidget(e.widget)),
      ];
      expect(texts, isNotEmpty, reason: g);
      for (var i = 0; i < texts.length; i++) {
        expect(box.contains(texts[i].topLeft), isTrue, reason: '$g $i');
        expect(box.right + 0.5, greaterThanOrEqualTo(texts[i].right));
        for (var j = i + 1; j < texts.length; j++) {
          expect(texts[i].overlaps(texts[j]), isFalse, reason: '$g $i/$j');
        }
      }
    }
  });

  testWidgets('without the dashboard the streak keeps its card', (t) async {
    await pumpScreen(t, view(sixWeeks()));
    expect(find.byKey(const Key('progress.streak')), findsOneWidget);
  });

  testWidgets('a lift row carries its rise (Top movers folded in)', (
    tester,
  ) async {
    final v = view(sixWeeks());
    final mover = insightsOf(v).movers.first;
    await pumpScreen(tester, v);
    await openAllGroups(tester);
    final row = find.byKey(Key('progress.lift.${mover.key}'));
    await tester.scrollUntilVisible(row, 200);
    expect(
      find.descendant(of: row, matching: find.textContaining('kg since')),
      findsOneWidget,
    );
  });

  testWidgets('sheet with nothing ignored', (tester) async {
    final c = view([
      workout('c', 2, [set(bench, 1, 70, 5)]),
    ]).cards.single;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiftSheet(card: c, onConfirm: (_) {}),
        ),
      ),
    );
    expect(find.text('Every set counted.'), findsOneWidget);
  });

  testWidgets('failed profile save keeps the old value', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsProfileScreen(
          initial: const Profile(),
          today: '2026-11-26',
          onSave: (_) => false,
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('profile.sex.male')));
    await tester.pump();
    expect(find.text('Could not save. Try again.'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(
      find.byKey(const Key('profile.sex.male')),
    );
    expect(chip.selected, isFalse);
  });

  testWidgets('sheet shows the bodyweight the ratio used', (tester) async {
    final p = const Profile().withWeighIn('2026-10-01', 90000);
    final c = view([
      workout('a', 30, [set(squat, 1, 120, 5)]),
    ], profile: p).cards.single;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiftSheet(card: c, onConfirm: (_) {}),
        ),
      ),
    );
    expect(find.textContaining('vs 90 kg (1 Oct 2026)'), findsOneWidget);
  });

  testWidgets('undated legacy bodyweight nudges for a dated weigh-in', (
    tester,
  ) async {
    await pumpScreen(tester, view(sixWeeks(), legacyG: 85000));
    expect(find.textContaining('bodyweight has no date'), findsOneWidget);
  });

  group('Progress tab over the engine', () {
    late eng.MemoryStore store;
    late GymDeps deps;
    int persisted = 0;

    setUp(() {
      persisted = 0;
      progressRunner = buildProgressInline;
      addTearDown(() => progressRunner = (i) => compute(buildProgressFrom, i));
      store = eng.MemoryStore()
        ..upsertGym(
          const eng.Gym(id: 'g1', name: 'Condo gym', kit: {}, createdAtMs: 1),
        );
      for (final w in typoWorkouts()) {
        store.upsertWorkout(w);
      }
      final engine = eng.GymEngine(
        catalog: progressCatalog,
        store: store,
        nowMs: () => progressNow,
        tzOffsetMin: () => 0,
        random: Random(5),
      );
      deps = GymDeps(
        engine: engine,
        port: FlakyPort(),
        catalog: progressCatalog,
        nowMs: () => progressNow,
        tzOffsetMin: () => 0,
        store: store,
        persist: () => persisted++,
      );
    });

    Future<void> openTab(
      WidgetTester tester, {
      bool settle = true,
      ThemeData? theme,
    }) async {
      phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: GymRoot(deps: deps),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progress'));
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump();
      }
    }

    testWidgets('shows a placeholder until the analysis returns', (
      tester,
    ) async {
      final done = Completer<ProgressView>();
      progressRunner = (_) => done.future;
      await openTab(tester, settle: false);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      done.complete(
        buildProgressFrom(
          ProgressInput(
            workouts: store.workouts(),
            catalog: progressCatalog,
            gymNames: gymNames,
            profile: const Profile(),
            nowMs: progressNow,
            tzOffsetMin: 0,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('PROGRESS'), findsOneWidget);
    });

    testWidgets('a failing analysis shows an error, Retry recovers', (
      tester,
    ) async {
      progressRunner = (_) => Future.error(StateError('boom'));
      await openTab(tester);
      expect(find.byKey(const Key('progress.error')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const Key('progress.profile')), findsOneWidget);
      progressRunner = buildProgressInline;
      await tester.tap(find.byKey(const Key('progress.retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress.error')), findsNothing);
      expect(find.text('PROGRESS'), findsOneWidget);
    });

    testWidgets('the error card lays out under the real app theme (B34)', (
      tester,
    ) async {
      progressRunner = (_) => Future.error(StateError('boom'));
      await openTab(tester, theme: gymAppTheme());
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('progress.retry')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('progress.retry'))).width,
        lessThan(300),
      );
    });

    testWidgets('building the input can throw: error, not a spinner', (
      tester,
    ) async {
      final bad = _ThrowingStore();
      final d = GymDeps(
        engine: eng.GymEngine(
          catalog: progressCatalog,
          store: bad,
          nowMs: () => progressNow,
          tzOffsetMin: () => 0,
          random: Random(5),
        ),
        port: FlakyPort(),
        catalog: progressCatalog,
        nowMs: () => progressNow,
        tzOffsetMin: () => 0,
        store: bad,
      );
      phone(tester);
      await tester.pumpWidget(MaterialApp(home: ProgressTab(deps: d)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress.error')), findsOneWidget);
    });

    testWidgets('the insight cards lead; the body map and its verdict follow', (
      tester,
    ) async {
      await openTab(tester);
      expect(find.byKey(const Key('progress.insights')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('body.verdict')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('body.verdict')), findsOneWidget);
    });

    testWidgets('a new user gets the map, no verdict', (tester) async {
      for (final w in typoWorkouts()) {
        store.deleteWorkout(w.uuid, progressNow);
      }
      await openTab(tester);
      expect(find.byType(BodySection), findsOneWidget);
      expect(find.byKey(const Key('body.verdict')), findsNothing);
    });

    testWidgets('confirm saves the set id and refreshes', (tester) async {
      await openTab(tester);
      expect(find.text('Confirm big number?'), findsOneWidget);
      await tester.tap(find.textContaining('Yes'));
      await tester.pumpAndSettle();
      expect(loadConfirmed(store), hasLength(1));
      expect(loadConfirmed(store).single.loadG, 200000);
      expect(persisted, 1);
      expect(find.text('Confirm big number?'), findsNothing);
    });

    testWidgets('U27 ignore persists, drops the row, survives a reload', (
      tester,
    ) async {
      await openTab(tester);
      expect(find.text('Confirm big number?'), findsOneWidget);
      await tester.tap(find.textContaining('Ignore'));
      await tester.pumpAndSettle();
      expect(loadIgnored(store), hasLength(1));
      expect(loadConfirmed(store), isEmpty);
      expect(find.text('Confirm big number?'), findsNothing);
    });

    testWidgets('profile: add a weigh-in, cards show × bodyweight', (
      tester,
    ) async {
      await openTab(tester);
      await tester.tap(find.byKey(const Key('progress.profile')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('profile.year')), '1990');
      await tester.tap(find.byKey(const Key('profile.sex.male')));
      await tester.enterText(find.byKey(const Key('profile.kg')), '82,5');
      await tester.tap(find.byKey(const Key('profile.add')));
      await tester.pumpAndSettle();
      final saved = Profile.load(store);
      expect(saved.birthYear, 1990);
      expect(saved.sex, 'male');
      expect(saved.log.single.grams, 82500);
      expect(saved.log.single.date, '2026-11-26');
      expect(persisted, greaterThan(0));
      expect(find.text('82.5 kg · 26 Nov'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress.noProfile')), findsNothing);
      // The lifts sit in their groups, under the body map.
      await openAllGroups(tester);
      await tester.scrollUntilVisible(
        find.byKey(Key('progress.lift.$bench')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('× bodyweight'), findsWidgets);
    });

    testWidgets('profile: bad inputs are refused', (tester) async {
      await openTab(tester);
      await tester.tap(find.byKey(const Key('progress.profile')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('profile.kg')), '5');
      await tester.tap(find.byKey(const Key('profile.add')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter your weight'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('profile.year')), '1850');
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter a year'), findsOneWidget);
      expect(Profile.load(store).isEmpty, isTrue);
    });

    testWidgets('profile: remove a weigh-in', (tester) async {
      Profile.parse(null).withWeighIn('2026-11-01', 80000).save(store);
      await openTab(tester);
      await tester.tap(find.byKey(const Key('progress.profile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile.remove.2026-11-01')));
      await tester.pumpAndSettle();
      expect(Profile.load(store).log, isEmpty);
    });
  });
}

/// A store whose reads fail, for the error state.
class _ThrowingStore extends eng.MemoryStore {
  @override
  List<eng.WorkoutRecord> workouts() => throw StateError('disk');
}
