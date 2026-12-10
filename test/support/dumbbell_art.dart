import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/dumbbell_slider.dart';

/// Decodes the slider's dumbbell before a golden: asset decoding is real
/// async work, which the test clock never runs.
Future<void> loadDumbbell(WidgetTester tester) => tester.runAsync(
  () => precacheImage(
    const AssetImage(dumbbellThumbAsset),
    tester.element(find.byType(WidgetsApp)),
  ),
);
