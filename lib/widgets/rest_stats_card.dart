import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;

import '../screens/view_models.dart' show LoadUnit;

/// The trend card on the rest screen (Features.restStats).
class RestStatsCard extends StatelessWidget {
  const RestStatsCard({
    super.key,
    required this.stats,
    required this.name,
    required this.unit,
    required this.nowMs,
    required this.tzOffsetMin,
  });

  final eng.RestStats stats;

  /// The lift the numbers are about (the finished one at an exercise change).
  final String name;
  final LoadUnit unit;
  final int nowMs;
  final int tzOffsetMin;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
