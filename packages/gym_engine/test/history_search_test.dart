// F19: history search, filters and paging (pure Dart, both stores).
import 'package:gym_engine/gym_engine.dart';
import 'package:gym_engine/sqlite_store.dart';
import 'package:test/test.dart';

import 'delete_edit_test.dart' as d;

void main() {
  for (final (label, make) in <(String, HistoryStore Function())>[
    ('memory store', MemoryStore.new),
    ('sqlite store', SqliteStore.inMemory),
  ]) {
    group(label, () {
      late GymEngine e;
      late String g1, g2;

      setUp(() {
        final store = make();
        e = GymEngine(
          catalog: d.catalog,
          store: store,
          nowMs: () => d.monday + 2 * 3600 * 1000,
          tzOffsetMin: () => 480,
        );
        final a = e.gymFromPreset('condo', name: 'Condo');
        final b = e.gymFromPreset('condo', name: 'Basement');
        e.saveGym(a);
        e.saveGym(b);
        g1 = a.id;
        g2 = b.id;
        // oldest first: w0 push g1 (bench), w1 pull g1 (row), w2 push g2,
        // w3 mixed g1 (bench + row), w4 push g1; 40 days .. 4 days back.
        final plan = <(String, String, String?, int, String)>[
          ('w0', g1, 'push', 40, d.bench),
          ('w1', g1, 'pull', 30, d.row),
          ('w2', g2, 'push', 20, d.bench),
          ('w3', g1, null, 10, d.row),
          ('w4', g1, 'push', 4, d.bench),
        ];
        for (final (id, g, t, back, ex) in plan) {
          store.upsertWorkout(
            d.rec(id, g, t, d.monday - back * d.day, [d.done(ex, 10000, 8)]),
          );
        }
      });

      List<String> ids(HistoryQuery q, {int limit = 50, int offset = 0}) => [
        for (final r in e.historySearch(q, limit: limit, offset: offset))
          r.uuid,
      ];

      test('no filter equals history(), newest first', () {
        expect(ids(const HistoryQuery()), ['w4', 'w3', 'w2', 'w1', 'w0']);
        expect(ids(const HistoryQuery()), [
          for (final r in e.history()) r.uuid,
        ]);
        expect(const HistoryQuery().isEmpty, isTrue);
      });

      test('text matches an exercise name, case and hyphen blind', () {
        expect(ids(const HistoryQuery(text: 'BENCH')), ['w4', 'w2', 'w0']);
        expect(ids(const HistoryQuery(text: 'bench press')), [
          'w4',
          'w2',
          'w0',
        ]);
        expect(ids(const HistoryQuery(text: 'dumbbell row')), ['w3', 'w1']);
        expect(ids(const HistoryQuery(text: 'squat')), isEmpty);
        expect(ids(const HistoryQuery(text: '  ')), hasLength(5));
      });

      test('every word must sit in the same exercise', () {
        // "bench" and "row" are in w3 only through different lifts: no match.
        expect(ids(const HistoryQuery(text: 'bench row')), isEmpty);
      });

      test('type, mixed, gym and date filters', () {
        expect(ids(const HistoryQuery(typeId: 'push')), ['w4', 'w2', 'w0']);
        expect(ids(const HistoryQuery(mixedOnly: true)), ['w3']);
        expect(ids(HistoryQuery(gymId: g2)), ['w2']);
        expect(ids(HistoryQuery(sinceMs: d.monday - 20 * d.day)), [
          'w4',
          'w3',
          'w2',
        ], reason: 'inclusive of the boundary');
      });

      test('filters combine', () {
        expect(ids(HistoryQuery(typeId: 'push', gymId: g1, text: 'bench')), [
          'w4',
          'w0',
        ]);
        expect(
          ids(HistoryQuery(typeId: 'push', sinceMs: d.monday - 5 * d.day)),
          ['w4'],
        );
      });

      test('paging walks the matches with no skip or repeat', () {
        const q = HistoryQuery(typeId: 'push');
        final all = [
          ...ids(q, limit: 2),
          ...ids(q, limit: 2, offset: 2),
          ...ids(q, limit: 2, offset: 4),
        ];
        expect(all, ['w4', 'w2', 'w0']);
        expect(ids(q, limit: 2, offset: 3), isEmpty);
      });

      test('a deleted workout never matches', () {
        e.deleteWorkout('w4');
        expect(ids(const HistoryQuery(text: 'bench')), ['w2', 'w0']);
      });
    });
  }
}
