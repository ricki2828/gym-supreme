import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/progress_model.dart';

import 'progress_fixtures.dart';

const row = 'bent-over-barbell-row';

/// Four full weeks of push / pull / legs (Mon, Wed, Fri, five sets each, the
/// loads rising), then this week (Thursday 26 Nov): push twice, pull once,
/// legs not yet. Synthetic: nothing here is anyone's real data.
List<eng.WorkoutRecord> climbingPush({String gym = 'g1'}) {
  eng.WorkoutRecord session(
    String id,
    int daysAgo,
    String type,
    String ex,
    num kg,
    int sets,
  ) => workout(
    id,
    daysAgo,
    [for (var i = 1; i <= sets; i++) set(ex, i, kg, 5)],
    type: type,
    gym: gym,
  );
  return [
    for (var wk = 4; wk >= 1; wk--) ...[
      session('p$wk', wk * 7 + 3, 'push', bench, 52.5 + (4 - wk) * 5, 5),
      session('l$wk', wk * 7 + 1, 'pull', row, 50 + (4 - wk) * 2.5, 5),
      session('g$wk', wk * 7 - 1, 'legs', squat, 80 + (4 - wk) * 5, 5),
    ],
    session('p0', 3, 'push', bench, 70, 6),
    session('l0', 2, 'pull', row, 60, 4),
    session('p00', 1, 'push', bench, 70, 6),
  ];
}

ProgressView climbingView() =>
    view(climbingPush(), profile: weighed('2026-11-20'));
