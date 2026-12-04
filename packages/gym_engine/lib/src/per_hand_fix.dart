/// D2: the "Check your dumbbell weights" card on an early workout. Dumbbell
/// loads are stored per hand; a first workout may have been logged with both
/// dumbbells added together. Pure rules here; the only write is the app's
/// existing history edit (GymEngine.editWorkout), taken by the user's tap.
library;

import 'dart:convert';

import 'api.dart' show WorkoutEdit;
import 'catalog.dart';
import 'model.dart';
import 'store.dart';

/// Timestamp (ms, JSON int) written ONCE, on the first launch of the build
/// that labels dumbbell weights "each hand". Never overwritten. A workout
/// that ended before it was logged under the old "ea" wording.
const perHandLabelSinceKey = 'per_hand_label_since';

/// JSON list of workout uuids whose card was answered or halved.
const perHandDismissedKey = 'per_hand_halve_dismissed';

/// Smallest step used to round a halved load when the gym lists no weights.
const halveFallbackStepG = 500;

/// Writes [nowMs] under [perHandLabelSinceKey] if there is no value yet, and
/// returns the stored one. Idempotent: a second launch changes nothing.
int ensurePerHandLabelSince(HistoryStore store, int nowMs) {
  final raw = store.setting(perHandLabelSinceKey);
  final have = raw == null ? null : int.tryParse(raw.trim());
  if (have != null) return have;
  store.saveSetting(perHandLabelSinceKey, '$nowMs');
  return nowMs;
}

/// The stored value, or null before the first launch of this build.
int? perHandLabelSince(HistoryStore store) {
  final raw = store.setting(perHandLabelSinceKey);
  return raw == null ? null : int.tryParse(raw.trim());
}

Set<String> perHandDismissed(HistoryStore store) {
  final raw = store.setting(perHandDismissedKey);
  if (raw == null || raw.trim().isEmpty) return <String>{};
  try {
    final v = jsonDecode(raw);
    return v is List
        ? {
            for (final u in v)
              if (u is String) u,
          }
        : <String>{};
  } on FormatException {
    // A malformed value reads as "none dismissed", never throws.
    return <String>{};
  }
}

void _saveDismissed(HistoryStore store, Set<String> s) =>
    store.saveSetting(perHandDismissedKey, jsonEncode(s.toList()..sort()));

/// "They're right" and after a halve: the card never shows for [uuid] again.
void dismissPerHand(HistoryStore store, String uuid) =>
    _saveDismissed(store, {...perHandDismissed(store), uuid});

/// Undo of a halve: the card may show again, so he can decide again.
void restorePerHand(HistoryStore store, String uuid) =>
    _saveDismissed(store, {...perHandDismissed(store)}..remove(uuid));

/// One edit the card would make: [setId] from [fromG] to [toG], reps kept.
class HalveEdit {
  const HalveEdit(this.setId, this.fromG, this.toG, this.reps);
  final String setId;
  final int fromG;
  final int toG;
  final int reps;
}

/// One card line: one lift at one logged load.
class HalveLine {
  const HalveLine({
    required this.exerciseId,
    required this.name,
    required this.sets,
    required this.reps,
    required this.fromG,
    required this.toG,
    required this.edits,
  });
  final String exerciseId;
  final String name;
  final int sets;

  /// The reps when every set agrees, else null.
  final int? reps;
  final int fromG;
  final int toG;
  final List<HalveEdit> edits;
}

String _kg(int g) {
  final v = g / 1000;
  return v == v.roundToDouble()
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
}

extension HalveLineText on HalveLine {
  /// "logged 3 × 10 · 40 kg each hand" (varying reps: "logged 3 sets · ...").
  String get loggedText =>
      'logged ${reps == null ? '$sets sets' : '$sets × $reps'} · '
      '${_kg(fromG)} kg each hand';

  /// "20 kg".
  String get toText => '${_kg(toG)} kg';
}

/// Half of [loadG], on the nearest of [stepsG] (the gym's dumbbell weights);
/// with none, the nearest 0.5 kg. A tie takes the lower one. Never below the
/// smallest step (an edit to 0 is refused by the engine).
int halveLoadG(int loadG, List<int> stepsG) {
  final target = loadG / 2;
  if (stepsG.isEmpty) {
    final k = (target / halveFallbackStepG).floor();
    final lo = k * halveFallbackStepG;
    final hi = lo + halveFallbackStepG;
    final pick = (target - lo) <= (hi - target) ? lo : hi;
    return pick < halveFallbackStepG ? halveFallbackStepG : pick;
  }
  var best = stepsG.first;
  for (final s in stepsG) {
    final d = (s - target).abs();
    final bd = (best - target).abs();
    if (d < bd) best = s;
  }
  return best;
}

/// The lines for [w]: every counted dumbbell set with reps and a load, grouped
/// by lift and load, in workout order. Empty when there is nothing to halve.
/// [stepsOf] gives the gym's dumbbell weights for a lift (grams, ascending).
List<HalveLine> halveLines(
  WorkoutRecord w,
  Catalog catalog,
  List<int> Function(String exerciseId) stepsOf,
) {
  final groups = <String, List<SetRecord>>{};
  final order = <String>[];
  for (final s in w.sets) {
    if (!s.counts || s.kind != SetKind.reps) continue;
    final g = s.loadG;
    if (g == null || g <= 0 || s.reps == null) continue;
    if (catalog.exercise(s.exerciseId)?.load != 'dumbbell') continue;
    final key = '${s.exerciseId}|$g';
    if (!groups.containsKey(key)) order.add(key);
    (groups[key] ??= []).add(s);
  }
  return [
    for (final key in order)
      () {
        final sets = groups[key]!;
        final first = sets.first;
        final from = first.loadG!;
        final to = halveLoadG(from, stepsOf(first.exerciseId));
        final reps = {for (final s in sets) s.reps}.length == 1
            ? first.reps
            : null;
        return HalveLine(
          exerciseId: first.exerciseId,
          name: first.exerciseName,
          sets: sets.length,
          reps: reps,
          fromG: from,
          toG: to,
          edits: [for (final s in sets) HalveEdit(s.setId, from, to, s.reps!)],
        );
      }(),
  ];
}

/// The card's lines for [w], or null when it must not show: no label-since
/// stamp yet, the workout ended at or after it, it was answered already, or
/// it has no counted dumbbell set.
List<HalveLine>? halveCardFor(
  WorkoutRecord w,
  Catalog catalog,
  HistoryStore store,
  List<int> Function(String exerciseId) stepsOf,
) {
  final since = perHandLabelSince(store);
  if (since == null || w.endedAtMs >= since) return null;
  if (perHandDismissed(store).contains(w.uuid)) return null;
  final lines = halveLines(w, catalog, stepsOf);
  return lines.isEmpty ? null : lines;
}

/// The edits "Halve these" makes: every line's sets to its halved load, reps
/// kept. Handed to GymEngine.editWorkout in ONE call.
List<WorkoutEdit> halveEdits(List<HalveLine> lines) => [
  for (final l in lines)
    for (final e in l.edits)
      WorkoutEdit.setValues(e.setId, loadG: e.toG, reps: e.reps),
];

/// Undo: the exact logged loads back, reps kept.
List<WorkoutEdit> undoHalveEdits(List<HalveLine> lines) => [
  for (final l in lines)
    for (final e in l.edits)
      WorkoutEdit.setValues(e.setId, loadG: e.fromG, reps: e.reps),
];
