import 'package:gym_engine/gym_engine.dart' as eng;

import 'progress_model.dart' show loadConfirmed;

/// Finished workouts, read once, for the numbers of one lift at a time
/// (Features.restStats). Read only: nothing here writes or starts anything.
class LiftHistory {
  LiftHistory._(this._all, this._confirmed);

  /// Everything in [store] but the running workout [except]. Throws what the
  /// store throws; the caller decides what a failed read means.
  factory LiftHistory.read(eng.HistoryStore store, {String? except}) {
    final all = [
      for (final w in store.workouts())
        if (w.uuid != except) w,
    ];
    final sets = {
      for (final w in all)
        for (final x in w.sets) x.setId: x,
    };
    // A confirmed typo flag holds only while the set is as confirmed.
    return LiftHistory._(all, {
      for (final k in loadConfirmed(store))
        if (sets[k.setId]?.loadG == k.loadG && sets[k.setId]?.reps == k.reps)
          k.setId,
    });
  }

  final List<eng.WorkoutRecord> _all;
  final Set<String> _confirmed;
  final Map<String, List<eng.WorkoutRecord>> _perLift = {};

  /// Stats for [exerciseId], counting what [today] holds of it (which may be
  /// nothing yet).
  eng.RestStats stats(
    String exerciseId, {
    required eng.WorkoutRecord today,
    required eng.Catalog catalog,
  }) => eng.restStats(
    exerciseId: exerciseId,
    history: _perLift.putIfAbsent(
      exerciseId,
      () => eng.liftHistory(_all, exerciseId),
    ),
    today: today,
    catalog: catalog,
    confirmedSetIds: _confirmed,
  );
}
