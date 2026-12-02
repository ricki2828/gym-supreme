// F3: Session.editDoneSet / deleteDoneSet. One rev each, journal-safe (the
// result still round-trips the strict snapshot codec), edits count as typed,
// nothing carries to later sets.
import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

const t0 = 1795400000000;

PlannedItem item(String id, int sets, {LoadUnit unit = LoadUnit.ea}) =>
    PlannedItem(
      exerciseId: id,
      name: id.toUpperCase(),
      unit: unit,
      sets: [
        for (var i = 0; i < sets; i++) const PlannedSet(loadG: 20000, reps: 10),
      ],
      repLo: 8,
      repHi: 12,
      restS: 90,
      reason: '',
      primary: const ['chest'],
    );

SessionSnapshot start({Map<String, String> loadKinds = const {}}) =>
    Session.start(
      SessionPlan(
        gymId: 'g',
        typeId: 'push',
        muscles: const ['chest'],
        estimatedMinutes: 30,
        uncovered: const [],
        items: [item('a', 3), item('b', 1)],
      ),
      nowMs: t0,
      tzOffsetMin: 0,
      workoutUuid: 'u',
      loadKinds: loadKinds,
    );

SnapshotSet set(SessionSnapshot s, String id) =>
    [for (final e in s.exercises) ...e.sets].firstWhere((x) => x.setId == id);

SessionSnapshot done2() {
  var s = start(loadKinds: const {'a': 'dumbbell'});
  s = Session.done(s, 'u:0', nowMs: t0 + 60000); // one tap
  s = Session.done(s, 'u:1', nowMs: t0 + 200000); // one tap
  return s;
}

void main() {
  group('editDoneSet', () {
    test('changes reps and load in one rev; times and source stay', () {
      final s0 = done2();
      final before = set(s0, 'u:1');
      final s = Session.editDoneSet(s0, 'u:1', reps: 8, loadG: 22500);
      expect(s.rev, s0.rev + 1);
      final x = set(s, 'u:1');
      expect([x.reps, x.loadG], [8, 22500]);
      expect(x.state, SetState.done);
      expect(
        [x.startedAtMs, x.endedAtMs, x.offsetMs, x.source],
        [before.startedAtMs, before.endedAtMs, before.offsetMs, before.source],
      );
      expect(s.rest?.setId, s0.rest?.setId, reason: 'rest untouched');
    });

    test('an edit is never one-tap: completion typed, entry typed', () {
      final s0 = done2();
      expect(set(s0, 'u:1').completion, Completion.tapUnchanged);
      final s = Session.editDoneSet(s0, 'u:1', reps: 9);
      expect(set(s, 'u:1').completion, Completion.typed);
      expect(set(s, 'u:1').entry, SetEntry.typed);
      expect(set(s, 'u:0').completion, Completion.tapUnchanged);
    });

    test('a cold start stays a cold start', () {
      var s = Session.start(
        SessionPlan(
          gymId: 'g',
          typeId: 'push',
          muscles: const ['chest'],
          estimatedMinutes: 30,
          uncovered: const [],
          items: [
            const PlannedItem(
              exerciseId: 'c',
              name: 'C',
              unit: LoadUnit.kg,
              sets: [PlannedSet(loadG: null, reps: 10)],
              repLo: 8,
              repHi: 12,
              restS: 90,
              reason: '',
              primary: ['chest'],
            ),
          ],
        ),
        nowMs: t0,
        tzOffsetMin: 0,
        workoutUuid: 'u',
        loadKinds: const {'c': 'stack'},
      );
      s = Session.done(s, 'u:0', nowMs: t0 + 1000, loadG: 30000);
      expect(set(s, 'u:0').completion, Completion.coldStart);
      s = Session.editDoneSet(s, 'u:0', loadG: 32500);
      expect(set(s, 'u:0').completion, Completion.coldStart);
      expect(set(s, 'u:0').loadG, 32500);
    });

    test('carries to later pending sets that held the old value', () {
      var s = Session.done(
        start(loadKinds: const {'a': 'dumbbell'}),
        'u:0',
        nowMs: t0 + 60000,
        loadG: 25000, // a typo; carries to u:1, u:2 on Done
      );
      expect(set(s, 'u:1').targetLoadG, 25000);
      final s2 = Session.editDoneSet(s, 'u:0', loadG: 22500);
      expect(set(s2, 'u:1').targetLoadG, 22500, reason: 'typo fixed ahead');
      expect(set(s2, 'u:2').targetLoadG, 22500);
      expect(set(s2, 'u:1').planLoadG, set(s, 'u:1').planLoadG, reason: 'plan');
      expect(s2.rev, s.rev + 1, reason: 'still one rev');
    });

    test('sets he stepped himself and done sets are left alone', () {
      var s = Session.done(
        start(loadKinds: const {'a': 'dumbbell'}),
        'u:0',
        nowMs: t0 + 60000,
        loadG: 25000,
      );
      s = Session.retarget(s, 'u:2', loadG: 30000); // his own step
      s = Session.done(s, 'u:1', nowMs: t0 + 150000); // logged at 25
      final s2 = Session.editDoneSet(s, 'u:0', loadG: 22500);
      expect(set(s2, 'u:1').loadG, 25000, reason: 'a done set is a fact');
      expect(set(s2, 'u:2').targetLoadG, 30000, reason: 'his own step');
    });

    test('no-ops return the same snapshot', () {
      final s = done2();
      expect(identical(Session.editDoneSet(s, 'u:1'), s), isTrue);
      expect(identical(Session.editDoneSet(s, 'u:1', reps: 10), s), isTrue);
      expect(identical(Session.editDoneSet(s, 'u:2', reps: 5), s), isTrue);
      expect(identical(Session.editDoneSet(s, 'nope', reps: 5), s), isTrue);
      final f = Session.finish(s, nowMs: t0 + 300000);
      expect(identical(Session.editDoneSet(f, 'u:1', reps: 5), f), isTrue);
    });

    test('skipped and timed sets are not editable', () {
      var s = Session.skip(start(), 'u:0', nowMs: t0 + 10);
      expect(identical(Session.editDoneSet(s, 'u:0', reps: 5), s), isTrue);
    });

    test('bad values throw', () {
      final s = done2();
      expect(() => Session.editDoneSet(s, 'u:1', reps: 0), throwsArgumentError);
      expect(
        () => Session.editDoneSet(s, 'u:1', loadG: -1),
        throwsArgumentError,
      );
      expect(
        () => Session.editDoneSet(s, 'u:1', loadG: null),
        throwsArgumentError,
        reason: 'a dumbbell lift needs a load',
      );
    });

    test('the result still round-trips the strict snapshot codec', () {
      final s = Session.editDoneSet(done2(), 'u:1', reps: 8, loadG: 22500);
      expect(SessionSnapshot.decode(s.encode()).encode(), s.encode());
    });

    test('undo of an edited set still works and reverses its carry', () {
      final s = Session.editDoneSet(done2(), 'u:1', loadG: 30000);
      final u = Session.undo(s, 'u:1');
      expect(set(u, 'u:1').state, SetState.pending);
      expect(set(s, 'u:2').targetLoadG, 30000, reason: 'the edit carried');
      expect(set(u, 'u:2').targetLoadG, 20000, reason: 'undo gives it back');
    });
  });

  group('deleteDoneSet', () {
    test('removes it, closes the ordinals, ends its rest, one rev', () {
      final s0 = done2();
      expect(s0.rest?.setId, 'u:1');
      final s = Session.deleteDoneSet(s0, 'u:0', nowMs: t0 + 300000);
      expect(s.rev, s0.rev + 1);
      expect(s.exercises[0].sets.map((x) => x.setId), ['u:1', 'u:2']);
      expect(s.exercises[0].sets.map((x) => x.setOrdinal), [1, 2]);
      expect(s.rest?.setId, 'u:1', reason: 'its rest is another set\'s');
      final t = Session.deleteDoneSet(s0, 'u:1', nowMs: t0 + 300000);
      expect(t.rest, isNull, reason: 'the deleted set owned the rest');
      expect(t.setReadyAtMs, t0 + 300000, reason: 'ready now, as after skip');
    });

    test('no-ops: pending, unknown, finished, a lift\'s only set', () {
      final s = done2();
      expect(identical(Session.deleteDoneSet(s, 'u:2', nowMs: t0), s), isTrue);
      expect(identical(Session.deleteDoneSet(s, 'x', nowMs: t0), s), isTrue);
      var one = Session.done(s, 'u:2', nowMs: t0 + 300000);
      one = Session.done(one, 'u:3', nowMs: t0 + 400000);
      expect(
        identical(Session.deleteDoneSet(one, 'u:3', nowMs: t0), one),
        isTrue,
      );
      final f = Session.finish(s, nowMs: t0 + 300000);
      expect(identical(Session.deleteDoneSet(f, 'u:0', nowMs: t0), f), isTrue);
    });

    test('the result round-trips the strict codec', () {
      final s = Session.deleteDoneSet(done2(), 'u:0', nowMs: t0 + 300000);
      expect(SessionSnapshot.decode(s.encode()).encode(), s.encode());
    });
  });
}
