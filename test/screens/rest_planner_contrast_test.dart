import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon;
import 'package:supreme_ui/supreme_ui.dart';

import 'fixtures.dart';
import 'live_fixtures.dart';
import 'planner_fixtures.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance() + 0.05, lb = b.computeLuminance() + 0.05;
  return la > lb ? la / lb : lb / la;
}

/// The colour painted behind [e]: nearest opaque fill above it.
Color _backgroundBehind(Element e) {
  final fills = <Color>[];
  e.visitAncestorElements((a) {
    final w = a.widget;
    Color? c;
    if (w is Material && w.type != MaterialType.transparency) c = w.color;
    if (w is ColoredBox) c = w.color;
    if (w is DecoratedBox) {
      final d = w.decoration;
      if (d is BoxDecoration) c = d.color;
      if (d is ShapeDecoration) c = d.color;
    }
    if (c != null && c.a > 0) {
      fills.add(c);
      if (c.a >= 1) return false;
    }
    return true;
  });
  var bg = Ledger.bg;
  for (final c in fills.reversed) {
    bg = Color.alphaBlend(c, bg);
  }
  return bg;
}

/// U1/U2: the group labels, reasons, icons and buttons on the rest screen
/// are readable on the card behind them (text 4.5:1, icons 3:1).
void main() {
  testWidgets('rest groups: text 4.5:1, icons 3:1 on their own fill', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymLiveTheme(),
        home: LiveScreen(
          view: liveView(
            restLeftS: 75,
            doneSets: 6,
            leftSets: 9,
            justDone: 'Dumbbell bench press · set 3 of 3',
          ),
          onReps: (_) {},
          onLoad: (_) {},
          onDone: () {},
          onRestDelta: (_) {},
          onSkipRest: () {},
          onReorder: (_, _) {},
          onDoLater: () {},
          onPickNext: (_) {},
          onChangeOrder: () {},
          onPause: () {},
          onFinish: () {},
          restPlanner: fakePlanner(nextExerciseId: 'incline-db'),
        ),
      ),
    );
    // Open the collapsed group so its rows count too.
    final more = find.byKey(const Key('planner.more'));
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pump();
    final bad = <String>[];
    var text = 0;
    var icons = 0;
    for (final el in find.byType(RichText).evaluate()) {
      final rt = el.widget as RichText;
      final c = rt.text.style?.color;
      if (c == null || c.a < 1) continue;
      final txt = rt.text.toPlainText().trim();
      if (txt.isEmpty) continue;
      final bg = _backgroundBehind(el);
      final r = _contrast(c, bg);
      // A Material icon is a font glyph.
      final isIcon = rt.text.style?.fontFamily == 'MaterialIcons';
      if (!isIcon) text++;
      if (r < (isIcon ? 3.0 : 4.5)) {
        bad.add('"$txt" ${r.toStringAsFixed(2)}:1');
      }
    }
    for (final el in find.byType(LaneIcon).evaluate()) {
      final icon = el.widget as LaneIcon;
      final c = icon.color ?? IconTheme.of(el).color;
      if (c == null || c.a < 1) continue;
      icons++;
      final r = _contrast(c, _backgroundBehind(el));
      if (r < 3) bad.add('${icon.icon.name} ${r.toStringAsFixed(2)}:1');
    }
    expect(text, greaterThan(15), reason: 'found the screen text');
    expect(icons, greaterThan(3), reason: 'found the group icons');
    expect(bad, isEmpty, reason: 'unreadable on the rest screen');
  });

  test('group accents on the card and its circle', () {
    for (final accent in [Ledger.success, Ledger.warning, Ledger.text3]) {
      expect(_contrast(accent, Ledger.card), greaterThanOrEqualTo(4.5));
      expect(_contrast(accent, Ledger.card2), greaterThanOrEqualTo(4.5));
    }
    // The greyed Not-today reason.
    expect(_contrast(Ledger.text3, Ledger.card), greaterThanOrEqualTo(4.5));
  });
}
