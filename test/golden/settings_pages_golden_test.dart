import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/settings_profile.dart';
import 'package:gym_supreme/screens/starting_weights_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/weight_list_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import '../screens/summary_fixtures.dart';

/// Goldens for the settings sub-pages, which had none. Synthetic loads only.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget home, {
    double scale = 1,
  }) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: gymAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  const weights = StartingWeightsScreen(
    rows: [
      StartingWeightRow(
        exerciseId: 'a',
        name: 'Dumbbell bench press',
        unit: LoadUnit.kgEach,
        section: 'Push',
        loadG: 20000,
      ),
      StartingWeightRow(
        exerciseId: 'b',
        name: 'Cable fly',
        unit: LoadUnit.kg,
        section: 'Push',
        hasHistory: true,
      ),
      StartingWeightRow(
        exerciseId: 'c',
        name: 'Lat pulldown',
        unit: LoadUnit.kg,
        section: 'Pull',
      ),
    ],
    onEdit: _ignore,
    onClear: _ignore,
  );

  testWidgets('starting weights', (t) => shot(t, 'starting_weights', weights));
  testWidgets(
    'starting weights, large text',
    (t) => shot(t, 'starting_weights_1_3x', weights, scale: 1.3),
  );
  testWidgets(
    'weight list',
    (t) => shot(
      t,
      'weight_list',
      const WeightListScreen(
        row: WeightRow(
          id: 'db',
          name: 'Dumbbells',
          weightsG: [5000, 7500, 10000, 12500, 15000, 20000],
        ),
      ),
    ),
  );
  testWidgets(
    'plate pairs',
    (t) => shot(
      t,
      'plate_pairs',
      const PlatePairsScreen(pairsG: [2500, 10000, 20000, 20000]),
    ),
  );
  testWidgets(
    'profile',
    (t) => shot(
      t,
      'profile',
      SettingsProfileScreen(
        initial: const Profile(),
        today: '2026-12-11',
        onSave: (_) => true,
      ),
    ),
  );
}

void _ignore(String _) {}
