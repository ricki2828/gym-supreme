import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/swap_model.dart';
import 'package:gym_supreme/screens/view_models.dart';

/// Made-up offers: one from here, one guess, one without a weight, and a
/// bodyweight one behind "Show more".
SwapView swapFixture() => SwapView(
  type: WorkoutType.push,
  gymName: 'Condo gym',
  replacing: const PlanItem(
    exerciseId: 'incline-dumbbell-press',
    name: 'Incline Dumbbell Press',
    sets: 3,
    reps: 10,
    loadG: 18000,
    unit: LoadUnit.kgEach,
  ),
  targets: const ['Chest', 'Front delts', 'Triceps'],
  offers: [
    SwapOffer(
      item: _item('Dumbbell Bench Press', eng.LoadUnit.ea, 22000, [11, 11, 10]),
      kit: 'Dumbbells, Adjustable bench',
      covers: const ['Chest', 'Front delts', 'Triceps'],
      skips: const [],
      basis: SwapBasis.here,
      note:
          '10, 10, 9 reps at 22 kg on 23 Nov. Hold 22 kg until every set '
          'reaches 12.',
    ),
    SwapOffer(
      item: _item('Incline Dumbbell Flyes', eng.LoadUnit.ea, 14000, [8, 8, 8]),
      kit: 'Dumbbells, Adjustable bench',
      covers: const ['Chest', 'Front delts'],
      skips: const ['Triceps'],
      basis: SwapBasis.elsewhere,
      note:
          'You did 8 × 15 kg each hand at Hotel gym on 23 Nov. The nearest '
          'weight here is 14 kg.',
    ),
    SwapOffer(
      item: _item('Standing Cable Chest Press', eng.LoadUnit.kg, null, [
        10,
        10,
        10,
      ]),
      kit: 'Cable stack',
      covers: const ['Chest', 'Front delts', 'Triceps'],
      skips: const [],
      basis: SwapBasis.none,
      note:
          'No weight yet: you have not logged it here. Pick one you can lift '
          'with clean reps.',
    ),
    SwapOffer(
      item: _item('Pushups', eng.LoadUnit.bodyweight, null, [10, 10, 10]),
      kit: 'No equipment',
      covers: const ['Chest', 'Front delts', 'Triceps'],
      skips: const [],
      basis: SwapBasis.bodyweight,
      note: 'You have no logged set of it here.',
    ),
  ],
);

eng.PlannedItem _item(
  String name,
  eng.LoadUnit unit,
  int? loadG,
  List<int> reps,
) => eng.PlannedItem(
  exerciseId: name,
  name: name,
  unit: unit,
  sets: [for (final r in reps) eng.PlannedSet(loadG: loadG, reps: r)],
  repLo: 8,
  repHi: 12,
  restS: 90,
  reason: '',
  primary: const ['chest'],
);
