import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

Program prog({
  Map<String, Map<String, num>> baselines = const {},
  Map<String, Map<String, List<int>>> rampAdds = const {},
  List<String> priority = const [],
}) => Program(
  blockNo: 1,
  blockStartedMs: 0,
  squatOrHinge: 'squat',
  slots: const {},
  baselines: baselines,
  rampAdds: rampAdds,
  priority: priority,
  snoozes: 1,
  deloadSnoozeUntil: 9,
);

void main() {
  group('fractional sets and baselines', () {
    test('primary 1 + secondary 0.5', () {
      expect(fractionalSets(primary: 3, secondary: 3), 4.5);
    });
    test('no history = 6 / 3', () {
      expect(initialBaseline(const MuscleHistory(lead: true)), 6);
      expect(initialBaseline(const MuscleHistory(lead: false)), 3);
    });
    test('mean of last 3 same-type sessions, nearest half, clamped', () {
      expect(
        initialBaseline(
          const MuscleHistory(lead: true, sessions: [9, 5, 6, 7]),
        ),
        6, // mean of 5,6,7
      );
      expect(
        initialBaseline(const MuscleHistory(lead: true, sessions: [5, 6])),
        5.5,
      );
      expect(
        initialBaseline(
          const MuscleHistory(lead: true, sessions: [12, 14, 13]),
        ),
        8,
      );
      expect(
        initialBaseline(const MuscleHistory(lead: true, sessions: [1, 2, 1])),
        4,
      );
      expect(
        initialBaseline(const MuscleHistory(lead: false, sessions: [0, 1, 0])),
        2,
      );
      expect(
        initialBaseline(const MuscleHistory(lead: false, sessions: [7, 7, 7])),
        4,
      );
    });
    test('freeze per variant key', () {
      final f = freezeInitialBaselines({
        'push-h': {
          'chest': const MuscleHistory(lead: true, sessions: [5, 5, 5]),
          'triceps': const MuscleHistory(lead: false),
        },
      });
      expect(f, {
        'push-h': {'chest': 5, 'triceps': 3},
      });
    });
  });

  group('ramp targets and baselines do not move mid-block', () {
    test('target = frozen baseline + adds through the step, capped at 10', () {
      const adds = [1, 1, 0, 0];
      expect(rampTarget(6, adds, 1), 6);
      expect(rampTarget(6, adds, 2), 7);
      expect(rampTarget(6, adds, 3), 8);
      expect(rampTarget(6, adds, 4), 8);
      expect(rampTarget(9.5, const [1, 1, 1, 1], 4), 10);
      expect(rampTarget(6, null, 4), 6);
    });
    test('recording adds never touches baselines; idempotent', () {
      final p0 = prog(
        baselines: {
          'push-h': {'chest': 6, 'triceps': 3},
        },
      );
      var p = withRampAdds(p0, 'push-h', 1, {'chest': 1, 'triceps': 0});
      p = withRampAdds(p, 'push-h', 2, {'chest': 1});
      final again = withRampAdds(p, 'push-h', 2, {'chest': 1});
      expect(p.baselines, p0.baselines);
      expect(p.rampAdds['push-h']!['chest'], [1, 1, 0, 0]);
      expect(again.rampAdds, p.rampAdds);
      expect(p.snoozes, 1);
      expect(() => withRampAdds(p, 'push-h', 5, {}), throwsRangeError);
    });
    test(
      'adds only through the recorded list: step 3 target on step 2 data',
      () {
        final p = withRampAdds(
          prog(
            baselines: {
              'push-h': {'chest': 6},
            },
          ),
          'push-h',
          2,
          {'chest': 1},
        );
        expect(rampTarget(6, p.rampAdds['push-h']!['chest'], 3), 7);
      },
    );
  });

  group('add rule and caps', () {
    int add({
      bool lead = true,
      bool priority = false,
      bool recovered = true,
      num target = 6,
      num weekly = 10,
    }) => rampAdd(
      lead: lead,
      priority: priority,
      recovered: recovered,
      currentTarget: target,
      trailingWeekly: weekly,
    );
    test('lead that recovered adds 1', () => expect(add(), 1));
    test('not recovered holds', () => expect(add(recovered: false), 0));
    test('non-lead holds unless priority', () {
      expect(add(lead: false), 0);
      expect(add(lead: false, priority: true), 1);
    });
    test('session cap 10', () {
      expect(add(target: 9.5), 1);
      expect(add(target: 10), 0);
    });
    test('weekly cap: 20 adds, 20.5 stops', () {
      expect(add(weekly: 20), 1);
      expect(add(weekly: 20.5), 0);
    });
    test('recovery gate', () {
      expect(recoveredFor(wreckedLastSession: false, repsHeld: true), isTrue);
      expect(recoveredFor(wreckedLastSession: true, repsHeld: true), isFalse);
      expect(recoveredFor(wreckedLastSession: false, repsHeld: false), isFalse);
    });
  });

  group('7-day window edge (day 7 vs 8)', () {
    const now = 20 * msPerDay + 15 * 3600000;
    test(
      'today is day 1, six days ago (day 7) is in, seven (day 8) is out',
      () {
        expect(inWeeklyWindow(now, now, 0), isTrue);
        expect(inWeeklyWindow(14 * msPerDay + 1000, now, 0), isTrue); // day 7
        expect(inWeeklyWindow(14 * msPerDay - 1, now, 0), isFalse); // day 8
        expect(inWeeklyWindow(13 * msPerDay + 3600000, now, 0), isFalse);
        expect(inWeeklyWindow(now + 1, now, 0), isTrue);
        expect(inWeeklyWindow(21 * msPerDay, now, 0), isFalse); // the future
      },
    );
    test('calendar days, not 168 hours: same day-of-week last week is out', () {
      // 14 days + 16h before `now` is still calendar day 7 of the window.
      expect(inWeeklyWindow(14 * msPerDay + 16 * 3600000, now, 0), isTrue);
      expect(inWeeklyWindow(13 * msPerDay + 23 * 3600000, now, 0), isFalse);
    });
    test('timezone offset moves the boundary', () {
      const n = 20 * msPerDay + 2 * 3600000; // 02:00 UTC day 20
      const tz = -5 * 3600000; // local: 21:00 on day 19
      const s = 13 * msPerDay + 23 * 3600000; // local 18:00 on day 13
      expect(inWeeklyWindow(s, n, 0), isFalse); // UTC: 7 days ago
      expect(inWeeklyWindow(s, n, tz), isTrue); // local: 6 days ago
    });
    test('trailing weekly sets sums only the window', () {
      final s = [
        MuscleSets(13 * msPerDay, {'chest': 8}), // day 8: out
        MuscleSets(14 * msPerDay, {'chest': 6, 'back': 1}), // day 7: in
        MuscleSets(19 * msPerDay, {'chest': 4.5}),
      ];
      expect(trailingWeeklySets(s, 'chest', nowMs: now, tzOffsetMs: 0), 10.5);
      expect(trailingWeeklySets(s, 'legs', nowMs: now, tzOffsetMs: 0), 0);
    });
  });

  group('next block baselines (step-2 level, N3-W4)', () {
    const lead = {
      'push-h': {'chest': true, 'triceps': false},
    };
    final p = prog(
      baselines: {
        'push-h': {'chest': 6, 'triceps': 3},
      },
      rampAdds: {
        'push-h': {
          'chest': [1, 1, 1, 1],
          'triceps': [0, 1, 1, 0],
        },
      },
    );
    test('step 2 completed (raw >= 3): baseline + entry 0 (what he trained '
        'at step 2)', () {
      for (final raw in [3, 4, 5]) {
        expect(nextBlockBaselines(p, rawStepAtEnd: raw, muscleIsLead: lead), {
          'push-h': {'chest': 7, 'triceps': 3},
        });
      }
    });
    test('step 2 not completed: the frozen baseline', () {
      for (final raw in [1, 2]) {
        expect(
          nextBlockBaselines(p, rawStepAtEnd: raw, muscleIsLead: lead),
          p.baselines,
        );
      }
    });
    test('clamped to plan 1.6 ranges: lead 4-8, secondary 2-4', () {
      final big = prog(
        baselines: {
          'x': {'lead': 8, 'sec': 4, 'lo': 1},
        },
        rampAdds: {
          'x': {
            'lead': [1, 1, 0, 0],
            'sec': [1, 0, 0, 0],
            'lo': [0, 0, 0, 0],
          },
        },
      );
      expect(
        nextBlockBaselines(
          big,
          rawStepAtEnd: 4,
          muscleIsLead: {
            'x': {'lead': true, 'sec': false, 'lo': false},
          },
        )['x'],
        {'lead': 8, 'sec': 4, 'lo': 2},
      );
    });
    test(
      'a priority muscle that is secondary clamps to 2-8 (floor stays 2)',
      () {
        final pr = prog(
          baselines: {
            'push-v': {'side_delts': 7, 'triceps': 3},
          },
          rampAdds: {
            'push-v': {
              'side_delts': [1, 0, 0, 0],
              'triceps': [0, 0, 0, 0],
            },
          },
          priority: ['side_delts'],
        );
        final isLead = {
          'push-v': {'side_delts': false, 'triceps': false},
        };
        expect(
          nextBlockBaselines(
            pr,
            rawStepAtEnd: 4,
            muscleIsLead: isLead,
          )['push-v'],
          {'side_delts': 8, 'triceps': 3},
        );
        expect(
          nextBlockBaselines(
            prog(
              baselines: {
                'push-v': {'side_delts': 1},
              },
              priority: ['side_delts'],
            ),
            rawStepAtEnd: 1,
            muscleIsLead: {
              'push-v': {'side_delts': false},
            },
          )['push-v'],
          {'side_delts': 2},
        );
      },
    );
    test('an unclassified muscle throws, not silently secondary', () {
      expect(
        () => nextBlockBaselines(
          p,
          rawStepAtEnd: 4,
          muscleIsLead: {
            'push-h': {'chest': true},
          },
        ),
        throwsArgumentError,
      );
      expect(
        () => nextBlockBaselines(p, rawStepAtEnd: 4, muscleIsLead: {}),
        throwsArgumentError,
      );
    });
  });

  group('deload sizing', () {
    test('sets x 0.5', () {
      expect(deloadTarget(7), 3.5);
      expect(
        [
          for (final n in [1, 2, 3, 4, 5]) deloadSets(n),
        ],
        [1, 1, 2, 2, 3],
      );
    });
  });

  group('time budget', () {
    PlannedLift l(String id, LiftRole r, int sets, [int? prev]) =>
        PlannedLift(id: id, role: r, sets: sets, prevStepSets: prev);
    final base = [
      l('main', LiftRole.main, 4), // 16
      l('lead1', LiftRole.lead, 4, 3), // 12
      l('sec1', LiftRole.secondary, 3), // 9
      l('sec2', LiftRole.secondary, 2), // 6
      l('extra1', LiftRole.extra, 3), // 9
    ];
    test('within budget: untouched', () {
      final r = applyTimeBudget(base, budgetMinutes: 52);
      expect((r.droppedSets, r.timeCapped, r.copy), (0, false, null));
      expect(r.lifts.length, 5);
    });
    test('1: secondary sets first', () {
      final r = applyTimeBudget(base, budgetMinutes: 50); // 52 -> 49
      expect(r.droppedSets, 1);
      expect(r.lifts[2].sets, 2);
      expect(r.copy, '1 set dropped');
      expect(r.timeCapped, isTrue);
    });
    test('2: then extra accessories, 3: then lead back to previous step', () {
      var r = applyTimeBudget(base, budgetMinutes: 40);
      // sec 3->2 (49), sec 2->1 (46), (sec2 2->1) 43, extra dropped 34.
      expect(
        [for (final x in r.lifts) x.id],
        ['main', 'lead1', 'sec1', 'sec2'],
      );
      expect(r.lifts[2].sets, 1);
      expect(r.lifts[3].sets, 1);
      expect(r.lifts[1].sets, 4);
      r = applyTimeBudget(base, budgetMinutes: 31);
      expect(r.lifts[1].sets, 3); // lead back to the previous step
      expect(r.overBudget, isFalse);
      expect(r.copy, '7 sets dropped'); // 3 secondary, 3 extra, 1 lead
    });
    test('never the main lift; reports over budget', () {
      final r = applyTimeBudget(base, budgetMinutes: 5);
      expect(r.lifts.first.id, 'main');
      expect(r.lifts.first.sets, 4);
      expect(r.overBudget, isTrue);
    });
    test('lift count cap 9 drops extras then secondary lifts, last first', () {
      final many = [
        l('main', LiftRole.main, 3),
        for (var i = 0; i < 4; i++) l('lead$i', LiftRole.lead, 3),
        l('sec', LiftRole.secondary, 3),
        for (var i = 0; i < 4; i++) l('extra$i', LiftRole.extra, 3),
      ]; // 10 lifts
      var r = applyTimeBudget(many, budgetMinutes: 999);
      expect(r.lifts.length, 9);
      expect(r.lifts.last.id, 'extra2');
      expect(r.droppedSets, 3);
      final over = [...many, l('extra9', LiftRole.extra, 3)]
        ..removeWhere((x) => x.role == LiftRole.extra);
      expect(applyTimeBudget(over, budgetMinutes: 999).lifts.length, 6);
      r = applyTimeBudget([
        l('main', LiftRole.main, 3),
        for (var i = 0; i < 9; i++) l('s$i', LiftRole.secondary, 2),
      ], budgetMinutes: 999);
      expect(r.lifts.length, 9);
      expect(r.lifts.last.id, 's7');
    });
  });
}
