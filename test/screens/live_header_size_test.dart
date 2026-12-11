import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'live_fixtures.dart';

/// The live header's count line ('LIFT 1 OF 5 · SET 3 OF 3' or the short
/// 'SET 3 OF 3') must stay readable: effective size (font size times the
/// FittedBox scale that is really applied) >= 13.
void main() {
  final line = find.textContaining(
    RegExp(r'^(LIFT \d+ OF \d+ · )?SET \d+ OF \d+$'),
  );
  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('live header count line >= 13 sp: ${width}dp x$scale', (
        t,
      ) async {
        t.view.physicalSize = Size(width * 2, 1600);
        t.view.devicePixelRatio = 2;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          MaterialApp(
            theme: gymLiveTheme(),
            home: LiveScreen(
              view: liveView(canSwap: true),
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
              onDiscard: () {},
              onRestPlanDelta: (_) {},
              onOpenLog: () {},
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(line, findsOneWidget, reason: 'the header count line is built');
        // Text with a semanticsLabel is wrapped in a Semantics node: take the
        // paragraph itself.
        final para = find.descendant(of: line, matching: find.byType(RichText));
        final rp = t.renderObject<RenderParagraph>(para);
        final style = (t.widget<Text>(line).style)!;
        // Painted width / laid-out width = the FittedBox scale in effect
        // (getRect maps through the paint transforms).
        final shown = t.getRect(para).width / rp.size.width;
        // Rendered size on screen: the user's text scale applies too. The rule
        // is never smaller than 13 at 1.0, whatever the phone or text setting.
        final scaled = MediaQuery.textScalerOf(t.element(para))
            .scale(style.fontSize!);
        final effective = scaled * shown;
        expect(
          effective,
          greaterThanOrEqualTo(13),
          reason:
              '${(t.widget<Text>(line).data)} at ${effective.toStringAsFixed(1)} sp',
        );
      });
    }
  }
}
