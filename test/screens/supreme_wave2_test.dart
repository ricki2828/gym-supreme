import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/history_search_screen.dart';
import 'package:gym_supreme/screens/post_workout_screen.dart';
import 'package:gym_supreme/screens/session_summary_screen.dart';
import 'package:gym_supreme/screens/settings_profile.dart';
import 'package:gym_supreme/screens/progress_model.dart' show Profile;
import 'package:gym_supreme/screens/starting_weights_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';
import 'package:gym_supreme/screens/weight_list_screen.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/theme/supreme_widgets.dart';

import 'fixtures.dart';
import 'session_summary_fixtures.dart';
import 'summary_fixtures.dart';

/// Restyle wave 2: pushed screens sit on Supreme paper, one colour per
/// workout type, one PB colour.
void main() {
  Future<void> pump(WidgetTester tester, Widget home) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(theme: gymAppTheme(), home: home));
    await tester.pumpAndSettle();
  }

  test('a workout type has one colour: hero, picker and chips', () {
    for (final t in WorkoutType.values) {
      expect(supremeAccent(t), t.colour, reason: t.name);
    }
  });

  /// The fill of the nearest filled box around [of].
  Color? fillAround(WidgetTester tester, Finder of) {
    for (final c in tester.widgetList<Container>(
      find.ancestor(of: of, matching: find.byType(Container)),
    )) {
      final d = c.decoration;
      if (d is BoxDecoration && d.color != null) return d.color;
    }
    return null;
  }

  testWidgets('PB is lime on post-workout', (tester) async {
    await pump(tester, PostWorkoutScreen(view: pushDone));
    expect(
      fillAround(tester, find.textContaining('PB · ').first),
      SupremeColors.glintLime,
    );
  });

  testWidgets('PB is the same lime on the session summary', (tester) async {
    await pump(tester, SessionSummaryScreen(view: fullSummary));
    await tester.scrollUntilVisible(
      find.text('PERSONAL BESTS'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      fillAround(tester, find.text('PERSONAL BESTS')),
      SupremeColors.glintLime,
    );
  });

  final screens = <String, Widget Function()>{
    'history': () => HistoryScreen(rows: historyRows),
    'history search': () => HistorySearchScreen(
      fetch: (_, _, _) => historyRows,
      gyms: const [],
      nowMs: 0,
    ),
    'workout detail': () => WorkoutDetailScreen(view: pushDetail),
    'profile': () => SettingsProfileScreen(
      initial: const Profile(),
      today: '2026-12-11',
      onSave: (_) => true,
    ),
    'weights': () => const WeightListScreen(
      row: WeightRow(id: 'db', name: 'Dumbbells', weightsG: [10000]),
    ),
    'plates': () => const PlatePairsScreen(pairsG: [20000]),
    'starting weights': () => const StartingWeightsScreen(rows: []),
  };
  for (final s in screens.entries) {
    testWidgets('${s.key} is on Supreme paper', (tester) async {
      await pump(tester, s.value());
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, SupremeColors.bgPaper);
    });
  }
}
