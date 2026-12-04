import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

/// t88 on #122: a spoken load must be ON the step grid (within 0.05 kg, float
/// noise only) or it is refused with 'step'. Never snapped, on any path.
void main() {
  const total = VoiceContext(unit: SetUnit.kg, stepG: 2500);
  const hands = VoiceContext(unit: SetUnit.kgEach, stepG: 2500);
  const twoKg = VoiceContext(unit: SetUnit.kg, stepG: 2000);

  group('2.5 kg step', () {
    test('8 kg is off the grid: step, not 7.5', () {
      expect(parseVoice('8 kg', total), const VoiceUnheard('step'));
      expect(parseVoice('8 kilos', total), const VoiceUnheard('step'));
    });
    test('7.5 kg is on the grid', () {
      expect(parseVoice('7.5 kg', total), const VoiceSet(loadG: 7500));
      expect(
        parseVoice('seven point five kilos', total),
        const VoiceSet(loadG: 7500),
      );
    });
    test('a pair: "8 at 9" refuses the load', () {
      expect(parseVoice('8 at 9', total), const VoiceUnheard('step'));
      expect(
        parseVoice('8 at 10', total),
        const VoiceSet(reps: 8, loadG: 10000),
      );
    });
    test('bare 8 with no references is reps (8 kg is not a load here)', () {
      expect(parseVoice('8', total), const VoiceSet(reps: 8));
    });
    test('within 0.05 kg of the grid is float noise and passes', () {
      expect(parseVoice('10.04 kg', total), const VoiceSet(loadG: 10000));
      expect(parseVoice('9.96 kg', total), const VoiceSet(loadG: 10000));
      expect(parseVoice('10.06 kg', total), const VoiceUnheard('step'));
    });
  });

  group('2 kg step', () {
    test('23 is off the grid', () {
      expect(parseVoice('23 kg', twoKg), const VoiceUnheard('step'));
      expect(parseVoice('22 kg', twoKg), const VoiceSet(loadG: 22000));
    });
  });

  group('per hand (kgEach) steps behave the same', () {
    test('tagged, pair and bare', () {
      expect(parseVoice('22 kilos', hands), const VoiceUnheard('step'));
      expect(parseVoice('22.5 kilos', hands), const VoiceSet(loadG: 22500));
      expect(parseVoice('8 at 24', hands), const VoiceUnheard('step'));
      expect(
        parseVoice('8 at 25', hands),
        const VoiceSet(reps: 8, loadG: 25000),
      );
      expect(parseVoice('8', hands), const VoiceSet(reps: 8));
    });
  });

  group('a step refusal is final', () {
    test('no fall-through to the next alternative', () {
      expect(
        parseVoiceAlternatives(['8 kg', '7.5 kg'], total),
        const VoiceUnheard('step'),
      );
    });
  });
}
