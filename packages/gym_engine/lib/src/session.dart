/// Cut-1 live-session transitions (t3x ruling (a), 23-Nov): pure functions
/// from one [SessionSnapshot] to the next. The UI calls these, then sends the
/// whole result to Kotlin with `submitSnapshot(json, baseRev)`. Kotlin is the
/// rev authority and sole journal writer; these functions bump `rev` by one so
/// the result can be submitted with `baseRev = before.rev`.
///
/// Every transition is a no-op (returns the input unchanged, same rev) when it
/// does not apply: unknown set id, a set already logged, a finished session.
/// Callers can compare `rev` to see whether anything changed.
library;

import 'dart:math';

import 'api.dart';
import 'model.dart';
import 'snapshot.dart';

/// Random UUID v4 (Random.secure).
String uuidV4([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

class Session {
  const Session._();

  /// A new session from a plan. Rev 0. Set ids are `<uuid>:<n>`.
  static SessionSnapshot start(
    SessionPlan plan, {
    required int nowMs,
    required int tzOffsetMin,
    String appVersion = '',
    Map<String, String> loadKinds = const {},
    String? workoutUuid,
    Random? random,
  }) {
    final uuid = workoutUuid ?? uuidV4(random);
    var n = 0;
    final snap = SessionSnapshot(
      workoutUuid: uuid,
      rev: 0,
      appVersion: appVersion,
      gymId: plan.gymId,
      typeId: plan.typeId,
      muscles: plan.muscles,
      startedAtMs: nowMs,
      tzOffsetMin: tzOffsetMin,
      setReadyAtMs: nowMs,
      exercises: [
        for (final item in plan.items)
          SnapshotExercise(
            exerciseId: item.exerciseId,
            name: item.name,
            loadKind: loadKinds[item.exerciseId] ?? _unitKind(item.unit),
            restS: item.restS,
            repLo: item.repLo,
            repHi: item.repHi,
            sets: [
              for (var i = 0; i < item.sets.length; i++)
                SnapshotSet(
                  setId: '$uuid:${n++}',
                  setOrdinal: i + 1,
                  kind: item.unit == LoadUnit.timed
                      ? SetKind.timed
                      : SetKind.reps,
                  // A starting weight is not an engine suggestion (S1).
                  planLoadG: item.loadFromStartingWeight
                      ? null
                      : item.sets[i].loadG,
                  planReps: item.sets[i].reps,
                  targetLoadG: item.sets[i].loadG,
                  targetReps: item.sets[i].reps,
                ),
            ],
          ),
      ],
    );
    return snap.copyWith(nextSetN: n);
  }

  /// Logs a set. Values default to the targets. A Done while paused resumes
  /// first, so that set is logged as starting at the Done (zero length):
  /// paused time is never set time. Starts the exercise's rest
  /// unless nothing is left to do. [completion] defaults to (judged against
  /// what was shown, t5t 0.2): `cold_start` when a loaded exercise had no
  /// planned load and no earlier logged set of the lift had one;
  /// `tap_unchanged` when each value equals the PLAN or the value carried
  /// from the lift's last logged set (a +/- on this set alone is not), or
  /// the Done came from the lock screen (R3); else `adjusted`. Known edge: a
  /// +/- on this set that lands exactly on the last logged value counts as
  /// shown. [via] marks a voice-logged set (optional key `via`); it never
  /// changes the completion (a spoken value is not `typed`).
  static SessionSnapshot done(
    SessionSnapshot s,
    String setId, {
    required int nowMs,
    Object? loadG = _keep,
    Object? reps = _keep,
    Completion? completion,
    SetSource source = SetSource.app,
    SetVia? via,
  }) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final ex = s.exercises[at.e];
    final set = ex.sets[at.s];
    if (set.state != SetState.pending) return s;

    final live = s.state == SessionState.paused ? _resumed(s, nowMs) : s;
    // Omitted = the target; an explicit null logs no load (e.g. no added
    // weight on a bodyweight move).
    final load = identical(loadG, _keep) ? set.targetLoadG : loadG as int?;
    final r = identical(reps, _keep) ? set.targetReps : reps as int?;
    final loaded = const {'dumbbell', 'stack', 'barbell'}.contains(ex.loadKind);
    // Judged against what was SHOWN (t5t, 0.2): the plan, or the value
    // carried forward from the lift's last logged set (see _carryForward).
    final prev = _lastLogged(ex, at.s);
    final loadShown =
        load == set.planLoadG || (prev != null && load == prev.loadG);
    final repsShown = r == set.planReps || (prev != null && r == prev.reps);
    final how =
        completion ??
        ((loaded && set.planLoadG == null && !_anyLoggedLoad(ex, at.s))
            ? Completion.coldStart
            : source == SetSource.lockscreen
            // A set he typed on the number pad stays `typed` when the lock
            // screen logs it (the one-tap rate measures engine suggestions
            // only; a first-time set stays cold_start, above).
            ? (set.entry == SetEntry.typed
                  ? Completion.typed
                  : Completion.tapUnchanged)
            : (loadShown && repsShown)
            ? Completion.tapUnchanged
            : Completion.adjusted);
    final started = _setStart(live, nowMs);
    final logged = set.copyWith(
      state: SetState.done,
      loadG: load,
      reps: r,
      completion: how,
      source: source,
      via: via,
      startedAtMs: started,
      endedAtMs: nowMs,
      offsetMs: nowMs - live.startedAtMs - live.pausedTotalMs,
    );
    var next = _carryForward(
      _replaceSet(live, at.e, at.s, logged),
      at.e,
      at.s,
      fromLoadG: set.targetLoadG,
      toLoadG: load,
      fromReps: set.targetReps,
      toReps: r,
    );
    final restMs = ex.restS * 1000;
    final more = next.current != null;
    next = next.copyWith(
      rev: s.rev + 1,
      rest: more && restMs > 0
          ? Rest(setId: setId, endsAtWallMs: nowMs + restMs, durationMs: restMs)
          : null,
      setReadyAtMs: nowMs + (more ? restMs : 0),
    );
    return next;
  }

  /// Puts a logged set back to pending (undo). Clears a rest it started.
  static SessionSnapshot undo(SessionSnapshot s, String setId) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final set = s.exercises[at.e].sets[at.s];
    if (set.state == SetState.pending) return s;
    final back = SnapshotSet(
      setId: set.setId,
      setOrdinal: set.setOrdinal,
      kind: set.kind,
      planLoadG: set.planLoadG,
      planReps: set.planReps,
      targetLoadG: set.targetLoadG,
      targetReps: set.targetReps,
      // The timer definition survives; run state and results do not, so a
      // redo starts clean (cut 2 re-arms it).
      block: _definitionOnly(set.block),
    );
    final next = _uncarry(_replaceSet(s, at.e, at.s, back), at.e, at.s, set);
    final clears = s.rest?.setId == setId;
    // Restore readiness when this set was the last thing logged: it owns the
    // running rest, or nothing is running and no done set ended after it.
    var latest = true;
    for (final e in s.exercises) {
      for (final x in e.sets) {
        if (x.state == SetState.done &&
            x.setId != setId &&
            (x.endedAtMs ?? 0) > (set.endedAtMs ?? 0)) {
          latest = false;
        }
      }
    }
    // ...but not across a pause (paused time is never set time). The set's
    // offset recorded the paused total at its end; a pause since changed it.
    final pausedAtEnd =
        (set.endedAtMs ?? 0) - s.startedAtMs - (set.offsetMs ?? 0);
    final resumedSince = set.offsetMs != null && s.pausedTotalMs != pausedAtEnd;
    final restore = clears || (s.rest == null && latest && !resumedSince);
    return next.copyWith(
      rev: s.rev + 1,
      rest: clears ? null : s.rest,
      // The undone set is ready again from when it first started.
      setReadyAtMs: restore
          ? (set.startedAtMs ?? s.setReadyAtMs)
          : s.setReadyAtMs,
    );
  }

  /// Generic hook for features layered on the session (cut-2 timers): maps
  /// one set through [f] and bumps rev. No-op if finished, the set is
  /// missing, or [f] returns the same object. [f] must keep `set_id`; the
  /// result must still satisfy the contract (strict decode).
  static SessionSnapshot replaceSet(
    SessionSnapshot s,
    String setId,
    SnapshotSet Function(SnapshotSet) f,
  ) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final old = s.exercises[at.e].sets[at.s];
    final next = f(old);
    if (identical(next, old)) return s;
    if (next.setId != setId) {
      throw ArgumentError('replaceSet must keep set_id $setId');
    }
    return _replaceSet(s, at.e, at.s, next).copyWith(rev: s.rev + 1);
  }

  /// F3: fixes a DONE set's reps and/or load while the session runs. One rev.
  /// The set stays where it is and keeps its times, source and rest; it is
  /// marked as a hand edit: `completion: typed` and `entry: typed`, so the
  /// one-tap rate never counts it. A first-time set stays `cold_start` (the
  /// edit does not change that it had nothing to start from).
  ///
  /// Carry-forward runs as it does for Done: later PENDING sets of the lift,
  /// planned like this one and still holding the value it logged, take the
  /// corrected value (so a typo does not leak into the sets still to do). Sets
  /// he stepped himself, a planned pyramid, and DONE sets are left alone: a
  /// later done set is a fact he logged.
  ///
  /// No-op for a finished session, an unknown, pending, skipped or timed set,
  /// or when nothing changes. Throws [ArgumentError] for reps < 1, a negative
  /// load, or no load on a loaded lift (the post-workout editor's rules).
  static SessionSnapshot editDoneSet(
    SessionSnapshot s,
    String setId, {
    Object? loadG = _keep,
    Object? reps = _keep,
  }) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final ex = s.exercises[at.e];
    final set = ex.sets[at.s];
    if (set.state != SetState.done || set.kind != SetKind.reps) return s;
    final load = identical(loadG, _keep) ? set.loadG : loadG as int?;
    final r = identical(reps, _keep) ? set.reps : reps as int?;
    if (load == set.loadG && r == set.reps) return s;
    if (r == null || r < 1) throw ArgumentError('reps must be >= 1, got $r');
    if (load != null && load < 0) {
      throw ArgumentError('load must be >= 0, got $load');
    }
    final loaded = const {'dumbbell', 'stack', 'barbell'}.contains(ex.loadKind);
    if (loaded && (load == null || load == 0)) {
      throw ArgumentError('a loaded lift needs a load > 0, got $load');
    }
    final edited = _replaceSet(
      s,
      at.e,
      at.s,
      set.copyWith(
        loadG: load,
        reps: r,
        completion: set.completion == Completion.coldStart
            ? Completion.coldStart
            : Completion.typed,
        entry: SetEntry.typed,
      ),
    );
    return _carryForward(
      edited,
      at.e,
      at.s,
      fromLoadG: set.loadG,
      toLoadG: load,
      fromReps: set.reps,
      toReps: r,
    ).copyWith(rev: s.rev + 1);
  }

  /// F3: removes a DONE set from the session (a set logged by mistake). One
  /// rev; ordinals of that lift's later sets close up and a rest that set was
  /// running ends (the next set is then ready at [nowMs], as after Skip rest).
  /// No-op for a finished session, an unknown or not-done set, or a lift's
  /// only set (remove the lift instead). Later targets are left alone.
  static SessionSnapshot deleteDoneSet(
    SessionSnapshot s,
    String setId, {
    required int nowMs,
  }) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final ex = s.exercises[at.e];
    if (ex.sets[at.s].state != SetState.done || ex.sets.length < 2) return s;
    final sets = [...ex.sets]..removeAt(at.s);
    final owned = s.rest?.setId == setId;
    final endedAt = ex.sets[at.s].endedAtMs;
    return _replaceExercise(s, at.e, ex.withSets(_renumber(sets))).copyWith(
      rev: s.rev + 1,
      // Its time must not read as rest for the next set (insights).
      removedAtMs: endedAt == null ? null : [...s.removedAtMs, endedAt],
      rest: owned ? null : s.rest,
      setReadyAtMs: owned ? nowMs : s.setReadyAtMs,
    );
  }

  /// Marks a pending set skipped. Kept for history; no volume.
  static SessionSnapshot skip(
    SessionSnapshot s,
    String setId, {
    required int nowMs,
  }) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final set = s.exercises[at.e].sets[at.s];
    if (set.state != SetState.pending) return s;
    final next = _replaceSet(
      s,
      at.e,
      at.s,
      set.copyWith(state: SetState.skipped, endedAtMs: nowMs),
    );
    return next.copyWith(
      rev: s.rev + 1,
      rest: next.current == null ? null : s.rest,
      setReadyAtMs: s.rest == null ? nowMs : s.setReadyAtMs,
    );
  }

  /// Changes what Done (and a lock-screen Done) will log for a pending set.
  /// The plan values stay. A +/- on this set and then Done is `adjusted`
  /// (B4). A changed value also carries forward to the lift's later pending
  /// sets ([_carryForward]); Done on those is judged against the carried
  /// value (see [done]). No-op when nothing changes. [typed] marks the set
  /// `entry: typed` (a value typed on the number pad) so Done logs `typed`
  /// even after a restart; undo clears it.
  static SessionSnapshot retarget(
    SessionSnapshot s,
    String setId, {
    Object? loadG = _keep,
    Object? reps = _keep,
    bool typed = false,
  }) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final set = s.exercises[at.e].sets[at.s];
    if (set.state != SetState.pending) return s;
    final load = identical(loadG, _keep) ? set.targetLoadG : loadG as int?;
    final r = identical(reps, _keep) ? set.targetReps : reps as int?;
    if (load == set.targetLoadG && r == set.targetReps) return s;
    return _carryForward(
      _replaceSet(
        s,
        at.e,
        at.s,
        // [typed]: he typed the value (number pad), so the set remembers it
        // in the snapshot; +/- keeps whatever is there.
        set.copyWith(
          targetLoadG: load,
          targetReps: r,
          entry: typed ? SetEntry.typed : set.entry,
        ),
      ),
      at.e,
      at.s,
      fromLoadG: set.targetLoadG,
      toLoadG: load,
      fromReps: set.targetReps,
      toReps: r,
    ).copyWith(rev: s.rev + 1);
  }

  /// Coach re-plan (programs P2, plan 2.2): sets plan AND target of every
  /// listed set that is still pending, in ONE rev, so a Done after it (app or
  /// lock screen) logs the new numbers as `tap_unchanged`. Never touches a
  /// done or skipped set, never carries forward, and leaves a set he typed a
  /// value for (`entry: typed`) as he typed it. Unknown ids are ignored. No-op
  /// (same snapshot, same rev) when nothing changes.
  static SessionSnapshot replan(
    SessionSnapshot s,
    Map<String, ({int? loadG, int reps})> plan,
  ) {
    if (s.finished || plan.isEmpty) return s;
    var changed = false;
    final exercises = [
      for (final ex in s.exercises)
        () {
          var exChanged = false;
          final sets = [
            for (final x in ex.sets)
              () {
                final p = plan[x.setId];
                if (p == null ||
                    x.state != SetState.pending ||
                    x.kind == SetKind.timed ||
                    x.entry == SetEntry.typed) {
                  return x;
                }
                if (x.planLoadG == p.loadG &&
                    x.targetLoadG == p.loadG &&
                    x.planReps == p.reps &&
                    x.targetReps == p.reps) {
                  return x;
                }
                exChanged = true;
                return SnapshotSet(
                  setId: x.setId,
                  setOrdinal: x.setOrdinal,
                  kind: x.kind,
                  planLoadG: p.loadG,
                  planReps: p.reps,
                  targetLoadG: p.loadG,
                  targetReps: p.reps,
                  block: x.block,
                  entry: x.entry,
                );
              }(),
          ];
          if (!exChanged) return ex;
          changed = true;
          return ex.withSets(sets);
        }(),
    ];
    return changed ? s.copyWith(rev: s.rev + 1, exercises: exercises) : s;
  }

  /// Adds a set to an exercise, copying the last set's targets.
  static SessionSnapshot addSet(SessionSnapshot s, int exerciseIndex) {
    if (s.finished ||
        exerciseIndex < 0 ||
        exerciseIndex >= s.exercises.length) {
      return s;
    }
    final ex = s.exercises[exerciseIndex];
    final last = ex.sets.isEmpty ? null : ex.sets.last;
    final added = SnapshotSet(
      setId: '${s.workoutUuid}:${_nextSetNumber(s)}',
      setOrdinal: ex.sets.length + 1,
      kind: last?.kind ?? SetKind.reps,
      // Nothing logged on a set with no engine load (a cold start, or a
      // starting weight, S1): the added set has none either.
      planLoadG:
          last?.loadG ??
          (last != null && last.planLoadG == null ? null : last?.targetLoadG),
      planReps: last?.reps ?? last?.targetReps,
      targetLoadG: last?.loadG ?? last?.targetLoadG,
      targetReps: last?.reps ?? last?.targetReps,
    );
    return _replaceExercise(
      s,
      exerciseIndex,
      ex.withSets([...ex.sets, added]),
    ).copyWith(rev: s.rev + 1, nextSetN: _nextSetNumber(s) + 1);
  }

  /// Removes a pending set; ordinals of later sets close up.
  static SessionSnapshot removeSet(SessionSnapshot s, String setId) {
    if (s.finished) return s;
    final at = _find(s, setId);
    if (at == null) return s;
    final ex = s.exercises[at.e];
    if (ex.sets[at.s].state != SetState.pending) return s;
    final sets = [...ex.sets]..removeAt(at.s);
    return _replaceExercise(
      s,
      at.e,
      ex.withSets(_renumber(sets)),
    ).copyWith(rev: s.rev + 1);
  }

  /// Drag to reorder exercises (item 4).
  static SessionSnapshot reorder(SessionSnapshot s, int from, int to) {
    final n = s.exercises.length;
    if (s.finished ||
        from < 0 ||
        from >= n ||
        to < 0 ||
        to >= n ||
        from == to) {
      return s;
    }
    final list = [...s.exercises];
    final moved = list.removeAt(from);
    list.insert(to, moved);
    return s.copyWith(rev: s.rev + 1, exercises: list);
  }

  /// Adds an exercise at the end (or [at]).
  static SessionSnapshot addExercise(
    SessionSnapshot s,
    PlannedItem item, {
    int? at,
    String? loadKind,
  }) {
    if (s.finished) return s;
    var n = _nextSetNumber(s);
    final ex = SnapshotExercise(
      exerciseId: item.exerciseId,
      name: item.name,
      loadKind: loadKind ?? _unitKind(item.unit),
      restS: item.restS,
      repLo: item.repLo,
      repHi: item.repHi,
      sets: [
        for (var i = 0; i < item.sets.length; i++)
          SnapshotSet(
            setId: '${s.workoutUuid}:${n++}',
            setOrdinal: i + 1,
            kind: item.unit == LoadUnit.timed ? SetKind.timed : SetKind.reps,
            planLoadG: item.loadFromStartingWeight ? null : item.sets[i].loadG,
            planReps: item.sets[i].reps,
            targetLoadG: item.sets[i].loadG,
            targetReps: item.sets[i].reps,
          ),
      ],
    );
    final list = [...s.exercises];
    list.insert((at ?? list.length).clamp(0, list.length), ex);
    return s.copyWith(rev: s.rev + 1, exercises: list, nextSetN: n);
  }

  /// Rest-screen planner (F2): [item] becomes the exercise done next: right
  /// after the current one (the first with a set pending) finishes, or, when
  /// nothing of the current exercise is logged yet (the rest between
  /// exercises), in front of it, so it IS the next set. With nothing
  /// pending it is simply appended and becomes current. One rev, like every
  /// transition: never chain this with another (Kotlin takes rev + 1 only).
  /// A lift that still has sets to do is left alone (same snapshot): move
  /// it with [reorder] instead. A lift already DONE in this session gets its
  /// planned sets appended to that same block, ordinals continuing, and the
  /// block moves up next: one exercise_id never has two blocks, so set
  /// ordinals stay unique and last time / ghosts read it as one lift.
  static SessionSnapshot insertNext(
    SessionSnapshot s,
    PlannedItem item, {
    String? loadKind,
  }) => _plan(s, item, loadKind, next: true);

  /// Rest-screen planner (F2): [item] goes to the end of the queue. One rev.
  /// A lift that still has sets to do is left alone (same snapshot); one
  /// already done is extended and moved to the end, as in [insertNext].
  static SessionSnapshot queueEnd(
    SessionSnapshot s,
    PlannedItem item, {
    String? loadKind,
  }) => _plan(s, item, loadKind, next: false);

  static SessionSnapshot _plan(
    SessionSnapshot s,
    PlannedItem item,
    String? loadKind, {
    required bool next,
  }) {
    if (s.finished || _hasPending(s, item.exerciseId)) return s;
    final cur = s.current;
    // "Next" is in front of the current exercise when nothing of it is logged
    // (the rest between exercises: it is only the default pick, and a block
    // in progress never moves); else right after it.
    final front =
        cur != null &&
        !s.exercises[cur.exercise].anyLogged &&
        s.currentSet?.block == null;
    final have = s.exercises.lastIndexWhere(
      (e) => e.exerciseId == item.exerciseId,
    );
    if (have < 0) {
      return addExercise(
        s,
        item,
        at: !next || cur == null
            ? null
            : (front ? cur.exercise : cur.exercise + 1),
        loadKind: loadKind,
      );
    }
    // Done earlier this session: more sets on the same block.
    final ex = s.exercises[have];
    var n = _nextSetNumber(s);
    final more = [
      for (var i = 0; i < item.sets.length; i++)
        SnapshotSet(
          setId: '${s.workoutUuid}:${n++}',
          setOrdinal: ex.sets.length + i + 1,
          kind: item.unit == LoadUnit.timed ? SetKind.timed : SetKind.reps,
          planLoadG: item.loadFromStartingWeight ? null : item.sets[i].loadG,
          planReps: item.sets[i].reps,
          targetLoadG: item.sets[i].loadG,
          targetReps: item.sets[i].reps,
        ),
    ];
    final list = [...s.exercises]..removeAt(have);
    var at = list.length;
    if (next && cur != null) {
      // The current exercise's place once the block is lifted out.
      at = (cur.exercise - (have < cur.exercise ? 1 : 0)) + (front ? 0 : 1);
    }
    list.insert(at.clamp(0, list.length), ex.withSets([...ex.sets, ...more]));
    return s.copyWith(rev: s.rev + 1, exercises: list, nextSetN: n);
  }

  static bool _hasPending(SessionSnapshot s, String exerciseId) =>
      s.exercises.any(
        (e) =>
            e.exerciseId == exerciseId &&
            e.sets.any((x) => x.state == SetState.pending),
      );

  /// Swaps an exercise that has nothing logged yet for another.
  static SessionSnapshot swap(
    SessionSnapshot s,
    int index,
    PlannedItem item, {
    String? loadKind,
  }) {
    if (s.finished || index < 0 || index >= s.exercises.length) return s;
    if (s.exercises[index].anyLogged) return s;
    final removed = [...s.exercises]..removeAt(index);
    return addExercise(
      s.copyWith(exercises: removed, swaps: s.swaps + 1),
      item,
      at: index,
      loadKind: loadKind,
    );
  }

  /// Removes an exercise with nothing logged. Clears any running rest if
  /// nothing remains pending.
  static SessionSnapshot removeExercise(SessionSnapshot s, int index) {
    if (s.finished || index < 0 || index >= s.exercises.length) return s;
    if (s.exercises[index].anyLogged) return s;
    final next = s.copyWith(
      rev: s.rev + 1,
      exercises: [...s.exercises]..removeAt(index),
    );
    return next.current == null ? next.copyWith(rest: null) : next;
  }

  static SessionSnapshot skipRest(SessionSnapshot s, {required int nowMs}) =>
      (s.finished || s.rest == null)
      ? s
      : s.copyWith(rev: s.rev + 1, rest: null, setReadyAtMs: nowMs);

  /// Changes the planned rest after exercise [exerciseIndex]'s sets (what the
  /// set screen's "THEN REST" -15/+15 edit), clamped to 0..600 s. One rev. A
  /// rest already running is left alone; the next Done uses the new value.
  /// No-op (same snapshot) when nothing changes.
  static SessionSnapshot setExerciseRest(
    SessionSnapshot s,
    int exerciseIndex,
    int restS,
  ) {
    if (s.finished ||
        exerciseIndex < 0 ||
        exerciseIndex >= s.exercises.length) {
      return s;
    }
    final ex = s.exercises[exerciseIndex];
    final v = restS.clamp(0, 600);
    if (v == ex.restS) return s;
    return _replaceExercise(
      s,
      exerciseIndex,
      ex.withRestS(v),
    ).copyWith(rev: s.rev + 1);
  }

  /// Changes the running rest's end, e.g. +30 s. A cut that reaches now clears
  /// the rest. A rest that has
  /// already ended is left alone: re-arming it would fire a fresh alert (new
  /// end, new id) straight away for a rest he already heard end.
  static SessionSnapshot extendRest(
    SessionSnapshot s,
    int deltaMs, {
    required int nowMs,
  }) {
    final r = s.rest;
    if (s.finished || r == null || r.endsAtWallMs <= nowMs) return s;
    // Shortened to (or past) now: the rest is over, so clear it as Skip does
    // instead of keeping a rest that ends this instant and re-fires an alert.
    if (r.endsAtWallMs + deltaMs <= nowMs) {
      return s.copyWith(rev: s.rev + 1, rest: null, setReadyAtMs: nowMs);
    }
    final end = r.endsAtWallMs + deltaMs;
    return s.copyWith(
      rev: s.rev + 1,
      rest: Rest(
        setId: r.setId,
        endsAtWallMs: end,
        durationMs: max(0, r.durationMs + (end - r.endsAtWallMs)),
      ),
      setReadyAtMs: end,
    );
  }

  /// Pause clears the rest (the service stops; plan ruling 5).
  static SessionSnapshot pause(SessionSnapshot s, {required int nowMs}) {
    if (s.finished || s.state == SessionState.paused) return s;
    return s.copyWith(
      rev: s.rev + 1,
      state: SessionState.paused,
      pausedAtMs: nowMs,
      rest: null,
    );
  }

  static SessionSnapshot resume(SessionSnapshot s, {required int nowMs}) {
    if (s.finished || s.state != SessionState.paused) return s;
    return _resumed(s, nowMs).copyWith(rev: s.rev + 1);
  }

  /// Ends the workout. Pending sets stay pending (dropped when stored).
  static SessionSnapshot finish(SessionSnapshot s, {required int nowMs}) {
    if (s.finished) return s;
    final live = s.state == SessionState.paused ? _resumed(s, nowMs) : s;
    return live.copyWith(
      rev: s.rev + 1,
      finished: true,
      endedAtMs: nowMs,
      rest: null,
    );
  }
}

const Object _keep = Object();

/// Block keys that define a timer: the "Definition" bullet of the `block`
/// section in contracts/session_snapshot.md. Keep in step when the contract
/// gains a definition key, or undo strips it (contract_fixtures_test checks).
const Set<String> blockDefinitionKeys = {
  'type',
  'work_ms',
  'rest_ms',
  'rounds',
  'cap_ms',
  'lead_in_ms',
  'warn_ms',
};

Map<String, Object?>? _definitionOnly(Map<String, Object?>? block) {
  if (block == null) return null;
  return {
    for (final e in block.entries)
      if (blockDefinitionKeys.contains(e.key) || e.key == 'run') e.key: e.value,
    if (block.containsKey('started_at_wall_ms')) 'started_at_wall_ms': null,
    if (block.containsKey('elapsed_before_ms')) 'elapsed_before_ms': 0,
    if (block.containsKey('cues')) 'cues': const <Object?>[],
  };
}

String _unitKind(LoadUnit u) => switch (u) {
  LoadUnit.kg => 'stack',
  LoadUnit.ea => 'dumbbell',
  LoadUnit.bodyweight => 'bodyweight',
  LoadUnit.timed => 'timed',
};

SessionSnapshot _resumed(SessionSnapshot s, int nowMs) {
  final at = s.pausedAtMs;
  if (s.state != SessionState.paused || at == null) return s;
  return s.copyWith(
    state: SessionState.active,
    pausedAtMs: null,
    pausedTotalMs: s.pausedTotalMs + max(0, nowMs - at),
    setReadyAtMs: nowMs,
  );
}

/// A set starts when it became ready (session start, rest end, skipped
/// rest, resume), capped at now. Lines without `set_ready_at_ms` fall back to
/// the latest done set's end.
int _setStart(SessionSnapshot s, int nowMs) {
  var ready = s.setReadyAtMs;
  if (ready == null) {
    ready = s.startedAtMs;
    for (final e in s.exercises) {
      for (final x in e.sets) {
        final end = x.endedAtMs;
        if (x.state == SetState.done && end != null && end > ready!) {
          ready = end;
        }
      }
    }
  }
  return min(ready!, nowMs);
}

({int e, int s})? _find(SessionSnapshot snap, String setId) {
  for (var e = 0; e < snap.exercises.length; e++) {
    final sets = snap.exercises[e].sets;
    for (var i = 0; i < sets.length; i++) {
      if (sets[i].setId == setId) return (e: e, s: i);
    }
  }
  return null;
}

int _nextSetNumber(SessionSnapshot s) {
  if (s.nextSetN != null) return s.nextSetN!;
  var n = 0;
  final prefix = '${s.workoutUuid}:';
  for (final e in s.exercises) {
    for (final x in e.sets) {
      if (x.setId.startsWith(prefix)) {
        final k = int.tryParse(x.setId.substring(prefix.length));
        if (k != null && k >= n) n = k + 1;
      }
    }
  }
  return n;
}

List<SnapshotSet> _renumber(List<SnapshotSet> sets) => [
  for (var i = 0; i < sets.length; i++) sets[i].copyWith(setOrdinal: i + 1),
];

SessionSnapshot _replaceExercise(
  SessionSnapshot s,
  int e,
  SnapshotExercise ex,
) => s.copyWith(exercises: [...s.exercises]..[e] = ex);

/// Whether any earlier done set of the same kind in [ex] logged a load.
bool _anyLoggedLoad(SnapshotExercise ex, int i) {
  final kind = ex.sets[i].kind;
  for (var k = 0; k < i; k++) {
    final x = ex.sets[k];
    if (x.kind == kind && x.state == SetState.done && x.loadG != null) {
      return true;
    }
  }
  return false;
}

/// The closest earlier done set of the same kind in [ex] before index [i].
SnapshotSet? _lastLogged(SnapshotExercise ex, int i) {
  final kind = ex.sets[i].kind;
  for (var k = i - 1; k >= 0; k--) {
    final x = ex.sets[k];
    if (x.kind == kind && x.state == SetState.done) return x;
  }
  return null;
}

/// Carry-forward (0.2, P1-1): when set [i] of exercise [e] moves from one
/// load (or reps) to another, every LATER pending set of the same kind that
/// was planned the same as set [i] and whose target still equals the old
/// value takes the new one. Sets the lifter changed on their own, a planned
/// pyramid (different plans, even when +/- steps through their values),
/// timed sets and a cleared (null) value are left alone. Plan values never
/// change. Each field carries independently. A set made by addSet copies
/// the last set's target as its plan, so it may stop following.
SessionSnapshot _carryForward(
  SessionSnapshot s,
  int e,
  int i, {
  required int? fromLoadG,
  required int? toLoadG,
  required int? fromReps,
  required int? toReps,
}) {
  // A cleared value (null) never carries: it would wipe the next sets.
  final loadMoved = toLoadG != null && fromLoadG != toLoadG;
  final repsMoved = toReps != null && fromReps != toReps;
  if (!loadMoved && !repsMoved) return s;
  final ex = s.exercises[e];
  final edited = ex.sets[i];
  final kind = edited.kind;
  if (kind == SetKind.timed) return s;
  var changed = false;
  final sets = [
    for (var k = 0; k < ex.sets.length; k++)
      if (k <= i ||
          ex.sets[k].state != SetState.pending ||
          ex.sets[k].kind != kind)
        ex.sets[k]
      else
        () {
          final x = ex.sets[k];
          final l =
              loadMoved &&
              x.targetLoadG == fromLoadG &&
              x.planLoadG == edited.planLoadG;
          final rr =
              repsMoved &&
              x.targetReps == fromReps &&
              x.planReps == edited.planReps;
          if (!l && !rr) return x;
          changed = true;
          return x.copyWith(
            targetLoadG: l ? toLoadG : x.targetLoadG,
            targetReps: rr ? toReps : x.targetReps,
          );
        }(),
  ];
  return changed ? _replaceExercise(s, e, ex.withSets(sets)) : s;
}

/// Reverses [_carryForward] for an undone [done] set: later pending sets of
/// the same kind, planned like it, that took its logged value go back to the
/// target it had before Done (null included: a cold start carries nothing).
/// Not when a later set of the lift is already done (it confirmed the value).
SessionSnapshot _uncarry(SessionSnapshot s, int e, int i, SnapshotSet done) {
  if (done.kind == SetKind.timed) return s;
  final loadMoved = done.loadG != null && done.loadG != done.targetLoadG;
  final repsMoved = done.reps != null && done.reps != done.targetReps;
  if (!loadMoved && !repsMoved) return s;
  final ex = s.exercises[e];
  // A later set already logged on the carried value confirmed it: leave it.
  for (var k = i + 1; k < ex.sets.length; k++) {
    if (ex.sets[k].state == SetState.done) return s;
  }
  var changed = false;
  final sets = [
    for (var k = 0; k < ex.sets.length; k++)
      if (k <= i ||
          ex.sets[k].state != SetState.pending ||
          ex.sets[k].kind != done.kind)
        ex.sets[k]
      else
        () {
          final x = ex.sets[k];
          final l =
              loadMoved &&
              x.targetLoadG == done.loadG &&
              x.planLoadG == done.planLoadG;
          final rr =
              repsMoved &&
              x.targetReps == done.reps &&
              x.planReps == done.planReps;
          if (!l && !rr) return x;
          changed = true;
          return x.copyWith(
            targetLoadG: l ? done.targetLoadG : x.targetLoadG,
            targetReps: rr ? done.targetReps : x.targetReps,
          );
        }(),
  ];
  return changed ? _replaceExercise(s, e, ex.withSets(sets)) : s;
}

SessionSnapshot _replaceSet(SessionSnapshot s, int e, int i, SnapshotSet set) {
  final ex = s.exercises[e];
  return _replaceExercise(s, e, ex.withSets([...ex.sets]..[i] = set));
}
