import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/supreme_icon.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/theme/supreme_widgets.dart';
import 'package:supreme_ui/supreme_ui.dart' show Ledger;

void main() {
  test('washes: the system tints, else a pale accent', () {
    expect(SupremeColors.wash(SupremeColors.gym), SupremeColors.gymSoft);
    expect(SupremeColors.wash(Ledger.pull), SupremeColors.pullSoft);
    final legs = SupremeColors.wash(Ledger.legs);
    expect(legs.computeLuminance(), greaterThan(0.75));
  });

  testWidgets('every glyph paints, and the art asset loads', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SupremeSurface(
          child: Column(
            children: [
              for (final g in SupremeGlyph.values) SupremeIcon(g),
              const SupremeSpotArt(SupremeArt.gymMascot),
              Builder(
                builder: (context) =>
                    Text('${SupremeTheme.maybeOf(context)?.accent}'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('${SupremeColors.gym}'), findsOneWidget);
  });
}
