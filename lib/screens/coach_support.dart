/// Plain helpers for the coach's review sheet: a plan as lines, and the diff
/// between a plan and the same plan with the coach's edit.
library;

import 'package:gym_engine/gym_engine.dart' as eng;

import '../widgets/coach_widgets.dart';

/// "3 × 8": working sets and the first working set's reps.
String coachRx(eng.PlannedItem i) {
  final work = [
    for (final s in i.sets)
      if (!s.warmup) s,
  ];
  if (work.isEmpty) return '';
  return '${work.length} × ${work.first.reps}';
}

int _workingSets(eng.PlannedItem i) => i.sets.where((s) => !s.warmup).length;

String _line(eng.PlannedItem i) {
  final rx = coachRx(i);
  return rx.isEmpty ? i.name : '${i.name} $rx';
}

/// The review's two columns: [before] and [after] as lines (a lift that is
/// new, or has more sets, is tagged "new" / "+1 set"), the minutes of each,
/// and the added minutes ("+6"), null when the length did not change.
({
  List<CoachLine> before,
  List<CoachLine> after,
  String beforeMinutes,
  String afterMinutes,
  String? delta,
})
coachDiff(eng.SessionPlan before, eng.SessionPlan after) {
  final was = {for (final i in before.items) i.exerciseId: i};
  final lines = <CoachLine>[
    for (final i in after.items)
      CoachLine(
        _line(i),
        tag: switch (was[i.exerciseId]) {
          null => 'new',
          final old when _workingSets(i) > _workingSets(old) =>
            '+${_workingSets(i) - _workingSets(old)} '
                '${_workingSets(i) - _workingSets(old) == 1 ? 'set' : 'sets'}',
          _ => null,
        },
      ),
  ];
  final d = after.estimatedMinutes - before.estimatedMinutes;
  return (
    before: [for (final i in before.items) CoachLine(_line(i))],
    after: lines,
    beforeMinutes: '${before.estimatedMinutes} min',
    afterMinutes: '${after.estimatedMinutes} min',
    delta: d == 0 ? null : (d > 0 ? '+$d' : '$d'),
  );
}
