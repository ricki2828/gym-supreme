import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

import '../../tool/gen_contract_fixtures.dart' as gen;

/// The voice mark `via` is optional and additive (schema stays 1): NOT a
/// Completion value, which older Dart and Kotlin readers parse strictly.
void main() {
  const t0 = 1795400000000;
  final fresh = gen.cases()['snapshot_v1_fresh']!;
  final id = '${fresh.workoutUuid}:0';
  File fx(String n) => File('test/fixtures/contract/$n.json');
  String line(String n) {
    final t = fx(n).readAsStringSync();
    return t.substring(0, t.length - 1);
  }

  SnapshotSet first(SessionSnapshot s) => s.exercises[0].sets[0];

  group('snapshot key', () {
    test(
      'the voice fixture decodes with via and re-encodes byte-identical',
      () {
        final l = line('snapshot_v1_voice');
        final s = SessionSnapshot.decode(l);
        expect(first(s).via, SetVia.voice);
        expect(first(s).completion, Completion.tapUnchanged);
        expect(s.encode(), l);
        expect(l, contains(',"via":"voice"}'));
      },
    );

    test('old reader: the voice line minus via IS the resting fixture', () {
      final m = jsonDecode(line('snapshot_v1_voice')) as Map<String, Object?>;
      for (final e in m['exercises'] as List) {
        for (final set in (e as Map)['sets'] as List) {
          (set as Map).remove('via');
        }
      }
      expect(jsonEncode(m), line('snapshot_v1_resting'));
    });

    test(
      'old reader: a strict decode that knows nothing of via accepts it',
      () {
        // Required keys only, as the Kotlin and pre-voice Dart readers check.
        final m = jsonDecode(line('snapshot_v1_voice')) as Map<String, Object?>;
        final set = ((m['exercises'] as List)[0] as Map)['sets'][0] as Map;
        for (final k in SnapshotSet.keys) {
          expect(set.containsKey(k), isTrue, reason: k);
        }
        expect(SnapshotSet.keys, isNot(contains('via')));
      },
    );

    test('every pre-voice fixture has no via and decodes unchanged', () {
      for (final n in [
        'fresh',
        'resting',
        'mid_set',
        'paused',
        'finished',
        'typed',
      ]) {
        final l = line('snapshot_v1_$n');
        expect(l, isNot(contains('"via"')), reason: n);
        final s = SessionSnapshot.decode(l);
        for (final e in s.exercises) {
          for (final x in e.sets) {
            expect(x.via, isNull, reason: n);
          }
        }
        expect(s.encode(), l, reason: n);
      }
    });

    test('an unknown via value reads as not recorded', () {
      final l = line('snapshot_v1_voice').replaceFirst('"voice"', '"robot"');
      expect(first(SessionSnapshot.decode(l)).via, isNull);
    });
  });

  group('Session', () {
    test('done(via: voice) keeps the completion the values imply', () {
      final same = Session.done(
        fresh,
        id,
        nowMs: t0 + 95000,
        via: SetVia.voice,
      );
      expect(first(same).via, SetVia.voice);
      expect(first(same).completion, Completion.tapUnchanged);
      expect(first(same).entry, isNull, reason: 'voice is not typed');

      final changed = Session.done(
        fresh,
        id,
        nowMs: t0 + 95000,
        reps: 8,
        via: SetVia.voice,
      );
      expect(first(changed).completion, Completion.adjusted);
      expect(first(changed).via, SetVia.voice);
    });

    test('a plain done has no via and writes no key', () {
      final s = Session.done(fresh, id, nowMs: t0 + 95000);
      expect(first(s).via, isNull);
      expect(s.encode(), isNot(contains('"via"')));
    });

    test('undo clears via with the rest of the set', () {
      final done = Session.done(
        fresh,
        id,
        nowMs: t0 + 95000,
        via: SetVia.voice,
      );
      final back = Session.undo(done, id);
      expect(first(back).via, isNull);
      expect(back.encode(), isNot(contains('"via"')));
    });

    test('a hand edit keeps via; the completion reads typed', () {
      final done = Session.done(
        fresh,
        id,
        nowMs: t0 + 95000,
        via: SetVia.voice,
      );
      final edited = Session.editDoneSet(done, id, reps: 9);
      expect(first(edited).via, SetVia.voice);
      expect(first(edited).completion, Completion.typed);
    });

    test('the finished record carries via', () {
      final done = Session.done(
        fresh,
        id,
        nowMs: t0 + 95000,
        via: SetVia.voice,
      );
      final recs = done.toSetRecords();
      expect(recs.single.via, SetVia.voice);
      expect(recs.single.withoutStart().via, SetVia.voice);
    });
  });
}
