import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/voice_hold.dart';

/// M7: the result banner shakes once for a refusal, only a refusal.
void main() {
  final banner = find.byKey(const Key('voice.banner'));
  final missed = VoiceNote(VoiceNoteKind.missed, 'Say a weight on your plates');
  final logged = VoiceNote(VoiceNoteKind.logged, 'Logged 10 at 50 kg');

  Future<void> show(WidgetTester t, VoiceNote? note, {bool reduce = false}) =>
      t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Scaffold(body: VoiceBanner(note: note)),
          ),
        ),
      );

  test('shake offset: 0 at both ends, moves between, dies away', () {
    expect(voiceShakeDx(0), 0);
    expect(voiceShakeDx(1), 0);
    var peak = 0.0;
    for (var t = 0.02; t < 1; t += 0.02) {
      peak = peak < voiceShakeDx(t).abs() ? voiceShakeDx(t).abs() : peak;
    }
    expect(peak, greaterThan(3));
    expect(peak, lessThan(8));
  });

  testWidgets('a refusal shakes once, then rests where it was', (t) async {
    await show(t, null);
    await show(t, missed);
    final home = t.getTopLeft(banner).dx;
    await t.pump(const Duration(milliseconds: 20));
    await t.pump(const Duration(milliseconds: 40));
    expect(t.getTopLeft(banner).dx, isNot(home));
    await t.pump(const Duration(milliseconds: 500));
    expect(t.getTopLeft(banner).dx, home);
    // Rebuilt with the same note: no second shake.
    await show(t, missed);
    await t.pump(const Duration(milliseconds: 40));
    expect(t.getTopLeft(banner).dx, home);
  });

  testWidgets('a logged note does not shake', (t) async {
    await show(t, null);
    await show(t, logged);
    final home = t.getTopLeft(banner).dx;
    await t.pump(const Duration(milliseconds: 60));
    expect(t.getTopLeft(banner).dx, home);
  });

  testWidgets('reduce motion: the red line, no shake', (t) async {
    await show(t, null, reduce: true);
    await show(t, missed, reduce: true);
    final home = t.getTopLeft(banner).dx;
    await t.pump(const Duration(milliseconds: 60));
    expect(t.getTopLeft(banner).dx, home);
    expect(find.text('Say a weight on your plates'), findsOneWidget);
  });
}
