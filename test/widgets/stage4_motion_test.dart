import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:flutter/services.dart';
import 'package:gym_supreme/screens/post_workout_screen.dart';
import 'package:gym_supreme/widgets/after_reveal.dart';
import 'package:gym_supreme/widgets/body_map.dart';
import 'package:gym_supreme/widgets/boundary_morph.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';
import 'package:gym_supreme/widgets/press_weight.dart';
import 'package:gym_supreme/widgets/roll_text.dart';
import 'package:gym_supreme/widgets/scroll_compress.dart';
import 'package:gym_supreme/widgets/set_ring.dart';
import 'package:gym_supreme/widgets/tab_glide.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// Stage 4 motion: rolling digits, count-up PB weight, the gliding tab pill,
/// the weighted DONE press, the set ring and the scroll-linked title. Each one
/// honours reduce motion and moves by transform/opacity/paint only.
double _probeX = 0;

/// Records the canvas x it is painted at, to see a paint-time flight.
class _Probe extends CustomPainter {
  const _Probe();
  @override
  void paint(Canvas canvas, Size size) => _probeX = canvas.getTransform()[12];
  @override
  bool shouldRepaint(_Probe old) => true;
}

void main() {
  Widget host(Widget child, {bool reduce = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        disableAnimations: reduce,
        size: const Size(360, 800),
      ),
      child: Scaffold(body: child),
    ),
  );

  group('RollDigits', () {
    const style = TextStyle(fontSize: 40);
    Future<void> clock(WidgetTester t, String v, int s) =>
        t.pumpWidget(host(RollDigits(v, seconds: s, style: style)));
    final moving = find.byKey(const Key('roll.new'));
    int rolling(WidgetTester t) => moving.evaluate().where((e) {
      final dy = (e.widget as Transform).transform.getTranslation().y;
      return dy != 0;
    }).length;

    testWidgets('only the digit that changed rolls (0:59 -> 0:58)', (t) async {
      await clock(t, '0:59', 59);
      await clock(t, '0:58', 58);
      await t.pump(const Duration(milliseconds: 40));
      expect(rolling(t), 1, reason: 'one slot, not four');
      await t.pump(const Duration(milliseconds: 400));
      expect(rolling(t), 0);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('1:00 -> 0:59 rolls three slots, the colon stays', (t) async {
      await clock(t, '1:00', 60);
      await clock(t, '0:59', 59);
      await t.pump(const Duration(milliseconds: 40));
      expect(rolling(t), 3);
    });

    testWidgets('counting down rolls from above, up (+15) from below', (
      t,
    ) async {
      await clock(t, '0:59', 59);
      await clock(t, '0:58', 58);
      await t.pump(const Duration(milliseconds: 40));
      final down =
          (moving
                  .evaluate()
                  .map((e) => e.widget as Transform)
                  .firstWhere((w) => w.transform.getTranslation().y != 0))
              .transform
              .getTranslation()
              .y;
      expect(down, lessThan(0));
      await t.pumpAndSettle();
      await clock(t, '1:13', 73);
      await t.pump(const Duration(milliseconds: 40));
      final up =
          (moving
                  .evaluate()
                  .map((e) => e.widget as Transform)
                  .firstWhere((w) => w.transform.getTranslation().y != 0))
              .transform
              .getTranslation()
              .y;
      expect(up, greaterThan(0));
      await t.pumpAndSettle();
    });

    testWidgets('reads as the whole clock to a screen reader', (t) async {
      final h = t.ensureSemantics();
      await clock(t, '1:15', 75);
      expect(find.bySemanticsLabel('1:15'), findsOneWidget);
      h.dispose();
    });

    testWidgets('reduce motion: the final digits at once', (t) async {
      await t.pumpWidget(
        host(const RollDigits('0:59', seconds: 59, style: style), reduce: true),
      );
      await t.pumpWidget(
        host(const RollDigits('0:58', seconds: 58, style: style), reduce: true),
      );
      await t.pump();
      expect(rolling(t), 0);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('a clock growing a digit keeps its columns (9:59 -> 10:00)', (
      t,
    ) async {
      await clock(t, '9:59', 599);
      await clock(t, '10:00', 600);
      await t.pump(const Duration(milliseconds: 40));
      await t.pumpAndSettle();
      expect(find.text('0'), findsNWidgets(3));
    });
  });

  group('PbCountUp', () {
    test('loadAt: old best at 0, new best at 1, half-kilo steps between', () {
      expect(PbCountUp.loadAt(22500, 25000, 0), 22500);
      expect(PbCountUp.loadAt(22500, 25000, 1), 25000);
      for (var i = 1; i < 20; i++) {
        final g = PbCountUp.loadAt(22500, 25000, i / 20);
        expect(g, inInclusiveRange(22500, 25000));
        expect(g % 500, 0);
      }
      // never overshoots when the old best is not on a half kilo
      expect(
        PbCountUp.loadAt(22250, 22750, 0.9),
        inInclusiveRange(22250, 22750),
      );
    });

    testWidgets('outside an AfterReveal it is the final text', (t) async {
      await t.pumpWidget(
        host(
          const PbCountUp(
            index: 0,
            reps: 10,
            fromG: 22500,
            toG: 25000,
            unit: LoadUnit.kg,
            style: TextStyle(fontSize: 30),
          ),
        ),
      );
      expect(find.text(setText(10, 25000, LoadUnit.kg)), findsOneWidget);
    });

    testWidgets(
      'inside an AfterReveal it climbs, then settles on the new best',
      (t) async {
        await t.pumpWidget(
          host(
            const AfterReveal(
              child: PbCountUp(
                index: 0,
                reps: 10,
                fromG: 20000,
                toG: 25000,
                unit: LoadUnit.kg,
                style: TextStyle(fontSize: 30),
              ),
            ),
          ),
        );
        final end = setText(10, 25000, LoadUnit.kg);
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        // Waiting out the delay: the old best shows, the end text only holds space.
        expect(find.byKey(const Key('after.pb_weight')), findsOneWidget);
        final seen = <String>{};
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 40));
          final f = find.byKey(const Key('after.pb_weight'));
          if (f.evaluate().isNotEmpty) seen.add(t.widget<Text>(f).data!);
        }
        expect(seen.length, greaterThan(2), reason: 'it counts through values');
        await t.pumpAndSettle();
        expect(find.text(end), findsOneWidget);
        expect(find.byKey(const Key('after.pb_weight')), findsNothing);
      },
    );

    testWidgets('reduce motion: just the new best', (t) async {
      await t.pumpWidget(
        host(
          const AfterReveal(
            child: PbCountUp(
              index: 0,
              reps: 10,
              fromG: 20000,
              toG: 25000,
              unit: LoadUnit.kg,
              style: TextStyle(fontSize: 30),
            ),
          ),
          reduce: true,
        ),
      );
      await t.pump();
      expect(find.text(setText(10, 25000, LoadUnit.kg)), findsOneWidget);
      expect(find.byKey(const Key('after.pb_weight')), findsNothing);
    });
  });

  group('GlideNavBar', () {
    Widget bar(int i, {bool reduce = false}) => host(
      Align(
        alignment: Alignment.bottomCenter,
        child: GlideNavBar(
          selectedIndex: i,
          onSelected: (_) {},
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home), label: 'Today'),
            NavigationDestination(icon: Icon(Icons.list), label: 'History'),
            NavigationDestination(
              icon: Icon(Icons.show_chart),
              label: 'Progress',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings),
              label: 'Settings',
            ),
          ],
        ),
      ),
      reduce: reduce,
    );
    double barW(WidgetTester t) => t.getSize(find.byType(GlideNavBar)).width;
    double pillX(WidgetTester t) =>
        t.getTopLeft(find.byKey(const Key('tabs.pill'))).dx;

    testWidgets('the pill glides to the selected tab on a spring', (t) async {
      await t.pumpWidget(bar(0));
      final x0 = pillX(t);
      await t.pumpWidget(bar(2));
      await t.pump(); // the spring's ticker starts on this frame
      await t.pump(const Duration(milliseconds: 60));
      final mid = pillX(t);
      expect(mid, greaterThan(x0));
      expect(t.hasRunningAnimations, isTrue);
      await t.pumpAndSettle();
      expect(pillX(t), closeTo(x0 + 2 * barW(t) / 4, 0.5));
    });

    testWidgets('reduce motion: the pill jumps', (t) async {
      await t.pumpWidget(bar(0, reduce: true));
      final x0 = pillX(t);
      await t.pumpWidget(bar(3, reduce: true));
      await t.pump();
      expect(pillX(t), closeTo(x0 + 3 * barW(t) / 4, 0.5));
    });

    testWidgets('a tab body fades in once, not on first show', (t) async {
      double fade(WidgetTester t) => t
          .widget<FadeTransition>(
            find
                .descendant(
                  of: find.byType(TabFadeIn),
                  matching: find.byType(FadeTransition),
                )
                .first,
          )
          .opacity
          .value;
      await t.pumpWidget(host(const TabFadeIn(first: true, child: Text('a'))));
      expect(fade(t), 1);
      await t.pumpWidget(
        host(const TabFadeIn(key: ValueKey(1), child: Text('b'))),
      );
      expect(fade(t), lessThan(1));
      await t.pumpAndSettle();
      expect(fade(t), 1);
    });
  });

  group('PressWeight / BigButton', () {
    double scaleOf(WidgetTester t) => t
        .widget<Transform>(find.byKey(const Key('press.weight')))
        .transform
        .storage[0];

    testWidgets(
      'the button sinks when pressed and springs back, tap still lands',
      (t) async {
        var taps = 0;
        await t.pumpWidget(
          host(
            Center(
              child: BigButton(
                label: 'DONE',
                colour: Colors.black,
                ink: Colors.white,
                weighted: true,
                onTap: () => taps++,
              ),
            ),
          ),
        );
        final f = find.text('DONE');
        final g = await t.startGesture(t.getCenter(f));
        await t.pump(); // the spring's ticker starts on this frame
        await t.pump(const Duration(milliseconds: 80));
        final scale = t
            .widget<Transform>(
              find.descendant(
                of: find.byType(PressWeight),
                matching: find.byType(Transform),
              ),
            )
            .transform
            .storage[0];
        expect(scale, lessThan(1));
        expect(scale, greaterThan(0.9));
        await g.up();
        await t.pumpAndSettle();
        expect(taps, 1);
        expect(scaleOf(t), closeTo(1, 0.001), reason: 'back at rest');
      },
    );

    testWidgets('reduce motion: no sinking', (t) async {
      await t.pumpWidget(
        host(
          Center(
            child: BigButton(
              label: 'DONE',
              colour: Colors.black,
              ink: Colors.white,
              weighted: true,
              onTap: () {},
            ),
          ),
          reduce: true,
        ),
      );
      final g = await t.startGesture(t.getCenter(find.text('DONE')));
      await t.pump(const Duration(milliseconds: 80));
      expect(scaleOf(t), 1);
      await g.up();
    });

    testWidgets('a disabled weighted button does not sink', (t) async {
      await t.pumpWidget(
        host(
          const Center(
            child: BigButton(
              label: 'DONE',
              colour: Colors.black,
              ink: Colors.white,
              weighted: true,
              onTap: null,
            ),
          ),
        ),
      );
      final g = await t.startGesture(t.getCenter(find.text('DONE')));
      await t.pump(const Duration(milliseconds: 80));
      expect(scaleOf(t), 1);
      await g.up();
    });
  });

  group('SetRing', () {
    setUp(SetRing.reset);

    test('claim is once per set screen', () {
      expect(SetRing.claim('a'), isTrue);
      expect(SetRing.claim('a'), isFalse);
      expect(SetRing.claim('b'), isTrue);
      expect(SetRing.claim(null), isFalse);
    });

    test('ring draws out and the tile swells then settles', () {
      expect(SetRing.drawn(0), 0);
      expect(SetRing.drawn(1), 1);
      expect(SetRing.scaleAt(0), 1);
      expect(SetRing.scaleAt(0.5), closeTo(1.06, 1e-9));
      expect(SetRing.scaleAt(1), closeTo(1, 1e-9));
    });

    testWidgets('plays once and leaves the plain tile', (t) async {
      await t.pumpWidget(
        host(
          const Center(
            child: SetRing(
              play: true,
              colour: Colors.pink,
              radius: 12,
              child: SizedBox(width: 60, height: 36),
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('live.set_ring')), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('live.set_ring')), findsNothing);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('reduce motion: no ring', (t) async {
      await t.pumpWidget(
        host(
          const Center(
            child: SetRing(
              play: true,
              colour: Colors.pink,
              radius: 12,
              child: SizedBox(width: 60, height: 36),
            ),
          ),
          reduce: true,
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('live.set_ring')), findsNothing);
    });
  });

  group('review fixes', () {
    testWidgets('PressWeight: disabled mid-press lets go of the weight', (
      t,
    ) async {
      Widget w(bool on) => host(
        Center(
          child: PressWeight(
            enabled: on,
            child: const ColoredBox(
              color: Colors.red,
              child: SizedBox(width: 100, height: 60),
            ),
          ),
        ),
      );
      await t.pumpWidget(w(true));
      final g = await t.startGesture(t.getCenter(find.byType(PressWeight)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(
        t
            .widget<Transform>(find.byKey(const Key('press.weight')))
            .transform
            .storage[0],
        lessThan(1),
      );
      await t.pumpWidget(w(false));
      await g.up();
      await t.pump();
      expect(
        t
            .widget<Transform>(find.byKey(const Key('press.weight')))
            .transform
            .storage[0],
        1,
      );
    });

    testWidgets('ScrollCompress: a list that shrinks puts the strip away', (
      t,
    ) async {
      late StateSetter set;
      var rows = 40;
      await t.pumpWidget(
        host(
          StatefulBuilder(
            builder: (context, s) {
              set = s;
              return ScrollCompress(
                title: 'BENCH PRESS',
                style: const TextStyle(fontSize: 24),
                side: 20,
                child: ListView(
                  children: [
                    for (var i = 0; i < rows; i++)
                      SizedBox(height: 60, child: Text('row $i')),
                  ],
                ),
              );
            },
          ),
        ),
      );
      await t.drag(find.byType(ListView), const Offset(0, -500));
      await t.pump();
      expect(find.byKey(const Key('live.compress')), findsOneWidget);
      set(() => rows = 3);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('live.compress')), findsNothing);
    });

    testWidgets('ScrollCompress strip is out of the semantics tree', (t) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(
        host(
          ScrollCompress(
            title: 'BENCH PRESS',
            style: const TextStyle(fontSize: 24),
            side: 20,
            child: ListView(
              children: [
                for (var i = 0; i < 40; i++)
                  SizedBox(height: 60, child: Text('row $i')),
              ],
            ),
          ),
        ),
      );
      await t.drag(find.byType(ListView), const Offset(0, -500));
      await t.pump();
      expect(find.bySemanticsLabel('BENCH PRESS'), findsNothing);
      h.dispose();
    });
  });

  group('ScrollCompress', () {
    test('progress: nothing before 70, whole by 130', () {
      expect(ScrollCompress.progress(0), 0);
      expect(ScrollCompress.progress(70), 0);
      expect(ScrollCompress.progress(100), closeTo(0.5, 1e-9));
      expect(ScrollCompress.progress(130), 1);
      expect(ScrollCompress.progress(900), 1);
    });

    Widget page({bool reduce = false}) => host(
      ScrollCompress(
        title: 'BENCH PRESS',
        style: const TextStyle(fontSize: 24),
        side: 20,
        child: ListView(
          children: [
            for (var i = 0; i < 40; i++)
              SizedBox(height: 60, child: Text('row $i')),
          ],
        ),
      ),
      reduce: reduce,
    );

    testWidgets(
      'the strip comes in as the list scrolls, by transform and opacity',
      (t) async {
        await t.pumpWidget(page());
        expect(find.byKey(const Key('live.compress')), findsNothing);
        await t.drag(find.byType(ListView), const Offset(0, -100));
        await t.pump();
        final mid = find.byKey(const Key('live.compress'));
        expect(mid, findsOneWidget);
        final o = t.widget<Opacity>(
          find.ancestor(of: mid, matching: find.byType(Opacity)).first,
        );
        expect(o.opacity, inExclusiveRange(0, 1));
        await t.drag(find.byType(ListView), const Offset(0, -400));
        await t.pump();
        expect(
          t
              .widget<Opacity>(
                find.ancestor(of: mid, matching: find.byType(Opacity)).first,
              )
              .opacity,
          1,
        );
        expect(
          t.getSize(find.byKey(const Key('live.compress'))).height,
          ScrollCompress.height,
          reason: 'fixed height: no layout change as it comes in',
        );
        await t.drag(find.byType(ListView), const Offset(0, 600));
        await t.pump();
        expect(find.byKey(const Key('live.compress')), findsNothing);
      },
    );

    testWidgets('reduce motion: the strip is either off or fully on', (
      t,
    ) async {
      await t.pumpWidget(page(reduce: true));
      await t.drag(find.byType(ListView), const Offset(0, -100));
      await t.pump();
      expect(find.byKey(const Key('live.compress')), findsNothing);
      await t.drag(find.byType(ListView), const Offset(0, -400));
      await t.pump();
      expect(
        t
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.byKey(const Key('live.compress')),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        1,
      );
    });

    testWidgets('it never takes a touch from the list under it', (t) async {
      await t.pumpWidget(page());
      await t.drag(find.byType(ListView), const Offset(0, -400));
      await t.pump();
      expect(
        t
            .widget<IgnorePointer>(
              find
                  .ancestor(
                    of: find.byKey(const Key('live.compress')),
                    matching: find.byType(IgnorePointer),
                  )
                  .first,
            )
            .ignoring,
        isTrue,
      );
    });
  });

  group('BodyMap ignition (Phase 2)', () {
    const order = ['chest', 'front-delts', 'triceps', 'lats'];
    final fills = {for (final m in order) m: Ledger.accent};

    Widget ignition({bool reduce = false, Key? key}) => host(
      AfterReveal(
        child: Center(
          child: BodyIgnition(
            key: key,
            order: order,
            builder: (o, t) =>
                BodyMap(fills: fills, width: 200, igniteOrder: o, igniteT: t),
          ),
        ),
      ),
      reduce: reduce,
    );

    BodyMap map(WidgetTester t) => t.widget<BodyMap>(find.byType(BodyMap));

    test('igniteLevel: 0 at start, 1 at end, first muscle leads', () {
      expect(BodyMap.igniteLevel(0, 4, 0), 0);
      expect(BodyMap.igniteLevel(3, 4, 1), 1);
      for (var i = 1; i < 20; i++) {
        final t = i / 20;
        final a = BodyMap.igniteLevel(0, 4, t);
        final b = BodyMap.igniteLevel(3, 4, t);
        expect(a, greaterThanOrEqualTo(b), reason: 't=$t');
        expect(a, inInclusiveRange(0, 1));
      }
      expect(
        BodyMap.igniteLevel(0, 4, 0.2),
        greaterThan(BodyMap.igniteLevel(3, 4, 0.2)),
      );
    });

    test('ignitionOrderOf: biggest group first, every lit muscle once', () {
      const v = PostWorkoutView(
        type: null,
        gymName: 'g',
        durationS: 1,
        volumeKg: 1,
        setCount: 1,
        musclesLit: ['triceps', 'lats', 'chest', 'traps', 'quads'],
        setsPerGroup: [('Back', 8), ('Chest', 5), ('Triceps', 3)],
        weeklyStreak: 0,
      );
      expect(ignitionOrderOf(v), [
        'lats',
        'traps',
        'chest',
        'triceps',
        'quads',
      ]);
    });

    testWidgets('lights in order through one RepaintBoundary, then rests', (
      t,
    ) async {
      await t.pumpWidget(ignition());
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      await t.pump(const Duration(milliseconds: 380));
      final mid = map(t).igniteT;
      expect(mid, inExclusiveRange(0, 1));
      expect(
        BodyMap.igniteLevel(0, order.length, mid),
        greaterThan(BodyMap.igniteLevel(3, order.length, mid)),
      );
      expect(
        find.descendant(
          of: find.byType(BodyMap),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );
      await t.pumpAndSettle();
      expect(map(t).igniteT, 1);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('leaving mid-ignition disposes cleanly', (t) async {
      await t.pumpWidget(ignition());
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpWidget(host(const SizedBox()));
      await t.pump(const Duration(seconds: 2));
      expect(t.takeException(), isNull);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('reduce motion: the final picture at once, no ticker', (
      t,
    ) async {
      await t.pumpWidget(ignition(reduce: true));
      await t.pump();
      expect(map(t).igniteT, 1);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('a light session (no muscles) runs no clock', (t) async {
      await t.pumpWidget(
        host(
          AfterReveal(
            child: BodyIgnition(
              order: const [],
              builder: (o, tt) =>
                  BodyMap(fills: const {}, igniteOrder: o, igniteT: tt),
            ),
          ),
        ),
      );
      await t.pump();
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('a tap jumps to the final picture', (t) async {
      await t.pumpWidget(ignition());
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(map(t).igniteT, lessThan(1));
      await t.tapAt(const Offset(10, 10));
      await t.pump();
      expect(map(t).igniteT, 1);
    });
  });

  group('BestRing', () {
    List<Object?> haptics(WidgetTester t) {
      final calls = <Object?>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (c) async {
          if (c.method == 'HapticFeedback.vibrate') calls.add(c.arguments);
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      return calls;
    }

    Widget ring({bool reduce = false}) => host(
      const AfterReveal(
        child: BestRing(child: SizedBox(width: 300, height: 100)),
      ),
      reduce: reduce,
    );

    testWidgets('one ring and one haptic, in sync with the PB climb', (
      t,
    ) async {
      final calls = haptics(t);
      await t.pumpWidget(ring());
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      await t.pump(const Duration(milliseconds: 150));
      expect(calls, isEmpty, reason: 'still in the ring delay');
      await t.pump(const Duration(milliseconds: 150));
      expect(calls, hasLength(1));
      await t.pumpAndSettle();
      expect(calls, hasLength(1));
    });

    testWidgets('reduce motion: no ring, no haptic', (t) async {
      final calls = haptics(t);
      await t.pumpWidget(ring(reduce: true));
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      expect(t.hasRunningAnimations, isFalse);
    });
  });

  group('Exercise boundary morph (U5, flagged)', () {
    setUp(() {
      BoundaryMorph.reset();
      _probeX = 0;
    });

    /// The flight is a paint transform: the child records where it is drawn.
    bool flying(WidgetTester t) =>
        _probeX < t.getTopLeft(find.byKey(const Key('title'))).dx - 40;

    Widget source() => host(
      const Align(
        alignment: Alignment.topLeft,
        child: BoundaryMorphSource(
          name: 'Squat',
          child: SizedBox(key: Key('title'), width: 100, height: 30),
        ),
      ),
    );
    Widget target({String name = 'Squat', bool reduce = false}) => host(
      Align(
        alignment: Alignment.bottomRight,
        child: BoundaryMorphTarget(
          name: name,
          child: CustomPaint(
            key: const Key('title'),
            size: const Size(120, 40),
            painter: const _Probe(),
          ),
        ),
      ),
      reduce: reduce,
    );

    test('ships on; one const to flip it off', () {
      expect(kExerciseBoundaryMorph, isTrue);
    });

    testWidgets('flies from the old title to the new, then rests', (t) async {
      await t.pumpWidget(source());
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pumpWidget(target());
      // The very first frame already paints at the old place: no hidden frame.
      expect(flying(t), isTrue, reason: 'frame one is at the old title');
      expect(
        find.ancestor(
          of: find.byKey(const Key('title')),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(flying(t), isTrue, reason: 'mid-flight');
      await t.pumpAndSettle();
      expect(flying(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
      expect(t.takeException(), isNull);
    });

    testWidgets('leaving mid-flight disposes cleanly', (t) async {
      await t.pumpWidget(source());
      await t.pump();
      await t.pumpWidget(target());
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      await t.pumpWidget(host(const SizedBox()));
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('a source that is still mounted hands over too', (t) async {
      await t.pumpWidget(
        host(
          const Align(
            alignment: Alignment.topLeft,
            child: BoundaryMorphSource(
              name: 'Squat',
              child: SizedBox(width: 100, height: 30),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pumpWidget(
        host(
          const Stack(
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: BoundaryMorphSource(
                  name: 'Squat',
                  child: SizedBox(width: 100, height: 30),
                ),
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: BoundaryMorphTarget(
                  name: 'Squat',
                  child: CustomPaint(
                    key: Key('title'),
                    size: Size(120, 40),
                    painter: _Probe(),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      expect(flying(t), isTrue);
      await t.pumpAndSettle();
      expect(flying(t), isFalse);
    });

    testWidgets('a handoff is used once, even from a live source', (t) async {
      Widget both({required bool target1, required bool target2}) => host(
        Stack(
          children: [
            if (target1 || target2)
              const Align(
                alignment: Alignment.topLeft,
                child: BoundaryMorphSource(
                  name: 'Squat',
                  child: SizedBox(width: 100, height: 30),
                ),
              ),
            if (target1)
              Align(
                alignment: Alignment.bottomRight,
                child: BoundaryMorphTarget(
                  name: 'Squat',
                  child: CustomPaint(
                    key: const Key('title'),
                    size: const Size(120, 40),
                    painter: const _Probe(),
                  ),
                ),
              ),
          ],
        ),
      );
      await t.pumpWidget(both(target1: false, target2: true));
      await t.pump();
      await t.pumpWidget(both(target1: true, target2: true));
      await t.pumpAndSettle();
      // Source leaves, a second target for the same exercise arrives.
      await t.pumpWidget(host(const SizedBox()));
      await t.pumpWidget(target());
      await t.pump();
      expect(flying(t), isFalse);
    });

    testWidgets('reduce motion snaps: nothing animates', (t) async {
      await t.pumpWidget(source());
      await t.pump();
      await t.pumpWidget(target(reduce: true));
      await t.pump();
      expect(flying(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
      // The snap used the handoff up: the next screen does not replay it.
      await t.pumpWidget(host(const SizedBox()));
      await t.pumpWidget(target());
      await t.pump();
      expect(flying(t), isFalse);
      expect(find.byKey(const Key('title')), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const Key('title')),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
    });

    testWidgets('a different exercise does not morph', (t) async {
      await t.pumpWidget(source());
      await t.pump();
      await t.pumpWidget(target(name: 'Deadlift'));
      await t.pump();
      expect(flying(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('a source from long ago is not a handoff', (t) async {
      await t.pumpWidget(source());
      await t.pump();
      await t.pumpWidget(host(const SizedBox()));
      await t.pump(const Duration(seconds: 5));
      await t.pumpWidget(target());
      await t.pump();
      expect(flying(t), isFalse);
      expect(t.hasRunningAnimations, isFalse);
    });
  });

  test('Ledger carries the merged gym accent', () {
    expect(Ledger.accent, const Color(0xFFDC3693));
    expect(Ledger.wash(Ledger.accent), Ledger.accentSoft);
    expect(Ledger.wash(Ledger.pull), Ledger.pullSoft);
  });
}
