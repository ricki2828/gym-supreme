import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/voice_hold.dart';

import '../screens/live_fixtures.dart';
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
  }) => Column(
    children: [
      Expanded(
        child: LiveScreen(
          view: view ?? liveView(),
          onReps: (_) {},
          onLoad: (_) {},
          onDone: () {},
          onSkipRest: () {},
          onPause: () {},
          onFinish: () {},
          onRestPlanDelta: (_) {},
          onSkipSet: () {},
          voiceButton: (stacked, height) => VoiceButton(
            listening: listening,
            onDown: () {},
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
    await tester.pumpWidget(ledgerWrap(home, reduceMotion: reduce));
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
  testWidgets(
    'voice set 320x640',
    (t) => shot(t, 'voice_set_320x640', screen(), width: 320, height: 640),
  );
  testWidgets(
    'voice listening',
    (t) => shot(
      t,
      'voice_listening',
      screen(listening: true, partial: 'eight at twenty two'),
    ),
  );
  testWidgets(
    'voice logged banner',
    (t) => shot(
      t,
      'voice_logged',
      screen(
        view: liveView(restLeftS: 75, justDone: 'Dumbbell bench press'),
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
