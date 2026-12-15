import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/roll_text.dart';

/// M2: +/- numbers roll once per change, never back down, nothing on first
/// show or with reduce motion.
void main() {
  const style = TextStyle(fontSize: 40);
  final shifted = find.byKey(const Key('roll.new'));

  Future<void> show(WidgetTester t, String v, {bool reduce = false}) =>
      t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Scaffold(body: RollText(v, style: style)),
          ),
        ),
      );

  double dy(WidgetTester t) =>
      t.widget<Transform>(shifted).transform.getTranslation().y;

  test(
    'direction: more rolls up, less rolls down, clock text counts as more',
    () {
      expect(RollText.directionOf('10', '12'), 1);
      expect(RollText.directionOf('12', '10'), -1);
      expect(RollText.directionOf('0:45', '1:00'), 1);
      expect(RollText.eased(0), 0);
      expect(RollText.eased(1), 1);
    },
  );

  testWidgets('first show does not roll', (t) async {
    await show(t, '10');
    expect(t.hasRunningAnimations, isFalse);
    expect(dy(t), 0);
  });

  testWidgets('a change rolls in from below for more, then rests', (t) async {
    await show(t, '10');
    await show(t, '12');
    await t.pump(const Duration(milliseconds: 40));
    expect(dy(t), greaterThan(0));
    expect(find.text('12'), findsOneWidget);
    expect(find.text('10'), findsNothing, reason: 'the old one is painted');
    await t.pump(const Duration(milliseconds: 400));
    expect(dy(t), 0);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('less rolls in from above', (t) async {
    await show(t, '12');
    await show(t, '10');
    await t.pump(const Duration(milliseconds: 40));
    expect(dy(t), lessThan(0));
    await t.pumpAndSettle();
  });

  testWidgets('a change during a roll just updates the number', (t) async {
    await show(t, '10');
    await show(t, '11');
    await t.pump(const Duration(milliseconds: 40));
    await show(t, '12');
    await t.pump(const Duration(milliseconds: 10));
    expect(dy(t), 0);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('reduce motion: the final number at once', (t) async {
    await show(t, '10', reduce: true);
    await show(t, '12', reduce: true);
    await t.pump();
    expect(dy(t), 0);
    expect(t.hasRunningAnimations, isFalse);
    expect(find.text('12'), findsOneWidget);
  });
}
