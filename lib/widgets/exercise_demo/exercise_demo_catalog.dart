import 'package:gym_engine/gym_engine.dart' as eng;

import 'exercise_demo_repository.dart';

/// Builds an [ExerciseDemoInfo] from a live `gym_engine` [eng.Catalog] and
/// [eng.Exercise] so primary/secondary muscles and coaching cues always reflect
/// `assets/exercises.json` at runtime.
ExerciseDemoInfo exerciseDemoInfoOf(eng.Catalog catalog, eng.Exercise ex) {
  final muscleNames = <String, String>{
    for (final m in catalog.muscles) m.id: m.name,
  };
  return ExerciseDemoInfo(
    exerciseId: ex.id,
    name: ex.name,
    primary: List<String>.unmodifiable(ex.primary),
    secondary: List<String>.unmodifiable(ex.secondary),
    cue: ex.cue,
    muscleNames: Map<String, String>.unmodifiable(muscleNames),
  );
}

/// Resolves [ExerciseDemoInfo] by exercise ID (or lift key `exerciseId@gymId`),
/// returning `null` if unknown to [catalog].
ExerciseDemoInfo? exerciseDemoInfoById(eng.Catalog catalog, String idOrKey) {
  final at = idOrKey.indexOf('@');
  final id = at < 0 ? idOrKey : idOrKey.substring(0, at);
  final ex = catalog.exercise(id);
  if (ex == null) return null;
  return exerciseDemoInfoOf(catalog, ex);
}
