/// F10: the Today hero's "trained yesterday" warning. Pure: given the
/// rotation's next type and the muscle status, says which of its muscles are
/// still resting (< 48 h, [MuscleStatus.resting]) and which other type in
/// the rotation is fresh. Types without muscles (Engine) never warn.
library;

import '../api.dart' show MuscleStatus;
import '../model.dart' show workoutType;

class RotationWarning {
  const RotationWarning({
    required this.typeId,
    required this.muscleIds,
    required this.daysSince,
    this.suggestId,
  });

  /// The rotation's next type.
  final String typeId;

  /// Its muscles trained hard under 48 h ago.
  final List<String> muscleIds;

  /// Whole days since the most recently trained of them (0 today, 1
  /// yesterday).
  final int daysSince;

  /// The first other rotation type with no resting muscle; null if none.
  final String? suggestId;
}

/// [upcoming] is the rotation starting at the next type
/// (`Rotation.upcoming`). Null when the next type is rested. [plannable]
/// limits the suggestion to types the gym can build a plan for (null: any
/// type with muscles).
RotationWarning? rotationWarning({
  required List<String> upcoming,
  required Map<String, MuscleStatus> status,
  Set<String>? plannable,
}) {
  if (upcoming.isEmpty) return null;
  List<String> resting(String id) => [
    for (final m in workoutType(id)?.muscles ?? const <String>[])
      if (status[m]?.resting ?? false) m,
  ];
  final next = upcoming.first;
  final tired = resting(next);
  if (tired.isEmpty) return null;
  var days = 1 << 30;
  for (final m in tired) {
    final d = status[m]?.daysSince;
    if (d != null && d < days) days = d;
  }
  String? suggest;
  for (final id in upcoming.skip(1)) {
    final t = workoutType(id);
    if (id != next &&
        t != null &&
        t.muscles.isNotEmpty &&
        (plannable?.contains(id) ?? true) &&
        resting(id).isEmpty) {
      suggest = id;
      break;
    }
  }
  return RotationWarning(
    typeId: next,
    muscleIds: tired,
    daysSince: days == 1 << 30 ? 1 : days,
    suggestId: suggest,
  );
}
