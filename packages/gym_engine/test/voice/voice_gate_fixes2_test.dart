import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

/// Opus re-gate on #122: with NO load reference a small whole bare number is
/// never accepted as a load on its own (the guard has nothing to check it
/// against). Reps shown, no load shown, no last time.
void main() {
  const c = VoiceContext(unit: SetUnit.kgEach, stepG: 500, shownReps: 8);

  group('no load reference, shownReps 8', () {
    test('5 fails reps and is NOT taken as a 5 kg load', () {
      expect(parseVoice('5', c), const VoiceUnheard('jump', 'bare'));
      expect(parseVoice('five', c), const VoiceUnheard('jump', 'bare'));
    });
    test('12 fails reps and is NOT taken as a 12 kg load', () {
      expect(parseVoice('12', c), const VoiceUnheard('jump', 'bare'));
    });
    test('1 and 30 are jumps too', () {
      expect(parseVoice('1', c), const VoiceUnheard('jump', 'bare'));
      expect(parseVoice('30', c), const VoiceUnheard('jump', 'bare'));
    });
    test('0 is never a load or reps', () {
      expect(parseVoice('0', c), const VoiceUnheard('jump', 'bare'));
      expect(parseVoice('zero', c), const VoiceUnheard('jump', 'bare'));
    });
    test('8 could be either: ambiguous', () {
      expect(parseVoice('8', c), const VoiceUnheard('ambiguous'));
    });
    test('over 30 is a load', () {
      expect(parseVoice('60', c), const VoiceSet(loadG: 60000));
    });
    test('a fraction can only be a load, even at or under 30', () {
      expect(
        parseVoice('twenty two and a half', c),
        const VoiceSet(loadG: 22500),
      );
      expect(parseVoice('22.5', c), const VoiceSet(loadG: 22500));
    });
  });

  group('off-step bare number with no references at all', () {
    const first = VoiceContext(unit: SetUnit.kgEach, stepG: 2500);
    test('9 is off a 2.5 kg step, so it can only be reps', () {
      expect(parseVoice('nine', first), const VoiceSet(reps: 9));
    });
    test('8 snaps to 7.5 on that step, so it stays ambiguous', () {
      expect(parseVoice('eight', first), const VoiceUnheard('ambiguous'));
    });
    test('an on-step number is ambiguous', () {
      expect(parseVoice('10', first), const VoiceUnheard('ambiguous'));
    });
  });

  group('zero load on a loaded lift', () {
    test('a tagged 0 kg is refused', () {
      expect(parseVoice('0 kg', c), const VoiceUnheard('load'));
      expect(parseVoice('zero kilos', c), const VoiceUnheard('load'));
      expect(parseVoice('8 reps at 0 kg', c), const VoiceUnheard('load'));
    });
    test('but bodyweight may log 0 kg added', () {
      const bw = VoiceContext(unit: SetUnit.bodyweight, shownReps: 8);
      expect(parseVoice('0 kg', bw), const VoiceSet(loadG: 0));
    });
  });
}
