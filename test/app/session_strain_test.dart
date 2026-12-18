import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/app/session_strain.dart';

/// Contract v1 (`test/fixtures/session_strain_v1.json`, a copy of
/// ~/ai/plans/hs-workout-sync-contract/session_strain_v1.json).
void main() {
  final fixture = jsonDecode(
    File('test/fixtures/session_strain_v1.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final cases = (fixture['cases']! as List).cast<Map<String, Object?>>();
  // Just after the fixture's sent_at (1766044001).
  const now = 1766044100;

  Map<String, Object?> good([Map<String, Object?> over = const {}]) => {
    'v': 1,
    'app': 'gym',
    'id': 'gym-0001-abcd',
    'start_ts': 1766040000,
    'end_ts': 1766043600,
    'strain': 11.4,
    'covered': 0.99,
    'avg_hr': 142,
    'final': true,
    'scored_at': 1766044000,
    'sent_at': 1766044001,
    ...over,
  };

  SessionStrain rec(
    String id,
    double strain,
    int scoredAt, {
    double c = 0.99,
  }) => SessionStrain(
    id: id,
    startTs: 1766040000,
    endTs: 1766043600,
    strain: strain,
    covered: c,
    isFinal: true,
    scoredAt: scoredAt,
  );

  group('decoder, every contract fixture case', () {
    test('fixture has the cases the contract lists', () {
      expect(cases.length, 12);
    });
    for (final c in cases) {
      test('${c['name']}: valid=${c['valid']}', () {
        final extras = (c['extras']! as Map).cast<String, Object?>();
        final r = decodeSessionStrain(extras, nowSec: now);
        expect(r != null, c['valid'], reason: '${c['name']}');
      });
    }
    test('the accepted gym case decodes to the right values', () {
      final extras =
          (cases.firstWhere((c) => c['name'] == 'gym_final')['extras']! as Map)
              .cast<String, Object?>();
      final r = decodeSessionStrain(extras, nowSec: now, app: 'gym')!;
      expect(r.id, 'gym-0001-abcd');
      expect(r.strain, 11.4);
      expect(r.covered, 0.99);
      expect(r.avgHr, 142);
      expect(r.isFinal, isTrue);
      expect(r.scoredAt, 1766044000);
    });
  });

  group('decoder, beyond the fixture', () {
    test('a receiver for gym drops a payload meant for run', () {
      final run = good({'app': 'run'});
      expect(decodeSessionStrain(run, nowSec: now), isNotNull);
      expect(decodeSessionStrain(run, nowSec: now, app: 'gym'), isNull);
      expect(decodeSessionStrain(good(), nowSec: now, app: 'gym'), isNotNull);
    });
    test('real NaN and infinity are refused', () {
      for (final bad in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(decodeSessionStrain(good({'strain': bad}), nowSec: now), isNull);
        expect(
          decodeSessionStrain(good({'covered': bad}), nowSec: now),
          isNull,
        );
      }
    });
    test('strain 0 and 21 are in, -0.1 and 21.01 are out', () {
      expect(
        decodeSessionStrain(good({'strain': 0.0}), nowSec: now),
        isNotNull,
      );
      expect(
        decodeSessionStrain(good({'strain': 21.0}), nowSec: now),
        isNotNull,
      );
      expect(decodeSessionStrain(good({'strain': -0.1}), nowSec: now), isNull);
      expect(decodeSessionStrain(good({'strain': 21.01}), nowSec: now), isNull);
    });
    test('v must be the integer 1, and -0.0 reads as 0.0', () {
      expect(decodeSessionStrain(good({'v': 1.0}), nowSec: now), isNull);
      final z = decodeSessionStrain(good({'strain': -0.0}), nowSec: now)!;
      expect(z.label, '0.0');
      expect(z.strain.isNegative, isFalse);
    });
    test('covered runs 0.8 to 1.0 inclusive', () {
      expect(
        decodeSessionStrain(good({'covered': 0.8}), nowSec: now),
        isNotNull,
      );
      expect(
        decodeSessionStrain(good({'covered': 1.0}), nowSec: now),
        isNotNull,
      );
      expect(decodeSessionStrain(good({'covered': 1.01}), nowSec: now), isNull);
    });
    test('avg_hr is optional but 30..250 when present', () {
      expect(decodeSessionStrain(good({'avg_hr': 30}), nowSec: now), isNotNull);
      expect(
        decodeSessionStrain(good({'avg_hr': 250}), nowSec: now),
        isNotNull,
      );
      expect(decodeSessionStrain(good({'avg_hr': 29}), nowSec: now), isNull);
      expect(decodeSessionStrain(good({'avg_hr': 251}), nowSec: now), isNull);
      expect(decodeSessionStrain(good({'avg_hr': 'x'}), nowSec: now), isNull);
      expect(decodeSessionStrain(good({'avg_hr': 142.5}), nowSec: now), isNull);
    });
    test('a window is at most 24 hours', () {
      expect(
        decodeSessionStrain(
          good({'end_ts': 1766040000 + 86400}),
          nowSec: now + 90000,
        ),
        isNotNull,
      );
      expect(
        decodeSessionStrain(
          good({'end_ts': 1766040000 + 86401}),
          nowSec: now + 90000,
        ),
        isNull,
      );
    });
    test('skew: 300 s ahead is fine, 301 s is not (each timestamp)', () {
      expect(
        decodeSessionStrain(good({'sent_at': now + 300}), nowSec: now),
        isNotNull,
      );
      expect(
        decodeSessionStrain(good({'sent_at': now + 301}), nowSec: now),
        isNull,
      );
      expect(
        decodeSessionStrain(good({'scored_at': now + 300}), nowSec: now),
        isNotNull,
      );
      expect(
        decodeSessionStrain(good({'scored_at': now + 301}), nowSec: now),
        isNull,
      );
      expect(
        decodeSessionStrain(good({'end_ts': now + 300}), nowSec: now),
        isNotNull,
      );
      expect(
        decodeSessionStrain(good({'end_ts': now + 301}), nowSec: now),
        isNull,
      );
      expect(
        decodeSessionStrain(
          good({'start_ts': now + 301, 'end_ts': now + 400}),
          nowSec: now + 100,
        ),
        isNotNull,
        reason: 'the same values are fine once the clock catches up',
      );
      expect(
        decodeSessionStrain(
          good({'start_ts': now + 301, 'end_ts': now + 400}),
          nowSec: now,
        ),
        isNull,
      );
    });
    test('sent_at must be positive', () {
      expect(decodeSessionStrain(good({'sent_at': 0}), nowSec: now), isNull);
    });
    test('wrong types are refused, not coerced', () {
      expect(decodeSessionStrain(good({'final': 'true'}), nowSec: now), isNull);
      expect(
        decodeSessionStrain(good({'start_ts': '1766040000'}), nowSec: now),
        isNull,
      );
      expect(
        decodeSessionStrain(good({'strain': '11.4'}), nowSec: now),
        isNull,
      );
      expect(decodeSessionStrain(good({'id': 7}), nowSec: now), isNull);
    });
  });

  group('label', () {
    test('covered >= 0.95 shows 11.4, 0.80..0.95 shows ~11.4', () {
      expect(rec('aaaaaaaa', 11.4, 1, c: 0.95).label, '11.4');
      expect(rec('aaaaaaaa', 11.4, 1, c: 0.99).label, '11.4');
      expect(rec('aaaaaaaa', 11.4, 1, c: 0.949).label, '~11.4');
      expect(rec('aaaaaaaa', 11.4, 1, c: 0.8).label, '~11.4');
      expect(rec('aaaaaaaa', 9, 1).label, '9.0');
    });
  });

  group('store', () {
    const t0 = 1766044000;

    test(
      'last write wins by scored_at; equal scored_at: later arrival',
      () async {
        final s = await SessionStrainStore.open(
          MemoryStrainStorage(),
          nowSec: () => t0,
        );
        await s.apply(rec('aaaaaaaa', 9.0, t0));
        expect(s.of('aaaaaaaa')!.strain, 9.0);
        await s.apply(rec('aaaaaaaa', 10.0, t0 + 10));
        expect(s.of('aaaaaaaa')!.strain, 10.0);
        // An older score arriving late does not replace it.
        expect(await s.apply(rec('aaaaaaaa', 5.0, t0 + 5)), isFalse);
        expect(s.of('aaaaaaaa')!.strain, 10.0);
        // Equal scored_at: the later arrival wins.
        await s.apply(rec('aaaaaaaa', 12.0, t0 + 10));
        expect(s.of('aaaaaaaa')!.strain, 12.0);
      },
    );

    test('survives a restart (own file), and tolerates a broken one', () async {
      final mem = MemoryStrainStorage();
      final a = await SessionStrainStore.open(mem, nowSec: () => t0);
      await a.apply(rec('aaaaaaaa', 9.0, t0));
      final b = await SessionStrainStore.open(mem, nowSec: () => t0);
      expect(b.of('aaaaaaaa')!.strain, 9.0);
      expect(b.of('aaaaaaaa')!.covered, 0.99);
      final bad = await SessionStrainStore.open(
        MemoryStrainStorage('{nope'),
        nowSec: () => t0,
      );
      expect(bad.length, 0);
    });

    test('remove drops the value and returns it for an undo', () async {
      final mem = MemoryStrainStorage();
      final s = await SessionStrainStore.open(mem, nowSec: () => t0);
      await s.apply(rec('aaaaaaaa', 9.0, t0));
      var notified = 0;
      s.addListener(() => notified++);
      final gone = await s.remove('aaaaaaaa');
      expect(gone!.strain, 9.0);
      expect(s.of('aaaaaaaa'), isNull);
      expect(notified, 1);
      await Future<void>.delayed(Duration.zero);
      final again = await SessionStrainStore.open(mem, nowSec: () => t0);
      expect(again.of('aaaaaaaa'), isNull, reason: 'the removal was written');
      // UNDO: the same record applies again.
      await s.apply(gone);
      expect(s.of('aaaaaaaa')!.strain, 9.0);
      expect(await s.remove('nothing-here'), isNull);
    });

    test('prunes records older than 120 days on open and on apply', () async {
      final mem = MemoryStrainStorage();
      final old = t0 - 121 * 86400;
      final young = t0 - 119 * 86400;
      final a = await SessionStrainStore.open(mem, nowSec: () => old + 100);
      await a.apply(rec('oldoldold', 3.0, old));
      await a.apply(rec('youngyoung', 4.0, young));
      expect(a.of('oldoldold'), isNotNull);
      final b = await SessionStrainStore.open(mem, nowSec: () => t0);
      expect(b.of('oldoldold'), isNull);
      expect(b.of('youngyoung'), isNotNull);
    });

    test('a failed write leaves memory as it was and throws', () async {
      final st = _SwitchStorage();
      final s = await SessionStrainStore.open(st, nowSec: () => t0);
      await s.apply(rec('aaaaaaaa', 9.0, t0));
      st.fail = true;
      var n = 0;
      s.addListener(() => n++);
      await expectLater(
        s.apply(rec('aaaaaaaa', 10.0, t0 + 5)),
        throwsA(anything),
      );
      expect(s.of('aaaaaaaa')!.strain, 9.0);
      expect(n, 0);
      st.fail = false;
      await s.apply(rec('aaaaaaaa', 10.0, t0 + 5));
      expect(s.of('aaaaaaaa')!.strain, 10.0);
    });

    test('a record past the keep window is refused, quietly', () async {
      final s = await SessionStrainStore.open(
        MemoryStrainStorage(),
        nowSec: () => t0,
      );
      var n = 0;
      s.addListener(() => n++);
      expect(await s.apply(rec('oldoldold', 3.0, t0 - 121 * 86400)), isFalse);
      expect(s.of('oldoldold'), isNull);
      expect(n, 0);
    });

    test('open never throws, even when tidying cannot be saved', () async {
      final mem = MemoryStrainStorage();
      final a = await SessionStrainStore.open(
        mem,
        nowSec: () => t0 - 200 * 86400,
      );
      await a.apply(rec('oldoldold', 3.0, t0 - 200 * 86400));
      final b = await SessionStrainStore.open(
        _ReadOnlyStorage(mem.text),
        nowSec: () => t0,
      );
      expect(b.length, 0);
    });

    test('remove with a failing write keeps the value and throws', () async {
      final st = _SwitchStorage();
      final s = await SessionStrainStore.open(st, nowSec: () => t0);
      await s.apply(rec('aaaaaaaa', 9.0, t0));
      st.fail = true;
      await expectLater(s.remove('aaaaaaaa'), throwsA(anything));
      expect(s.of('aaaaaaaa'), isNotNull, reason: 'a failed save keeps it');
    });

    test('remove during a slow apply of another id: stays removed', () async {
      final st = _SlowStorage();
      final s = await SessionStrainStore.open(st, nowSec: () => t0);
      await s.apply(rec('wwwwwwww1', 9.0, t0));
      st.gate = Completer<void>();
      final slow = s.apply(rec('wwwwwwww2', 5.0, t0));
      final gone = s.remove('wwwwwwww1');
      st.gate!.complete();
      await slow;
      expect((await gone)!.strain, 9.0);
      expect(s.of('wwwwwwww1'), isNull);
      expect(s.of('wwwwwwww2'), isNotNull);
      final back = await SessionStrainStore.open(st, nowSec: () => t0);
      expect(back.of('wwwwwwww1'), isNull, reason: 'gone on disk too');
      expect(back.of('wwwwwwww2'), isNotNull);
    });

    test(
      'remove during an in-flight apply of the same id removes it',
      () async {
        final st = _SlowStorage();
        final s = await SessionStrainStore.open(st, nowSec: () => t0);
        st.gate = Completer<void>();
        final slow = s.apply(rec('wwwwwwww1', 9.0, t0));
        final gone = s.remove('wwwwwwww1');
        st.gate!.complete();
        await slow;
        expect((await gone)?.strain, 9.0);
        expect(s.of('wwwwwwww1'), isNull);
        final back = await SessionStrainStore.open(st, nowSec: () => t0);
        expect(back.of('wwwwwwww1'), isNull);
      },
    );

    test('hsInstalled notifies when it flips', () async {
      final s = await SessionStrainStore.open(
        MemoryStrainStorage(),
        nowSec: () => t0,
      );
      var n = 0;
      s.addListener(() => n++);
      s.hsInstalled = true;
      s.hsInstalled = true;
      expect(n, 1);
    });

    test('notifies on a new value only', () async {
      final s = await SessionStrainStore.open(
        MemoryStrainStorage(),
        nowSec: () => t0,
      );
      var n = 0;
      s.addListener(() => n++);
      await s.apply(rec('aaaaaaaa', 9.0, t0));
      await s.apply(rec('aaaaaaaa', 9.0, t0));
      expect(n, 1);
    });
  });

  group('sync', () {
    const t0 = 1766044100;

    String entry(Map<String, Object?> m) => jsonEncode(m);

    test(
      'stores valid entries, drops invalid and run payloads, acks all',
      () async {
        final store = await SessionStrainStore.open(
          MemoryStrainStorage(),
          nowSec: () => t0,
        );
        final tr = _FakeTransport([
          StrainEntry(5, entry(good())),
          StrainEntry(6, entry(good({'strain': 99.0}))),
          StrainEntry(7, entry(good({'app': 'run', 'id': 'run-0001-abcd'}))),
          StrainEntry(8, 'not json'),
        ]);
        final sync = SessionStrainSync(
          store: store,
          transport: tr,
          nowSec: () => t0,
        );
        expect(await sync.drain(), 1);
        expect(store.of('gym-0001-abcd')!.strain, 11.4);
        expect(store.of('run-0001-abcd'), isNull);
        expect(tr.acked, [8]);
      },
    );

    test('does not ack what it could not store', () async {
      final store = await SessionStrainStore.open(
        _FailingStorage(),
        nowSec: () => t0,
      );
      final tr = _FakeTransport([StrainEntry(5, entry(good()))]);
      final sync = SessionStrainSync(
        store: store,
        transport: tr,
        nowSec: () => t0,
      );
      await sync.drain();
      expect(tr.acked, isEmpty, reason: 'retried on the next drain');
    });

    test(
      'start reads whether Health Supreme is installed, then drains',
      () async {
        final store = await SessionStrainStore.open(
          MemoryStrainStorage(),
          nowSec: () => t0,
        );
        final tr = _FakeTransport([StrainEntry(1, entry(good()))])
          ..installed = true;
        final sync = SessionStrainSync(
          store: store,
          transport: tr,
          nowSec: () => t0,
        );
        await sync.start();
        expect(store.hsInstalled, isTrue);
        expect(store.of('gym-0001-abcd'), isNotNull);
      },
    );

    test(
      'a drain asked for while one runs waits for it; counts true applies',
      () async {
        final store = await SessionStrainStore.open(
          MemoryStrainStorage(),
          nowSec: () => t0,
        );
        final tr = _FakeTransport([StrainEntry(1, entry(good()))]);
        final sync = SessionStrainSync(
          store: store,
          transport: tr,
          nowSec: () => t0,
        );
        final first = sync.drain();
        final second = sync.drain();
        expect(await first, 1);
        await second;
        expect(store.of('gym-0001-abcd'), isNotNull);
        // The same payload again is not a new apply.
        tr.queue.add(StrainEntry(2, entry(good())));
        expect(await sync.drain(), 0);
      },
    );

    test('a poke from native drains', () async {
      final store = await SessionStrainStore.open(
        MemoryStrainStorage(),
        nowSec: () => t0,
      );
      final tr = _FakeTransport([]);
      SessionStrainSync(store: store, transport: tr, nowSec: () => t0);
      tr.queue.add(StrainEntry(2, entry(good())));
      tr.poke!();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.of('gym-0001-abcd'), isNotNull);
    });
  });

  group('waiting for band', () {
    const end = 1766043600000;
    test('only with no value, HS installed and under 24 h', () {
      bool w({SessionStrain? s, bool hs = true, int ago = 3600000}) =>
          strainWaiting(
            strain: s,
            hsInstalled: hs,
            endedAtMs: end,
            nowMs: end + ago,
          );
      expect(w(), isTrue);
      expect(w(hs: false), isFalse);
      expect(w(ago: 24 * 3600 * 1000 - 1), isTrue);
      expect(w(ago: 24 * 3600 * 1000), isFalse);
      expect(w(s: rec('aaaaaaaa', 9, 1)), isFalse);
    });
  });
}

class _FakeTransport implements StrainTransport {
  _FakeTransport(List<StrainEntry> q) : queue = [...q];
  final List<StrainEntry> queue;
  final List<int> acked = [];
  bool installed = false;
  void Function()? poke;

  @override
  set onPoke(void Function()? fn) => poke = fn;
  @override
  Future<List<StrainEntry>> peek() async => [...queue];
  @override
  Future<void> ack(int throughSeq) async {
    acked.add(throughSeq);
    queue.removeWhere((e) => e.seq <= throughSeq);
  }

  @override
  Future<bool> hsInstalled() async => installed;
}

class _FailingStorage implements StrainStorage {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String json) async =>
      throw const FileSystemException('disk');
}

class _SwitchStorage implements StrainStorage {
  bool fail = false;
  String? text;
  @override
  Future<String?> read() async => text;
  @override
  Future<void> write(String json) async {
    if (fail) throw const FileSystemException('disk');
    text = json;
  }
}

class _ReadOnlyStorage implements StrainStorage {
  _ReadOnlyStorage(this.text);
  final String? text;
  @override
  Future<String?> read() async => text;
  @override
  Future<void> write(String json) async =>
      throw const FileSystemException('ro');
}

class _SlowStorage implements StrainStorage {
  Completer<void>? gate;
  String? text;
  @override
  Future<String?> read() async => text;
  @override
  Future<void> write(String json) async {
    final g = gate;
    gate = null;
    if (g != null) await g.future;
    text = json;
  }
}
