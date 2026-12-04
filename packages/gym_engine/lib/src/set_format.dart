/// The one set notation (U40): "10 × 22.5 kg each hand". Every screen that prints a
/// set (live, ghost, post-workout PB, progress flags, workout detail) calls
/// [formatSet]; the Kotlin lock-screen twin is SnapshotView.formatSet. Both
/// are pinned by test/fixtures/contract/setformat_v1_vectors.json (identical
/// copy in android/core/src/test/fixtures/contract).
library;

/// How a set's load reads.
enum SetUnit {
  /// kg, total (stack pin, barbell): "10 × 40 kg".
  kg,

  /// kg per hand (dumbbells): "10 × 22.5 kg each hand".
  kgEach,

  /// Bodyweight; a load, if any, is added weight.
  bodyweight,

  /// Seconds held or worked: "0:45".
  timed,
}

/// Snapshot load kind to unit. "ea" means per implement (dumbbells), as the
/// app has always shown it; a one-sided stack or cable lift reads plain kg.
SetUnit setUnitOfKind(String loadKind) => switch (loadKind) {
  'dumbbell' => SetUnit.kgEach,
  'timed' || 'distance' => SetUnit.timed,
  'stack' || 'barbell' || 'plates' => SetUnit.kg,
  _ => SetUnit.bodyweight,
};

/// Grams as kg: up to two decimals, trailing zeros trimmed ("22.5", "21.25").
String _kg(int grams) {
  final hundredths = (grams.abs() / 10).round();
  final sign = grams < 0 && hundredths != 0 ? '-' : '';
  final frac = (hundredths % 100)
      .toString()
      .padLeft(2, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return frac.isEmpty
      ? '$sign${hundredths ~/ 100}'
      : '$sign${hundredths ~/ 100}.$frac';
}

/// Seconds as m:ss (h:mm:ss from an hour).
String _clock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final ss = (s % 60).toString().padLeft(2, '0');
  if (s < 3600) return '${s ~/ 60}:$ss';
  return '${s ~/ 3600}:${(s % 3600 ~/ 60).toString().padLeft(2, '0')}:$ss';
}

/// "10 × 22.5 kg each hand", "10 × 40 kg", "12 reps", "12 × bodyweight + 10 kg",
/// "0:45". For a timed set [reps] is the seconds. Missing parts drop out:
/// no reps gives the load alone ("22.5 kg each hand"), no load on a loaded lift
/// gives the reps alone ("10 reps"). Empty when there is nothing to say.
String formatSet({int? reps, int? loadG, required SetUnit unit}) {
  switch (unit) {
    case SetUnit.timed:
      if (reps == null) return 'Timed';
      final t = _clock(reps);
      return loadG == null || loadG == 0 ? t : '$t · ${_kg(loadG)} kg';
    case SetUnit.bodyweight:
      final added = loadG == null || loadG == 0 ? null : '+ ${_kg(loadG)} kg';
      if (added == null) return reps == null ? 'bodyweight' : '$reps reps';
      return reps == null ? 'bodyweight $added' : '$reps × bodyweight $added';
    case SetUnit.kg:
    case SetUnit.kgEach:
      if (loadG == null) return reps == null ? '' : '$reps reps';
      final load =
          '${_kg(loadG)} kg${unit == SetUnit.kgEach ? ' each hand' : ''}';
      return reps == null ? load : '$reps × $load';
  }
}
