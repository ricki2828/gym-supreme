import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/cut2/amrap_entry.dart';

import '../screens/fixtures.dart';

/// The two typed-entry dialogs of the live workout, under the live theme.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    void Function(BuildContext) open,
  ) async {
    phone(tester);
    late BuildContext inside;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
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
    open(inside);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets(
    'number entry',
    (t) => shot(
      t,
      'live_number_dialog',
      (c) => askNumber(c, title: 'Weight', unit: 'kg', initial: 22),
    ),
  );
  testWidgets(
    'AMRAP rounds',
    (t) => shot(t, 'live_amrap_dialog', askAmrapResult),
  );
}
