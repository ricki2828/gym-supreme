import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/voice_hold.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/live_fixtures.dart';
import '../support/dumbbell_art.dart';
import 'ledger_fixture.dart';

/// V-ui goldens: the set screen with HOLD TO SAY (default, 1.3x, reduce
/// motion, 320x640), listening, and the result banners as LiveFlow lays them
/// out (under the screen).
void main() {
  Widget screen({
    LiveView? view,
    bool listening = false,
    VoiceNote? note,
    String? partial,
    VoidCallback? onDown,
  }) => Column(
    children: [
      Expanded(
        child: LiveScreen(
          view: view ?? liveView(doneSets: 2),
          onReps: (_) {},
          onLoad: (_) {},
          onSlideLoad: (_, _) async {},
          onDone: () {},
          onSkipRest: () {},
          onPause: () {},
          onFinish: () {},
          onRestPlanDelta: (_) {},
          onSkipSet: () {},
          voiceButton: (stacked, height) => VoiceButton(
            listening: listening,
            onDown: onDown ?? () {},
            onUp: () {},
            height: height,
            stacked: stacked,
          ),
        ),
      ),
      VoiceBanner(note: note, partial: partial, onUndo: () {}),
    ],
  );

  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget home, {
    double textScale = 1.0,
    double width = 360,
    double height = 800,
    bool reduce = false,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height, width: width);
    await tester.pumpWidget(ledgerWrap(home, reduceMotion: reduce, live: true));
    await loadDumbbell(tester);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets(
    'voice set default',
    (t) => shot(t, 'voice_set_default', screen()),
  );
  testWidgets(
    'voice set 1.3x',
    (t) => shot(t, 'voice_set_1_3x', screen(), textScale: 1.3, height: 1100),
  );
  testWidgets(
    'voice set reduce motion',
    (t) => shot(t, 'voice_set_reduce', screen(), reduce: true),
  );
  testWidgets('voice set 320x640 (scrolled to the button)', (t) async {
    ledgerPhone(t, width: 320, height: 640);
    final home = screen();
    await t.pumpWidget(ledgerWrap(home, live: true));
    await t.pump(const Duration(milliseconds: 50));
    await t.ensureVisible(find.byKey(const Key('voice.button')));
    await t.pump(const Duration(milliseconds: 50));
    expect(t.takeException(), isNull);
    await expectLater(
      find.byWidget(home),
      matchesGoldenFile('goldens/voice_set_320x640.png'),
    );
  });

  testWidgets('320x640: scrolling puts the WHOLE button above the bar', (
    t,
  ) async {
    ledgerPhone(t, width: 320, height: 640);
    var downs = 0;
    await t.pumpWidget(ledgerWrap(screen(onDown: () => downs++), live: true));
    await t.pump(const Duration(milliseconds: 50));
    final button = find.byKey(const Key('voice.button'));
    await t.ensureVisible(button);
    await t.pump(const Duration(milliseconds: 50));
    final r = t.getRect(button);
    final bar = find.byKey(const Key('live.finish'));
    if (bar.evaluate().isNotEmpty) {
      expect(r.bottom, lessThanOrEqualTo(t.getRect(bar).top));
    }
    expect(r.bottom, lessThanOrEqualTo(640));
    expect(r.top, greaterThanOrEqualTo(0));
    final g = await t.startGesture(r.center);
    await t.pump();
    expect(downs, 1, reason: 'a hold starts listening');
    await g.up();
  });

  test('each word of a button label fits the button inner width', () {
    const inner = 88.0 - 16; // width less 8 dp padding each side
    for (final label in [voiceLabelIdle, voiceLabelListening]) {
      for (final scale in [1.0, 1.14]) {
        for (final word in label.split(' ')) {
          final p = TextPainter(
            text: TextSpan(
              text: word,
              style: LedgerType.kicker(Colors.white).copyWith(fontSize: 14),
            ),
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.linear(scale),
          )..layout();
          // The real font (flutter_test_config loads it), never Ahem: Ahem
          // draws every glyph one em wide.
          expect(
            p.width,
            isNot(word.length * 14.0 * scale),
            reason: 'measured with the Ahem test font, not the app font',
          );
          expect(
            p.width,
            lessThanOrEqualTo(inner),
            reason: '"$word" in "$label" at x$scale breaks mid-word',
          );
        }
      }
    }
  });
  testWidgets(
    'voice listening',
    (t) => shot(
      t,
      'voice_listening',
      screen(listening: true, partial: 'eight at twenty four'),
    ),
  );
  testWidgets(
    'voice logged banner',
    (t) => shot(
      t,
      'voice_logged',
      screen(
        // Set 2 of 3 just logged at 8 x 24: the rest card's NEXT is set 3 of
        // 3 and carries the same numbers.
        view: liveView(
          doneSets: 2,
          reps: 8,
          loadG: 24000,
          targetReps: 8,
          targetLoadG: 24000,
          restLeftS: 75,
          justDone: 'Dumbbell bench press',
        ),
        note: const VoiceNote(
          VoiceNoteKind.logged,
          'Logged 8 × 24 kg each hand',
        ),
      ),
    ),
  );
  testWidgets(
    'voice missed banner',
    (t) => shot(
      t,
      'voice_missed',
      screen(note: const VoiceNote(VoiceNoteKind.missed, 'Say kilos or reps')),
    ),
  );
}
