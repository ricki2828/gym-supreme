import 'dart:convert';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

LedgerEntry entry({
  DayType type = DayType.push,
  Variant v = Variant.heavy,
  Variant? planned,
  int step = 1,
  int block = 1,
  List<String> tags = const [],
  Map<String, String> slots = const {},
}) => LedgerEntry(
  type: type,
  variant: v,
  plannedVariant: planned ?? v,
  step: step,
  blockNo: block,
  tags: tags,
  slots: slots,
  warmupSetIds: const ['w1'],
  topRir: const {'s1': 15},
  wrecked: true,
);

Program program() => const Program(
  blockNo: 2,
  blockStartedMs: 1000,
  squatOrHinge: 'hinge',
  slots: {
    'push-h': ProgramSlot(
      exerciseId: 'dumbbell-bench-press',
      tmG: 30000,
      misses: 1,
    ),
  },
  baselines: {
    'push-h': {'chest': 6, 'triceps': 3.5},
  },
  rampAdds: {
    'push-h': {
      'chest': [1, 1, 0, 0],
    },
  },
  priority: ['chest', 'side-delts'],
  deloadSnoozeUntil: 7,
  snoozes: 1,
  longRunDays: [6, 7],
);

void main() {
  group('ledger round trip', () {
    test('encode -> parse is identical', () {
      final l = Ledger.empty.withEntry('a', entry(slots: {'push-h': 'x'}));
      final p = LedgerParse.parse(l.encode());
      expect(p.corrupt, isFalse);
      expect(jsonEncode(p.ledger!.toJson()), jsonEncode(l.toJson()));
      final e = p.ledger!.entries['a']!;
      expect(e.wrecked, true);
      expect(e.topRir, {'s1': 15});
      expect(e.warmupSetIds, ['w1']);
    });
    test('missing blob = empty, writable', () {
      final p = LedgerParse.parse(null);
      expect(p.corrupt, isFalse);
      expect(p.ledger!.entries, isEmpty);
      expect(p.encodeWithEntry('u', entry()), isNotNull);
    });
    test('encodeWithEntry is idempotent by uuid', () {
      final p = LedgerParse.parse(
        Ledger.empty.withEntry('u', entry()).encode(),
      );
      expect(p.encodeWithEntry('u', entry()), isNull);
    });
    test('without removes only that entry', () {
      final l = Ledger.empty.withEntry('a', entry()).withEntry('b', entry());
      expect(l.without('a').entries.keys, ['b']);
    });
  });

  group('strict parse refuses writes over a bad blob (W1)', () {
    final bad = <String, String>{
      'not json': '{oops',
      'array': '[]',
      'wrong version': '{"v":2,"entries":{}}',
      'missing entries': '{"v":1}',
      'entry not object': '{"v":1,"entries":{"a":5}}',
      'unknown type': jsonEncode({
        'v': 1,
        'entries': {
          'a': {...entry().toJson(), 'type': 'arms'},
        },
      }),
      'bad step type': jsonEncode({
        'v': 1,
        'entries': {
          'a': {...entry().toJson(), 'step': '1'},
        },
      }),
      'tags not strings': jsonEncode({
        'v': 1,
        'entries': {
          'a': {
            ...entry().toJson(),
            'tags': [1],
          },
        },
      }),
      'missing wrecked': jsonEncode({
        'v': 1,
        'entries': {
          'a': {...entry().toJson()}..remove('wrecked'),
        },
      }),
    };
    bad.forEach((name, raw) {
      test(name, () {
        final p = LedgerParse.parse(raw);
        expect(p.corrupt, isTrue);
        expect(p.rawForBackup, raw);
        expect(p.ledger, isNull);
        expect(
          () => p.encodeWithEntry('u', entry()),
          throwsA(isA<CorruptBlobError>()),
        );
        expect(
          () => p.encodeForWrite(Ledger.empty),
          throwsA(isA<CorruptBlobError>()),
        );
      });
    });
  });

  group('program blob', () {
    test('round trip incl. fractional baseline', () {
      final p = ProgramParse.parse(program().encode());
      expect(p.corrupt, isFalse);
      expect(p.program!.encode(), program().encode());
      expect(p.program!.slots['push-h']!.tmG, 30000);
      expect(p.program!.baselines['push-h']!['triceps'], 3.5);
    });
    test('missing = empty', () {
      final p = ProgramParse.parse(null);
      expect((p.empty, p.corrupt), (true, false));
    });
    test('bad shapes are corrupt and refuse writes', () {
      final good = program().toJson();
      final bads = <String>[
        '{',
        '{"v":9}',
        jsonEncode({...good, 'squat_or_hinge': 'lunge'}),
        jsonEncode({
          ...good,
          'long_run_days': [0],
        }),
        jsonEncode({
          ...good,
          'slots': {
            'a': {'exercise_id': 'x', 'tm_g': 0, 'misses': 0},
          },
        }),
        jsonEncode({
          ...good,
          'slots': {
            'a': {'exercise_id': 'x', 'tm_g': 1.5, 'misses': 0},
          },
        }),
        jsonEncode({...good, 'snoozes': 'two'}),
        jsonEncode({...good}..remove('priority')),
      ];
      for (final raw in bads) {
        final p = ProgramParse.parse(raw);
        expect(p.corrupt, isTrue, reason: raw);
        expect(p.rawForBackup, raw);
        expect(
          () => p.encodeForWrite(program()),
          throwsA(isA<CorruptBlobError>()),
        );
      }
    });
    test('good blob writes', () {
      final p = ProgramParse.parse(program().encode());
      expect(
        p.encodeForWrite(program().copyWith(snoozes: 2)),
        contains('"snoozes":2'),
      );
    });
  });
}
