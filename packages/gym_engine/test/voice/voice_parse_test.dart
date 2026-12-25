import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

/// Dumbbell, 2.5 kg step, shown 22.5 x 8, last time 20 x 8.
const db = VoiceContext(
  unit: SetUnit.kgEach,
  stepG: 2500,
  shownLoadG: 22500,
  shownReps: 8,
  lastLoadG: 20000,
  lastReps: 8,
);

/// Barbell, no step known, nothing shown yet (cold start).
const cold = VoiceContext(unit: SetUnit.kg);

/// Bodyweight, shown 15 reps.
const bw = VoiceContext(unit: SetUnit.bodyweight, shownReps: 15, lastReps: 14);

/// Timed hold.
const timed = VoiceContext(unit: SetUnit.timed, shownReps: 45);

/// A lift where 20 reads as a load or as reps equally well.
const both = VoiceContext(unit: SetUnit.kg, shownLoadG: 20000, shownReps: 20);

void main() {
  void sets(Map<String, VoiceSet> table, VoiceContext ctx) {
    table.forEach((heard, want) {
      test('"$heard" -> $want', () {
        expect(parseVoice(heard, ctx), want);
      });
    });
  }

  void unheard(Map<String, VoiceUnheard> table, VoiceContext ctx) {
    table.forEach((heard, want) {
      test('"$heard" refused: ${want.reason}', () {
        expect(parseVoice(heard, ctx), want);
      });
    });
  }

  group('both values, digits and words', () {
    sets({
      '25 for 8': const VoiceSet(reps: 8, loadG: 25000),
      '8 at 22.5': const VoiceSet(reps: 8, loadG: 22500),
      '8 reps at 22.5': const VoiceSet(reps: 8, loadG: 22500),
      '8 reps at 22.5 kilos': const VoiceSet(reps: 8, loadG: 22500),
      '22.5 kilos for 8 reps': const VoiceSet(reps: 8, loadG: 22500),
      '8 x 22.5': const VoiceSet(reps: 8, loadG: 22500),
      '8x22.5': const VoiceSet(reps: 8, loadG: 22500),
      '8 @ 22.5': const VoiceSet(reps: 8, loadG: 22500),
      '22.5 kg 8 reps': const VoiceSet(reps: 8, loadG: 22500),
      'twenty five for eight': const VoiceSet(reps: 8, loadG: 25000),
      'Eight at twenty-two point five': const VoiceSet(reps: 8, loadG: 22500),
      'eight reps at twenty two and a half': const VoiceSet(
        reps: 8,
        loadG: 22500,
      ),
      'okay 8 at 22.5 please': const VoiceSet(reps: 8, loadG: 22500),
      '8 at 22.5 each hand': const VoiceSet(reps: 8, loadG: 22500),
    }, db);
  });

  group('one value with a tag', () {
    sets({
      '8 reps': const VoiceSet(reps: 8),
      'twelve reps': const VoiceSet(reps: 12),
      '22.5 kilos': const VoiceSet(loadG: 22500),
      '22.5kg': const VoiceSet(loadG: 22500),
      '22.5 k': const VoiceSet(loadG: 22500),
      'twenty two and a half kg each': const VoiceSet(loadG: 22500),
    }, db);
  });

  group('number words on a free-step lift', () {
    sets({
      'a hundred and two point five kilos': const VoiceSet(loadG: 102500),
      'one oh two point five kg': const VoiceSet(loadG: 102500),
      '102.5 kg': const VoiceSet(loadG: 102500),
      'one hundred kilos': const VoiceSet(loadG: 100000),
      'a hundred kg': const VoiceSet(loadG: 100000),
      'eighty five kilos': const VoiceSet(loadG: 85000),
      'eighty-five kilos': const VoiceSet(loadG: 85000),
      'one hundred and twenty kg': const VoiceSet(loadG: 120000),
      'twenty two and a half kilos': const VoiceSet(loadG: 22500),
      'twenty two point two five kg': const VoiceSet(loadG: 22250),
      'fifteen reps': const VoiceSet(reps: 15),
      'ten kilos for five': const VoiceSet(reps: 5, loadG: 10000),
    }, cold);
  });

  group('bare number: the rule', () {
    // Loaded lift: load-plausible only -> load.
    sets({'25': const VoiceSet(loadG: 25000)}, db);
    sets({'twenty five': const VoiceSet(loadG: 25000)}, db);
    // reps-plausible only -> reps.
    sets({
      '8': const VoiceSet(reps: 8),
      'ten': const VoiceSet(reps: 10),
      'nine': const VoiceSet(reps: 9),
    }, db);
    // No references at all: > 30 can only be a load; <= 30 is ambiguous
    // (never guessed as reps).
    sets({
      '60': const VoiceSet(loadG: 60000),
      'a hundred': const VoiceSet(loadG: 100000),
    }, cold);
    unheard({
      '8': const VoiceUnheard('ambiguous'),
      '20': const VoiceUnheard('ambiguous'),
    }, cold);
    // Both readings pass the guard: ask again, never guess.
    unheard({
      '20': const VoiceUnheard('ambiguous'),
      '22': const VoiceUnheard('ambiguous'),
    }, both);
    // Neither reading is plausible: a jump.
    unheard({
      'fifty': const VoiceUnheard('jump', 'bare'),
      '3': const VoiceUnheard('jump', 'bare'),
    }, db);
    // Bodyweight lift: bare is reps.
    sets({
      '12': const VoiceSet(reps: 12),
      'fifty': const VoiceSet(reps: 50),
    }, bw);
    // Timed: refused.
    unheard({'45': const VoiceUnheard('timed')}, timed);
  });

  group('bodyweight with added weight', () {
    sets({
      '10 kilos': const VoiceSet(loadG: 10000),
      '8 reps at 10 kilos': const VoiceSet(reps: 8, loadG: 10000),
    }, bw);
  });

  group('refused', () {
    unheard({
      '50 pounds': const VoiceUnheard('unit'),
      '135 lbs': const VoiceUnheard('unit'),
      'eight at one thirty five pounds': const VoiceUnheard('unit'),
      '24 kilos': const VoiceUnheard('step'),
      // Never snapped to a neighbour: 22 is not 22.5.
      '22 kg': const VoiceUnheard('step'),
      '8 at 24': const VoiceUnheard('step'),
      '24 8': const VoiceUnheard('ambiguous'),
      '8 24 5': const VoiceUnheard('ambiguous'),
      '0 reps': const VoiceUnheard('reps'),
      '2.5 reps': const VoiceUnheard('reps'),
      'banana': const VoiceUnheard('words'),
      'hello 8 reps': const VoiceUnheard('words'),
      'kilos': const VoiceUnheard('words'),
      'at': const VoiceUnheard('words'),
      '8 at': const VoiceUnheard('words'),
      '': const VoiceUnheard('nothing'),
      '   ': const VoiceUnheard('nothing'),
      'ok': const VoiceUnheard('nothing'),
      '8 reps reps': const VoiceUnheard('words'),
    }, db);
    unheard({
      '8 for 25': const VoiceUnheard('timed'),
      '25 kilos': const VoiceUnheard('timed'),
    }, timed);
    unheard({'2000 kilos': const VoiceUnheard('load')}, cold);
  });

  group('control words', () {
    for (final p in [
      'same',
      'same again',
      'as planned',
      'same as planned',
      'Same.',
      'okay same',
      'the same',
    ]) {
      test('"$p" = same', () => expect(parseVoice(p, db), isA<VoiceSame>()));
    }
    for (final p in ['skip', 'skip it', 'skip this set', 'Skip!']) {
      test('"$p" = skip', () => expect(parseVoice(p, db), isA<VoiceSkip>()));
    }
    for (final p in ['undo', 'undo that', 'scratch that', 'please undo']) {
      test('"$p" = undo', () => expect(parseVoice(p, db), isA<VoiceUndo>()));
    }
    test('control words work on a timed set', () {
      expect(parseVoice('same', timed), isA<VoiceSame>());
      expect(parseVoice('skip', timed), isA<VoiceSkip>());
      expect(parseVoice('undo', timed), isA<VoiceUndo>());
    });
    test('"same 8" is not "same"', () {
      expect(parseVoice('same 8', db), isA<VoiceUnheard>());
    });
  });

  group('alternatives', () {
    test('the first that parses wins', () {
      expect(
        parseVoiceAlternatives(['banana', '8 at 22.5', '9 at 22.5'], db),
        const VoiceSet(reps: 8, loadG: 22500),
      );
    });
    test('first that parses wins even if the guard would refuse it', () {
      final r = parseVoiceAlternatives(['fifty', 'fifteen'], bw);
      expect(r, const VoiceSet(reps: 50));
      expect(voiceGuard(r as VoiceSet, bw), const VoiceUnheard('jump', 'reps'));
      expect(
        hearVoice(['fifty', 'fifteen'], bw),
        const VoiceUnheard('jump', 'reps'),
      );
    });
    test('none can be read: the first refusal', () {
      expect(
        parseVoiceAlternatives(['banana', 'kilos'], db),
        const VoiceUnheard('words'),
      );
    });
    test('an empty list is nothing', () {
      expect(parseVoiceAlternatives([], db), const VoiceUnheard('nothing'));
    });
    test('hearVoice guards what parses', () {
      expect(
        hearVoice(['8 at 22.5'], db),
        const VoiceSet(reps: 8, loadG: 22500),
      );
      expect(hearVoice(['8 at 40'], db), const VoiceUnheard('jump', 'load'));
    });
  });

  group('voiceGuard', () {
    const ten = VoiceContext(
      unit: SetUnit.kg,
      shownLoadG: 10000,
      shownReps: 10,
    );
    VoiceIntent g(int? load, int? reps, [VoiceContext c = ten]) =>
        voiceGuard(VoiceSet(loadG: load, reps: reps), c);

    test('exactly 30% passes, one gram over refuses (load)', () {
      expect(g(13000, null), const VoiceSet(loadG: 13000));
      expect(g(7000, null), const VoiceSet(loadG: 7000));
      expect(g(13001, null), const VoiceUnheard('jump', 'load'));
      expect(g(6999, null), const VoiceUnheard('jump', 'load'));
    });
    test('exactly 30% passes, one rep over refuses (reps)', () {
      expect(g(null, 13), const VoiceSet(reps: 13));
      expect(g(null, 7), const VoiceSet(reps: 7));
      expect(g(null, 14), const VoiceUnheard('jump', 'reps'));
      expect(g(null, 6), const VoiceUnheard('jump', 'reps'));
    });
    test('close to EITHER the shown or the last value passes', () {
      const c = VoiceContext(
        unit: SetUnit.kg,
        shownLoadG: 10000,
        lastLoadG: 20000,
      );
      expect(g(26000, null, c), const VoiceSet(loadG: 26000));
      expect(g(30000, null, c), const VoiceUnheard('jump', 'load'));
    });
    test('a missing reference is skipped; none at all accepts', () {
      const onlyLast = VoiceContext(unit: SetUnit.kg, lastLoadG: 10000);
      expect(g(13000, null, onlyLast), const VoiceSet(loadG: 13000));
      expect(g(14000, null, onlyLast), const VoiceUnheard('jump', 'load'));
      const none = VoiceContext(unit: SetUnit.kg);
      expect(g(500000, 99, none), const VoiceSet(reps: 99, loadG: 500000));
    });
    test('bodyweight: a 0 load reference is skipped, reps still guarded', () {
      const c = VoiceContext(
        unit: SetUnit.bodyweight,
        shownLoadG: 0,
        shownReps: 15,
      );
      expect(g(5000, 15, c), const VoiceSet(loadG: 5000, reps: 15));
      expect(g(null, 50, c), const VoiceUnheard('jump', 'reps'));
      expect(g(0, 15, c), const VoiceSet(loadG: 0, reps: 15));
    });
    test('per-hand values: 22.5 each, exactly 30% = 29.25', () {
      const c = VoiceContext(unit: SetUnit.kgEach, shownLoadG: 22500);
      expect(g(29250, null, c), const VoiceSet(loadG: 29250));
      expect(g(29251, null, c), const VoiceUnheard('jump', 'load'));
      expect(g(15750, null, c), const VoiceSet(loadG: 15750));
      expect(g(15749, null, c), const VoiceUnheard('jump', 'load'));
    });
    test('reps within 2 always pass, both directions', () {
      const three = VoiceContext(unit: SetUnit.kg, shownReps: 3);
      const five = VoiceContext(unit: SetUnit.kg, shownReps: 5);
      expect(g(null, 5, three), const VoiceSet(reps: 5));
      expect(g(null, 3, five), const VoiceSet(reps: 3));
      expect(g(null, 1, three), const VoiceSet(reps: 1));
      expect(g(null, 6, three), const VoiceUnheard('jump', 'reps'));
      expect(g(null, 2, five), const VoiceUnheard('jump', 'reps'));
    });
    test('load checked first; reps jump alone reports reps', () {
      expect(g(30000, 10), const VoiceUnheard('jump', 'load'));
      expect(g(10000, 30), const VoiceUnheard('jump', 'reps'));
    });
  });

  group('voiceReadback', () {
    test('kg total', () {
      expect(
        voiceReadback(const VoiceSet(reps: 8, loadG: 24000), SetUnit.kg),
        '8 at 24 kilos, logged',
      );
    });
    test('dumbbell, each hand', () {
      expect(
        voiceReadback(const VoiceSet(reps: 8, loadG: 22500), SetUnit.kgEach),
        '8 at 22.5 kilos each hand, logged',
      );
      expect(
        voiceReadback(const VoiceSet(reps: 6, loadG: 21250), SetUnit.kgEach),
        '6 at 21.25 kilos each hand, logged',
      );
    });
    test('bodyweight', () {
      expect(
        voiceReadback(const VoiceSet(reps: 8), SetUnit.bodyweight),
        '8, logged',
      );
      expect(
        voiceReadback(const VoiceSet(reps: 8, loadG: 0), SetUnit.bodyweight),
        '8, logged',
      );
      expect(
        voiceReadback(
          const VoiceSet(reps: 8, loadG: 10000),
          SetUnit.bodyweight,
        ),
        '8 plus 10 kilos added, logged',
      );
    });
    test('one side only', () {
      expect(voiceReadback(const VoiceSet(reps: 8), SetUnit.kg), '8, logged');
      expect(
        voiceReadback(const VoiceSet(loadG: 22500), SetUnit.kgEach),
        '22.5 kilos each hand, logged',
      );
      expect(
        voiceReadback(const VoiceSet(loadG: 60000), SetUnit.kg),
        '60 kilos, logged',
      );
    });
    test('no symbols, only text and digits', () {
      final s = voiceReadback(
        const VoiceSet(reps: 8, loadG: 22500),
        SetUnit.kgEach,
      );
      expect(RegExp(r'^[A-Za-z0-9 ,.]+$').hasMatch(s), isTrue);
    });
  });

  group('odd numbers', () {
    // The phone often writes the whole part in digits and the half in words.
    test('digits then a spoken fraction are one weight', () {
      for (final e in {
        '22 and a half for 8': const VoiceSet(reps: 8, loadG: 22500),
        '22 and half for 8': const VoiceSet(reps: 8, loadG: 22500),
        '8 at 22 and a half': const VoiceSet(reps: 8, loadG: 22500),
        '17 point 5 for 10': const VoiceSet(reps: 10, loadG: 17500),
        '17 point five for 10': const VoiceSet(reps: 10, loadG: 17500),
        '17 point 5 kg': const VoiceSet(loadG: 17500),
      }.entries) {
        expect(parseVoice(e.key, db), e.value, reason: e.key);
      }
    });

    test('a fraction that is not one stays refused', () {
      for (final heard in [
        '22.5 and a half for 8', // two fractions
        '22 and a for 8',
        '22 point for 8',
        '22 for 8 and a half', // half a rep
        '22 point 5 5', // 22.5 and 5 reps, never 22.55
        '22 point 5 4 8', // "for" heard as 4
      ]) {
        expect(parseVoice(heard, db), isA<VoiceUnheard>(), reason: heard);
      }
      expect(parseVoice('22 point 5 8', cold), isA<VoiceUnheard>());
    });

    test('a leading point is a fraction, not a whole number', () {
      expect(parseVoice('.5 kg', cold), const VoiceSet(loadG: 500));
      expect(parseVoice('22.5 kg', db), const VoiceSet(loadG: 22500));
    });

    test('a very long run of digit words is refused, not thrown', () {
      final heard = '${List.filled(30, 'nine').join(' ')} kg';
      expect(() => parseVoice(heard, cold), returnsNormally);
      expect(parseVoice(heard, cold), isA<VoiceUnheard>());
    });
  });
}
