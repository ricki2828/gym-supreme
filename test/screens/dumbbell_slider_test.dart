import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/widgets/dumbbell_slider.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'live_fixtures.dart';

/// The dumbbell weight slider beside - / +, and the DONE chalk burst.
void main() {
  final loads = <int>[];
  var done = 0;
  const slider = Key('live.load_slider');
  const burst = Key('live.done_burst');
  setUp(() {
    loads.clear();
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
  }) async {
    t.view.physicalSize = Size(w, h);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var current = view;
    // A fresh tree: nothing carries over from an earlier show.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      MaterialApp(
        theme: gymTheme(),
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: c!,
        ),
        home: StatefulBuilder(
          builder: (context, set) => LiveScreen(
            zones: zones,
            view: current,
            onReps: (_) {},
            onLoad: loads.add,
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
  /// 24 dp touch overlay).
  Offset thumb(WidgetTester t, int i, int n) {
    expect(find.byKey(slider), findsOneWidget);
    final r = t.getRect(find.byKey(slider));
    return Offset(r.left + 24 + (r.width - 48) * i / (n - 1), r.center.dy);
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

    testWidgets('$name: 360x640 keeps DONE where it was', (t) async {
      await show(
        t,
        liveView(loadStepsG: const []),
        zones: zones,
        w: 360,
        h: 640,
      );
      final before = t.getRect(find.text('DONE', skipOffstage: false));
      await show(t, liveView(), zones: zones, w: 360, h: 640);
      expect(t.getRect(find.text('DONE', skipOffstage: false)), before);
      // The slider is under it, so it never pushes DONE down.
      expect(find.byKey(slider, skipOffstage: false), findsOneWidget);
      expect(
        t.getRect(find.byKey(slider, skipOffstage: false)).top,
        greaterThanOrEqualTo(before.bottom),
      );
    });
  }

  testWidgets('a drag logs once, on release, in stepper steps', (t) async {
    await show(t, liveView());
    final g = await t.startGesture(thumb(t, 10, 12));
    await g.moveBy(const Offset(-40, 0));
    await g.moveBy(const Offset(-600, 0));
    await t.pump();
    expect(loads, isEmpty);
    await g.up();
    await t.pumpAndSettle();
    expect(loads, [-10]);
  });

  testWidgets('from a typed weight off the list, steps count as + does', (
    t,
  ) async {
    await show(t, liveView(loadG: 21000));
    final g = await t.startGesture(thumb(t, 9, 12));
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(600, 0));
    await g.up();
    await t.pumpAndSettle();
    // 21 -> 22 -> 24.
    expect(loads, [2]);
  });

  testWidgets('a tap on the track and a scroll over it change nothing', (
    t,
  ) async {
    await show(t, liveView(), zones: false, w: 412, h: 760);
    await t.tapAt(thumb(t, 2, 12));
    await t.pumpAndSettle();
    expect(loads, isEmpty);
    final top = t.getTopLeft(find.byKey(slider)).dy;
    final g = await t.startGesture(thumb(t, 10, 12));
    await t.pump(const Duration(milliseconds: 150));
    await g.moveBy(const Offset(0, -30));
    await g.moveBy(const Offset(0, -80));
    await g.up();
    await t.pumpAndSettle();
    expect(loads, isEmpty);
    expect(t.getTopLeft(find.byKey(slider)).dy, lessThan(top));
  });

  testWidgets('the thumb tilts with a drag, not with reduce motion', (t) async {
    for (final reduce in [false, true]) {
      await show(t, liveView(), reduce: reduce);
      DumbbellThumbShape shape() =>
          SliderTheme.of(t.element(find.byKey(slider))).thumbShape!
              as DumbbellThumbShape;
      final g = await t.startGesture(thumb(t, 10, 12));
      await g.moveBy(const Offset(-40, 0));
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
}
