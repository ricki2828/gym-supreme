import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';

/// M8: the row under the finger lifts as the others slide apart.
void main() {
  final proxy = find.byKey(const Key('lift.proxy'));

  Future<void> show(WidgetTester t, {bool reduce = false}) => t.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Builder(
          builder: (context) => Scaffold(
            body: ReorderableListView(
              buildDefaultDragHandles: false,
              onReorderItem: (_, _) {},
              proxyDecorator: (child, _, a) => liftProxy(context, child, a),
              children: [
                for (var i = 0; i < 3; i++)
                  ReorderableDragStartListener(
                    key: ValueKey(i),
                    index: i,
                    child: SizedBox(height: 60, child: Text('row $i')),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  double elevation(WidgetTester t) => t.widget<Material>(proxy).elevation;

  test('lift amount: 0 at the start, 1 at the end, never above 1', () {
    expect(liftAmount(0), 0);
    expect(liftAmount(1), 1);
    for (var t = 0.0; t <= 1; t += 0.05) {
      expect(liftAmount(t), lessThanOrEqualTo(1));
    }
  });

  testWidgets('picking a row up lifts it over the animation', (t) async {
    await show(t);
    final g = await t.startGesture(t.getCenter(find.text('row 0')));
    await t.pump(const Duration(milliseconds: 20));
    await g.moveBy(const Offset(0, 20));
    await t.pump(const Duration(milliseconds: 40));
    expect(proxy, findsOneWidget);
    expect(elevation(t), lessThan(8));
    await t.pump(const Duration(milliseconds: 500));
    expect(elevation(t), 8);
    await g.up();
    await t.pumpAndSettle();
  });

  testWidgets('reduce motion: lifted at once', (t) async {
    await show(t, reduce: true);
    final g = await t.startGesture(t.getCenter(find.text('row 0')));
    await t.pump(const Duration(milliseconds: 20));
    await g.moveBy(const Offset(0, 20));
    await t.pump();
    expect(elevation(t), 8);
    await g.up();
    await t.pumpAndSettle();
  });
}
