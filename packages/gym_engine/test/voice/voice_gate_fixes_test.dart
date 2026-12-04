import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

/// Opus gate on #122: P1 (alternatives fall through only on 'words' and
/// 'nothing') and P2 (a bare number with no load reference is never guessed).
void main() {
  group('P1: alternatives fall through only on words / nothing', () {
    const kg = VoiceContext(unit: SetUnit.kg, shownLoadG: 50000, shownReps: 8);

    test('a pounds refusal is returned at once, not swapped for the next', () {
      expect(
        parseVoiceAlternatives(['50 pounds', '50'], kg),
        const VoiceUnheard('unit'),
      );
    });

    test('an off-step refusal is returned at once', () {
      // 2 kg step: 23 is off it, 22 is on it.
      const c = VoiceContext(
        unit: SetUnit.kgEach,
        stepG: 2000,
        shownLoadG: 22000,
        shownReps: 8,
      );
      expect(parseVoice('22 kg', c), const VoiceSet(loadG: 22000));
      expect(
        parseVoiceAlternatives(['23 kg', '22 kg'], c),
        const VoiceUnheard('step'),
      );
    });

    test('an ambiguous bare number is returned at once', () {
      // "ten" reads as load (12 kg shown) and as reps (10 shown): ambiguous.
      // "eight" would be reps only (8 kg is 33% under 12 kg).
      const c = VoiceContext(
        unit: SetUnit.kg,
        shownLoadG: 12000,
        shownReps: 10,
      );
      expect(parseVoice('eight', c), const VoiceSet(reps: 8));
      expect(parseVoice('ten', c), const VoiceUnheard('ambiguous'));
      expect(
        parseVoiceAlternatives(['ten', 'eight'], c),
        const VoiceUnheard('ambiguous'),
      );
    });

    test('a timed refusal is returned at once', () {
      const c = VoiceContext(unit: SetUnit.timed, shownReps: 45);
      expect(
        parseVoiceAlternatives(['45', 'banana'], c),
        const VoiceUnheard('timed'),
      );
    });

    test('words and nothing DO fall through to the next alternative', () {
      const c = VoiceContext(unit: SetUnit.kg, shownLoadG: 50000, shownReps: 8);
      expect(
        parseVoiceAlternatives(['banana', '8 reps'], c),
        const VoiceSet(reps: 8),
      );
      expect(
        parseVoiceAlternatives(['', '8 reps'], c),
        const VoiceSet(reps: 8),
      );
    });
  });

  group('P2: no load reference on a loaded lift', () {
    test(
      'first-ever dumbbell lift, nothing shown: "twenty four" is ambiguous',
      () {
        const first = VoiceContext(unit: SetUnit.kgEach, stepG: 1000);
        expect(
          parseVoice('twenty four', first),
          const VoiceUnheard('ambiguous'),
        );
        expect(parseVoice('8', first), const VoiceUnheard('ambiguous'));
        expect(parseVoice('20', first), const VoiceUnheard('ambiguous'));
      },
    );

    test('over 30 can only be a load', () {
      const first = VoiceContext(unit: SetUnit.kg);
      expect(parseVoice('60', first), const VoiceSet(loadG: 60000));
    });

    test('tagged numbers are still fine with no reference', () {
      const first = VoiceContext(unit: SetUnit.kgEach, stepG: 1000);
      expect(parseVoice('24 kilos', first), const VoiceSet(loadG: 24000));
      expect(parseVoice('8 reps', first), const VoiceSet(reps: 8));
    });
  });
}
