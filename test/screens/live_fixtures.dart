import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/view_models.dart';

import 'fixtures.dart';

/// Set 3 of 3 on dumbbell bench press at the condo gym, as last time.
LiveView liveView({
  int reps = 10,
  int? loadG = 22000,
  int? targetLoadG = 22000,
  int targetReps = 10,
  int? restLeftS,
  int? restTotalS,
  List<int>? platesG,
  bool allDone = false,
  double volumeKg = 0,
  LoadUnit unit = LoadUnit.kgEach,
  String name = 'Dumbbell bench press',
  String? undoLabel,
  bool canSwap = false,
  int doneSets = 0,
  int leftSets = 0,
  int? startingWeightG,
  WorkoutType? type = WorkoutType.push,
  bool timerBlock = false,
  String? plateLine,
  bool atExerciseEnd = false,
  bool canDoLater = true,
  int restS = 90,
  String? justDone,
  List<PlanItem>? queue,
  List<int>? loadStepsG,
  String? setId,
  List<SetTile>? rail,
}) => LiveView(
  // The condo dumbbells, 2 to 24 kg by 2.
  loadStepsG: loadStepsG ?? [for (var g = 2000; g <= 24000; g += 2000) g],
  setId: setId,
  timerBlock: timerBlock,
  plateLine: plateLine,
  startingWeightG: startingWeightG,
  undoLabel: undoLabel,
  justDone: justDone,
  canSwap: canSwap,
  type: type,
  exerciseName: name,
  lift: 1,
  lifts: 5,
  // A boundary starts a fresh exercise: set 1 of N, all of it still to do.
  set: rail != null
      ? rail.indexOf(SetTile.current) + 1
      : atExerciseEnd
      ? 1
      : 3,
  sets: rail?.length ?? 3,
  rail:
      rail ??
      (atExerciseEnd
          ? const [SetTile.current, SetTile.pending, SetTile.pending]
          : const [SetTile.done, SetTile.done, SetTile.current]),
  reps: reps,
  loadG: loadG,
  unit: unit,
  targetReps: targetReps,
  targetLoadG: targetLoadG,
  lastTime: targetLoadG == null
      ? null
      : 'Last time 3 sets · 10 × 22 kg each hand',
  restS: restS,
  upNext: (queue ?? pushPlan.items).sublist(1),
  queue: queue ?? pushPlan.items,
  canDoLater: canDoLater,
  atExerciseEnd: atExerciseEnd,
  elapsedS: 12 * 60 + 40,
  restLeftS: restLeftS,
  restTotalS:
      restTotalS ??
      (restLeftS == null ? null : (restLeftS > restS ? restLeftS : restS)),
  platesG: platesG,
  allDone: allDone,
  doneSets: doneSets,
  volumeKg: volumeKg,
  leftSets: leftSets,
);
