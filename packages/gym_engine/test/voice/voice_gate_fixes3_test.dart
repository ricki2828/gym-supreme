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

  group('irregular rack (allowedLoadsG)', () {
    final rack = VoiceContext(
      unit: SetUnit.kgEach,
      stepG: 2000,
      allowedLoadsG: [for (var kg = 2; kg <= 20; kg += 2) kg * 1000, 22500],
    );
    test('22.5 and 20 pass, 22 is off the rack', () {
      expect(parseVoice('22.5 kg', rack), const VoiceSet(loadG: 22500));
      expect(parseVoice('20 kg', rack), const VoiceSet(loadG: 20000));
      expect(parseVoice('22 kg', rack), const VoiceUnheard('step'));
      expect(parseVoice('21 kg', rack), const VoiceUnheard('step'));
    });
    test('pairs and bare numbers use the rack too', () {
      expect(
        parseVoice('8 at 22.5', rack),
        const VoiceSet(reps: 8, loadG: 22500),
      );
      expect(parseVoice('8 at 22', rack), const VoiceUnheard('step'));
      // 24 is not on the rack and 8 is: bare 8 is reps (8 kg IS on the rack
      // but no references -> ambiguous), 22 can only be reps.
      expect(parseVoice('22', rack), const VoiceSet(reps: 22));
      expect(parseVoice('8', rack), const VoiceUnheard('ambiguous'));
    });
    test('0 is still refused on a loaded lift', () {
      expect(parseVoice('0 kg', rack), const VoiceUnheard('step'));
    });
    test('a step refusal is final across alternatives', () {
      expect(
        parseVoiceAlternatives(['22 kg', '22.5 kg'], rack),
        const VoiceUnheard('step'),
      );
    });
    test('null allowedLoadsG keeps the stepG rule; empty list too', () {
      expect(parseVoice('22 kg', twoKg), const VoiceSet(loadG: 22000));
      const empty = VoiceContext(
        unit: SetUnit.kg,
        stepG: 2000,
        allowedLoadsG: [],
      );
      expect(parseVoice('23 kg', empty), const VoiceUnheard('step'));
      expect(parseVoice('22 kg', empty), const VoiceSet(loadG: 22000));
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
