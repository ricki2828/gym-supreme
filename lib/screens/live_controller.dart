import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;

import '../app/feature_flags.dart';
import '../app/workout_port.dart';
import '../widgets/live_clock.dart';
import 'engine_adapter.dart';
import 'live_screen.dart';
import 'lift_history.dart';
import 'screen_awake.dart';
import 'view_models.dart' show LoadUnit;

/// What [LiveController.addSetTo] did.
class AddSetOutcome {
  const AddSetOutcome(this.ok, this.after);
  final bool ok;

  /// The current exercise the lift was moved behind, or null (added in place).
  final String? after;
}

/// V-ui: the set a spoken result is judged against, and the id it was said
/// on. [coldStart]: a loaded lift with no weight yet (a set with no load
/// cannot be logged, as with a DONE tap).
class VoiceTarget {
  const VoiceTarget({
    required this.setId,
    required this.ctx,
    required this.coldStart,
    required this.unit,
  });
  final String setId;
  final eng.VoiceContext ctx;
  final bool coldStart;
  final LoadUnit unit;
}

/// What a planner tap ([LiveController.slotNext] / [LiveController.queueEnd])
/// did.
enum PlanResult {
  /// A new exercise went into the session and was saved.
  added,

  /// The lift was already waiting in the queue; it was moved.
  moved,

  /// Nothing to do: already where asked, an unknown or timed lift, or no
  /// session, or the current exercise is the one asked for.
  unchanged,

  /// The save failed (see [LiveController.lastError]), or the session moved
  /// on under the tap (a lock-screen Done won).
  failed,
}

/// Why [LiveController.swapCurrent] did what it did.
enum SwapResult {
  /// The exercise was swapped and saved.
  swapped,

  /// Nothing was swapped because the session moved on under the sheet: the
  /// exercise changed (a Done or lock-screen Done) or a set of it is logged.
  moved,

  /// Saving failed ([LiveController.lastError] says why; the banner shows).
  failed,
}

/// PLAN or STATS on the rest screen, and the workout it was chosen in. Held
/// outside the controller: leaving and resuming a workout builds a new one.
class RestStatsSide {
  String? workout;
  bool open = false;
}

/// Runs one live workout: gym_engine's Session transitions in Dart, each new
/// snapshot sent whole to the WorkoutService through [WorkoutPort], which
/// writes the journal and owns `rev` (integration rulings 1-2, t3x 23-Nov).
///
/// Every intent is queued, so two quick taps never race on `baseRev`. A
/// transition that returns the same snapshot is a no-op and sends nothing.
class LiveController extends ChangeNotifier {
  LiveController({
    required this.engine,
    required this.port,
    required this.nowMs,
    required this.tzOffsetMin,
    this.appVersion = '',
    this.tick = const Duration(seconds: 1),
    this.store,
    this.onStored,
    this.onStarted,
    this.onDiscarded,
    this.awake,
    this.plateMath = false,
    this.restStatsCatalog,
    RestStatsSide? restStatsSide,
  }) : _side = restStatsSide ?? RestStatsSide() {
    _foreign = port.snapshots.listen(_onSnapshot, onError: (Object _) {});
  }

  /// 0.3 P1 (Features.plateMath): a per-side plate line under barbell loads.
  final bool plateMath;

  /// Set when Features.restStats is on: keep the history [restStats] needs.
  final eng.Catalog? restStatsCatalog;
  final RestStatsSide _side;

  /// History for the cut-2 ghost and rotation; null hides both.
  final eng.HistoryStore? store;

  /// Screen stays on while a session runs (0.3 X1): on at [start] and
  /// [resume], off at pause, finish, discard and dispose. Null = untouched.
  final ScreenAwake? awake;
  bool _awakeOn = false;

  void _keepAwake(bool on) {
    final a = awake;
    if (a == null || _awakeOn == on) return;
    _awakeOn = on;
    // Cosmetic: a failed call never blocks logging.
    unawaited(a.set(on).catchError((Object _) {}));
  }

  final eng.GymApi engine;
  final WorkoutPort port;
  final int Function() nowMs;
  final int tzOffsetMin;
  final String appVersion;

  /// Clock and rest countdown refresh.
  final Duration tick;

  /// Called once a finished workout is in the store (0.3 H1: Health
  /// Connect). Must not throw or block; never called for a discard.
  final void Function(String workoutUuid)? onStored;

  /// A session began (HS sibling signal): uuid and its start time.
  final void Function(String workoutUuid, int startedAtMs)? onStarted;

  /// A session was discarded (never stored): uuid and its start time.
  final void Function(String workoutUuid, int startedAtMs)? onDiscarded;

  eng.SessionSnapshot? _s;
  Timer? _timer;
  Future<void> _queue = Future.value();
  final Map<String, eng.LoadSteps> _steps = {};

  /// The last error (port refusal, storage), for a banner; cleared by the
  /// next success.
  Object? lastError;

  /// Set once the workout is stored and its journal deleted.
  String? finishedUuid;

  final Map<String, eng.LastTime?> _last = {};

  /// Per exercise: his typed starting weight when it seeded this session
  /// (no history anywhere; 0.3 S1), else null. Read once per workout.
  final Map<String, int?> _start = {};
  final Map<String, bool> _elsewhere = {};

  eng.SessionSnapshot? get snapshot => _s;
  bool get active => _s != null && !_s!.finished;

  /// Starts a session from [plan] at rev 0.
  Future<void> start(eng.SessionPlan plan) => _enqueue(() async {
    _closing = false;
    final loadKinds = <String, String>{
      for (final i in plan.items) i.exerciseId: ?_barKind(plan.gymId, i),
    };
    final s = eng.Session.start(
      plan,
      loadKinds: loadKinds,
      nowMs: nowMs(),
      tzOffsetMin: tzOffsetMin,
      appVersion: appVersion,
    );
    await port.startSession(s.encode());
    onStarted?.call(s.workoutUuid, s.startedAtMs);
    _readHistory(s.workoutUuid);
    _set(s);
    _keepAwake(true);
  });

  /// Resumes a pending journal (found on open; plan 7). The service accepts a
  /// submit against the journal head and runs again.
  /// False when the resume was not saved (see [lastError]).
  Future<bool> resume(eng.SessionSnapshot pending) async {
    _closing = false;
    var ok = true;
    await _enqueue(() async {
      _s = pending;
      _readHistory(pending.workoutUuid);
      _keepAwake(true);
      // TimerSession.resume re-anchors a paused timer block; with no block it
      // is byte-identical to Session.resume.
      final next = c2.TimerSession.resume(pending, nowMs: nowMs());
      if (identical(next, pending)) {
        _set(pending);
        return;
      }
      // A newer head of this workout that is running is fine to show too.
      ok =
          await _submit(next) ||
          (_caughtUp && _s?.state != eng.SessionState.paused);
    });
    return ok;
  }

  // ---- intents from LiveScreen --------------------------------------------

  // Held +/- (8 a second) add up here while one submit is in flight, so a
  // long hold writes a few journal lines, not one per tick, and the steps
  // never run on after he lets go (review of #36, P2).
  /// The step job queued and not yet run; later taps add to it.
  _Steps? _batch;

  /// A step job is queued and not yet run (tests: it must never stick).
  @visibleForTesting
  bool get stepQueued => _batch != null;

  Future<void> reps(int delta, {String? setId}) =>
      _step(reps: delta, setId: setId);

  /// Steps along the gym's real weight list (plan 5.6). A lift with no weight
  /// yet (first time here) starts partway up the list, not at the lightest:
  /// mid-list for dumbbells (about 12 kg, not a dozen taps from 2 kg; P1-1),
  /// a third of the way for machine stacks (about 35 kg, not 50).
  Future<void> load(int delta, {String? setId}) =>
      _step(load: delta, setId: setId);

  /// The slider's weight, in grams, for the set it was dragged on: a weight
  /// rather than a count of steps, so taps still queued can't shift it. Does
  /// nothing once another set is current. Not `typed`, like - / +.
  Future<void> loadTo(int grams, {String? setId}) {
    if (_closing) return _queue;
    // Taps from here on land after this, not in an earlier batch.
    _batch = null;
    return _enqueue(() async {
      final s = _s;
      if (s == null || s.finished) return;
      final set = s.currentSet;
      if (set == null || (setId != null && set.setId != setId)) return;
      if (grams == set.targetLoadG) return;
      await _submit(eng.Session.retarget(s, set.setId, loadG: grams));
    });
  }

  /// Done; false when nothing was logged (refused, or a lock-screen tap won).
  Future<bool> logDone({String? setId}) => _done(setId);

  Future<void> _step({int reps = 0, int load = 0, String? setId}) {
    if (_closing) return _queue;
    // The set on screen now; a DONE queued ahead must not pass the tap on.
    final id = setId ?? _s?.currentSet?.setId;
    final waiting = _batch;
    if (waiting != null && waiting.setId == id) {
      waiting
        ..reps += reps
        ..load += load;
      return _queue;
    }
    final batch = _batch = _Steps(id)
      ..reps = reps
      ..load = load;
    return _enqueue(() async {
      // Let go of it first, whatever happens below (no current set,
      // finished...), so the steppers can never stay dead (#36 review).
      if (identical(_batch, batch)) _batch = null;
      final dr = batch.reps;
      final dl = batch.load;
      final s = _s;
      if (s == null || s.finished) return;
      final set = s.currentSet;
      if (set == null || set.setId != batch.setId) return;
      int? reps;
      int? loadG;
      if (dr != 0) {
        // A held − stops at 1, it doesn't drop the whole batch.
        final r = max(1, (set.targetReps ?? 0) + dr);
        if (r != set.targetReps) reps = r;
      }
      if (dl != 0) {
        final g = _stepLoad(s, set, dl);
        if (g != null && g != set.targetLoadG) loadG = g;
      }
      if (reps == null && loadG == null) return;
      // One retarget, so the snapshot is exactly rev + 1 (two chained
      // retargets made rev + 2, which the service refuses).
      final next = reps != null && loadG != null
          ? eng.Session.retarget(s, set.setId, reps: reps, loadG: loadG)
          : reps != null
          ? eng.Session.retarget(s, set.setId, reps: reps)
          : eng.Session.retarget(s, set.setId, loadG: loadG);
      await _submit(next);
    });
  }

  /// The plan only carries a load unit; a bar lift is `barbell`, not `stack`.
  String? _barKind(String gymId, eng.PlannedItem item) =>
      item.unit == eng.LoadUnit.kg &&
          engine.barSetup(gymId: gymId, exerciseId: item.exerciseId) != null
      ? 'barbell'
      : null;

  int? _stepLoad(eng.SessionSnapshot s, eng.SnapshotSet set, int delta) {
    final steps = _stepsFor(s);
    if (steps == null || steps.loadsG.isEmpty) return null;
    var g = set.targetLoadG;
    var left = delta.abs();
    if (g == null) {
      final c = s.current;
      final kind = c == null ? '' : s.exercises[c.exercise].loadKind;
      final n = steps.loadsG.length;
      // A new bar lift starts at the empty bar, not half way up the plates.
      g = kind == 'barbell'
          ? steps.loadsG.first
          : steps.loadsG[kind == 'stack' ? (n - 1) ~/ 3 : (n - 1) ~/ 2];
      left--;
    }
    for (; left > 0; left--) {
      final n = delta > 0 ? steps.next(g) : steps.prev(g);
      if (n == null) break;
      g = n;
    }
    return g;
  }

  // A set whose value he typed carries `entry: typed` in the snapshot (0.3
  // X1), so its Done is logged as `typed` (B4) after a pause, a restart and
  // Resume too. Undo clears it (Session.undo restores the plan).

  /// A typed rep count (or seconds on a timed set), for the set the number
  /// pad was opened on ([setId]); dropped if that set is no longer pending.
  Future<void> setReps(int reps, {String? setId}) => _onSet(setId, (s, set) {
    if (reps < 1 || reps == set.targetReps) return s;
    return eng.Session.retarget(s, set.setId, reps: reps, typed: true);
  });

  /// A typed load in grams. Any value, on the gym's list or not: he logs
  /// what he lifted (P1-2); the list only drives +/- and progression.
  Future<void> setLoad(int grams, {String? setId}) => _onSet(setId, (s, set) {
    if (grams < 0 || grams == set.targetLoadG) return s;
    // 0 kg is no weight on a lift that is loaded (as in history edits).
    if (grams == 0 && _isLoaded(s, set.setId)) return s;
    return eng.Session.retarget(s, set.setId, loadG: grams, typed: true);
  });

  /// Runs [f] on the set [setId] if it is still pending, else on the current
  /// set when no id is given.
  Future<void> _onSet(
    String? setId,
    eng.SessionSnapshot Function(eng.SessionSnapshot, eng.SnapshotSet) f,
  ) => _transition((s) {
    if (setId == null) {
      final cur = s.currentSet;
      return cur == null ? s : f(s, cur);
    }
    for (final e in s.exercises) {
      for (final x in e.sets) {
        if (x.setId == setId) {
          return x.state == eng.SetState.pending ? f(s, x) : s;
        }
      }
    }
    return s;
  });

  bool _isLoaded(eng.SessionSnapshot s, String setId) => s.exercises.any(
    (e) =>
        const {'dumbbell', 'stack', 'barbell'}.contains(e.loadKind) &&
        e.sets.any((x) => x.setId == setId),
  );

  /// `typed` when he typed this set's value, except a first-time set, which
  /// stays a cold start (the one-tap rate leaves those out).
  eng.Completion? _completionFor(eng.SessionSnapshot s, eng.SnapshotSet set) {
    if (set.entry != eng.SetEntry.typed) return null;
    final c = s.current;
    final kind = c == null ? '' : s.exercises[c.exercise].loadKind;
    final loaded = const {'dumbbell', 'stack', 'barbell'}.contains(kind);
    if (loaded && set.planLoadG == null) return null;
    return eng.Completion.typed;
  }

  /// Done on a timer block logs the block (TimerSession.finish); any other
  /// set is a plain Done.
  Future<void> done({String? setId}) => _done(setId);

  /// True when this call logged the set and it was saved.
  Future<bool> _done(String? setId) => _onShown(setId, (s, set) {
    final now = nowMs();
    final f = c2.TimerSession.finish(s, set.setId, nowMs: now);
    return identical(f, s)
        ? eng.Session.done(
            s,
            set.setId,
            nowMs: now,
            completion: _completionFor(s, set),
          )
        : f;
  });

  /// V-ui: what a spoken result is judged against. Null unless the SET
  /// screen of a reps set is up: running, not paused, not resting, not a
  /// timed set or timer block.
  VoiceTarget? voiceTarget() {
    final s = _s;
    if (s == null || s.finished || s.state == eng.SessionState.paused) {
      return null;
    }
    final cur = s.currentSet;
    final at = s.current;
    if (cur == null || at == null || cur.state != eng.SetState.pending) {
      return null;
    }
    if (view()?.restLeftS != null || currentTimer != null) return null;
    final ex = s.exercises[at.exercise];
    final unit = unitOfKind(ex.loadKind);
    if (unit == LoadUnit.timed) return null;
    // The lift's own grid (rack, plates, stack): a spoken load must be on it.
    final grid = _stepsFor(s)?.loadsG ?? const <int>[];
    final last = engine
        .lastTime(gymId: s.gymId, exerciseId: ex.exerciseId)
        ?.sets
        .lastOrNull;
    return VoiceTarget(
      setId: cur.setId,
      unit: unit,
      coldStart:
          cur.targetLoadG == null &&
          (unit == LoadUnit.kg || unit == LoadUnit.kgEach),
      ctx: eng.VoiceContext(
        unit: switch (unit) {
          LoadUnit.kg => eng.SetUnit.kg,
          LoadUnit.kgEach => eng.SetUnit.kgEach,
          _ => eng.SetUnit.bodyweight,
        },
        allowedLoadsG: grid.isEmpty ? null : List.of(grid),
        shownLoadG: cur.targetLoadG,
        shownReps: cur.targetReps,
        lastLoadG: last?.loadG,
        lastReps: last?.reps,
      ),
    );
  }

  /// V-ui: a spoken set. The same Done as a tap (same completion rules, the
  /// rest starts), with [reps] / [loadG] when he said them (omitted = as
  /// shown) and `via: voice`. Only for [setId] while it is still the current
  /// pending set; true when it was logged and saved.
  Future<bool> doneVoice(String setId, {int? reps, int? loadG}) async {
    var applied = false;
    await _transition((s) {
      final set = s.currentSet;
      if (set == null || set.setId != setId) return s;
      final next = eng.Session.done(
        s,
        setId,
        nowMs: nowMs(),
        loadG: loadG ?? set.targetLoadG,
        reps: reps ?? set.targetReps,
        completion: _completionFor(s, set),
        via: eng.SetVia.voice,
      );
      applied = !identical(next, s);
      return next;
    });
    return applied && !_caughtUp && lastError == null;
  }

  /// Undo the most recently logged set (P1-6): it goes back to pending with
  /// its plan, and its rest is cleared. One path with timers (TimerSession).
  /// True when this call undid it and it was saved.
  Future<bool> undoLast() {
    final shown = _s == null ? null : lastDoneSet(_s!)?.setId;
    return _applied((s) {
      final last = lastDoneSet(s);
      if (last == null || last.setId != shown) return s;
      return c2.TimerSession.undo(_dropEasier(s, last.setId), last.setId);
    });
  }

  /// The lighter next set after missed reps ([eng.easierNextOf]): take it, or
  /// go back to the weight he just used. Only while [setId] is still next.
  Future<bool> easierNext(bool use, {String? setId}) => _onShown(
    setId,
    (s, _) =>
        eng.applyEasierNext(s, _stepsFor(s)?.loadsG ?? const [], use: use),
  );

  /// [s] without a lighter next set that set [missedSetId] was the reason for.
  /// Its lift may not be the current one ("Do this lift later").
  eng.SessionSnapshot _dropEasier(eng.SessionSnapshot s, String missedSetId) {
    final lift = s.exercises
        .where((e) => e.sets.any((x) => x.setId == missedSetId))
        .firstOrNull;
    if (lift == null) return s;
    return eng.withoutEasierNext(
      s,
      _stepsOf(s.gymId, lift.exerciseId).loadsG,
      missedSetId: missedSetId,
    );
  }

  /// One more set on the current exercise, copying its last set's targets.
  Future<void> addSet() => _transition((s) {
    final c = s.current;
    return c == null ? s : eng.Session.addSet(s, c.exercise);
  });

  /// F3: fix a logged set's reps and/or load (grams). One rev; it counts as
  /// a hand edit (`typed`), nothing carries to later sets. False when nothing
  /// changed, the set is not a done reps set, the values are invalid, or the
  /// change did not reach the journal (see [lastError]).
  Future<bool> editDoneSet(String setId, {int? reps, int? loadG}) => _applied((
    s,
  ) {
    // The missed set changes: a lighter next set is asked about again.
    final base = _dropEasier(s, setId);
    eng.SessionSnapshot edited() {
      // Omitted = unchanged (the engine's sentinel is private).
      if (reps != null && loadG != null) {
        return eng.Session.editDoneSet(base, setId, reps: reps, loadG: loadG);
      }
      if (reps != null) return eng.Session.editDoneSet(base, setId, reps: reps);
      if (loadG != null) {
        return eng.Session.editDoneSet(base, setId, loadG: loadG);
      }
      return base;
    }

    try {
      final next = edited();
      return identical(next, base) ? s : next;
    } on ArgumentError {
      return s;
    }
  });

  /// F3: delete a logged set (not a lift's only set). One rev.
  Future<bool> deleteDoneSet(String setId) => _applied((s) {
    final base = _dropEasier(s, setId);
    final next = eng.Session.deleteDoneSet(base, setId, nowMs: nowMs());
    return identical(next, base) ? s : next;
  });

  /// F3: one more set on [exerciseId], done or not, copying its last set's
  /// targets. One rev. A lift that is finished and not the one on screen
  /// would become the current exercise, so it is moved to right after the
  /// current one in the same step ([AddSetOutcome.after] names that exercise):
  /// the lift in progress carries on. `ok` is false when the lift is not in
  /// the session or the change did not reach the journal.
  Future<AddSetOutcome> addSetTo(String exerciseId) async {
    String? after;
    final ok = await _applied((s) {
      after = null;
      final i = s.exercises.indexWhere((e) => e.exerciseId == exerciseId);
      if (i < 0) return s;
      final added = eng.Session.addSet(s, i);
      final cur = s.current?.exercise;
      final waiting = s.exercises[i].sets.any(
        (x) => x.state == eng.SetState.pending,
      );
      if (cur == null || cur == i || waiting) return added;
      final moved = eng.Session.reorder(added, i, i < cur ? cur : cur + 1);
      after = s.exercises[cur].name;
      // addSet and reorder are one change: one rev for the journal.
      return moved.copyWith(rev: s.rev + 1);
    });
    return AddSetOutcome(ok, ok ? after : null);
  }

  /// The next load up/down along the gym's weight list for [exerciseId]
  /// from [currentG] ([delta] > 0 up, < 0 down); null at the end of the list
  /// or when the lift has no list. The session log's edit sheet steps with it.
  int? stepLoadFor(String exerciseId, int? currentG, int delta) {
    final s = _s;
    if (s == null) return null;
    final steps = _steps.putIfAbsent(
      '${s.gymId}/$exerciseId',
      () => engine.loadSteps(gymId: s.gymId, exerciseId: exerciseId),
    );
    return delta > 0 ? steps.next(currentG) : steps.prev(currentG);
  }

  /// Runs [f] as one transition; true when it changed the snapshot and the
  /// change was accepted (a stale-rev catch-up drops it).
  Future<bool> _applied(
    eng.SessionSnapshot Function(eng.SessionSnapshot) f,
  ) async {
    var changed = false;
    await _transition((s) {
      final next = f(s);
      changed = !identical(next, s);
      return next;
    });
    return changed && !_caughtUp && lastError == null;
  }

  /// Swap the current exercise for [item] (only before any set of it is
  /// logged; the engine refuses otherwise). Counts toward the swaps metric.
  /// [replacingId]: the exercise the swap sheet was opened for. If a Done
  /// (or a lock-screen Done) moved the session on meanwhile, nothing is
  /// swapped rather than the next exercise. See [SwapResult].
  Future<SwapResult> swapCurrent(
    eng.PlannedItem item, {
    String? replacingId,
  }) async {
    var swapped = false;
    await _transition((s) {
      final c = s.current;
      if (c == null) return s;
      if (replacingId != null &&
          s.exercises[c.exercise].exerciseId != replacingId) {
        return s;
      }
      final next = eng.Session.swap(
        s,
        c.exercise,
        item,
        loadKind: _barKind(s.gymId, item),
      );
      swapped = !identical(next, s);
      return next;
    });
    // Only an attempted submit can fail; a stale error from an earlier tap
    // must not turn "the session moved on" into "failed".
    // A quiet stale-rev catch-up (a lock-screen tap won) dropped the swap:
    // the session moved on under the sheet, not a save failure.
    if (!swapped || _caughtUp) return SwapResult.moved;
    return lastError == null ? SwapResult.swapped : SwapResult.failed;
  }

  /// One path for skip (and undo): the TimerSession versions stop or re-arm a
  /// timer block; for any other set they equal the Session versions.
  Future<bool> skipSet({String? setId}) => _onShown(
    setId,
    (s, set) => c2.TimerSession.skip(s, set.setId, nowMs: nowMs()),
  );

  /// [_onCurrent], but only while the current set is still [setId] (by
  /// default the one current when called): a second tap made before the
  /// first saved must not act on the next set.
  Future<bool> _onShown(
    String? setId,
    eng.SessionSnapshot Function(eng.SessionSnapshot, eng.SnapshotSet) f,
  ) {
    final id = setId ?? _s?.currentSet?.setId;
    return _applied((s) {
      final set = s.currentSet;
      return set == null || set.setId != id ? s : f(s, set);
    });
  }

  // ---- cut 2: timer blocks (entry points gated by Features.timers) ---------

  /// Adds [block] as a timed entry of the current exercise, placed before it
  /// so it is the current set now. Lights that exercise's muscles (R4).
  Future<void> addTimer(c2.TimerBlock block) => _transition((s) {
    final cur = s.current;
    if (cur == null || s.state == eng.SessionState.paused) return s;
    final ex = s.exercises[cur.exercise];
    final added = eng.Session.addExercise(
      s,
      eng.PlannedItem(
        exerciseId: ex.exerciseId,
        name: ex.name,
        unit: eng.LoadUnit.timed,
        sets: const [eng.PlannedSet(loadG: null, reps: 0)],
        repLo: 0,
        repHi: 0,
        restS: ex.restS,
        reason: block.title,
        primary: const [],
      ),
      at: cur.exercise,
    );
    if (identical(added, s)) return s;
    final setId = added.exercises[cur.exercise].sets.first.setId;
    // One rev for the whole tap.
    return c2.TimerSession.attach(added, setId, block).copyWith(rev: s.rev + 1);
  });

  /// The current set's timer block, or null.
  c2.TimerBlock? get currentTimer {
    final s = _s;
    final set = s?.currentSet;
    if (s == null || set == null) return null;
    return c2.TimerSession.blockOf(s, set.setId);
  }

  int timerElapsedMs(int now) {
    final s = _s;
    final set = s?.currentSet;
    if (s == null || set == null) return 0;
    return c2.TimerSession.elapsedMs(s, set.setId, now);
  }

  bool get timerRunning {
    final s = _s;
    final set = s?.currentSet;
    return s != null && set != null && c2.TimerSession.isRunning(s, set.setId);
  }

  Future<void> startTimer() => _onCurrent(
    (s, set) => c2.TimerSession.start(s, set.setId, nowWallMs: nowMs()),
  );

  Future<void> markRound() => _onCurrent(
    (s, set) => c2.TimerSession.mark(s, set.setId, nowMs: nowMs()),
  );

  Future<void> finishTimer({int? amrapRounds, int? amrapExtraReps}) =>
      _onCurrent(
        // Paused (a Pause raced the dialog): never resume the session here.
        (s, set) => s.state == eng.SessionState.paused
            ? s
            : c2.TimerSession.finish(
                s,
                set.setId,
                nowMs: nowMs(),
                amrapRounds: amrapRounds,
                amrapExtraReps: amrapExtraReps,
              ),
      );

  // ---- cut 2: ghost (gated by Features.ghost) ------------------------------

  String? _ghostFor;
  Map<String, c2.ExerciseGhost?> _ghosts = const {};

  /// Last time's sets per exercise, read once per workout (history does not
  /// change during it); new exercises added later get looked up then.
  Map<String, c2.ExerciseGhost?> _ghostsOf(eng.SessionSnapshot s) {
    final st = store;
    if (st == null) return const {};
    final missing = s.exercises.any((e) => !_ghosts.containsKey(e.exerciseId));
    if (_ghostFor != s.workoutUuid || missing) {
      _ghosts = c2.ghostsForSession(
        s,
        st.workouts(),
        // S1: a lift with no history at all shows his starting weight.
        startingWeights: engine.startingWeights(),
        gymScoped: engine.startingWeightGymScoped,
      );
      _ghostFor = s.workoutUuid;
    }
    return _ghosts;
  }

  /// The ghost line for the current set; null when hidden.
  c2.SetGhostLine? currentGhost() {
    final s = _s;
    final set = s?.currentSet;
    if (s == null || set == null) return null;
    return c2.ghostLineFor(s, set.setId, _ghostsOf(s));
  }

  /// Whether the current exercise is loaded per hand (dumbbells: "ea").
  bool get currentPerHand {
    final s = _s;
    final c = s?.current;
    return c != null && s!.exercises[c.exercise].loadKind == 'dumbbell';
  }

  Future<void> restDelta(int seconds) => _transition(
    (s) => eng.Session.extendRest(s, seconds * 1000, nowMs: nowMs()),
  );

  /// ±[seconds] on the rest planned after the current exercise's sets (the
  /// set screen's THEN REST pills; there is no running rest to extend).
  Future<void> restPlanDelta(int seconds) => _transition((s) {
    final c = s.current;
    if (c == null) return s;
    return eng.Session.setExerciseRest(
      s,
      c.exercise,
      s.exercises[c.exercise].restS + seconds,
    );
  });

  Future<void> skipRest() =>
      _transition((s) => eng.Session.skipRest(s, nowMs: nowMs()));

  /// Drag in the reorder list: [from]/[to] index the exercises that still
  /// have sets to do (the current one is index 0; [to] is the final index).
  /// Logged sets stay inside their exercise, and the rest timer, ghosts and
  /// rotation do not care about order, so one `Session.reorder` is the whole
  /// change. Whichever exercise is first with a pending set is then current.
  Future<void> reorderQueue(int from, int to) => _transition((s) {
    final pend = pendingExercises(s);
    if (from < 0 || to < 0 || from >= pend.length || to >= pend.length) {
      return s;
    }
    // A timer block in progress cannot move (its clock is on that set).
    if ((from == 0 || to == 0) && _currentHasBlock(s)) return s;
    return eng.Session.reorder(s, pend[from], pend[to]);
  });

  /// "Do later": the current exercise goes to just after the next one that
  /// still has sets to do. A no-op with nothing else waiting.
  Future<void> doLater() => reorderQueue(0, 1);

  /// "What's next?" pick: the exercise at [queueIndex] of the pending list
  /// becomes the first pending one and the rest keep their relative order
  /// (the same result as "Do later" for index 1). One `Session.reorder`, so
  /// rev, journal and lock-screen Done follow it. Rest keeps running.
  ///
  /// Taken by exercise id, resolved to a place in the list INSIDE the
  /// transition, so a lock-screen Done or a double tap that moved things first
  /// can never move the wrong exercise: absent or already current is a no-op.
  Future<void> pickNow(String exerciseId) => _transition((s) {
    final pend = pendingExercises(s);
    final i = pend.indexWhere((x) => s.exercises[x].exerciseId == exerciseId);
    if (i <= 0) return s;
    if (_currentHasBlock(s)) return s;
    return eng.Session.reorder(s, pend[i], pend[0]);
  });

  /// One step up (-1) or down (+1) in the pending list for the sheet's menu,
  /// by exercise id and resolved inside the transition like [pickNow].
  Future<void> moveQueueItem(String exerciseId, int delta) => _transition((s) {
    final pend = pendingExercises(s);
    final i = pend.indexWhere((x) => s.exercises[x].exerciseId == exerciseId);
    final to = i + delta;
    if (i < 0 || to < 0 || to >= pend.length) return s;
    if ((i == 0 || to == 0) && _currentHasBlock(s)) return s;
    return eng.Session.reorder(s, pend[i], pend[to]);
  });

  // ---- rest-screen planner (F2; the UI is slice 2, behind Features.planner)

  /// Lifts that could go in next at this gym, best first (see
  /// [eng.PlanNextFilter]). Empty with no session.
  List<eng.PlanCandidate> candidates([
    eng.PlanNextFilter filter = const eng.PlanNextFilter(),
  ]) {
    final s = _s;
    if (s == null || s.finished) return const [];
    return engine.planNextCandidates(
      gymId: s.gymId,
      session: s,
      filter: filter,
    );
  }

  /// The filter chips: equipment at this gym that unlocks a lift.
  List<eng.Equipment> planEquipment() {
    final s = _s;
    return s == null ? const [] : engine.planNextEquipment(gymId: s.gymId);
  }

  /// "NEXT": [exerciseId] is done next: in front of the current exercise
  /// between exercises (nothing of it logged), else right after it. A lift
  /// already waiting in the queue is moved there; any other is added with the
  /// prescription suggest would give it at this gym. One rev either way. Taken
  /// by id and resolved inside the transition, so a Done that landed first
  /// can never move or duplicate the wrong thing.
  Future<PlanResult> slotNext(String exerciseId) =>
      _plan(exerciseId, atEnd: false);

  /// "+ Queue": [exerciseId] goes to the end of the queue (an exercise
  /// already waiting moves there). One rev.
  Future<PlanResult> queueEnd(String exerciseId) =>
      _plan(exerciseId, atEnd: true);

  /// "Swap in" (rest-screen Good swaps): [newId] takes the place of
  /// [replaceId], a lift still to do with nothing logged, through the same
  /// engine op as the swap sheet (Session.swap: same slot, counts toward the
  /// swaps metric). Resolved by id inside the transition, so a Done that
  /// landed first can never swap the wrong lift. [PlanResult.added] when it
  /// swapped; [PlanResult.unchanged] when the lift has since been started,
  /// the new one is already waiting, or the swap is not possible.
  ///
  /// [item] is the plan he was shown for [newId]; without it, the engine's.
  Future<PlanResult> swapIn(
    String replaceId,
    String newId, {
    eng.PlannedItem? item,
  }) async {
    var result = PlanResult.unchanged;
    await _transition((s) {
      final i = s.exercises.indexWhere(
        (e) =>
            e.exerciseId == replaceId &&
            !e.anyLogged &&
            e.sets.any((x) => x.state == eng.SetState.pending),
      );
      if (i < 0) return s;
      final waiting = s.exercises.any(
        (e) =>
            e.exerciseId == newId &&
            e.sets.any((x) => x.state == eng.SetState.pending),
      );
      if (waiting || (i == s.current?.exercise && _currentHasBlock(s))) {
        return s;
      }
      final add = engine.plannedAdd(
        gymId: s.gymId,
        exerciseId: newId,
        muscles: s.muscles,
      );
      if (add == null) return s;
      final next = eng.Session.swap(
        s,
        i,
        item ?? add.item,
        loadKind: add.loadKind,
      );
      if (!identical(next, s)) result = PlanResult.added;
      return next;
    });
    if (result == PlanResult.unchanged) return result;
    if (_caughtUp || lastError != null) return PlanResult.failed;
    return result;
  }

  /// "Add exercise" (flag `flex`): any lift, with the sets he asked for;
  /// reps-only lifts go "as many as you can". One rev, like [slotNext].
  Future<PlanResult> addLift(
    String exerciseId, {
    required int sets,
    required bool atEnd,
  }) => _plan(exerciseId, atEnd: atEnd, sets: sets, openReps: true);

  /// Removes an unstarted exercise from the running workout by id (resolved
  /// inside the transition so a racing lock-screen Done can never remove the
  /// wrong lift). Refuses if any set of it is logged, if a timer block runs on
  /// it, or if removing it would leave a planned workout with zero lifts and
  /// nothing logged.
  Future<PlanResult> removeExercise(String exerciseId) async {
    var result = PlanResult.unchanged;
    await _transition((s) {
      final i = s.exercises.indexWhere(
        (e) => e.exerciseId == exerciseId && !e.anyLogged,
      );
      if (i < 0) return s;
      if (i == s.current?.exercise && _currentHasBlock(s)) return s;
      // Keep at least one lift in a planned workout when nothing is logged.
      final anyDone = s.exercises.any((e) => e.anyLogged);
      if (s.typeId != null && !anyDone && s.exercises.length <= 1) return s;
      final next = eng.Session.removeExercise(s, i);
      if (!identical(next, s)) result = PlanResult.moved;
      return next;
    });
    if (result == PlanResult.unchanged) return result;
    if (_caughtUp || lastError != null) return PlanResult.failed;
    return result;
  }

  Future<PlanResult> _plan(
    String exerciseId, {
    required bool atEnd,
    int sets = 3,
    bool openReps = false,
  }) async {
    var result = PlanResult.unchanged;
    await _transition((s) {
      final pend = pendingExercises(s);
      final i = pend.indexWhere((x) => s.exercises[x].exerciseId == exerciseId);
      if (i >= 0) {
        // Already in the queue: move it. "Next" is the front of the queue
        // when nothing of the current exercise is logged (the rest between
        // exercises) and no timer block runs on it, else right after it.
        final front = !s.exercises[pend[0]].anyLogged && !_currentHasBlock(s);
        final to = atEnd ? pend.length - 1 : (front ? 0 : 1);
        // The current exercise stays put (it is already next / in progress).
        if (i == 0 || i == to || to >= pend.length) return s;
        result = PlanResult.moved;
        return eng.Session.reorder(s, pend[i], pend[to]);
      }
      final add = engine.plannedAdd(
        gymId: s.gymId,
        exerciseId: exerciseId,
        muscles: s.muscles,
        sets: sets,
        openReps: openReps,
      );
      if (add == null) return s;
      final next = atEnd
          ? eng.Session.queueEnd(s, add.item, loadKind: add.loadKind)
          : eng.Session.insertNext(s, add.item, loadKind: add.loadKind);
      if (!identical(next, s)) result = PlanResult.added;
      return next;
    });
    if (result == PlanResult.unchanged) return result;
    // A stale-rev catch-up (a lock-screen tap won) dropped the change.
    if (_caughtUp || lastError != null) return PlanResult.failed;
    return result;
  }

  bool _currentHasBlock(eng.SessionSnapshot s) => s.currentSet?.block != null;

  /// True when the journal holds the paused snapshot (safe to leave). The
  /// service is told to stop only after that snapshot was accepted.
  Future<bool> pause() async {
    // Set at the tap: nothing tapped after it may restart the workout.
    _closing = true;
    var ok = false;
    await _enqueue(() async {
      ok = await _pauseNow();
    });
    if (!ok) _closing = false;
    return ok;
  }

  /// [pause] without queueing, for jobs that already hold the queue.
  Future<bool> _pauseNow() async {
    final s = _s;
    if (s == null) return false;
    if (s.finished) {
      // The journal already holds the finished snapshot: leaving is safe,
      // and the next open (or Resume) retries the save.
      return true;
    }
    if (!await _submitLifecycle(
      (x) => c2.TimerSession.pause(x, nowMs: nowMs()),
    )) {
      return false;
    }
    _keepAwake(false);
    try {
      await port.pauseSession();
    } on Object catch (e) {
      // The accepted paused snapshot already stops the service; the
      // journal is the truth, so leaving is still safe.
      lastError = e;
    }
    return true;
  }

  /// Set once [discard] deleted the journal.
  String? discardedUuid;

  /// The last [discard] did not finish: the pause was refused (the workout
  /// still runs; a pause that collided with a lock-screen tap was already
  /// retried once on the new head, see [_submitLifecycle]) or the delete
  /// failed after a good pause (the workout is paused and still offered as
  /// Resume). [lastError] always says why. Cleared by the next snapshot
  /// change.
  bool discardFailed = false;

  /// Throws the workout away: pause (the journal holds the paused snapshot
  /// and the service stops), then delete the journal. Nothing is written to
  /// SQLite and the rotation does not move. True when the journal is gone.
  ///
  /// Kotlin stops a running service synchronously on the main thread (the
  /// paused snapshot's `endSession` resets `status.running` before the submit
  /// returns), and a start still queued behind it is cancelled natively
  /// (`WorkoutService.cancelPendingStart`), so the delete needs no retry. A
  /// `still_running` refusal means something else (a spike run) holds the
  /// service: the workout stays paused.
  ///
  /// Every intent shares [_queue], so anything queued before this runs
  /// first and anything after sees no session and does nothing: no
  /// submitSnapshot can follow the delete (and the service would refuse it
  /// with not_running anyway).
  Future<bool> discard() async {
    _closing = true;
    var ok = false;
    await _enqueue(() async {
      final s = _s;
      if (s == null || s.finished || finishedUuid != null) return;
      discardFailed = false;
      if (!await _pauseNow()) {
        discardFailed = true;
        return;
      }
      try {
        await port.deleteJournal(s.workoutUuid);
      } on Object catch (e) {
        lastError = e;
        discardFailed = true;
        notifyListeners();
        return;
      }
      discardedUuid = s.workoutUuid;
      onDiscarded?.call(s.workoutUuid, s.startedAtMs);
      lastError = null;
      _keepAwake(false);
      _s = null;
      _syncTimer();
      notifyListeners();
      ok = true;
    });
    // Still paused with its journal (the delete failed) or still running:
    // the screen decides whether to stay; taps count again if it does.
    if (!ok && _s?.state != eng.SessionState.paused) _closing = false;
    return ok;
  }

  /// Finish order (plan 7, B1): the finished snapshot goes to the service
  /// and is fsync'd, Dart upserts it into SQLite, and only then is the
  /// journal deleted. Returns the workout uuid for the summary.
  ///
  /// Safe to call again after a failure: each step is idempotent (the
  /// service returns an already-finished journal unchanged; the upsert is by
  /// uuid). Returns null, with [lastError] set, if a step failed.
  Future<String?> finish() async {
    await _enqueue(() async {
      final s = _s;
      if (s == null || finishedUuid != null) return;
      if (!s.finished &&
          !await _submitLifecycle(
            (x) => eng.Session.finish(x, nowMs: nowMs()),
          )) {
        return;
      }
      try {
        final done = eng.SessionSnapshot.decode(await port.finishSession());
        await _complete(done);
      } on Object catch (e) {
        lastError = e;
        notifyListeners();
      }
    });
    return finishedUuid;
  }

  /// Store, then delete the journal (B1). Never deletes before the save.
  Future<void> _complete(eng.SessionSnapshot done) async {
    // P2 (B5): the save, the rotation and the program ledger are one
    // transaction; a failure rolls all back and Finish can be tapped again.
    // `program` stays null until a session is started from a ProgramDay
    // (P4 passes ProgramFinish(day: <the started day>) behind
    // Features.program); a plain session never writes the ledger.
    engine.finishWorkout(done, rotation: Features.rotation);
    // H1: stored, so Health Connect may have it; fire and forget.
    onStored?.call(done.workoutUuid);
    await port.deleteJournal(done.workoutUuid);
    finishedUuid = done.workoutUuid;
    lastError = null;
    _keepAwake(false);
    _set(done);
  }

  // ---- stats between sets ---------------------------------------------------

  /// Finished workouts, read once at [start] / [resume]: history cannot
  /// change during a session, so nothing is read while resting.
  LiftHistory? _history;
  (int, eng.RestStats?)? _restStats;
  (int, String, eng.RestStats?)? _liftStats;

  void _readHistory(String runningUuid) {
    // The side stays for this workout, also through a resume.
    if (_side.workout != runningUuid) _side.open = false;
    _side.workout = runningUuid;
    _history = null;
    _restStats = null;
    _liftStats = null;
    final st = store;
    if (restStatsCatalog == null || st == null) return;
    try {
      _history = LiftHistory.read(st, except: runningUuid);
    } on Object {
      // Stats are extra: a failed read hides them, never blocks the workout.
    }
  }

  /// The STATS side of the rest screen: opened by him, kept for the rest of
  /// this workout.
  bool get restStatsOpen => _side.open;

  void showRestStats(bool open) {
    if (restStatsOpen == open) return;
    _side.open = open;
    notifyListeners();
  }

  /// Stats for the lift of the last done set (at an exercise boundary that is
  /// the finished lift, not the next one). Null when off or nothing is done.
  /// Computed once per snapshot rev, so clock ticks return the same object.
  eng.RestStats? restStats() {
    final s = _s;
    final history = _history;
    if (s == null || history == null) return null;
    final cached = _restStats;
    if (cached != null && cached.$1 == s.rev) return cached.$2;
    String? lift;
    var latest = 0;
    for (final e in s.exercises) {
      for (final set in e.sets) {
        final at = set.endedAtMs ?? 0;
        if (set.state == eng.SetState.done && at >= latest) {
          // Resting after a timed set: no card, not the lift before it.
          lift = set.kind == eng.SetKind.reps ? e.exerciseId : null;
          latest = at;
        }
      }
    }
    eng.RestStats? out;
    try {
      if (lift != null) {
        out = history.stats(
          lift,
          today: s.toRecord(),
          catalog: restStatsCatalog!,
        );
      }
    } on Object {
      // Stats are extra: a bad record hides them, never breaks the screen.
    }
    _restStats = (s.rev, out);
    return out;
  }

  /// A lift can be looked up now ([statsFor]).
  bool get canPreviewStats => _s != null && _history != null;

  /// The same stats for any lift of this workout, before its first set too.
  /// Reads only: no transition, nothing sent. Null when off or unreadable.
  /// Kept apart from [restStats], which is about the lift just done.
  eng.RestStats? statsFor(String exerciseId) {
    final s = _s;
    final history = _history;
    if (s == null || history == null) return null;
    final cached = _liftStats;
    if (cached != null && cached.$1 == s.rev && cached.$2 == exerciseId) {
      return cached.$3;
    }
    eng.RestStats? out;
    try {
      out = history.stats(
        exerciseId,
        today: s.toRecord(),
        catalog: restStatsCatalog!,
      );
    } on Object {
      // As in [restStats]: a bad record never breaks the screen.
    }
    _liftStats = (s.rev, exerciseId, out);
    return out;
  }

  // ---- view ----------------------------------------------------------------

  /// Null before start and once the workout is stored. A finished snapshot
  /// that is not stored yet (a failed finish) shows as all done, so Finish
  /// can be tapped again.
  LiveView? view() {
    final s = _s;
    if (s == null || finishedUuid != null) return null;
    return liveViewOf(
      s,
      nowMs: nowMs(),
      steps: _stepsFor(s),
      // Cached per exercise: the view rebuilds every second.
      lastTime: (exerciseId) => _last.putIfAbsent(
        exerciseId,
        () => engine.lastTime(gymId: s.gymId, exerciseId: exerciseId),
      ),
      doneElsewhere: (exerciseId) => _elsewhere.putIfAbsent(
        exerciseId,
        () => engine.gyms().any(
          (g) =>
              g.id != s.gymId &&
              engine.lastTime(gymId: g.id, exerciseId: exerciseId) != null,
        ),
      ),
      plateLine: plateMath
          ? (exerciseId, loadG) {
              final r = _plates(s.gymId, exerciseId, loadG);
              return r == null ? null : c2.plateText(r);
            }
          : null,
      plates: plateMath
          ? (exerciseId, loadG) =>
                _plates(s.gymId, exerciseId, loadG)?.exact?.perSideG
          : null,
      startingWeight: (exerciseId) => _start.putIfAbsent(
        exerciseId,
        () =>
            engine.startingLoad(gymId: s.gymId, exerciseId: exerciseId) == null
            ? null
            : engine.startingWeights()[exerciseId],
      ),
    );
  }

  // ---- plumbing ------------------------------------------------------------

  final Map<String, eng.BarSetup?> _bars = {};

  /// Per gym, lift and load: the view rebuilds every second and the plate
  /// search is not free.
  final Map<String, c2.PlateResult?> _loadings = {};

  c2.PlateResult? _plates(String gymId, String exerciseId, int loadG) =>
      _loadings.putIfAbsent('$gymId/$exerciseId/$loadG', () {
        final bar = _bars.putIfAbsent(
          '$gymId/$exerciseId',
          () => engine.barSetup(gymId: gymId, exerciseId: exerciseId),
        );
        if (bar == null) return null;
        return c2.loadBar(loadG, barG: bar.barG, pairs: bar.pairs);
      });

  eng.LoadSteps? _stepsFor(eng.SessionSnapshot s) {
    final c = s.current;
    if (c == null) return null;
    return _stepsOf(s.gymId, s.exercises[c.exercise].exerciseId);
  }

  eng.LoadSteps _stepsOf(String gymId, String id) => _steps.putIfAbsent(
    '$gymId/$id',
    () => engine.loadSteps(gymId: gymId, exerciseId: id),
  );

  Future<void> _onCurrent(
    eng.SessionSnapshot Function(eng.SessionSnapshot, eng.SnapshotSet) f,
  ) => _transition((s) {
    final set = s.currentSet;
    return set == null ? s : f(s, set);
  });

  Future<void> _transition(
    eng.SessionSnapshot Function(eng.SessionSnapshot) f,
  ) => _closing
      ? _queue
      : _enqueue(() async {
          final s = _s;
          if (s == null || s.finished) return;
          final next = f(s);
          if (identical(next, s)) return;
          await _submit(next);
        });

  /// Finish and pause (discard pauses first): a lock-screen tap that landed
  /// just before must not swallow them. [f] is applied to the current
  /// snapshot; on a collision (stale rev, the view now on the newer head) it
  /// is applied ONCE more to that head. Both are idempotent, so the retry
  /// cannot double anything. A second collision is reported as
  /// `changed_elsewhere` so the tap never fails silently. A head finished
  /// elsewhere is stored by the resync ([finishedUuid] set): false here.
  Future<bool> _submitLifecycle(
    eng.SessionSnapshot Function(eng.SessionSnapshot) f,
  ) async {
    final s0 = _s!;
    final n0 = f(s0);
    if (identical(n0, s0)) return true;
    if (await _submit(n0, quietCollision: false)) return true;
    final s1 = _s;
    if (!_caughtUp ||
        s1 == null ||
        finishedUuid != null ||
        s1.finished ||
        s1.workoutUuid != s0.workoutUuid ||
        s1.rev <= s0.rev) {
      return false;
    }
    final n1 = f(s1);
    if (identical(n1, s1)) return true;
    if (await _submit(n1, quietCollision: false)) return true;
    if (_caughtUp) {
      lastError = WorkoutPortException(
        'changed_elsewhere',
        'the workout changed on the lock screen while saving; try again',
      );
      notifyListeners();
    }
    return false;
  }

  /// The last [_submit] hit a stale rev and [_resync] caught up with a newer
  /// head of this workout (a lock-screen tap won).
  bool _caughtUp = false;

  /// True when the service accepted [next]. A stale rev that resyncs onto a
  /// newer head of this workout (a lock-screen tap won) clears [lastError]
  /// either way and sets [_caughtUp], so [_submitLifecycle] can retry without
  /// a banner flash. [quietCollision]: a head that finished elsewhere clears
  /// it too (set-level taps are simply dropped); lifecycle intents keep that
  /// 'finished' error.
  Future<bool> _submit(
    eng.SessionSnapshot next, {
    bool quietCollision = true,
  }) async {
    final base = _s!;
    if (identical(next, base)) return true;
    _caughtUp = false;
    try {
      await port.submitSnapshot(next.encode(), base.rev);
      lastError = null;
      _set(next);
      return true;
    } on WorkoutPortException catch (e) {
      lastError = e;
      if (e is StaleRevException || e.code == 'finished') {
        // Another writer moved the journal (cut 2: lock-screen Done or
        // Finish). Take the service's head; the tap is dropped rather than
        // applied twice.
        await _resync(base, quietCollision: quietCollision);
      } else {
        notifyListeners();
      }
      return false;
    } on Object catch (e) {
      lastError = e;
      notifyListeners();
      return false;
    }
  }

  /// Parse the journal head without side effects. A head finished elsewhere
  /// (lock screen) completes here with the same save-then-delete order.
  Future<void> _resync(
    eng.SessionSnapshot base, {
    bool quietCollision = true,
  }) async {
    try {
      final text = await port.readPendingJournal();
      final head = text == null ? null : eng.readJournal(text).last;
      if (head == null) {
        notifyListeners();
        return;
      }
      // A higher rev of this workout is another writer's tap (0.3 L1: the
      // lock screen) that landed first: the view catches up and this tap is
      // dropped, which is not an error to show.
      final caughtUp =
          head.workoutUuid == base.workoutUuid && head.rev > base.rev;
      _caughtUp = caughtUp;
      // The stale_rev is resolved by the catch-up, so it is gone before the
      // head is shown: a retry that follows (lifecycle intents) must not
      // flash a banner in between (0.3 L1/R1 P3). A head finished elsewhere
      // keeps its 'finished' error for a lifecycle intent.
      if (caughtUp && (quietCollision || !head.finished)) lastError = null;
      // Show the head first: if completing it fails, the view is "all
      // done" (Finish retries) rather than the stale active base.
      _set(head);
      if (head.finished) await _complete(head);
    } on Object catch (e) {
      lastError = e;
      notifyListeners();
    }
  }

  // ---- snapshots written by the service (0.3 L1: lock-screen actions) ------

  StreamSubscription<String>? _foreign;
  bool _disposed = false;

  /// Every snapshot the service accepted or wrote. Our own submits come back
  /// at a rev we already hold and are ignored; a lock-screen Done / +1 rep /
  /// Skip rest arrives at a higher rev for the same workout and is adopted,
  /// so the screen shows it and the next tap is based on it (not dropped as
  /// stale). Queued like any intent: never runs beside an in-flight submit.
  /// Ignored once this workout is stored or discarded.
  void _onSnapshot(String json) {
    if (_disposed) return;
    unawaited(
      _enqueue(() async {
        final s = _s;
        if (_disposed ||
            s == null ||
            finishedUuid != null ||
            discardedUuid != null) {
          return;
        }
        final eng.SessionSnapshot head;
        try {
          head = eng.SessionSnapshot.decode(json);
        } on Object {
          return;
        }
        if (head.workoutUuid != s.workoutUuid || head.rev <= s.rev) return;
        lastError = null;
        _set(head);
        // Finished elsewhere: store it here, same order as Finish (B1).
        if (head.finished) {
          try {
            await _complete(head);
          } on Object catch (e) {
            // Shown as all done; Finish retries (as in _resync).
            if (_disposed) return;
            lastError = e;
            notifyListeners();
          }
        }
      }),
    );
  }

  Future<void> _enqueue(Future<void> Function() job) {
    // A job still waiting when the screen is gone never runs.
    final run = _queue.then((_) => _disposed ? null : job());
    _queue = run.catchError((Object _) {});
    return run;
  }

  /// Pausing or discarding: intents made from now on are dropped.
  bool _closing = false;

  /// The session clock and rest countdown, published every tick. A tick that
  /// changes only these does not call [notifyListeners]: the live screen's
  /// clock widgets listen here, so the rest of the tree stays put.
  final ValueNotifier<LiveClock> clock = ValueNotifier(
    const LiveClock(0, null),
  );
  bool _restShown = false;

  /// Publishes the clock for the current snapshot; true when a rest started or
  /// ended since the last publish (the screen changes shape, so it rebuilds).
  bool _publishClock() {
    final v = view();
    if (v == null) return false;
    clock.value = LiveClock(v.elapsedS, v.restLeftS);
    final rest = v.restLeftS != null;
    final shape = rest != _restShown;
    _restShown = rest;
    return shape;
  }

  void _onTick() {
    if (_disposed) return;
    // A rest starting or ending changes the screen: rebuild it. Otherwise
    // only the clock widgets move.
    if (_publishClock()) super.notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    _publishClock();
    super.notifyListeners();
  }

  void _set(eng.SessionSnapshot s) {
    _s = s;
    discardFailed = false;
    _syncTimer();
    notifyListeners();
  }

  /// Ticks the clock and rest countdown once a second while a session runs.
  void _syncTimer() {
    if (_disposed) return;
    final running =
        _s != null && !_s!.finished && _s!.state == eng.SessionState.active;
    if (running && _timer == null) {
      _timer = Timer.periodic(tick, (_) => _onTick());
    } else if (!running) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _keepAwake(false);
    _disposed = true;
    unawaited(_foreign?.cancel());
    _timer?.cancel();
    // [clock] is left alone on purpose. The controller goes as soon as the live
    // route is popped, while that route is still sliding away: pausing from the
    // rest screen swaps in the set screen there, whose clock widgets then
    // listen to [clock] for the first time. It holds no resource, and nothing
    // publishes to it once [_disposed] is set.
    super.dispose();
  }
}

/// The most recently logged set of [s] (latest end time), or null.
eng.SnapshotSet? lastDoneSet(eng.SessionSnapshot s) {
  eng.SnapshotSet? best;
  for (final e in s.exercises) {
    for (final set in e.sets) {
      // A skip is undoable too (review of #40: Skip sits beside Swap and
      // Add a set, so a mis-tap needs a way back). Skip stamps endedAtMs.
      if (set.state == eng.SetState.pending) continue;
      if (best == null || (set.endedAtMs ?? 0) >= (best.endedAtMs ?? 0)) {
        best = set;
      }
    }
  }
  return best;
}

/// +/- taps not yet submitted.
class _Steps {
  _Steps(this.setId);
  final String? setId;
  int reps = 0;
  int load = 0;
}
