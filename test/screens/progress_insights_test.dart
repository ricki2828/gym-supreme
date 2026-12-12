import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/progress_insights.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:supreme_visuals/supreme_visuals.dart' show DeltaTone;

import 'progress_fixtures.dart';

/// A hand-made view: only what the insights read.
ProgressView hand({
  String today = '2026-11-27', // a Friday
  List<LaneSets> lanes = const [],
  List<WeekVolume> weeks = const [],
  List<LiftCard> cards = const [],
  int historyWeeks = 4,
}) => ProgressView(
  cards: cards,
  weeks: weeks,
  muscles: const [],
  pbs: const [],
  flagged: const [],
  profile: const Profile(),
  bodyweight: null,
  today: today,
  sessions: 5,
  lanes: lanes,
  historyWeeks: historyWeeks,
);

LiftCard lift(String name, List<double?> trend, {bool rough = false}) =>
    LiftCard(key: name, name: name, bestKg: 100, rough: rough, trend: trend);

void main() {
  group('lanes', () {
    test('past its usual and an untouched lane late in the week', () {
      final i = laneInsightOf(
        hand(
          lanes: const [
            LaneSets('Push', 11, 10),
            LaneSets('Pull', 9, 10),
            LaneSets('Legs', 0, 9),
          ],
        ),
      )!;
      expect(i.headline, 'Push climbing, legs behind');
      expect(i.total, 20);
      expect(i.known, isTrue);
    });

    test('early in the week nothing is behind, however short', () {
      final i = laneInsightOf(
        hand(
          today: '2026-11-23', // Monday
          lanes: const [
            LaneSets('Push', 3, 10),
            LaneSets('Pull', 0, 10),
            LaneSets('Legs', 0, 9),
          ],
        ),
      )!;
      expect(i.headline, '3 sets so far');
    });

    test('a short lane that has sets is not behind, even on a Friday', () {
      final i = laneInsightOf(
        hand(
          lanes: const [
            LaneSets('Push', 5, 10),
            LaneSets('Pull', 4, 10),
            LaneSets('Legs', 2, 9),
          ],
        ),
      )!;
      expect(i.headline, '11 sets so far');
    });

    test('no usual yet: the plain count, no verdict', () {
      final i = laneInsightOf(
        hand(
          lanes: const [
            LaneSets('Push', 7, null),
            LaneSets('Pull', 0, null),
            LaneSets('Legs', 0, null),
          ],
        ),
      )!;
      expect(i.known, isFalse);
      expect(i.headline, '7 sets so far');
    });

    test('a lane with a tiny usual never reads as behind', () {
      final i = laneInsightOf(
        hand(
          lanes: const [
            LaneSets('Push', 6, 5),
            LaneSets('Pull', 0, 1),
            LaneSets('Legs', 0, 2),
          ],
        ),
      )!;
      expect(i.headline, 'Push past its usual');
    });

    test('lanes count each set once, under its main muscle', () {
      final v = view([
        ...sixWeeks(),
        workout('cur', 1, [
          set(bench, 1, 60, 8),
          set(bench, 2, 70, 5),
          set(squat, 1, 100, 5),
        ]),
      ]);
      // Three sets this week: bench x2 (Push), squat x1 (Legs).
      expect(v.lanes.map((l) => (l.name, l.thisWeek)), [
        ('Push', 2),
        ('Pull', 0),
        ('Legs', 1),
      ]);
      // A muscle-by-muscle sum counts secondaries again: the trap avoided.
      final everyMuscle = v.muscles.fold<int>(0, (a, m) => a + m.thisWeek);
      expect(everyMuscle, greaterThan(3));
      expect(v.lanes.map((l) => l.name), ['Push', 'Pull', 'Legs']);
    });
  });

  group('volume', () {
    WeekVolume w(double kg, int n) => WeekVolume('1 Nov', kg, n);

    test('the first week is a neutral Week 1 with no usual line', () {
      final i = volumeInsightOf(hand(weeks: [w(3000, 2)], historyWeeks: 0))!;
      expect(i.chip, 'Week 1');
      expect(i.tone, DeltaTone.neutral);
      expect(i.usual, isNull);
    });

    test('under the usual mid-week says so far, not behind', () {
      final i = volumeInsightOf(
        hand(weeks: [w(4000, 3), w(4000, 3), w(2900, 2)], historyWeeks: 2),
      )!;
      expect(i.chip, '73% of usual so far');
      expect(i.tone, DeltaTone.neutral);
      expect(i.usual, 4000);
    });

    test('over the usual is a plain win', () {
      final i = volumeInsightOf(
        hand(weeks: [w(4000, 3), w(4000, 3), w(4400, 3)], historyWeeks: 2),
      )!;
      expect(i.chip, '110% of usual');
      expect(i.tone, DeltaTone.better);
    });

    test('a week with no session yet is Nothing yet, not 0% of usual', () {
      final i = volumeInsightOf(
        hand(weeks: [w(4000, 3), w(4000, 3), w(0, 0)], historyWeeks: 2),
      )!;
      expect(i.chip, 'Nothing yet');
      expect(i.tone, DeltaTone.neutral);
    });

    test('no weeks, no insight', () {
      expect(volumeInsightOf(hand()), isNull);
    });
  });

  group('movers', () {
    test('only lifts that rose, biggest rise first, at most three', () {
      final v = hand(
        cards: [
          lift('Bench', [80, null, 90]),
          lift('Squat', [100, 100, 100]),
          lift('Row', [50, 60]),
          lift('Press', [40, 41, 42]),
          lift('Curl', [20, 30, 31, 32]),
          lift('Dip', [null, null, 70]),
        ],
      );
      final m = moversOf(v);
      expect(m.map((x) => x.name), ['Curl', 'Row', 'Bench']);
      expect(m.first.weeks, 3);
      expect(m.first.deltaKg, 12);
    });

    test('a rough best keeps its flag', () {
      final m = moversOf(
        hand(
          cards: [
            lift('Bench', [80, 90], rough: true),
          ],
        ),
      );
      expect(m.single.rough, isTrue);
    });

    test('a lift that fell is no mover', () {
      expect(
        moversOf(
          hand(
            cards: [
              lift('Bench', [90, 80]),
            ],
          ),
        ),
        isEmpty,
      );
    });
  });

  test('an empty view has no insights at all', () {
    expect(insightsOf(view(const [])).isEmpty, isTrue);
  });

  test('real fixture: every insight is there with a week of history', () {
    final i = insightsOf(view(sixWeeks()));
    expect(i.lanes, isNotNull);
    expect(i.volume, isNotNull);
    expect(i.streak, isNotNull);
  });
}
