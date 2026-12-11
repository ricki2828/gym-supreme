import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';

/// Ledger golden surface (spec section 5): 360 logical px wide, light, at
/// dpr 2 (physical 720 wide). [height] is 800 by default; a long scrolling
/// screen passes a taller one so every section is built and in the picture.
/// Resets itself when the test ends.
void ledgerPhone(
  WidgetTester tester, {
  double textScale = 1.0,
  double height = 800,
  double width = 360,
}) {
  tester.view.physicalSize = Size(width * 2, height * 2);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// A MaterialApp with the app's theme around [child]. [reduceMotion] sets
/// MediaQuery.disableAnimations, as Android's "Remove animations" does.
///
/// [live] wraps [child] as the app wraps the live workout.
Widget ledgerWrap(
  Widget child, {
  bool reduceMotion = false,
  bool live = false,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: gymAppTheme(),
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: c!,
  ),
  home: live ? LiveTheme(child: child) : child,
);
