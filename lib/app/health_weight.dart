import 'package:flutter/foundation.dart' show Listenable;

import '../platform/platform_api.g.dart';
import '../screens/progress_model.dart';

/// Setting key: epoch ms of the last good bodyweight import (0.4.1).
const String healthWeightWatermarkKey = 'hc_weight_last_import_ms';

/// The first import reads this far back (Health Connect's own default
/// history window for an app with no history permission).
const int healthWeightFirstDays = 30;

/// Later imports start this far before the last one, so a weigh-in a scale
/// syncs late, or a second one the same day, is still picked up.
const int healthWeightOverlapMs = 48 * 3600 * 1000;

/// Readings outside this are not a body weight (the profile screen's range).
const int _minGrams = 20000;
const int _maxGrams = 400000;

/// Where an import starts reading: 30 days back with no watermark, else the
/// watermark minus the overlap (never earlier than the 30-day window).
int healthWeightSince(int nowMs, int? watermarkMs) {
  final floor = nowMs - healthWeightFirstDays * 86400000;
  if (watermarkMs == null || watermarkMs <= 0) return floor;
  final since = watermarkMs - healthWeightOverlapMs;
  return since < floor ? floor : since;
}

/// Merges Health Connect readings into [p]'s bodyweight log.
///
/// - A reading's day is its calendar date at the phone's offset then
///   ([tzOffsetMinAt] answers for an instant); the latest reading of a day wins.
/// - A day he typed by hand is never touched. A day imported earlier is
///   replaced by the newer reading (it is refreshed, not duplicated).
/// - A day he removed after it was imported is skipped.
/// - Readings outside 20 to 400 kg are skipped.
///
/// Returns [p] itself (identical) when nothing changed.
Profile mergeHealthWeights(
  Profile p,
  List<WeightSample> samples, {
  required int Function(int epochMs) tzOffsetMinAt,
}) {
  final latest = <String, WeightSample>{};
  for (final s in samples) {
    if (s.grams < _minGrams || s.grams > _maxGrams) continue;
    final day = isoDate(
      DateTime.fromMillisecondsSinceEpoch(
        s.epochMs + tzOffsetMinAt(s.epochMs) * 60000,
        isUtc: true,
      ),
    );
    final cur = latest[day];
    if (cur == null || s.epochMs >= cur.epochMs) latest[day] = s;
  }
  if (latest.isEmpty) return p;
  final byDate = {for (final e in p.log) e.date: e};
  var changed = false;
  latest.forEach((day, s) {
    if (p.removedImports.contains(day)) return; // he removed it: stays removed
    final old = byDate[day];
    if (old != null && !old.imported) return; // typed by hand: never touched
    if (old != null && old.grams == s.grams) return;
    byDate[day] = BodyweightEntry(day, s.grams, imported: true);
    changed = true;
  });
  if (!changed) return p;
  return p.copyWith(
    log: byDate.values.toList()..sort((a, b) => a.date.compareTo(b.date)),
  );
}

/// What the profile screen needs for the import row. Null there = no row.
class WeightImportControl {
  const WeightImportControl({
    required this.status,
    required this.setEnabled,
    required this.importNow,
    this.imported,
  });

  /// Bumps when an import changed the profile (a resume import while the
  /// screen is open); the screen reloads its copy.
  final Listenable? imported;

  final Future<WeightStatus?> Function() status;

  /// On asks for the permission; the new status.
  final Future<WeightStatus?> Function(bool on) setEnabled;

  /// Imports now (joins one already running) and completes when it is done.
  final Future<void> Function() importNow;
}

/// One line under the switch.
String weightStatusText(WeightStatus? s) {
  if (s == null) return 'Checking Health Connect…';
  return switch (s.availability) {
    HealthAvailability.flagOff => 'Off in this build.',
    HealthAvailability.notDeclared =>
      'This build cannot read weight from Health Connect.',
    HealthAvailability.notInstalled =>
      'Health Connect is not installed. Install it from the Play Store, '
          'then come back.',
    HealthAvailability.needsUpdate =>
      'Health Connect needs an update. Update it in the Play Store, then '
          'come back.',
    HealthAvailability.unsupported =>
      'Health Connect is not available on this phone.',
    HealthAvailability.available =>
      !s.enabled
          ? 'Off. Turn on to bring in the weights Google Fit, Samsung Health '
                'or your scale put in Health Connect.'
          : s.granted
          ? 'On. New weights are imported when you open the app. Weights '
                'you type yourself are never replaced.'
          : 'On, but Health Connect permission is off. Turn the switch off '
                'and on again to allow it.',
  };
}
