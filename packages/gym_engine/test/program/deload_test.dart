import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const lead = {
  'push-h': {'chest': true},
};
const P = DayType.push, U = DayType.pull, L = DayType.legs;
const H = Variant.heavy, V = Variant.volume;

Program prog({int snoozes = 0, int until = 0}) => Program(
  blockNo: 1,
  blockStartedMs: 0,
  squatOrHinge: 'squat',
  slots: const {},
  baselines: const {
    'push-h': {'chest': 6},
  },
  rampAdds: const {
    'push-h': {
      'chest': [1, 1, 0, 0],
    },
  },
  snoozes: snoozes,
  deloadSnoozeUntil: until,
);

class Sim {
  final ledger = <String, LedgerEntry>{};
  final keys = <String, WorkoutKey>{};
  final shown = <int>[];
  int blockNo = 1;
  int blockStartedMs = 0;
  int n = 0;

  List<OrderedEntry> get ordered => orderedEntries(Ledger(ledger), keys);

  BlockPhase phase(int nowMs) => blockPhase(
    ordered,
    blockNo: blockNo,
    blockStartedMs: blockStartedMs,
    nowMs: nowMs,
  );

  /// Trains one session at [nowMs]; false when the block is over.
  bool train(int nowMs, {List<String> tags = const [], int? step}) {
    final ph = phase(nowMs);
    if (ph.kind == BlockPhaseKind.startNextBlock) return false;
    final type = DayType.values[n % 3];
    final owed = owedVariant(type, ordered);
    final id = 'w${1000 + n}';
    ledger[id] = LedgerEntry(
      type: type,
      variant: owed,
      plannedVariant: owed,
      step: step ?? ph.shownStep,
      blockNo: blockNo,
      tags: [if (ph.tagNextAsDeload) LedgerTags.deload, ...tags],
    );
    keys[id] = WorkoutKey(startedAtMs: nowMs);
    shown.add(ph.shownStep);
    n++;
    return true;
  }
}

/// Runs a block at [weekDays] (days within a 7-day week) until it ends.
Sim runBlock(List<int> weekDays) {
  final sim = Sim();
  for (var week = 0; week < 20; week++) {
    for (final d in weekDays) {
      if (!sim.train((week * 7 + d) * msPerDay + 9 * 3600000)) return sim;
    }
  }
  fail('block never ended');
}

TriggerExposure x(
  String id,
  int day, {
  DayType type = DayType.push,
  Variant variant = Variant.heavy,
  List<String> tags = const [],
  bool wrecked = false,
  Set<String> missed = const {},
  Map<String, int> tm = const {},
  int volDown = 0,
  int block = 1,
}) => TriggerExposure(
  uuid: id,
  type: type,
  variant: variant,
  startedAtMs: day * msPerDay + 9 * 3600000,
  blockNo: block,
  tags: tags,
  wrecked: wrecked,
  missedSlots: missed,
  tmMoveG: tm,
  volumeLiftsDown: volDown,
);

List<DeloadTriggerKind> kinds(List<TriggerExposure> es, {int day = 30}) => [
  for (final h in earlyTriggers(
    es,
    blockNo: 1,
    nowMs: day * msPerDay + 12 * 3600000,
    tzOffsetMs: 0,
  ))
    h.kind,
];

void main() {
  group('block lifecycle: step 4 then one deload', () {
    for (final (name, days) in [
      ('3 days a week', [0, 2, 4]),
      ('4 days a week', [0, 1, 3, 4]),
      ('5 days a week', [0, 1, 2, 4, 5]),
      ('6 days a week', [0, 1, 2, 3, 4, 5]),
    ]) {
      test(name, () {
        final sim = runBlock(days);
        // 24 accumulation sessions (8 per type), then one deload per type.
        expect(sim.shown.toSet(), {1, 2, 3, 4});
        expect(sim.shown.take(24).toList(), [
          for (final st in [1, 2, 3, 4]) ...List.filled(6, st),
        ]);
        final deloads = sim.ordered.where((o) => o.entry.isDeload).toList();
        expect(deloads.length, 3);
        expect({for (final o in deloads) o.entry.type}, {P, U, L});
        expect(sim.ordered.length, 27);
        // The deload came from the schedule, not the 9-week cap.
        final last = sim.ordered.last.key.startedAtMs;
        expect(sim.phase(last).kind, BlockPhaseKind.startNextBlock);
        expect(sim.phase(last).scheduled, isTrue);
        expect(sim.phase(last).capReached, isFalse);
        // The 24th accumulation session lands in week 24 / days - 1.
        final week = (24 / days.length).ceil() - 1;
        expect(sim.ordered[23].key.startedAtMs ~/ msPerDay ~/ 7, week);
      });
    }

    test('next block starts clean: step 1, accumulating, snoozes cleared', () {
      final sim = runBlock([0, 1, 2, 3, 4, 5]);
      final end = sim.ordered.last.key.startedAtMs + msPerDay;
      final ph = sim.phase(end);
      final next = startNextBlock(
        prog(snoozes: 2, until: 40),
        rawStepAtEnd: ph.rawStep,
        nowMs: end,
        muscleIsLead: lead,
      );
      expect((next.blockNo, next.blockStartedMs), (2, end));
      expect((next.snoozes, next.deloadSnoozeUntil), (0, 0));
      expect(next.rampAdds, isEmpty);
      // step 2 completed: baseline 6 + adds[0..1] = 7.
      expect(next.baselines['push-h']!['chest'], 7);
      final p2 = blockPhase(
        sim.ordered,
        blockNo: 2,
        blockStartedMs: end,
        nowMs: end,
      );
      expect(
        (p2.kind, p2.rawStep, p2.deloadExposures.values.sum),
        (BlockPhaseKind.accumulating, 1, 0),
      );
    });

    test('a block skipping one type waits for it until the 9-week cap', () {
      final sim = Sim();
      // Push and Pull only, every other day; Legs never trained.
      for (var i = 0; i < 31; i++) {
        final id = 'w$i';
        final t = i.isEven ? P : U;
        final v = owedVariant(t, sim.ordered);
        sim.ledger[id] = LedgerEntry(
          type: t,
          variant: v,
          plannedVariant: v,
          step: 1,
          blockNo: 1,
        );
        sim.keys[id] = WorkoutKey(startedAtMs: i * 2 * msPerDay);
      }
      final before = 9 * 7 * msPerDay - 1;
      var ph = sim.phase(before);
      expect(
        (ph.kind, ph.rawStep, ph.capReached),
        (BlockPhaseKind.accumulating, 1, false),
      );
      ph = sim.phase(9 * 7 * msPerDay);
      expect(
        (ph.kind, ph.rawStep, ph.capReached),
        (BlockPhaseKind.deload, 1, true),
      );
    });

    test('raw 4 accumulates, raw 5 is a scheduled deload (r4 W3)', () {
      final sim = Sim();
      var t = 0;
      for (var i = 0; i < 18; i++) {
        sim.train((t++) * msPerDay);
      }
      var ph = sim.phase(t * msPerDay);
      expect(
        (ph.rawStep, ph.shownStep, ph.kind),
        (4, 4, BlockPhaseKind.accumulating),
      );
      for (var i = 0; i < 6; i++) {
        sim.train((t++) * msPerDay);
      }
      ph = sim.phase(t * msPerDay);
      expect(
        (ph.rawStep, ph.shownStep, ph.kind),
        (5, 4, BlockPhaseKind.deload),
      );
      expect(ph.typesStillOwed, [P, U, L]);
      expect(ph.tagNextAsDeload, isTrue);
    });

    test(
      'deload exposures do not move the raw step (no deload of the deload)',
      () {
        final sim = runBlock([0, 1, 2, 3, 4, 5]);
        expect(rawCycleStep(sim.ordered, 1), 5);
      },
    );

    test(
      '8 days after the first deload session ends it with a type missing',
      () {
        final sim = Sim();
        var t = 0;
        for (var i = 0; i < 24; i++) {
          sim.train((t++) * msPerDay);
        }
        sim.train((t++) * msPerDay); // Push deload, day 24
        final first = (t - 1) * msPerDay;
        expect(sim.phase(first + 8 * msPerDay - 1).kind, BlockPhaseKind.deload);
        expect(
          sim.phase(first + 8 * msPerDay).kind,
          BlockPhaseKind.startNextBlock,
        );
      },
    );

    test('9-week cap deloads with steps left; baseline stays frozen', () {
      final sim = Sim();
      for (var i = 0; i < 6; i++) {
        sim.train(i * 5 * msPerDay);
      }
      final nine = 9 * 7 * msPerDay;
      expect(sim.phase(nine - 1).kind, BlockPhaseKind.accumulating);
      final ph = sim.phase(nine);
      expect(
        (ph.kind, ph.capReached, ph.rawStep),
        (BlockPhaseKind.deload, true, 2),
      );
      final next = startNextBlock(
        prog(),
        rawStepAtEnd: ph.rawStep,
        nowMs: nine,
        muscleIsLead: lead,
      );
      expect(next.baselines['push-h']!['chest'], 6); // step 2 not completed
    });

    test('an early deload in flight is a deload phase with no schedule', () {
      final sim = Sim();
      for (var i = 0; i < 4; i++) {
        sim.train(i * msPerDay);
      }
      expect(sim.phase(5 * msPerDay).kind, BlockPhaseKind.accumulating);
      // Accepted early deload: the caller tags the next sessions.
      sim.train(5 * msPerDay, tags: [LedgerTags.deload]);
      var ph = sim.phase(6 * msPerDay);
      expect((ph.kind, ph.scheduled), (BlockPhaseKind.deload, false));
      sim.train(6 * msPerDay, tags: [LedgerTags.deload]);
      sim.train(7 * msPerDay, tags: [LedgerTags.deload]);
      ph = sim.phase(8 * msPerDay);
      expect(ph.kind, BlockPhaseKind.startNextBlock);
      // Deload sessions did not count toward the step (4 sessions: raw 1).
      expect(ph.rawStep, 1);
    });
  });

  group('early triggers', () {
    test('nothing holds on clean sessions', () {
      expect(kinds([x('a', 1), x('b', 2), x('c', 3)]), isEmpty);
    });

    test('1. misses on 2+ distinct main slots within the last 4', () {
      expect(
        kinds([
          x('a', 1, missed: {'bench'}),
          x('b', 2, missed: {'bench'}),
        ]),
        isEmpty,
        reason: 'same slot twice is one slot',
      );
      expect(
        kinds([
          x('a', 1, missed: {'bench'}),
          x('b', 2, missed: {'row'}),
        ]),
        [DeloadTriggerKind.mainMisses],
      );
      // The fifth-from-last no longer counts.
      expect(
        kinds([
          x('a', 1, missed: {'bench'}),
          x('b', 2),
          x('c', 3),
          x('d', 4),
          x('e', 5, missed: {'row'}),
        ]),
        isEmpty,
      );
      expect(
        kinds([
          x('a', 1, missed: {'bench'}),
          x('b', 2),
          x('c', 3),
          x('e', 5, missed: {'row'}),
        ]),
        [DeloadTriggerKind.mainMisses],
      );
    });

    test('2. Volume reps down on 3+ lifts, latest Volume session', () {
      expect(kinds([x('a', 1, variant: V, volDown: 2)]), isEmpty);
      expect(kinds([x('a', 1, variant: V, volDown: 3)]), [
        DeloadTriggerKind.volumeRepsDown,
      ]);
      // A later, clean Volume session replaces it.
      expect(
        kinds([x('a', 1, variant: V, volDown: 4), x('b', 5, variant: V)]),
        isEmpty,
      );
      // Heavy sessions never feed this trigger.
      expect(kinds([x('a', 1, variant: H, volDown: 5)]), isEmpty);
    });

    test('3. Wrecked twice in the last 7 days (day 7 in, day 8 out)', () {
      // now = day 30; day 24 is day 7 of the window, day 23 is day 8.
      expect(kinds([x('a', 24, wrecked: true), x('b', 29, wrecked: true)]), [
        DeloadTriggerKind.wreckedTwice,
      ]);
      expect(
        kinds([x('a', 23, wrecked: true), x('b', 29, wrecked: true)]),
        isEmpty,
      );
    });

    test('4. TM held or cut on 2 consecutive exposures for 2+ slots', () {
      List<TriggerExposure> run(int a1, int a2, int b1, int b2) => [
        x('a', 1, tm: {'bench': a1, 'row': b1}),
        x('b', 2, tm: {'bench': a2, 'row': b2}),
      ];
      expect(kinds(run(0, -500, 0, 0)), [DeloadTriggerKind.tmStalled]);
      expect(kinds(run(0, 0, 500, 0)), isEmpty, reason: 'row moved up once');
      expect(kinds(run(0, 0, 0, 500)), isEmpty, reason: 'row moved up last');
      // One slot stalled is not enough.
      expect(
        kinds([
          x('a', 1, tm: {'bench': 0}),
          x('b', 2, tm: {'bench': 0}),
        ]),
        isEmpty,
      );
      // Exposures of other slots between do not break "consecutive".
      expect(
        kinds([
          x('a', 1, tm: {'bench': 0, 'row': 0}),
          x('m', 2, tm: {'squat': 900}),
          x('b', 3, tm: {'bench': 0, 'row': 0}),
        ]),
        [DeloadTriggerKind.tmStalled],
      );
    });

    test('evidence names the sessions and slots', () {
      final hits = earlyTriggers(
        [
          x('a', 1, missed: {'bench'}),
          x('b', 2, missed: {'row'}),
        ],
        blockNo: 1,
        nowMs: 30 * msPerDay,
        tzOffsetMs: 0,
      );
      expect(hits.single.slotIds, ['bench', 'row']);
      expect(hits.single.exposureUuids, ['a', 'b']);
      expect(hits.single.detail, contains('2 main lifts'));
    });

    group('exclusions (W9)', () {
      final bad = <String, List<String>>{
        'deload': [LedgerTags.deload],
        'reentry': [LedgerTags.reentry],
        'time_capped': [LedgerTags.timeCapped],
      };
      bad.forEach((name, tags) {
        test('$name sessions are ignored by every trigger', () {
          final es = [
            x(
              'a',
              24,
              tags: tags,
              wrecked: true,
              missed: {'bench'},
              tm: {'bench': 0, 'row': 0},
            ),
            x(
              'b',
              25,
              tags: tags,
              wrecked: true,
              missed: {'row'},
              tm: {'bench': 0, 'row': 0},
            ),
            x('c', 26, tags: tags, variant: V, volDown: 5),
          ];
          expect(kinds(es), isEmpty);
          // The same sessions untagged do trigger.
          final plain = [
            for (final e in es)
              x(
                e.uuid,
                e.startedAtMs ~/ msPerDay,
                variant: e.variant,
                wrecked: e.wrecked,
                missed: e.missedSlots,
                tm: e.tmMoveG,
                volDown: e.volumeLiftsDown,
              ),
          ];
          expect(kinds(plain).toSet(), DeloadTriggerKind.values.toSet());
        });
      });

      test('capped:<slot> drops only that slot', () {
        final capped = LedgerTags.cappedFor('bench');
        expect(
          kinds([
            x('a', 1, tags: [capped], missed: {'bench'}),
            x('b', 2, missed: {'row'}),
          ]),
          isEmpty,
          reason: 'the capped slot miss does not count',
        );
        expect(
          kinds([
            x('a', 1, tags: [capped], missed: {'bench', 'row'}),
            x('b', 2, missed: {'squat'}),
          ]),
          [DeloadTriggerKind.mainMisses],
          reason: 'other slots of the same session still count',
        );
        expect(
          kinds([
            x('a', 1, tags: [capped], tm: {'bench': 0, 'row': 0}),
            x('b', 2, tags: [capped], tm: {'bench': 0, 'row': 0}),
          ]),
          isEmpty,
          reason: 'bench is capped; row alone is one slot',
        );
      });

      test('calibration / below_range sessions never read as a held TM', () {
        for (final tag in [LedgerTags.calibration, LedgerTags.belowRange]) {
          expect(
            kinds([
              x('a', 1, tags: [tag], tm: {'bench': 0, 'row': 0}),
              x('b', 2, tags: [tag], tm: {'bench': 0, 'row': 0}),
            ]),
            isEmpty,
            reason: tag,
          );
        }
        // Other triggers still read those sessions.
        expect(
          kinds([
            x('a', 28, tags: [LedgerTags.calibration], wrecked: true),
            x('b', 29, tags: [LedgerTags.calibration], wrecked: true),
          ]),
          [DeloadTriggerKind.wreckedTwice],
        );
      });

      test('other blocks are ignored', () {
        expect(
          kinds([
            x('a', 1, block: 0, missed: {'bench'}),
            x('b', 2, block: 2, missed: {'row'}),
          ]),
          isEmpty,
        );
      });
    });
  });

  group('proposal and snooze', () {
    final es = [
      x('a', 1, missed: {'bench'}),
      x('b', 2, missed: {'row'}),
    ];
    BlockPhase accumulating() => const BlockPhase(
      kind: BlockPhaseKind.accumulating,
      rawStep: 2,
      shownStep: 2,
      deloadExposures: {P: 0, U: 0, L: 0},
      scheduled: false,
      capReached: false,
    );
    ProposalState state(Program p, int count, {BlockPhase? phase}) =>
        proposeEarlyDeload(
          program: p,
          phase: phase ?? accumulating(),
          exposures: es,
          sessionCount: count,
          nowMs: 30 * msPerDay,
          tzOffsetMs: 0,
        ).state;

    test('proposed with its evidence', () {
      final r = proposeEarlyDeload(
        program: prog(),
        phase: accumulating(),
        exposures: es,
        sessionCount: 10,
        nowMs: 30 * msPerDay,
        tzOffsetMs: 0,
      );
      expect(r.show, isTrue);
      expect(r.hits.single.kind, DeloadTriggerKind.mainMisses);
    });

    test('snooze stores sessions + 3 and counts one', () {
      final p = snoozeEarlyDeload(prog(), 10)!;
      expect((p.deloadSnoozeUntil, p.snoozes), (13, 1));
      expect(state(p, 10), ProposalState.snoozed);
      expect(state(p, 12), ProposalState.snoozed);
      expect(state(p, 13), ProposalState.proposed);
    });

    test('re-proposal only if a trigger still holds', () {
      final p = snoozeEarlyDeload(prog(), 10)!;
      final r = proposeEarlyDeload(
        program: p,
        phase: accumulating(),
        exposures: [x('a', 1), x('b', 2)],
        sessionCount: 13,
        nowMs: 30 * msPerDay,
        tzOffsetMs: 0,
      );
      expect(r.state, ProposalState.none);
    });

    test('2 snoozes in a block stop the proposal; a third is refused', () {
      final p1 = snoozeEarlyDeload(prog(), 10)!;
      final p2 = snoozeEarlyDeload(p1, 13)!;
      expect((p2.deloadSnoozeUntil, p2.snoozes), (16, 2));
      expect(canSnooze(p2), isFalse);
      expect(snoozeEarlyDeload(p2, 16), isNull);
      expect(state(p2, 16), ProposalState.stopped);
      expect(state(p2, 99), ProposalState.stopped);
    });

    test('a new block clears the snoozes', () {
      final p2 = snoozeEarlyDeload(snoozeEarlyDeload(prog(), 10)!, 13)!;
      final next = startNextBlock(
        p2,
        rawStepAtEnd: 5,
        nowMs: 1,
        muscleIsLead: lead,
      );
      expect(canSnooze(next), isTrue);
      expect(next.deloadSnoozeUntil, 0);
    });

    test('no proposal during or after the deload', () {
      for (final k in [BlockPhaseKind.deload, BlockPhaseKind.startNextBlock]) {
        final ph = BlockPhase(
          kind: k,
          rawStep: 5,
          shownStep: 4,
          deloadExposures: const {P: 1, U: 0, L: 0},
          scheduled: true,
          capReached: false,
        );
        expect(state(prog(), 10, phase: ph), ProposalState.none);
      }
    });
  });

  group('accepted early deload is stored (D4)', () {
    test('accept on Sunday, train on Tuesday: deload starts though the '
        'trigger has left its window', () {
      // Wrecked twice on days 22 and 23 (Sat, Sun = day 23): trigger holds.
      final es = [x('a', 22, wrecked: true), x('b', 23, wrecked: true)];
      final sunday = 23 * msPerDay + 12 * 3600000;
      final tuesday = 25 * msPerDay + 12 * 3600000;
      expect(
        earlyTriggers(es, blockNo: 1, nowMs: sunday, tzOffsetMs: 0),
        isNotEmpty,
      );
      final accepted = acceptEarlyDeload(prog(), sunday);
      // Tuesday of the NEXT week (day 30): the window has moved on.
      final nextTue = 30 * msPerDay + 12 * 3600000;
      expect(
        earlyTriggers(es, blockNo: 1, nowMs: nextTue, tzOffsetMs: 0),
        isEmpty,
      );
      final sim = Sim();
      for (var i = 0; i < 4; i++) {
        sim.train(i * msPerDay);
      }
      BlockPhase at(int t, Program p) => blockPhase(
        sim.ordered,
        blockNo: 1,
        blockStartedMs: 0,
        nowMs: t,
        deloadAcceptedAtMs: p.deloadAcceptedAtMs,
      );
      expect(at(tuesday, prog()).kind, BlockPhaseKind.accumulating);
      expect(at(nextTue, accepted).kind, BlockPhaseKind.deload);
      expect(at(nextTue, accepted).tagNextAsDeload, isTrue);
      // And the home card does not re-propose or snooze it.
      expect(
        proposeEarlyDeload(
          program: accepted,
          phase: at(nextTue, accepted),
          exposures: es,
          sessionCount: 4,
          nowMs: nextTue,
          tzOffsetMs: 0,
        ).state,
        ProposalState.none,
      );
    });

    test('Program round-trips the field; old blobs parse as null', () {
      final p = acceptEarlyDeload(prog(), 12345);
      expect(Program.fromJson(p.toJson()).deloadAcceptedAtMs, 12345);
      expect(Program.fromJson(p.toJson()).encode(), p.encode());
      final old = prog().toJson();
      expect(old.containsKey('deload_accepted_at_ms'), isFalse);
      expect(Program.fromJson(old).deloadAcceptedAtMs, isNull);
      final bad = {...p.toJson(), 'deload_accepted_at_ms': 'x'};
      expect(
        () => Program.fromJson(bad),
        throwsA(isA<ProgramFormatException>()),
      );
    });

    test(
      'an acceptance from an older block is ignored; next block clears it',
      () {
        final sim = Sim();
        sim.train(0);
        final ph = blockPhase(
          sim.ordered,
          blockNo: 2,
          blockStartedMs: 100 * msPerDay,
          nowMs: 101 * msPerDay,
          deloadAcceptedAtMs: 50 * msPerDay,
        );
        expect(ph.kind, BlockPhaseKind.accumulating);
        final next = startNextBlock(
          acceptEarlyDeload(prog(), 5),
          rawStepAtEnd: 1,
          nowMs: 9,
          muscleIsLead: lead,
        );
        expect(next.deloadAcceptedAtMs, isNull);
      },
    );
  });

  group('trigger refinements', () {
    test('trigger 2 judges each type on its own latest Volume session', () {
      expect(
        kinds([
          x('a', 1, type: P, variant: V, volDown: 3),
          x('b', 2, type: U, variant: V),
        ]),
        [DeloadTriggerKind.volumeRepsDown],
      );
      expect(
        kinds([
          x('a', 1, type: P, variant: V, volDown: 3),
          x('b', 2, type: U, variant: V),
          x('c', 3, type: P, variant: V),
        ]),
        isEmpty,
      );
    });

    test('condo: below_range / calibration sessions fire no miss proposal', () {
      for (final tag in [LedgerTags.belowRange, LedgerTags.calibration]) {
        expect(
          kinds([
            x('a', 1, tags: [tag], missed: {'bench'}),
            x('b', 2, tags: [tag], missed: {'row'}),
          ]),
          isEmpty,
          reason: tag,
        );
      }
      // They do not eat the 4-session window either.
      expect(
        kinds([
          x('a', 1, missed: {'bench'}),
          x('b', 2, tags: [LedgerTags.belowRange]),
          x('c', 3, tags: [LedgerTags.belowRange]),
          x('d', 4, tags: [LedgerTags.belowRange]),
          x('e', 5, tags: [LedgerTags.belowRange]),
          x('f', 6, missed: {'row'}),
        ]),
        [DeloadTriggerKind.mainMisses],
      );
    });
  });

  group('gap: repeat the step restarts the step in progress', () {
    // Trains one session through the gap plan, as the app would.
    GapPlan sessionAt(Sim sim, int day) {
      final now = day * msPerDay + 3600000;
      final plan = planAfterGap(
        sim.ordered,
        blockNo: sim.blockNo,
        shownStep: sim.phase(now).shownStep,
        nowMs: now,
        tzOffsetMs: 0,
      );
      sim.train(
        now,
        step: plan.step,
        tags: [if (plan.tagRepeat) repeatStepTag],
      );
      return plan;
    }

    int sessionsAtStep(Sim sim, int step) =>
        sim.ordered.where((o) => o.entry.step == step).length;

    test('mid-cycle: 3 of 6 step-2 sessions, 6-day gap = 3 extra, no more', () {
      final sim = Sim();
      var day = 0;
      for (var i = 0; i < 9; i++) {
        sessionAt(sim, day);
        day += 2;
      }
      expect(sessionsAtStep(sim, 2), 3);
      expect(sim.phase(day * msPerDay).rawStep, 2);
      day += 6 - 2; // 6 days since the last session
      final plan = sessionAt(sim, day);
      expect(
        (plan.kind, plan.days, plan.step, plan.tagRepeat),
        (GapKind.repeatStep, 6, 2, true),
      );
      // The three earlier step-2 sessions are voided; the cycle counts on.
      final ph = sim.phase((day + 1) * msPerDay);
      expect((ph.rawStep, ph.shownStep), (2, 2));
      for (var i = 0; i < 5; i++) {
        day += 2;
        sessionAt(sim, day);
      }
      expect(sim.phase((day + 1) * msPerDay).rawStep, 3);
      // 3 voided + the 6 that count: at most one cycle's worth extra.
      expect(sessionsAtStep(sim, 2), 9);
    });

    test(
      'a gap right after a deload ends: no repeat, step 1 not stretched',
      () {
        final sim = Sim();
        var day = 0;
        for (var i = 0; i < 27; i++) {
          final ph = sim.phase(day * msPerDay);
          if (ph.kind == BlockPhaseKind.startNextBlock) break;
          sessionAt(sim, day);
          day += 2;
        }
        expect(sim.ordered.last.entry.isDeload, isTrue);
        final end = sim.phase((day + 1) * msPerDay);
        expect(end.kind, BlockPhaseKind.startNextBlock);
        // Next block, first session after a 7-day break: no repeat tag.
        final nextDay = day + 5; // 7 days after the last session
        final plan = planAfterGap(
          sim.ordered,
          blockNo: 2,
          shownStep: 1,
          nowMs: nextDay * msPerDay,
          tzOffsetMs: 0,
        );
        expect(
          (plan.kind, plan.tagRepeat, plan.step),
          (GapKind.repeatStep, false, 1),
        );
        // Same block, last session a deload: also no repeat.
        final same = planAfterGap(
          sim.ordered,
          blockNo: 1,
          shownStep: 4,
          nowMs: nextDay * msPerDay,
          tzOffsetMs: 0,
        );
        expect(same.tagRepeat, isFalse);
      },
    );

    test('two 7-day gaps in one block still reach step 4 before the cap', () {
      final sim = Sim();
      // 3 days a week: Mon/Wed/Fri. Skip the 4 days after the 7th and 13th
      // sessions so each gap is 7 days (both in the first session of a step).
      var day = 0;
      var n = 0;
      var tagged = 0;
      int? stepFourDay;
      const week = [0, 2, 4];
      var weekStart = 0;
      var wi = 0;
      while (day < 9 * 7) {
        final plan = sessionAt(sim, day);
        if (plan.tagRepeat) tagged++;
        n++;
        if (stepFourDay == null &&
            sim.phase((day + 1) * msPerDay).rawStep >= 4) {
          stepFourDay = day;
        }
        wi++;
        if (wi == week.length) {
          wi = 0;
          weekStart += 7;
        }
        day = weekStart + week[wi];
        if (n == 7 || n == 13) day += 4; // 7-day gap
      }
      expect(tagged, 2);
      expect(stepFourDay, isNotNull);
      expect(stepFourDay! < 9 * 7, isTrue);
      expect(sim.phase(stepFourDay * msPerDay).capReached, isFalse);
    });
  });
}

extension on Iterable<int> {
  int get sum => fold(0, (a, b) => a + b);
}
