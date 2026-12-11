import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:supreme_ui/supreme_ui.dart';

void main() {
  test('pushed screens inherit the Supreme system', () {
    final t = gymAppTheme();
    expect(t.extension<SupremeTheme>(), isNotNull);
    expect(t.scaffoldBackgroundColor, SupremeColors.bgPaper);
    final card = t.cardTheme.shape! as RoundedRectangleBorder;
    expect(card.borderRadius, BorderRadius.circular(SupremeShapes.rMd));
    expect(card.side.color, SupremeColors.line200);
    expect(t.filledButtonTheme.style!.shape!.resolve({}), isA<StadiumBorder>());
  });

  testWidgets('the live theme is the old one, sheets included', (tester) async {
    late BuildContext inside;
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: LiveTheme(
          child: Builder(
            builder: (context) {
              inside = context;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    void expectOld(BuildContext c) {
      expect(SupremeTheme.maybeOf(c), isNull);
      expect(Theme.of(c).scaffoldBackgroundColor, Ledger.bg);
    }

    expectOld(inside);
    late BuildContext sheet;
    showModalBottomSheet<void>(
      context: inside,
      builder: (c) {
        sheet = c;
        return const SizedBox(height: 100);
      },
    );
    await tester.pumpAndSettle();
    expectOld(sheet);
  });
}
