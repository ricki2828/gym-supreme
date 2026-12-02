import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/live_controller.dart' show PlanResult;
import 'package:gym_supreme/widgets/rest_planner.dart';

eng.PlanCandidate cand(
  String id,
  String name, {
  List<String> primary = const ['chest'],
  String equipment = 'Dumbbells',
  ({int n, int reps, int? loadG})? last,
  bool todays = true,
  bool inPlan = false,
  bool done = false,
  eng.LoadUnit unit = eng.LoadUnit.ea,
}) => eng.PlanCandidate(
  exerciseId: id,
  name: name,
  primary: primary,
  unit: unit,
  equipment: equipment,
  todaysMuscle: todays,
  inPlan: inPlan,
  done: done,
  last: last == null
      ? null
      : eng.LastTime(
          workoutUuid: 'w',
          atMs: 0,
          sets: [
            for (var i = 0; i < last.n; i++)
              eng.PlannedSet(loadG: last.loadG, reps: last.reps),
          ],
        ),
);

/// What the mock-up shows, in the engine's order.
final plannerRows = [
  cand(
    'incline-db',
    'Incline dumbbell press',
    equipment: 'Dumbbells + Adjustable bench',
    last: (n: 3, reps: 10, loadG: 18000),
    inPlan: true,
  ),
  cand(
    'cable-fly',
    'Cable fly',
    equipment: 'Cable stack',
    unit: eng.LoadUnit.kg,
    last: (n: 3, reps: 12, loadG: 15000),
    inPlan: true,
  ),
  cand(
    'pushup-w',
    'Push-up, weighted',
    equipment: 'Bodyweight',
    unit: eng.LoadUnit.bodyweight,
  ),
  cand(
    'cable-cross',
    'Cable crossover, low',
    equipment: 'Cable stack',
    unit: eng.LoadUnit.kg,
    last: (n: 3, reps: 12, loadG: 10000),
  ),
  cand(
    'machine-press',
    'Machine chest press',
    equipment: 'Chest press',
    unit: eng.LoadUnit.kg,
    last: (n: 3, reps: 10, loadG: 45000),
  ),
  cand(
    'db-shoulder',
    'Dumbbell shoulder press',
    primary: const ['front-delts'],
    last: (n: 3, reps: 10, loadG: 16000),
    inPlan: true,
  ),
];

final plannerEquipment = [
  const eng.Equipment('bodyweight', 'Bodyweight', 'bodyweight'),
  const eng.Equipment('dumbbells', 'Dumbbells', 'dumbbell'),
  const eng.Equipment('cable-stack', 'Cable stack', 'stack'),
  const eng.Equipment('adjustable-bench', 'Adjustable bench', 'none'),
];

/// A planner over a fixed list; [calls] records what the filter asked for.
Widget fakePlanner({
  List<eng.PlanCandidate>? rows,
  int revision = 1,
  List<eng.PlanNextFilter>? calls,
  Future<PlanResult> Function(String id)? onNext,
  Future<PlanResult> Function(String id)? onQueue,
}) => RestPlanner(
  revision: revision,
  equipment: plannerEquipment,
  candidates: (f) {
    calls?.add(f);
    return rows ?? plannerRows;
  },
  onNext: onNext ?? (_) async => PlanResult.added,
  onQueue: onQueue ?? (_) async => PlanResult.added,
);
