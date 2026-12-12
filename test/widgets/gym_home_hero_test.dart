import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/gym_home_hero.dart';

import '../screens/progress_fixtures.dart';
import '../screens/fixtures.dart' show phone;

List<HomePage> pages() => [
  for (final id in ['a', 'b', 'c'])
    HomePage(
      id: id,
      kicker: 'KICK $id',
      title: 'title $id',
      visual: (_) => SizedBox(height: 40, key: Key('visual.$id')),
    ),
];

Future<void> pump(WidgetTester t, {bool reduce = false}) async {
  phone(t);
  await t.pumpWidget(
    MaterialApp(
      theme: gymAppTheme(),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: c!,
      ),
      home: Scaffold(body: GymHomeHero(pages: pages())),
    ),
  );
}

/// The id of the page showing.
String showing(WidgetTester t) {
  final w = t.widget<Text>(
    find.byKey(const Key('home.hero.title')).hitTestable(),
  );
  return w.data!.substring(w.data!.length - 1).toLowerCase();
}

void main() {
  test('the pace is 7 s a page and 12 s after a touch', () {
    expect(GymHomeHero.advance, const Duration(seconds: 7));
    expect(GymHomeHero.resumeAfterTouch, const Duration(seconds: 12));
  });

  testWidgets('no turn before 7 s, one turn at 7 s, then every 7 s', (t) async {
    await pump(t);
    expect(showing(t), 'a');
    await t.pump(const Duration(milliseconds: 6900));
    expect(showing(t), 'a');
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 300));
    expect(showing(t), 'b');
    await t.pump(const Duration(seconds: 7));
    await t.pump(const Duration(milliseconds: 300));
    expect(showing(t), 'c');
  });

  testWidgets('a touch holds the page for 12 s', (t) async {
    await pump(t);
    await t.pump(const Duration(seconds: 5));
    final g = await t.startGesture(
      t.getCenter(find.byKey(const Key('home.hero'))),
    );
    await g.up();
    // 11.9 s after the touch: still the first page.
    await t.pump(const Duration(milliseconds: 11900));
    expect(showing(t), 'a');
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 300));
    expect(showing(t), 'b');
  });

  testWidgets('reduced motion never turns the page', (t) async {
    await pump(t, reduce: true);
    await t.pump(const Duration(seconds: 60));
    expect(showing(t), 'a');
  });

  testWidgets('a screen reader on never turns the page', (t) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
          child: c!,
        ),
        home: Scaffold(body: GymHomeHero(pages: pages())),
      ),
    );
    await t.pump(const Duration(seconds: 60));
    expect(showing(t), 'a');
  });

  testWidgets('a swipe turns the page and the dots say which', (t) async {
    final sem = t.ensureSemantics();
    await pump(t);
    expect(find.bySemanticsLabel('Card 1 of 3'), findsOneWidget);
    await t.fling(
      find.byKey(const Key('home.hero.title')),
      const Offset(-300, 0),
      1000,
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(showing(t), 'b');
    expect(find.bySemanticsLabel('Card 2 of 3'), findsOneWidget);
    sem.dispose();
  });

  testWidgets('one page: no dots, no turn', (t) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(body: GymHomeHero(pages: pages().take(1).toList())),
      ),
    );
    await t.pump(const Duration(seconds: 30));
    expect(find.textContaining('Card 1'), findsNothing);
    expect(showing(t), 'a');
  });

  heroStateTests();
  scrollTests();
  loadRaceTests();

  group('the loader', () {
    testWidgets('no history: nothing is drawn', (t) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: Scaffold(
            body: GymHomeHeroLoader(
              cache: HeroPagesCache(),
              load: () async => view(const []),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('home.hero')), findsNothing);
    });

    testWidgets('history: three pages once loaded; a failed load is quiet', (
      t,
    ) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: Scaffold(
            body: GymHomeHeroLoader(
              cache: HeroPagesCache(),
              load: () async => view(sixWeeks()),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('home.hero')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Card 1 of')), findsOneWidget);
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: Scaffold(
            body: GymHomeHeroLoader(
              cache: HeroPagesCache(),
              epoch: 1,
              load: () async => throw StateError('boom'),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump();
      expect(find.byKey(const Key('home.hero')), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}

class _Counted extends StatefulWidget {
  const _Counted(this.counter);
  final List<int> counter;
  @override
  State<_Counted> createState() => _CountedState();
}

class _CountedState extends State<_Counted> {
  @override
  void initState() {
    super.initState();
    widget.counter.add(1);
  }

  @override
  Widget build(BuildContext context) => const SizedBox(height: 40);
}

void heroStateTests() {
  testWidgets('turning pages does not rebuild the pictures', (t) async {
    final built = <int>[];
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: GymHomeHero(
            pages: [
              for (final id in ['a', 'b', 'c'])
                HomePage(
                  id: id,
                  kicker: 'K',
                  title: 'title $id',
                  visual: (_) => _Counted(built),
                ),
            ],
          ),
        ),
      ),
    );
    final first = built.length;
    await t.pump(const Duration(seconds: 7));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(seconds: 7));
    await t.pump(const Duration(milliseconds: 300));
    expect(built.length, first, reason: 'no picture re-created by a turn');
  });
}

void scrollTests() {
  testWidgets(
    'scrolled off and back: no new analysis, page 1, a fresh 7 s wait',
    (t) async {
      phone(t);
      final cache = HeroPagesCache();
      var loads = 0;
      final scroll = ScrollController();
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: Scaffold(
            body: ListView(
              controller: scroll,
              // No cache extent: off screen is really unmounted.
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              children: [
                GymHomeHeroLoader(
                  cache: cache,
                  load: () async {
                    loads++;
                    return view(sixWeeks());
                  },
                ),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump();
      expect(loads, 1);
      expect(find.byKey(const Key('home.hero')), findsOneWidget);
      // Turn to page 2, then scroll the hero away and let 30 s pass.
      await t.pump(const Duration(seconds: 7));
      await t.pump(const Duration(milliseconds: 300));
      scroll.jumpTo(2500);
      await t.pump();
      expect(find.byKey(const Key('home.hero')), findsNothing);
      await t.pump(const Duration(seconds: 30));
      scroll.jumpTo(0);
      await t.pump();
      expect(find.byKey(const Key('home.hero')), findsOneWidget);
      expect(loads, 1, reason: 'cached: the analysis did not run again');
      // A remounted hero starts at page 1 with a full wait.
      String title() => t
          .widget<Text>(find.byKey(const Key('home.hero.title')).hitTestable())
          .data!;
      final firstTitle = homePagesOf(view(sixWeeks())).first.title
          .toUpperCase();
      expect(title(), firstTitle);
      await t.pump(const Duration(milliseconds: 6900));
      expect(title(), firstTitle);
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 300));
      expect(title(), isNot(firstTitle), reason: 'and then it does turn');
    },
  );
}

void loadRaceTests() {
  testWidgets('rebuilds during a pending load start one analysis', (t) async {
    phone(t);
    final cache = HeroPagesCache();
    final gate = Completer<ProgressView>();
    var loads = 0;
    Widget host() => MaterialApp(
      theme: gymAppTheme(),
      home: Scaffold(
        body: GymHomeHeroLoader(
          cache: cache,
          load: () {
            loads++;
            return gate.future;
          },
        ),
      ),
    );
    await t.pumpWidget(host());
    await t.pumpWidget(host());
    await t.pumpWidget(host());
    expect(loads, 1);
    gate.complete(view(sixWeeks()));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('home.hero')), findsOneWidget);
    expect(loads, 1);
  });

  testWidgets('a slow older load never overwrites a newer one', (t) async {
    phone(t);
    final cache = HeroPagesCache();
    final old = Completer<ProgressView>();
    final fresh = Completer<ProgressView>();
    Widget host(int epoch, Completer<ProgressView> c) => MaterialApp(
      theme: gymAppTheme(),
      home: Scaffold(
        body: GymHomeHeroLoader(
          cache: cache,
          epoch: epoch,
          load: () => c.future,
        ),
      ),
    );
    await t.pumpWidget(host(0, old));
    await t.pumpWidget(host(1, fresh));
    // The newer load finishes first (data: history), then the older one
    // finishes with nothing: it must not blank the hero.
    fresh.complete(view(sixWeeks()));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('home.hero')), findsOneWidget);
    old.complete(view(const []));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('home.hero')), findsOneWidget);
    expect(cache.epoch, 1);
  });
}
