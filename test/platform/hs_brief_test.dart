import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/platform/hs_brief.dart';

import '../support/hs_brief_fakes.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/readiness_brief_v1.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final now = DateTime.fromMillisecondsSinceEpoch(
    (fixture['now'] as int) * 1000,
    isUtc: true,
  );

  group('contract fixture', () {
    for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () async {
        final reply = (c['reply'] as Map).cast<String, Object?>();
        final b = parseHsBrief(reply);
        expect(b != null, c['valid'], reason: 'parsed');
        if (b == null) return;
        expect(hsBriefStale(b, now), c['stale'], reason: 'stale');
        final read = await HsBriefReader(
          transport: FakeBriefTransport(reply),
          now: () => now,
        ).read();
        expect(read != null, !(c['stale'] as bool));
      });
    }
  });

  final noon = DateTime(2026, 11, 24, 12);

  HsBrief brief(Map<String, Object?> extra) =>
      parseHsBrief(briefReply(now, extra: extra))!;

  test('score fields are read', () {
    final b = brief({'score_parts': 2, 'score_of': 3});
    expect((b.scoreDay, b.score, b.scoreDelta), (hsDayKey(now), 71, 4));
  });

  test('absent fields stay unknown, never 0 or false', () {
    final b = parseHsBrief({
      'ok': true,
      'v': 1,
      'as_of': fixture['now'] as int,
      'derive_version': 1,
    })!;
    expect(b.recoveryPct, isNull);
    expect(b.sleepMin, isNull);
    expect(b.illnessWatch, isNull);
    expect(b.score, isNull);
    expect(b.scoreDelta, isNull);
    expect(hsReadinessLine(b), isNull);
    expect(hsBriefTakeItEasy(b), isFalse);
  });

  test(
    "yesterday's morning figures are dropped, today's strain kept",
    () async {
      Future<HsBrief?> read(Map<String, Object?> extra) => HsBriefReader(
        transport: FakeBriefTransport(briefReply(noon, extra: extra)),
        now: () => noon,
      ).read();
      final b = (await read({
        'readiness_day': '2026-11-23',
        'illness_watch': true,
        'strain_today': 4.2,
      }))!;
      expect(b.recoveryPct, isNull);
      expect(b.sleepMin, isNull);
      expect(b.illnessWatch, isNull);
      expect(b.strainToday, 4.2);
      expect((await read({'readiness_day': '2026-11-24'}))!.recoveryPct, 84);
    },
  );

  test('no readiness_day: the day it was written decides', () async {
    final night = DateTime(2026, 11, 24, 0, 30);
    final b = await HsBriefReader(
      transport: FakeBriefTransport(
        briefReply(
          night,
          extra: {'as_of': night.millisecondsSinceEpoch ~/ 1000 - 3600},
        ),
      ),
      now: () => night,
    ).read();
    expect(b!.recoveryPct, isNull);
  });

  test('a day that is not a real date is refused', () {
    for (final day in ['2025-02-30', '2025-1-1', 'today', '']) {
      expect(
        parseHsBrief(briefReply(now, extra: {'score_day': day})),
        isNull,
        reason: day,
      );
    }
  });

  test('the readiness line', () {
    expect(hsReadinessLine(brief({})), 'Recovery 84%, HRV up 9%, slept 7h 42m');
    expect(
      hsReadinessLine(brief({'recovery_pct': 39})),
      'Take it easy: recovery 39%, HRV up 9%, slept 7h 42m',
    );
    expect(
      hsReadinessLine(brief({'recovery_pct': 40})),
      startsWith('Recovery'),
    );
    expect(
      hsReadinessLine(brief({'illness_watch': true})),
      'Take it easy: recovery 84%, HRV up 9%, slept 7h 42m, illness watch on',
    );
  });

  test('change against last week, in words', () {
    expect(hsScoreDeltaText(4), '+4 vs last week');
    expect(hsScoreDeltaText(-4), '\u22124 vs last week');
    expect(hsScoreDeltaText(0), 'Same as last week');
  });

  test('a transport that throws is no brief', () async {
    final r = HsBriefReader(transport: _Throws(), now: () => now);
    expect(await r.read(), isNull);
  });
}

class _Throws implements HsBriefTransport {
  @override
  Future<Map<Object?, Object?>?> fetch() async => throw StateError('gone');
}
