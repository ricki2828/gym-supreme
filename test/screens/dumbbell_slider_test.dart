import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/dumbbell_slider.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon;

import 'live_fixtures.dart';

/// The dumbbell weight slider beside - / +, and DONE's lanes.
void main() {
  final loads = <int>[];
  final picks = <int>[];
  var done = 0;
  const slider = Key('live.load_slider');
  const burst = Key('live.done_burst');
  setUp(() {
    loads.clear();
    picks.clear();
    done = 0;
  });

  Future<void> show(
    WidgetTester t,
    LiveView view, {
    bool zones = true,
    double w = 412,
    double h = 915,
    bool reduce = false,
    LiveView? afterDone,
    // What the app does with a step: move the load, or (false) drop it.
    bool? apply,
  }) async {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var current = view;
    // A fresh tree: nothing carries over from an earlier show.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      MaterialApp(
        theme: gymLiveTheme(),
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: c!,
        ),
        home: StatefulBuilder(
          builder: (context, set) => LiveScreen(
            zones: zones,
            view: current,
            onReps: (_) {},
            onLoad: (d) {
              loads.add(d);
              if (apply == null) return;
              set(() {
                if (!apply) return;
                final list = current.loadStepsG;
                final g = list[list.indexOf(current.loadG!) + d];
                current = liveView(loadG: g);
              });
            },
            onSlideLoad: (g, id) async {
              picks.add(g);
              if (apply == true) set(() => current = liveView(loadG: g));
              if (apply == false) set(() {});
            },
            onPause: () {},
            onFinish: () {},
            onDone: () {
              done++;
              if (afterDone != null) set(() => current = afterDone);
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  /// The middle of the thumb for stop [i] of [n] (the track is inset by the
  /// 37 dp half-width of the thumb).
  Offset thumb(WidgetTester t, int i, int n) {
    expect(find.byKey(slider), findsOneWidget);
    final r = t.getRect(find.byKey(slider));
    return Offset(r.left + 37 + (r.width - 74) * i / (n - 1), r.center.dy);
  }

  Slider widgetOf(WidgetTester t) => t.widget<Slider>(find.byKey(slider));

  for (final zones in [false, true]) {
    final name = zones ? 'zones' : 'classic';

    testWidgets('$name: a stop per real weight, the thumb on 22 kg', (t) async {
      await show(t, liveView(), zones: zones);
      expect(find.byKey(slider), findsOneWidget);
      expect(widgetOf(t).max, 11);
      expect(widgetOf(t).divisions, 11);
      expect(widgetOf(t).value, 10);
      // The steppers stay.
      expect(find.bySemanticsLabel('Less kilograms'), findsOneWidget);
      expect(find.bySemanticsLabel('More kilograms'), findsOneWidget);
      expect(
        widgetOf(t).semanticFormatterCallback!(10),
        '22 kilograms each hand',
      );
      expect(
        t.getRect(find.byKey(slider)).bottom,
        lessThanOrEqualTo(t.getRect(find.text('DONE')).top),
        reason: 'a tall phone: beside the stepper, above DONE',
      );
    });

    testWidgets('$name: a short phone folds the slider under KG, never '
        'after DONE', (t) async {
      await show(t, liveView(), zones: zones, w: 360, h: 640);
      final toggle = find.byKey(const Key('live.slider_toggle'));
      expect(find.byKey(slider), findsNothing);
      expect(t.getSize(toggle).height, greaterThanOrEqualTo(48));
      final done = t.getRect(find.byType(BigButton).first);
      expect(t.getRect(toggle).bottom, lessThanOrEqualTo(done.top));
      expect(done.bottom, lessThanOrEqualTo(640), reason: 'DONE in view');
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byKey(slider)).bottom,
        lessThanOrEqualTo(t.getRect(find.byType(BigButton).first).top),
      );
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(find.byKey(slider), findsNothing);
    });

    for (final (w, h, scale) in [(360.0, 600.0, 1.3), (320.0, 640.0, 1.5)]) {
      testWidgets('$name: ${w.toInt()}x${h.toInt()} at ${scale}x keeps the '
          'slider, behind a 48 dp button', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await show(t, liveView(), zones: zones, w: w, h: h);
        expect(t.takeException(), isNull);
        final toggle = find.byKey(const Key('live.slider_toggle'));
        await t.ensureVisible(toggle);
        await t.pumpAndSettle();
        // As painted: a scaled-down button is smaller than its layout size.
        final hit = t.getRect(toggle);
        expect(hit.height, greaterThanOrEqualTo(48));
        expect(hit.width, greaterThanOrEqualTo(48));
        await t.tap(toggle);
        await t.pumpAndSettle();
        await t.ensureVisible(find.byKey(slider));
        await t.pumpAndSettle();
        final g = await t.startGesture(thumb(t, 10, 12));
        await g.moveBy(const Offset(-20, 0));
        await g.moveBy(const Offset(-600, 0));
        await g.up();
        await t.pumpAndSettle();
        expect(picks, [2000]);
      });
    }

    // P0-4: at 1.3x the slider sat below DONE.
    for (final (w, h) in [(412.0, 915.0), (393.0, 851.0)]) {
      testWidgets('$name: 1.3x text at ${w.toInt()}x${h.toInt()}, the slider '
          'is between KG and DONE and DONE is in view', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await show(t, liveView(), zones: zones, w: w, h: h);
        final s = t.getRect(find.byKey(slider));
        final done = t.getRect(find.byType(BigButton).first);
        expect(
          s.top,
          greaterThanOrEqualTo(
            t.getRect(find.bySemanticsLabel('More kilograms')).bottom,
          ),
        );
        expect(s.bottom, lessThanOrEqualTo(done.top));
        final fold = zones
            ? t.getRect(find.byKey(const Key('live.dock'))).top
            : h;
        expect(done.bottom, lessThanOrEqualTo(fold));
      });
    }
  }

  test('DONE: the check is whole before the button goes, never undone', () {
    expect(DoneLanes.drawn(0), 0);
    expect(DoneLanes.drawn(1), 1);
    expect(DoneLanes.opacity(0), 1);
    expect(DoneLanes.opacity(1), 0);
    for (final lane in [0, 1]) {
      expect(DoneLanes.lap(0, lane), 0);
      expect(DoneLanes.lap(1, lane), 1);
    }
    var last = 0.0;
    for (var t = 0.0; t <= 1; t += 0.05) {
      expect(DoneLanes.drawn(t), greaterThanOrEqualTo(last));
      last = DoneLanes.drawn(t);
      if (DoneLanes.opacity(t) < 1) {
        expect(last, 1);
        expect(DoneLanes.lap(t, 1), greaterThan(0.99));
      }
    }
  });

  double pullOf(WidgetTester t) {
    final shape = SliderTheme.of(t.element(find.byKey(slider))).thumbShape;
    return (shape! as DumbbellThumbShape).pull;
  }

  testWidgets(
    'magnet: crossing a stop leaves the art behind, then pulls it on',
    (t) async {
      await show(t, liveView());
      expect(pullOf(t), 0);
      final g = await t.startGesture(thumb(t, 10, 12));
      await g.moveBy(const Offset(-20, 0));
      await g.moveBy(const Offset(-60, 0));
      await t.pump(const Duration(milliseconds: 40));
      expect(
        pullOf(t),
        greaterThan(0),
        reason: 'trails the stop it left; slider at ${widgetOf(t).value}',
      );
      await t.pump(const Duration(milliseconds: 300));
      expect(pullOf(t), 0, reason: 'pulled onto the stop');
      await g.up();
      await t.pumpAndSettle();
    },
  );

  testWidgets('magnet: reduce motion snaps, nothing trails', (t) async {
    await show(t, liveView(), reduce: true);
    final g = await t.startGesture(thumb(t, 10, 12));
    await g.moveBy(const Offset(-8, 0));
    await g.moveBy(const Offset(-40, 0));
    await t.pump(const Duration(milliseconds: 40));
    expect(pullOf(t), 0);
    await g.up();
    await t.pumpAndSettle();
  });

  testWidgets('a drag sends one weight, on release', (t) async {
    await show(t, liveView());
    final g = await t.startGesture(thumb(t, 10, 12));
    await g.moveBy(const Offset(-20, 0));
    await g.moveBy(const Offset(-600, 0));
    await t.pump();
    expect(picks, isEmpty);
    await g.up();
    await t.pumpAndSettle();
    expect(picks, [2000]);
  });

  testWidgets('from a typed weight off the list, a drag picks a stop', (
    t,
  ) async {
    await show(t, liveView(loadG: 21000));
    final g = await t.startGesture(thumb(t, 9, 12));
    await g.moveBy(const Offset(20, 0));
    await g.moveBy(const Offset(600, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(picks, [24000]);
  });

  testWidgets('the thumb follows the drag, then the stepper', (t) async {
    await show(t, liveView(), apply: true);
    final g = await t.startGesture(thumb(t, 10, 12));
    await g.moveBy(const Offset(-20, 0));
    await g.moveBy(const Offset(-600, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(widgetOf(t).value, 0);
    await t.tap(find.bySemanticsLabel('More kilograms'));
    await t.pumpAndSettle();
    expect(widgetOf(t).value, 1);
  });

  testWidgets('a dropped step puts the thumb back', (t) async {
    await show(t, liveView(), apply: false);
    final g = await t.startGesture(thumb(t, 10, 12));
    await g.moveBy(const Offset(-20, 0));
    await g.moveBy(const Offset(-600, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(picks, [2000]);
    expect(widgetOf(t).value, 10);
  });

  /// A phone whose writes are still queued: the view never moves, the clock
  /// rebuilds it, and everything asked for lands in order at the end.
  Future<int> queued(WidgetTester t, List<int> drags) async {
    final list = [for (var g = 2000; g <= 30000; g += 2000) g];
    final ops = <int Function(int)>[];
    late StateSetter tick;
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: gymLiveTheme(),
        home: StatefulBuilder(
          builder: (context, set) {
            tick = set;
            return LiveScreen(
              zones: true,
              view: liveView(loadStepsG: list),
              onReps: (_) {},
              onLoad: (d) => ops.add((g) => list[list.indexOf(g) + d]),
              onSlideLoad: (g, id) {
                ops.add((_) => g);
                return Completer<void>().future;
              },
            );
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('More kilograms'));
    var at = 10;
    for (final to in drags) {
      tick(() {});
      await t.pump();
      final r = t.getRect(find.byKey(slider));
      final stop = (r.width - 74) / 14;
      final g = await t.startGesture(thumb(t, at, 15));
      final way = to > at ? 1.0 : -1.0;
      await g.moveBy(Offset(20 * way, 0));
      await g.moveBy(Offset((to - at) * stop, 0));
      await g.up();
      await t.pumpAndSettle();
      at = to;
    }
    return ops.fold<int>(22000, (g, op) => op(g));
  }

  testWidgets('+ still queued, then a drag to 26: 26 is logged', (t) async {
    expect(await queued(t, [12]), 26000);
  });

  testWidgets('a drag out and back before it lands: 22', (t) async {
    expect(await queued(t, [12, 10]), 22000);
  });

  testWidgets('a refused Done has no burst', (t) async {
    // Typed, as the app's own handler is.
    Future<bool> refused() async => false;
    t.view.physicalSize = const Size(412, 915);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: gymLiveTheme(),
        home: LiveScreen(zones: true, view: liveView(), onDone: refused),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('DONE'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(find.byKey(burst), findsNothing);
    await t.pumpAndSettle();
  });

  testWidgets('the thumb is a 40 dp dumbbell with a 48 dp grab', (t) async {
    await show(t, liveView());
    final theme = SliderTheme.of(t.element(find.byKey(slider)));
    final art = theme.thumbShape!.getPreferredSize(true, true);
    expect(art.height, greaterThanOrEqualTo(40));
    expect(art.width, greaterThanOrEqualTo(70));
    final grab = theme.overlayShape!.getPreferredSize(true, true);
    expect(grab.height, greaterThanOrEqualTo(48));
  });

  testWidgets('a typed weight off the list is read as typed', (t) async {
    await show(t, liveView(loadG: 21000));
    expect(
      widgetOf(t).semanticFormatterCallback!(widgetOf(t).value),
      '21 kilograms each hand',
    );
  });

  // 742 is the shortest phone with the slider open.
  for (final h in [640.0, 740.0, 742.0]) {
    testWidgets('zones at 360x${h.toInt()}: DONE is wholly on screen', (
      t,
    ) async {
      await show(t, liveView(), w: 360, h: h);
      expect(find.byKey(slider), h < 742 ? findsNothing : findsOneWidget);
      expect(
        t.getRect(find.byType(BigButton).first).bottom,
        lessThanOrEqualTo(t.getTopLeft(find.text('NEXT')).dy),
      );
    });
  }

  testWidgets('a tap on the track and a scroll over it change nothing', (
    t,
  ) async {
    await show(t, liveView(), zones: false, w: 412, h: 760);
    await t.tapAt(thumb(t, 2, 12));
    await t.pumpAndSettle();
    expect(picks, isEmpty);
    final top = t.getTopLeft(find.byKey(slider)).dy;
    final g = await t.startGesture(thumb(t, 10, 12));
    await t.pump(const Duration(milliseconds: 150));
    await g.moveBy(const Offset(0, -30));
    await g.moveBy(const Offset(0, -80));
    await g.up();
    await t.pumpAndSettle();
    expect(picks, isEmpty);
    expect(t.getTopLeft(find.byKey(slider)).dy, lessThan(top));
  });

  testWidgets('the thumb tilts with a drag, not with reduce motion', (t) async {
    for (final reduce in [false, true]) {
      await show(t, liveView(), reduce: reduce);
      DumbbellThumbShape shape() =>
          SliderTheme.of(t.element(find.byKey(slider))).thumbShape!
              as DumbbellThumbShape;
      final g = await t.startGesture(thumb(t, 10, 12));
      await g.moveBy(const Offset(-20, 0));
      await g.moveBy(const Offset(-40, 0));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      expect(shape().tilt, reduce ? 0 : lessThan(0));
      await g.up();
      await t.pumpAndSettle();
      expect(shape().tilt, 0);
    }
  });

  testWidgets('no slider where there is no weight stepper', (t) async {
    // A list that is there to slide, so the absence is the rule's.
    await show(t, liveView());
    expect(find.byKey(slider), findsOneWidget);
    for (final v in [
      liveView(unit: LoadUnit.bodyweight, loadG: null),
      liveView(loadStepsG: const [22000]),
      liveView(restLeftS: 60),
    ]) {
      await show(t, v);
      expect(find.byKey(slider, skipOffstage: false), findsNothing);
    }
  });

  testWidgets('cold start: the slider waits for the first - / +', (t) async {
    await show(t, liveView(loadG: null, targetLoadG: null));
    expect(widgetOf(t).onChanged, isNull);
  });

  testWidgets('DONE logs at once; the burst blocks nothing and goes', (
    t,
  ) async {
    await show(t, liveView());
    await t.tap(find.text('DONE'));
    expect(done, 1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(find.byKey(burst), findsOneWidget);
    await t.tap(find.text('DONE'));
    expect(done, 2);
    await t.pumpAndSettle();
    expect(find.byKey(burst), findsNothing);
  });

  testWidgets('the burst plays on over the rest screen', (t) async {
    await show(t, liveView(), afterDone: liveView(restLeftS: 90));
    await t.tap(find.text('DONE'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(find.text('DONE'), findsNothing);
    expect(find.byKey(burst), findsOneWidget);
    await t.pumpAndSettle();
  });

  testWidgets('reduce motion: no burst', (t) async {
    await show(t, liveView(), reduce: true);
    await t.tap(find.text('DONE'));
    expect(done, 1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(find.byKey(burst), findsNothing);
  });

  testWidgets('the dumbbell stays inside the track, which is empty at the '
      'lightest weight and full at the heaviest', (t) async {
    for (final (g, stop) in [(2000, 0), (24000, 11)]) {
      await show(t, liveView(loadG: g));
      final box = t.renderObject<RenderBox>(find.byKey(slider));
      final theme = SliderTheme.of(t.element(find.byKey(slider)));
      // The stops keep half a dumbbell of room each side.
      final stops = theme.trackShape!.getPreferredRect(
        parentBox: box,
        sliderTheme: theme,
        isEnabled: true,
        isDiscrete: true,
      );
      final half = theme.thumbShape!.getPreferredSize(true, true).width / 2;
      expect(stops.left - half, greaterThanOrEqualTo(0));
      expect(stops.right + half, lessThanOrEqualTo(box.size.width));
      expect(widgetOf(t).value, stop);
      // One bar, edge to edge: no stub of the other colour past the dumbbell.
      final bars = <(RRect, Color)>[];
      expect(
        box,
        paints..everything((method, args) {
          if (method == #drawRRect) {
            bars.add((args[0] as RRect, (args[1] as Paint).color));
          }
          return true;
        }),
      );
      final (bar, colour) = bars.single;
      expect(bar.left, moreOrLessEquals(0));
      expect(bar.right, moreOrLessEquals(box.size.width));
      expect(
        colour.a,
        moreOrLessEquals(stop == 0 ? 0.22 : 1, epsilon: 0.01),
        reason: 'at $g g',
      );
    }
  });

  testWidgets('one step from either end, the fill still ends behind the '
      'dumbbell', (t) async {
    // A barbell's long list, where one step is only a few dp.
    final steps = [for (var g = 20000; g <= 300000; g += 2500) g];
    for (final g in [22500, 297500]) {
      await show(t, liveView(loadG: g, loadStepsG: steps));
      final box = t.renderObject<RenderBox>(find.byKey(slider));
      final theme = SliderTheme.of(t.element(find.byKey(slider)));
      final stops = theme.trackShape!.getPreferredRect(
        parentBox: box,
        sliderTheme: theme,
        isEnabled: true,
        isDiscrete: true,
      );
      final cap = theme.trackHeight! / 2;
      final at = steps.indexOf(g) / (steps.length - 1);
      final centre = stops.left + cap + at * (stops.width - 2 * cap);
      final fills = <RRect>[];
      expect(
        box,
        paints..everything((method, args) {
          if (method == #drawRRect && (args[1] as Paint).color.a > 0.9) {
            fills.add(args[0] as RRect);
          }
          return true;
        }),
      );
      expect(fills.single.right, moreOrLessEquals(centre, epsilon: cap + 1));
    }
  });

  testWidgets('the lightest and heaviest weight are under the ends', (t) async {
    for (final scale in [1.0, 1.3]) {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await show(t, liveView());
      final ends = find.byKey(const Key('live.slider_ends'));
      Rect end(String s) =>
          t.getRect(find.descendant(of: ends, matching: find.text(s)));
      final s = t.getRect(find.byKey(slider));
      expect(end('2 kg').left, s.left);
      expect(end('24 kg').right, moreOrLessEquals(s.right, epsilon: 0.5));
      // Under the 42 dp dumbbell, above DONE.
      expect(end('24 kg').top, greaterThanOrEqualTo(s.center.dy + 21));
      expect(
        end('24 kg').bottom,
        lessThanOrEqualTo(t.getRect(find.byType(BigButton).first).top),
      );
    }
  });

  for (final zones in [false, true]) {
    testWidgets('220 dp wide at 3x text: the Slider button fits, 48 dp '
        '(${zones ? 'zones' : 'classic'})', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 3;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      // The header's own row is too long for this width, which no phone has;
      // only the slider's row is held to it here.
      final old = FlutterError.onError;
      FlutterError.onError = (_) {};
      late final Rect hit, row, label, chevron;
      late final double natural, room;
      try {
        await show(t, liveView(), zones: zones, w: 220, h: 640);
        final toggle = find.byKey(const Key('live.slider_toggle'));
        // Below the fold here, and not built until it is scrolled to.
        await t.scrollUntilVisible(
          toggle,
          100,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await t.pumpAndSettle();
        hit = t.getRect(toggle);
        label = t.getRect(find.text('Slider'));
        chevron = t.getRect(
          find.descendant(of: toggle, matching: find.byType(LaneIcon)),
        );
        final outer = find
            .ancestor(of: toggle, matching: find.byType(Row))
            .first;
        row = t.getRect(outer);
        room = t.renderObject<RenderBox>(outer).constraints.maxWidth;
        natural = t.getSize(find.text('Slider')).width;
      } finally {
        FlutterError.onError = old;
      }
      // Unscaled, the button (its label, 16 + 4 + 16) and the gap do not fit.
      expect(natural + 36 + 8, greaterThan(room));
      expect(hit.width, greaterThanOrEqualTo(48));
      expect(hit.height, greaterThanOrEqualTo(48));
      expect(hit.right, lessThanOrEqualTo(row.right + 0.01));
      // And what is in the button stays in it, as painted.
      expect(label.left, greaterThanOrEqualTo(hit.left));
      expect(label.right, lessThanOrEqualTo(chevron.left + 0.01));
      expect(chevron.right, lessThanOrEqualTo(hit.right + 0.01));
    });
  }
}
