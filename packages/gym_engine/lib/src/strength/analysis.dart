/// Offline strength analysis, computed on read from finished workouts (no
/// schema change, nothing cached). Rules: B1 strength design sections 3-4.
library;

import '../catalog.dart';
import '../model.dart';
import 'e1rm.dart';
import 'lift_detail.dart';

const int _dayMs = 86400000;

/// The window of "best e1RM" and the typo guard's prior-best look-back.
const int strengthWindowDays = 90;

/// A set is a warm-up when it opens the exercise below this share of the
/// workout's heaviest load for the exercise.
const double warmUpShare = 0.6;

/// Typo guard: above this multiple of the prior 90-day best ...
const double typoHigh = 1.2;

/// ... or below this multiple, the set is parked until confirmed.
const double typoLow = 0.4;

/// A later workout within this share of a parked value confirms it.
const double typoConfirmBand = 0.10;

/// A parked value is only confirmed by a later workout within this many
/// days of it (B51). 90 matches the best-e1RM window: a value older than the
/// window no longer informs any best, so a typo from last year cannot be
/// revived by one coincidental later set.
const int typoConfirmMaxAgeDays = 90;

/// Why a set does not count as an e1RM candidate.
enum RejectReason {
  workoutDeleted,
  skipped,
  timed,
  noLoad,
  noReps,
  warmUp,
  coldStart,
  repsOver12,

  /// The workout's top set for the lift looks like a typo; parked until a
  /// later workout lands within 10% of it, or he confirms it.
  typoUnconfirmed,
}

/// What the analysis decided about one stored set.
class SetVerdict {
  const SetVerdict({
    required this.set,
    required this.workoutUuid,
    required this.gymId,
    required this.startedAtMs,
    this.reason,
    this.e1rm,
    this.isTop = false,
    this.parkedLow = false,
  });

  final SetRecord set;
  final String workoutUuid;
  final String gymId;
  final int startedAtMs;

  /// Null when the set was eligible (it may still not be the top set).
  final RejectReason? reason;

  /// Set when the set is eligible, or parked as [RejectReason.typoUnconfirmed].
  final E1rm? e1rm;

  /// The workout's top set for the exercise that counts.
  final bool isTop;

  /// With [RejectReason.typoUnconfirmed]: parked for being far lighter than
  /// the prior best (else far heavier).
  final bool parkedLow;

  bool get rejected => reason != null;
}

/// The e1RM a workout contributed for one exercise.
class StrengthPoint {
  const StrengthPoint({
    required this.exerciseId,
    required this.workoutUuid,
    required this.gymId,
    required this.startedAtMs,
    required this.setId,
    required this.loadG,
    required this.reps,
    required this.e1rm,
  });

  final String exerciseId;
  final String workoutUuid;
  final String gymId;
  final int startedAtMs;
  final String setId;
  final int loadG;
  final int reps;
  final E1rm e1rm;
}

/// The best e1RM for an exercise in the window, with what it came from.
class ExerciseStrength {
  const ExerciseStrength({
    required this.exerciseId,
    required this.best,
    required this.bestSolid,
    required this.points,
    required this.rejected,
    this.gymId,
  });

  final String exerciseId;

  /// Set for per-gym (stack/machine) lifts: the gym the numbers belong to.
  /// Null for lifts merged across gyms (barbell, dumbbell, bodyweight).
  final String? gymId;

  /// Max e1RM in the window, rough sets included.
  final StrengthPoint best;

  /// Max over sets of 10 reps or fewer (a workout's best solid set counts
  /// even when a rough set was its top); null when only rough sets exist
  /// ("needs a heavier set").
  final StrengthPoint? bestSolid;

  /// Every counted workout's top point in the window, oldest first.
  final List<StrengthPoint> points;

  /// Rejected sets for this exercise in the window.
  final List<SetVerdict> rejected;
}

/// A new all-time best e1RM (non-rough only).
class PbEntry {
  const PbEntry({required this.point, required this.previousG});
  final StrengthPoint point;

  /// The best before this one; null for the first-ever.
  final double? previousG;
}

/// Hard sets of one muscle in one week.
class HardSets {
  const HardSets({this.primary = 0, this.secondary = 0});
  final int primary;
  final int secondary;

  /// Sets that name the muscle as primary or secondary (no fractions).
  int get total => primary + secondary;

  @override
  bool operator ==(Object other) =>
      other is HardSets &&
      other.primary == primary &&
      other.secondary == secondary;

  @override
  int get hashCode => Object.hash(primary, secondary);

  @override
  String toString() => 'HardSets($primary+$secondary)';
}

/// One training week, Monday to Sunday in the workouts' own local time.
class WeeklyStrength {
  const WeeklyStrength({
    required this.weekStart,
    required this.workouts,
    required this.volumeGReps,
    required this.hardSetsByMuscle,
    this.hardSetsByLane = const {},
  });

  /// Monday, as a UTC midnight DateTime holding the local calendar date.
  final DateTime weekStart;
  final int workouts;

  /// Load x reps over every counted reps set (warm-ups included), gram-reps.
  final int volumeGReps;

  /// Muscle id -> hard sets. Only muscles with a set appear.
  final Map<String, HardSets> hardSetsByMuscle;

  /// Lane name (Push, Pull, Legs, Core) -> hard sets, each set counted ONCE
  /// under the lane that owns its first primary muscle. Summing
  /// [hardSetsByMuscle] over a lane's muscles counts a set once per muscle it
  /// works, so it cannot say how many sets a lane had.
  final Map<String, int> hardSetsByLane;

  double get volumeKgReps => volumeGReps / 1000;
}

/// The analysis. Built from the finished workouts; every query is a read
/// over the result. [nowMs] is the injected clock (UTC epoch ms).
///
/// Lifts on a weight stack (catalog load `stack`) are per gym: the typo
/// guard, bests and PBs never merge two gyms' stacks. Everything else
/// (barbell, dumbbell, bodyweight) is merged across gyms.
///
/// Hard sets count every done reps set that is not a warm-up, including
/// cold-start sets and sets parked by the typo guard. On a ramp such as
/// 40/60/80/100 kg only sets below 60% of the heaviest (40) are warm-ups, so
/// 60 and 80 are hard sets.
class StrengthAnalysis {
  StrengthAnalysis({
    required Iterable<WorkoutRecord> workouts,
    required this.catalog,
    required this.nowMs,
    Set<String> deletedUuids = const {},
    Set<String> confirmedSetIds = const {},
  }) : _confirmed = confirmedSetIds {
    final list = workouts.toList()
      ..sort((a, b) {
        final c = a.startedAtMs.compareTo(b.startedAtMs);
        return c != 0 ? c : a.uuid.compareTo(b.uuid);
      });
    for (final w in list) {
      if (deletedUuids.contains(w.uuid)) {
        _deleted.add(w);
      } else {
        _live.add(w);
      }
    }
    _classify(list);
  }

  final Catalog catalog;
  final int nowMs;
  final Set<String> _confirmed;
  final List<WorkoutRecord> _deleted = [];
  final List<WorkoutRecord> _live = [];
  final List<SetVerdict> _verdicts = [];

  /// Verdicts by exercise id, in chronological order.
  final Map<String, List<SetVerdict>> _byExercise = {};

  /// Per-gym lift -> gym of the newest live workout that contains it.
  final Map<String, String> _lastGym = {};

  /// (lift, gym) pairs with a loaded set in a live workout read so far.
  final Set<(String, String)> _doneAt = {};

  /// Set ids that are warm-ups.
  final Set<String> _warmUps = {};

  /// Set ids parked by the typo guard and never confirmed.
  final Set<String> _parkedIds = {};

  /// The parked ids that were parked for being too light.
  final Set<String> _parkedLow = {};

  /// Accepted lift-days by group key, oldest first.
  final Map<String, List<_LiftDay>> _days = {};

  /// Every set with its verdict (deleted workouts included).
  List<SetVerdict> get verdicts => List.unmodifiable(_verdicts);

  bool _perGym(String exerciseId) =>
      catalog.exercise(exerciseId)?.load == 'stack';

  String _group(String exerciseId, String gymId) =>
      _perGym(exerciseId) ? '$exerciseId@$gymId' : exerciseId;

  static RejectReason? _staticReason(SetRecord s) {
    if (s.skipped) return RejectReason.skipped;
    if (s.kind == SetKind.timed) return RejectReason.timed;
    if ((s.loadG ?? 0) <= 0) return RejectReason.noLoad;
    if ((s.reps ?? 0) < 1) return RejectReason.noReps;
    return null;
  }

  /// Epley without the 12-rep cap, only for the typo screen.
  static double _rawEpley(SetRecord s) =>
      s.reps == 1 ? s.loadG!.toDouble() : s.loadG! * (1 + s.reps! / 30);

  void _classify(List<WorkoutRecord> all) {
    final raws = <_Raw>[];
    final parked = <String, List<_Parked>>{};
    for (final w in all) {
      if (_deleted.contains(w)) {
        for (final s in w.sets) {
          raws.add(_Raw(w, s)..reason = RejectReason.workoutDeleted);
        }
        continue;
      }
      final byEx = <String, List<SetRecord>>{};
      for (final s in w.sets) {
        (byEx[s.exerciseId] ??= []).add(s);
        if (_perGym(s.exerciseId)) _lastGym[s.exerciseId] = w.gymId;
      }
      final exIds = byEx.keys.toList()
        ..sort((a, b) {
          final c = byEx[a]!.first.exercisePosition.compareTo(
            byEx[b]!.first.exercisePosition,
          );
          return c != 0 ? c : a.compareTo(b);
        });
      for (final exId in exIds) {
        final sets = byEx[exId]!
          ..sort((a, b) {
            final c = a.setOrdinal.compareTo(b.setOrdinal);
            return c != 0 ? c : a.setId.compareTo(b.setId);
          });
        _liftDay(w, exId, sets, raws, parked);
      }
    }
    // Final verdicts.
    final topIds = <String>{
      for (final days in _days.values)
        for (final d in days) d.point.setId,
    };
    for (final r in raws) {
      final id = r.set.setId;
      final isParked = _parkedIds.contains(id);
      final v = SetVerdict(
        set: r.set,
        workoutUuid: r.w.uuid,
        gymId: r.w.gymId,
        startedAtMs: r.w.startedAtMs,
        reason: isParked ? RejectReason.typoUnconfirmed : r.reason,
        e1rm: r.e1rm,
        isTop: !isParked && r.reason == null && topIds.contains(id),
        parkedLow: isParked && _parkedLow.contains(id),
      );
      _verdicts.add(v);
      (_byExercise[r.set.exerciseId] ??= []).add(v);
    }
  }

  void _liftDay(
    WorkoutRecord w,
    String exId,
    List<SetRecord> sets,
    List<_Raw> raws,
    Map<String, List<_Parked>> parkedByGroup,
  ) {
    final group = _group(exId, w.gymId);
    final prior = _priorBest(group, w.startedAtMs);
    bool confirmed(SetRecord s) => _confirmed.contains(s.setId);
    bool high(SetRecord s) =>
        prior != null &&
        (s.loadG ?? 0) > 0 &&
        (s.reps ?? 0) >= 1 &&
        !confirmed(s) &&
        _rawEpley(s) > typoHigh * prior;

    // Warm-ups: the reference is the heaviest load of the exercise, capped
    // at 1.2x the prior best so a typo cannot raise the bar, and real sets
    // that look too heavy (so are parked) still keep the warm-ups below them.
    final loaded = [
      for (final s in sets)
        if (s.counts && s.kind == SetKind.reps && (s.loadG ?? 0) > 0) s,
    ];
    final warm = <String>{};
    if (loaded.length >= 2) {
      final cap = prior == null ? double.infinity : typoHigh * prior;
      final heaviest = loaded
          .map((s) => s.loadG! > cap ? cap : s.loadG!.toDouble())
          .reduce((a, b) => a > b ? a : b);
      for (final s in loaded) {
        if (s.loadG! < warmUpShare * heaviest) {
          warm.add(s.setId);
        } else {
          break;
        }
      }
    }
    _warmUps.addAll(warm);

    // A picked weight is a guess only the first time he does the lift at a
    // gym. After a session here (a swap can still come without a weight, when
    // that session is held back as a likely typo) he knows what he lifts.
    final firstHere = loaded.isEmpty || !_doneAt.contains((exId, w.gymId));
    if (loaded.isNotEmpty) _doneAt.add((exId, w.gymId));

    final cands = <_Raw>[];
    for (final s in sets) {
      final r = _Raw(w, s);
      raws.add(r);
      r.reason =
          _staticReason(s) ??
          (warm.contains(s.setId) ? RejectReason.warmUp : null) ??
          (s.completion == Completion.coldStart && (firstHere || nowMs > 0)
              ? RejectReason.coldStart
              : null);
      if (r.reason != null) continue;
      final e = e1rm(s.loadG, s.reps);
      if (e == null) {
        r.reason = RejectReason.repsOver12;
        continue;
      }
      r.e1rm = e;
      cands.add(r);
    }
    if (cands.isEmpty) return;

    // High outliers are parked set by set; they are not candidates.
    final outliers = [
      for (final c in cands)
        if (high(c.set)) c,
    ];
    final keep = [
      for (final c in cands)
        if (!high(c.set)) c,
    ];
    _Raw? better(_Raw? a, _Raw b) {
      if (a == null) return b;
      final c = b.e1rm!.grams.compareTo(a.e1rm!.grams);
      if (c != 0) return c > 0 ? b : a;
      final l = b.set.loadG!.compareTo(a.set.loadG!);
      if (l != 0) return l > 0 ? b : a;
      final o = b.set.setOrdinal.compareTo(a.set.setOrdinal);
      if (o != 0) return o < 0 ? b : a;
      return b.set.setId.compareTo(a.set.setId) < 0 ? b : a;
    }

    _Raw? top, solid;
    for (final c in keep) {
      top = better(top, c);
      if (!c.e1rm!.rough) solid = better(solid, c);
    }
    _Raw? outTop;
    for (final c in outliers) {
      outTop = better(outTop, c);
    }
    StrengthPoint pointOf(_Raw r) => StrengthPoint(
      exerciseId: exId,
      workoutUuid: w.uuid,
      gymId: w.gymId,
      startedAtMs: w.startedAtMs,
      setId: r.set.setId,
      loadG: r.set.loadG!,
      reps: r.set.reps!,
      e1rm: r.e1rm!,
    );

    _LiftDay? day;
    if (top != null) {
      final low =
          prior != null &&
          !confirmed(top.set) &&
          top.e1rm!.grams < typoLow * prior;
      if (low) {
        // The best set is implausibly light: park it, no point.
        _parkedIds.add(top.set.setId);
        _parkedLow.add(top.set.setId);
        (parkedByGroup[group] ??= []).add(
          _Parked(pointOf(top), solid == null ? null : pointOf(solid), [
            top.set.setId,
          ]),
        );
      } else {
        day = _LiftDay(pointOf(top), solid == null ? null : pointOf(solid));
      }
    }
    _Parked? newlyParked;
    if (outTop != null) {
      final ids = [for (final o in outliers) o.set.setId];
      _parkedIds.addAll(ids);
      final solidOut = outliers
          .where((o) => !o.e1rm!.rough)
          .fold<_Raw?>(null, better);
      newlyParked = _Parked(
        pointOf(outTop),
        solidOut == null ? null : pointOf(solidOut),
        ids,
      );
      (parkedByGroup[group] ??= []).add(newlyParked);
    }
    if (day != null) _addDay(group, day);
    // A later workout within 10% confirms earlier parked values.
    final refs = <double>[
      if (day != null) day.point.e1rm.grams,
      if (newlyParked != null) newlyParked.point.e1rm.grams,
    ];
    final list = parkedByGroup[group] ?? const <_Parked>[];
    var changed = true;
    while (changed) {
      changed = false;
      for (final p in list) {
        if (p.confirmed) continue;
        final a = p.point.e1rm.grams;
        final earlier = p.point.startedAtMs < w.startedAtMs;
        final fresh =
            w.startedAtMs - p.point.startedAtMs <=
            typoConfirmMaxAgeDays * 86400000;
        final hit =
            earlier &&
            fresh &&
            refs.any((b) => (b - a).abs() <= typoConfirmBand * a);
        if (hit) {
          _confirm(group, p);
          changed = true;
          // The fresh parked value is consistent with a confirmed one.
          if (newlyParked != null && !newlyParked.confirmed) {
            final b = newlyParked.point.e1rm.grams;
            if ((b - a).abs() <= typoConfirmBand * a) {
              _confirm(group, newlyParked);
            }
          }
        }
      }
    }
  }

  void _confirm(String group, _Parked p) {
    p.confirmed = true;
    _parkedIds.removeAll(p.setIds);
    _addDay(group, _LiftDay(p.point, p.solid));
  }

  /// Adds a lift-day in time order; a second day for the same workout is
  /// merged into one (best top, best solid).
  void _addDay(String group, _LiftDay d) {
    final list = _days[group] ??= [];
    final i = list.indexWhere(
      (x) => x.point.workoutUuid == d.point.workoutUuid,
    );
    if (i >= 0) {
      list[i] = list[i].merge(d);
      return;
    }
    var at = list.length;
    while (at > 0 && list[at - 1].point.startedAtMs > d.point.startedAtMs) {
      at--;
    }
    list.insert(at, d);
  }

  /// Best accepted top e1RM in the 90 days before [atMs], grams; null if
  /// none. Scans back from the newest day and stops at the window edge.
  double? _priorBest(String group, int atMs) {
    final list = _days[group];
    if (list == null) return null;
    final from = atMs - strengthWindowDays * _dayMs;
    double? best;
    for (var i = list.length - 1; i >= 0; i--) {
      final t = list[i].point.startedAtMs;
      if (t < from) break;
      if (t >= atMs) continue;
      final g = list[i].point.e1rm.grams;
      if (best == null || g > best) best = g;
    }
    return best;
  }

  // ---- queries ----

  bool _inWindow(int ms) =>
      ms <= nowMs && ms >= nowMs - strengthWindowDays * _dayMs;

  /// The group key a query means. A per-gym lift with no [gymId] resolves to
  /// the gym of its newest accepted point (never a merge of gyms).
  String? _resolve(String exerciseId, String? gymId) {
    if (!_perGym(exerciseId)) return exerciseId;
    if (gymId != null) return '$exerciseId@$gymId';
    final g = _lastGym[exerciseId];
    return g == null ? null : '$exerciseId@$g';
  }

  /// Best e1RM per lift over the last 90 days. Keys are the exercise id for
  /// merged lifts, but `id@gym` (e.g. `leg-press@g1`) for stack lifts, which
  /// are per gym: callers must not look those up by exercise id alone (use
  /// [bestFor]). With [gymId], only that gym's lifts.
  Map<String, ExerciseStrength> bestIn90Days({String? gymId}) {
    final out = <String, ExerciseStrength>{};
    for (final key in _days.keys) {
      final at = key.indexOf('@');
      final ex = at < 0 ? key : key.substring(0, at);
      final g = at < 0 ? null : key.substring(at + 1);
      if (gymId != null && g != null && g != gymId) continue;
      final r = _strengthFor(ex, key, g, gymFilter: g == null ? gymId : null);
      if (r != null) out[key] = r;
    }
    return out;
  }

  /// [gymId] limits merged lifts to one gym's workouts and picks the gym of a
  /// per-gym lift (default: the one trained most recently).
  ExerciseStrength? bestFor(String exerciseId, {String? gymId}) {
    final key = _resolve(exerciseId, gymId);
    if (key == null) return null;
    final at = key.indexOf('@');
    return _strengthFor(
      exerciseId,
      key,
      at < 0 ? null : key.substring(at + 1),
      gymFilter: at < 0 ? gymId : null,
    );
  }

  ExerciseStrength? _strengthFor(
    String exerciseId,
    String key,
    String? lockedGym, {
    String? gymFilter,
  }) {
    final days = [
      for (final d in _days[key] ?? const <_LiftDay>[])
        if (_inWindow(d.point.startedAtMs) &&
            (gymFilter == null || d.point.gymId == gymFilter))
          d,
    ];
    if (days.isEmpty) return null;
    StrengthPoint? best, solid;
    for (final d in days) {
      if (best == null || d.point.e1rm.grams > best.e1rm.grams) best = d.point;
      final sp = d.solid;
      if (sp != null && (solid == null || sp.e1rm.grams > solid.e1rm.grams)) {
        solid = sp;
      }
    }
    final g = lockedGym ?? gymFilter;
    return ExerciseStrength(
      exerciseId: exerciseId,
      gymId: lockedGym,
      best: best!,
      bestSolid: solid,
      points: [for (final d in days) d.point],
      rejected: [
        for (final v in _byExercise[exerciseId] ?? const <SetVerdict>[])
          if (v.rejected &&
              _inWindow(v.startedAtMs) &&
              (g == null || v.gymId == g))
            v,
      ],
    );
  }

  /// Rejected sets, oldest workout first; optionally for one exercise.
  List<SetVerdict> rejectedSets({String? exerciseId}) => [
    for (final v
        in exerciseId == null
            ? _verdicts
            : (_byExercise[exerciseId] ?? const <SetVerdict>[]))
      if (v.rejected) v,
  ];

  /// All-time PB history for a lift: each workout's best non-rough set that
  /// beat every earlier one, oldest first. Window-independent. Per-gym lifts
  /// follow the same gym rule as [bestFor].
  List<PbEntry> pbHistory(String exerciseId, {String? gymId}) {
    final key = _resolve(exerciseId, gymId);
    if (key == null) return const [];
    final at = key.indexOf('@');
    final filter = at < 0 ? gymId : null;
    final out = <PbEntry>[];
    double? best;
    for (final d in _days[key] ?? const <_LiftDay>[]) {
      final p = d.solid;
      if (p == null) continue;
      if (filter != null && p.gymId != filter) continue;
      if (best == null || p.e1rm.grams > best) {
        out.add(PbEntry(point: p, previousG: best));
        best = p.e1rm.grams;
      }
    }
    return out;
  }

  /// F5: the lift page for one lift. [gymId] picks the gym of a per-gym lift
  /// (default: the one trained most recently, as [bestFor]) and limits a
  /// merged lift to one gym's workouts when given. [tzOffsetMin] places "this
  /// week" (as [weekly]). Null when the lift has no stored set at all.
  LiftDetail? liftDetail(String exerciseId, {String? gymId, int? tzOffsetMin}) {
    final key = _resolve(exerciseId, gymId);
    if (key == null) return null;
    final at = key.indexOf('@');
    final locked = at < 0 ? null : key.substring(at + 1);
    final gym = locked ?? gymId;
    final live = {for (final w in _live) w.uuid: w};
    final verdicts = [
      for (final v in _byExercise[exerciseId] ?? const <SetVerdict>[])
        if (live.containsKey(v.workoutUuid) && (gym == null || v.gymId == gym))
          v,
    ];
    if (verdicts.isEmpty) return null;
    final es = _strengthFor(
      exerciseId,
      key,
      locked,
      gymFilter: locked == null ? gymId : null,
    );
    final allDays = [
      for (final d in _days[key] ?? const <_LiftDay>[])
        if (gym == null || d.point.gymId == gym) d.point,
    ];
    final inWin = [
      for (final p in allDays)
        if (_inWindow(p.startedAtMs)) p,
    ];
    final change = inWin.length < 2 || inWin.first.e1rm.grams <= 0
        ? null
        : (inWin.last.e1rm.grams - inWin.first.e1rm.grams) /
              inWin.first.e1rm.grams;

    final byWorkout = <String, List<SetVerdict>>{};
    for (final v in verdicts) {
      if (v.reason == RejectReason.skipped || v.reason == RejectReason.timed) {
        continue;
      }
      (byWorkout[v.workoutUuid] ??= []).add(v);
    }
    for (final l in byWorkout.values) {
      l.sort((a, b) => a.set.setOrdinal.compareTo(b.set.setOrdinal));
    }

    // Rep maxes: heaviest load for at least n reps. Sets that counted feed
    // them directly. Sets over 12 reps (no e1RM) and first-session guesses
    // (cold start) are real lifts too, but nothing checked them for typos, so
    // they pass a plausibility band first: not above 10% over the heaviest
    // counted load of the lift, or, with nothing counted yet, not above twice
    // the median of those sets.
    int? heaviestCounted;
    for (final v in verdicts) {
      final l = v.set.loadG;
      if (v.reason == null && l != null && l > 0) {
        if (heaviestCounted == null || l > heaviestCounted) heaviestCounted = l;
      }
    }
    final unchecked = [
      for (final v in verdicts)
        if ((v.reason == RejectReason.repsOver12 ||
                v.reason == RejectReason.coldStart) &&
            (v.set.loadG ?? 0) > 0 &&
            (v.set.reps ?? 0) >= 1)
          v,
    ];
    final int? ceiling;
    if (heaviestCounted != null) {
      ceiling = (heaviestCounted * (1 + typoConfirmBand)).floor();
    } else if (unchecked.isEmpty) {
      ceiling = null;
    } else {
      final loads = [for (final v in unchecked) v.set.loadG!]..sort();
      ceiling = loads[loads.length ~/ 2] * 2;
    }
    bool plausible(SetVerdict v) => switch (v.reason) {
      RejectReason.typoUnconfirmed => false,
      RejectReason.repsOver12 || RejectReason.coldStart =>
        ceiling == null || (v.set.loadG ?? 0) <= ceiling,
      _ => true,
    };

    // Warm-ups: the stats' own (under 60% of the day's heaviest load) and the
    // easy sets on the way up. Only plausible sets set that bar. The set the
    // workout summary names as a best is no warm-up.
    final bests = _bestWhenLogged(exerciseId);
    final warm = <String>{};
    for (final l in byWorkout.values) {
      final real = [for (final v in l.where(plausible)) v];
      final easy = easyOpeners([
        for (final v in real) (reps: v.set.reps, loadG: v.set.loadG),
      ]);
      for (var i = 0; i < real.length; i++) {
        final id = real[i].set.setId;
        if (bests.contains(id)) continue;
        if (real[i].reason == RejectReason.warmUp || easy.contains(i)) {
          warm.add(id);
        }
      }
    }

    void ladder(Map<int, RepBest> into, SetVerdict v) {
      final r = v.set.reps, l = v.set.loadG;
      if (r == null || l == null || l <= 0) return;
      for (final n in repMaxLadder) {
        if (r < n) continue;
        final b = into[n];
        final better =
            b == null ||
            l > b.loadG ||
            (l == b.loadG &&
                (r > b.reps || (r == b.reps && v.startedAtMs < b.startedAtMs)));
        if (!better) continue;
        into[n] = RepBest(
          loadG: l,
          reps: r,
          startedAtMs: v.startedAtMs,
          workoutUuid: v.workoutUuid,
        );
      }
    }

    // [all]: the heaviest for at least n reps, without the stats' own
    // warm-ups. [working]: the same without the easy sets on the way up.
    final all = <int, RepBest>{}, working = <int, RepBest>{};
    for (final v in [
      for (final v in verdicts)
        if (v.reason == null ||
            (v.reason == RejectReason.warmUp && bests.contains(v.set.setId)))
          v,
      ...unchecked.where(plausible),
    ]) {
      ladder(all, v);
      if (!warm.contains(v.set.setId)) ladder(working, v);
    }

    // Sessions, newest first; weekly volume of this lift.
    final sessions = [
      for (final e in byWorkout.entries)
        if (e.value.isNotEmpty)
          LiftSession(
            workoutUuid: e.key,
            startedAtMs: live[e.key]!.startedAtMs,
            tzOffsetMin: live[e.key]!.tzOffsetMin,
            gymId: live[e.key]!.gymId,
            sets: [
              for (final v in e.value)
                LiftSessionSet(
                  setId: v.set.setId,
                  reps: v.set.reps,
                  loadG: v.set.loadG,
                  counted:
                      v.reason == null || v.reason == RejectReason.repsOver12,
                  warmUp: warm.contains(v.set.setId),
                  flagged: v.reason == RejectReason.typoUnconfirmed,
                ),
            ],
          ),
    ]..sort((a, b) => b.startedAtMs.compareTo(a.startedAtMs));

    final volByWeek = <int, int>{};
    for (final v in verdicts) {
      if (v.reason == RejectReason.typoUnconfirmed) continue;
      final w = live[v.workoutUuid]!;
      final k = _weekStart(w).millisecondsSinceEpoch;
      volByWeek[k] = (volByWeek[k] ?? 0) + v.set.volumeGReps;
    }
    final offset = tzOffsetMin ?? (_live.isEmpty ? 0 : _live.last.tzOffsetMin);
    final thisWeek = _mondayOf(
      DateTime.fromMillisecondsSinceEpoch(nowMs + offset * 60000, isUtc: true),
    );
    int vol(int back) =>
        volByWeek[thisWeek
            .subtract(Duration(days: 7 * back))
            .millisecondsSinceEpoch] ??
        0;
    final avg4 = (vol(1) + vol(2) + vol(3) + vol(4)) / 4;

    return LiftDetail(
      exerciseId: exerciseId,
      gymId: locked,
      best: es?.best,
      bestSolid: es?.bestSolid,
      points: allDays,
      changePct: change,
      repMaxesG: {for (final e in all.entries) e.key: e.value.loadG},
      repBests: working,
      changeFrom: change == null ? null : inWin.first,
      changeTo: change == null ? null : inWin.last,
      weekVolumeGReps: vol(0),
      avg4WeekVolumeGReps: avg4,
      sessions: sessions,
    );
  }

  /// The sets the workout summary names as a best ([liftBestOf]), one load and
  /// rep count per workout at most. Over every gym, as the summary.
  Set<String> _bestWhenLogged(String exerciseId) {
    final out = <String>{};
    final before = <SetRecord>[];
    for (final w in _live) {
      final now = [
        for (final s in w.sets)
          if (s.exerciseId == exerciseId && s.counts) s,
      ];
      for (final s in now) {
        final was = before.where((b) => b.loadG == s.loadG);
        final asMany = before.where((b) => (b.reps ?? 0) >= (s.reps ?? 0));
        if ((was.isNotEmpty &&
                was.every((b) => (b.reps ?? 0) < (s.reps ?? 0))) ||
            (asMany.isNotEmpty &&
                asMany.every((b) => (b.loadG ?? 0) < (s.loadG ?? 0)))) {
          out.add(s.setId);
        }
      }
      before.addAll(now);
    }
    return out;
  }

  /// Weekly volume and hard sets for the last [weeks] weeks, ending with the
  /// week that holds [nowMs]; empty weeks are included. Oldest first. Volume
  /// leaves out sets parked by the typo guard.
  List<WeeklyStrength> weekly({int weeks = 12, int? tzOffsetMin}) {
    final byWeek = <int, _WeekAcc>{};
    for (final w in _live) {
      final key = _weekStart(w).millisecondsSinceEpoch;
      final acc = byWeek[key] ??= _WeekAcc();
      acc.workouts++;
      for (final s in w.sets) {
        if (!_parkedIds.contains(s.setId)) acc.volume += s.volumeGReps;
        if (!_isHardSet(s)) continue;
        final ex = catalog.exercise(s.exerciseId);
        if (ex == null) continue;
        for (final m in ex.primary) {
          acc.primary[m] = (acc.primary[m] ?? 0) + 1;
        }
        final lane = ex.primary.isEmpty ? null : _laneOf(ex.primary.first);
        if (lane != null) acc.lane[lane] = (acc.lane[lane] ?? 0) + 1;
        for (final m in ex.secondary) {
          if (ex.primary.contains(m)) continue;
          acc.secondary[m] = (acc.secondary[m] ?? 0) + 1;
        }
      }
    }
    // `nowMs` has no stored offset: the newest workout's offset is the best
    // local guess, else UTC.
    final offset = tzOffsetMin ?? (_live.isEmpty ? 0 : _live.last.tzOffsetMin);
    final thisWeek = _mondayOf(
      DateTime.fromMillisecondsSinceEpoch(nowMs + offset * 60000, isUtc: true),
    );
    return [
      for (var i = weeks - 1; i >= 0; i--)
        _week(thisWeek.subtract(Duration(days: 7 * i)), byWeek),
    ];
  }

  WeeklyStrength _week(DateTime start, Map<int, _WeekAcc> byWeek) {
    final a = byWeek[start.millisecondsSinceEpoch];
    if (a == null) {
      return WeeklyStrength(
        weekStart: start,
        workouts: 0,
        volumeGReps: 0,
        hardSetsByMuscle: const {},
        hardSetsByLane: const {},
      );
    }
    final ms = {...a.primary.keys, ...a.secondary.keys}.toList()..sort();
    return WeeklyStrength(
      weekStart: start,
      workouts: a.workouts,
      volumeGReps: a.volume,
      hardSetsByMuscle: {
        for (final m in ms)
          m: HardSets(
            primary: a.primary[m] ?? 0,
            secondary: a.secondary[m] ?? 0,
          ),
      },
      hardSetsByLane: Map.unmodifiable(a.lane),
    );
  }

  /// The lane (workout type name) that owns [muscle]; null for none.
  static String? _laneOf(String muscle) {
    for (final t in workoutTypes) {
      if (t.id != 'engine' && t.muscles.contains(muscle)) return t.name;
    }
    return null;
  }

  /// A hard set: a done reps set with at least one rep that is not a
  /// warm-up. Cold-start and parked sets still count (the effort happened).
  bool _isHardSet(SetRecord s) =>
      s.counts &&
      s.kind == SetKind.reps &&
      (s.reps ?? 0) >= 1 &&
      !_warmUps.contains(s.setId);

  static DateTime _weekStart(WorkoutRecord w) => _mondayOf(w.localStart);

  static DateTime _mondayOf(DateTime local) {
    final d = DateTime.utc(local.year, local.month, local.day);
    return d.subtract(Duration(days: d.weekday - DateTime.monday));
  }
}

class _Raw {
  _Raw(this.w, this.set);
  final WorkoutRecord w;
  final SetRecord set;
  RejectReason? reason;
  E1rm? e1rm;
}

/// One workout's accepted result for a lift: its top point, and its best
/// non-rough point (which differs when the top was a rough 11-12 rep set).
class _LiftDay {
  const _LiftDay(this.point, this.solid);
  final StrengthPoint point;
  final StrengthPoint? solid;

  _LiftDay merge(_LiftDay o) {
    final p = o.point.e1rm.grams > point.e1rm.grams ? o.point : point;
    StrengthPoint? s = solid;
    final os = o.solid;
    if (os != null && (s == null || os.e1rm.grams > s.e1rm.grams)) s = os;
    return _LiftDay(p, s);
  }
}

class _Parked {
  _Parked(this.point, this.solid, this.setIds);
  final StrengthPoint point;
  final StrengthPoint? solid;
  final List<String> setIds;
  bool confirmed = false;
}

class _WeekAcc {
  int workouts = 0;
  int volume = 0;
  final Map<String, int> primary = {};
  final Map<String, int> secondary = {};
  final Map<String, int> lane = {};
}
