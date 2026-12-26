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
  bool canSwapThen = false,
  int doneSets = 0,
  int leftSets = 0,
  int? startingWeightG,
  String? lastTime,
  bool doneElsewhere = false,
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
  List<LiveSetRow> setRows = const [],
  EasierChoice? easier,
}) => LiveView(
  setRows: setRows,
  easier: easier,
  // The condo dumbbells, 2 to 24 kg by 2.
  loadStepsG: loadStepsG ?? [for (var g = 2000; g <= 24000; g += 2000) g],
  setId: setId,
  timerBlock: timerBlock,
  plateLine: plateLine,
  startingWeightG: startingWeightG,
  undoLabel: undoLabel,
  justDone: justDone,
  canSwap: canSwap,
  canSwapThen: canSwapThen,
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
  lastTime:
      lastTime ??
      (targetLoadG == null ? null : 'Last time 3 sets · 10 × 22 kg each hand'),
  doneElsewhere: doneElsewhere,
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

/// Sets 1 and 2 of [liveView]'s lift logged, set 3 to come. [second]: the
/// reps set 2 got of the 10 planned.
List<LiveSetRow> benchRows({
  int second = 10,
  int nextLoadG = 22000,
  int nextReps = 10,
}) => [
  const LiveSetRow(ordinal: 1, tile: SetTile.done, reps: 10, loadG: 22000),
  LiveSetRow(
    ordinal: 2,
    tile: SetTile.done,
    reps: second,
    loadG: 22000,
    short: 10 - second,
  ),
  LiveSetRow(
    ordinal: 3,
    tile: SetTile.current,
    reps: nextReps,
    loadG: nextLoadG,
  ),
];

/// Two reps short at 22 kg: 20 kg is offered.
EasierChoice easierChoice({bool using = false}) => EasierChoice(
  afterSet: 2,
  plannedReps: 10,
  short: 2,
  loadG: 20000,
  reps: 10,
  keepLoadG: 22000,
  keepReps: 8,
  using: using,
);

/// The rest after that set, with the lighter choice taken or not.
LiveView easierView({bool using = false}) => liveView(
  restLeftS: 72,
  reps: using ? 10 : 8,
  loadG: using ? 20000 : 22000,
  doneSets: 2,
  leftSets: 13,
  undoLabel: 'Dumbbell bench press 8 × 22 kg each hand',
  setRows: benchRows(
    second: 8,
    nextLoadG: using ? 20000 : 22000,
    nextReps: using ? 10 : 8,
  ),
  easier: easierChoice(using: using),
);
