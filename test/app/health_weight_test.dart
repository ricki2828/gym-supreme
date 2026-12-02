import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/health_sync.dart';
import 'package:gym_supreme/app/health_weight.dart';
import 'package:gym_supreme/platform/platform_api.g.dart';
import 'package:gym_supreme/screens/progress_model.dart';

int _ms(int y, int mo, int d, [int h = 0, int mi = 0]) =>
    DateTime.utc(y, mo, d, h, mi).millisecondsSinceEpoch;

WeightSample _s(int ms, int g) => WeightSample(epochMs: ms, grams: g);

int Function(int) _utc = (_) => 0;
int Function(int) _nz = (_) => 780; // +13:00

class _FakeApi extends HealthApi {
  WeightStatus st = WeightStatus(
    availability: HealthAvailability.available,
    granted: true,
    enabled: true,
  );
  List<WeightSample> samples = [];
  final reads = <int>[];
  bool throwOnRead = false;

  @override
  Future<WeightStatus> weightStatus() async => st;

  @override
  Future<WeightStatus> setWeightImport(bool on) async => st;
  Completer<void>? hold;

  @override
  Future<List<WeightSample>> readWeights(int sinceEpochMs) async {
    reads.add(sinceEpochMs);
    await hold?.future;
    // Kotlin answers every failure and every gate as an error, never as [].
    if (throwOnRead) throw PlatformException(code: 'failed:IOException');
    return samples;
  }
}

void main() {
  group('mergeHealthWeights', () {
    test('adds a reading as an imported entry on its day', () {
      final out = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      expect(out.log, hasLength(1));
      expect(out.log.single.date, '2026-12-01');
      expect(out.log.single.grams, 82400);
      expect(out.log.single.imported, isTrue);
    });

    test('latest reading of a day wins', () {
      final out = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 18), 83000),
        _s(_ms(2026, 12, 1, 7), 82000),
        _s(_ms(2026, 12, 1, 12), 82500),
      ], tzOffsetMinAt: _utc);
      expect(out.log.single.grams, 83000);
    });

    test('the day is the local date, not the UTC date', () {
      // 2026-12-01 20:00 UTC is 2026-12-02 09:00 at +13:00.
      final out = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 20), 81000),
      ], tzOffsetMinAt: _nz);
      expect(out.log.single.date, '2026-12-02');
      // Two readings either side of UTC midnight are two days in UTC but one
      // local day at +13:00 (09:00 and 12:00 on the 2nd).
      final out2 = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 20), 81000),
        _s(_ms(2026, 12, 1, 23), 81500),
      ], tzOffsetMinAt: _nz);
      expect(out2.log, hasLength(1));
      expect(out2.log.single.grams, 81500);
    });

    test('a weight he typed is never overwritten', () {
      final typed = const Profile().withWeighIn('2026-12-01', 90000);
      final out = mergeHealthWeights(typed, [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      expect(identical(out, typed), isTrue);
      expect(out.log.single.grams, 90000);
      expect(out.log.single.imported, isFalse);
    });

    test('typing over an imported day makes it his, and it stays', () {
      var p = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      p = p.withWeighIn('2026-12-01', 91000);
      expect(p.log.single.imported, isFalse);
      final out = mergeHealthWeights(p, [
        _s(_ms(2026, 12, 1, 9), 82000),
      ], tzOffsetMinAt: _utc);
      expect(out.log.single.grams, 91000);
    });

    test('an imported day is refreshed by a newer reading, not duplicated', () {
      var p = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      p = mergeHealthWeights(p, [
        _s(_ms(2026, 12, 1, 8), 82400),
        _s(_ms(2026, 12, 1, 19), 82900),
      ], tzOffsetMinAt: _utc);
      expect(p.log, hasLength(1));
      expect(p.log.single.grams, 82900);
      expect(p.log.single.imported, isTrue);
    });

    test('no change returns the same profile', () {
      final p = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      final again = mergeHealthWeights(p, [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      expect(identical(again, p), isTrue);
      expect(
        identical(mergeHealthWeights(p, const [], tzOffsetMinAt: _utc), p),
        isTrue,
      );
    });

    test('keeps the log sorted and leaves other days alone', () {
      final p = const Profile()
          .withWeighIn('2026-11-20', 80000)
          .withWeighIn('2026-12-05', 79000);
      final out = mergeHealthWeights(p, [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      expect(out.log.map((e) => e.date), [
        '2026-11-20',
        '2026-12-01',
        '2026-12-05',
      ]);
      expect(out.log.map((e) => e.imported), [false, true, false]);
    });

    test('skips readings that are not a body weight', () {
      final out = mergeHealthWeights(const Profile(), [
        _s(_ms(2026, 12, 1, 8), 500),
        _s(_ms(2026, 12, 2, 8), 900000),
      ], tzOffsetMinAt: _utc);
      expect(out.log, isEmpty);
    });
  });

  group('profile JSON', () {
    test('old JSON without src parses as typed by hand', () {
      final p = Profile.parse(
        '{"v":1,"bodyweight":[{"d":"2026-11-01","g":80000}]}',
      );
      expect(p.log.single.imported, isFalse);
    });

    test('src round-trips and typed entries carry no src', () {
      final p = const Profile()
          .withWeighIn('2026-11-01', 80000)
          .copyWith(
            log: [
              const BodyweightEntry('2026-11-01', 80000),
              const BodyweightEntry('2026-11-02', 81000, imported: true),
            ],
          );
      final text = p.toJsonText();
      expect(text, contains('"src":"hc"'));
      expect('"src"'.allMatches(text), hasLength(1));
      final back = Profile.parse(text);
      expect(back.log.map((e) => e.imported), [false, true]);
    });

    test('an unknown src value reads as typed by hand', () {
      final p = Profile.parse(
        '{"bodyweight":[{"d":"2026-11-01","g":80000,"src":"zzz"}]}',
      );
      expect(p.log.single.imported, isFalse);
    });
  });

  group('removed imports', () {
    test('removing an imported day remembers it; a typed day does not', () {
      final p = const Profile()
          .copyWith(
            log: [
              const BodyweightEntry('2026-12-01', 82000, imported: true),
              const BodyweightEntry('2026-12-02', 83000),
            ],
          )
          .withoutWeighIn('2026-12-01')
          .withoutWeighIn('2026-12-02');
      expect(p.removedImports, ['2026-12-01']);
      expect(Profile.parse(p.toJsonText()).removedImports, ['2026-12-01']);
    });

    test('the merge skips a removed day', () {
      final p = const Profile(removedImports: ['2026-12-01']);
      final out = mergeHealthWeights(p, [
        _s(_ms(2026, 12, 1, 8), 82400),
      ], tzOffsetMinAt: _utc);
      expect(identical(out, p), isTrue);
    });

    test('old JSON has none; the list is capped', () {
      expect(Profile.parse('{"bodyweight":[]}').removedImports, isEmpty);
      var p = Profile(
        log: [
          for (var i = 0; i < 70; i++)
            BodyweightEntry(
              DateTime.utc(2026, 1, 1 + i).toIso8601String().substring(0, 10),
              80000,
              imported: true,
            ),
        ],
      );
      for (final e in List.of(p.log)) {
        p = p.withoutWeighIn(e.date);
      }
      expect(p.removedImports, hasLength(maxRemovedImports));
    });
  });

  group('healthWeightSince', () {
    final now = _ms(2026, 12, 2, 12);
    test('first import reads 30 days back', () {
      expect(healthWeightSince(now, null), now - 30 * 86400000);
    });

    test('later imports start 48 h before the watermark', () {
      final mark = now - 3600000;
      expect(healthWeightSince(now, mark), mark - healthWeightOverlapMs);
    });

    test('never earlier than the 30-day window', () {
      expect(healthWeightSince(now, now - 40 * 86400000), now - 30 * 86400000);
    });
  });

  group('HealthSync.importWeights', () {
    late _FakeApi api;
    late eng.MemoryStore store;
    late HealthSync sync;
    final now = _ms(2026, 12, 2, 12);

    setUp(() {
      api = _FakeApi();
      store = eng.MemoryStore();
      sync = HealthSync(api: api, store: store, flag: true);
    });

    test('imports into the saved profile and sets the watermark', () async {
      api.samples = [_s(_ms(2026, 12, 1, 8), 82400)];
      final p = await sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      expect(p, isNotNull);
      expect(Profile.load(store).log.single.grams, 82400);
      expect(api.reads.single, now - 30 * 86400000);
      expect(store.setting(healthWeightWatermarkKey), '$now');
    });

    test('second run reads from the watermark and changes nothing', () async {
      api.samples = [_s(_ms(2026, 12, 1, 8), 82400)];
      await sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      final later = now + 3600000;
      final p = await sync.importWeights(nowMs: later, tzOffsetMinAt: _utc);
      expect(p, isNull);
      expect(api.reads.last, now - healthWeightOverlapMs);
    });

    test('keeps a typed weight that landed before the merge', () async {
      store.saveSetting(
        profileKey,
        const Profile().withWeighIn('2026-12-01', 90000).toJsonText(),
      );
      api.samples = [_s(_ms(2026, 12, 1, 8), 82400)];
      final p = await sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      expect(p, isNull);
      expect(Profile.load(store).log.single.grams, 90000);
    });

    test('does not read when the switch or permission is off', () async {
      api.st = WeightStatus(
        availability: HealthAvailability.available,
        granted: true,
        enabled: false,
      );
      expect(await sync.importWeights(nowMs: now), isNull);
      api.st = WeightStatus(
        availability: HealthAvailability.available,
        granted: false,
        enabled: true,
      );
      expect(await sync.importWeights(nowMs: now), isNull);
      api.st = WeightStatus(
        availability: HealthAvailability.notInstalled,
        granted: false,
        enabled: true,
      );
      expect(await sync.importWeights(nowMs: now), isNull);
      expect(api.reads, isEmpty);
      expect(store.setting(healthWeightWatermarkKey), isNull);
    });

    test('a failed first read does not lose the 30-day window', () async {
      api.samples = [_s(_ms(2026, 12, 1, 8), 82400)];
      api.throwOnRead = true;
      await sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      expect(store.setting(healthWeightWatermarkKey), isNull);
      api.throwOnRead = false;
      final later = now + 600000;
      final p = await sync.importWeights(nowMs: later, tzOffsetMinAt: _utc);
      expect(p, isNotNull);
      expect(api.reads.last, later - 30 * 86400000);
    });

    test('turning the switch on resets the watermark', () async {
      store.saveSetting(healthWeightWatermarkKey, '$now');
      await sync.setWeightImport(true);
      api.samples = [];
      await sync.importWeights(nowMs: now + 1000, tzOffsetMinAt: _utc);
      expect(api.reads.last, now + 1000 - 30 * 86400000);
    });

    test('two callers share one import, neither gets nothing', () async {
      api.samples = [_s(_ms(2026, 12, 1, 8), 82400)];
      api.hold = Completer<void>();
      final a = sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      final b = sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      api.hold!.complete();
      final ra = await a;
      final rb = await b;
      expect(api.reads, hasLength(1));
      expect(ra, isNotNull);
      expect(identical(ra, rb), isTrue);
    });

    test('notifies listeners only when the profile changed', () async {
      var n = 0;
      sync.weightsImported.addListener(() => n++);
      api.samples = [_s(_ms(2026, 12, 1, 8), 82400)];
      await sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      await sync.importWeights(nowMs: now + 1, tzOffsetMinAt: _utc);
      expect(n, 1);
    });

    test('a removed imported day is not brought back', () async {
      api.samples = [_s(_ms(2026, 12, 1, 8), 82400)];
      await sync.importWeights(nowMs: now, tzOffsetMinAt: _utc);
      Profile.load(store).withoutWeighIn('2026-12-01').save(store);
      final p = await sync.importWeights(nowMs: now + 1, tzOffsetMinAt: _utc);
      expect(p, isNull);
      expect(Profile.load(store).log, isEmpty);
    });

    test('flag off: nothing happens', () async {
      final off = HealthSync(api: api, store: store, flag: false);
      expect(await off.importWeights(nowMs: now), isNull);
      expect(api.reads, isEmpty);
    });

    test('a failed read is counted, silent, and keeps the watermark', () async {
      api.throwOnRead = true;
      final p = await sync.importWeights(nowMs: now);
      expect(p, isNull);
      expect(sync.failed, 1);
      expect(store.setting(healthWeightWatermarkKey), isNull);
    });
  });
}
