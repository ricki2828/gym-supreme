import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// Ledger golden surface (spec section 5): 360 logical px wide, dark, at
/// dpr 2 (physical 720 wide). [height] is 800 by default; a long scrolling
/// screen passes a taller one so every section is built and in the picture.
/// Resets itself when the test ends.
void ledgerPhone(
  WidgetTester tester, {
  double textScale = 1.0,
  double height = 800,
}) {
  tester.view.physicalSize = Size(360 * 2, height * 2);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// A dark MaterialApp around [child]. [reduceMotion] sets
/// MediaQuery.disableAnimations, as Android's "Remove animations" does.
Widget ledgerWrap(Widget child, {bool reduceMotion = false}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Ledger.bg,
    canvasColor: Ledger.bg,
    colorScheme: const ColorScheme.dark(
      surface: Ledger.bg,
      onSurface: Ledger.text,
      primary: Ledger.text,
    ),
  ),
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: c!,
  ),
  home: child,
);
