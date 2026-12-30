/// gym_engine API v0 (contract C1). The UI codes against [GymApi] and the
/// view types below. Breaking changes after C1 go in `API_CHANGES.md` with an
/// hc ping to t5t and the UI lane.
///
/// All calls are synchronous: the store is SQLite through `package:sqlite3`
/// (FFI, sync) and the data is small. Wrap in a Future/isolate in the UI if a
/// call ever shows up in a frame.
library;

import 'catalog.dart' show Equipment;
import 'cut2/rotation.dart';
import 'import.dart';
import 'model.dart';
import 'plan_next.dart';
import 'program/model.dart' show Variant;
import 'program/program_store.dart' show ProgramDay, ProgramFinish;
import 'snapshot.dart';
import 'starting_weights.dart';
import 'summary/session_insights.dart';

/// Days-since for one muscle (plan 5.2; body map and picker).
class MuscleStatus {
  const MuscleStatus({
    required this.muscleId,
    required this.lastTrainedAtMs,
    required this.daysSince,
    required this.resting,
    required this.uncoveredAtGym,
  });

  final String muscleId;

  /// End of the last workout that trained it hard; null = never.
  final int? lastTrainedAtMs;

  /// Whole local calendar days since then (0 = today); null = never.
  final int? daysSince;

  /// Trained hard under 48 hours ago. Still pickable (plan 18).
  final bool resting;

  /// No exercise for it with this gym's kit (B5: "No kit here").
  final bool uncoveredAtGym;

  /// Body map fill window: "trained in the last 4 days" (plan 18).
  bool get lit => daysSince != null && daysSince! < 4;
}

/// Unit label the UI shows next to a load.
enum LoadUnit {
  /// kg, total (stack pin, barbell).
  kg,

  /// kg each (dumbbells, per hand).
  ea,

  /// Bodyweight; a load, if any, is added weight.
  bodyweight,

  /// A timed or distance block; no load.
  timed,
}

class PlannedSet {
  const PlannedSet({
    required this.loadG,
    required this.reps,
    this.warmup = false,
  });

  /// Null = cold start (no history and no safe guess) or plain bodyweight.
  final int? loadG;
  final int reps;

  /// A program warm-up (P2, plan 1.3): before the top set, not a working set.
  final bool warmup;
}

/// One exercise in a suggested session.
class PlannedItem {
  const PlannedItem({
    required this.exerciseId,
    required this.name,
    required this.unit,
    required this.sets,
    required this.repLo,
    required this.repHi,
    required this.restS,
    required this.reason,
    required this.primary,
    this.loadFromStartingWeight = false,
    this.openReps = false,
  });

  final String exerciseId;
  final String name;
  final LoadUnit unit;
  final List<PlannedSet> sets;

  /// The loads came from his starting weight (0.3 S1), not from the engine.
  /// `Session.start` then leaves `plan_load_g` null and puts the load in the
  /// target only, so the first Done is a `cold_start` (in the app and on the
  /// lock screen alike) and the one-tap rate measures engine suggestions
  /// only.
  final bool loadFromStartingWeight;

  /// "As many as you can": the reps in [sets] are a starting point (last
  /// time's), not a target.
  final bool openReps;
  final int repLo;
  final int repHi;
  final int restS;

  /// One line, e.g. "Chest is 5 days rested. You did 3 x 10 at 22 kg last
  /// time."
  final String reason;
  final List<String> primary;

  int get setCount => sets.length;
}

/// One row of the "Add an exercise" list ([GymApi.flexOptions]).
class FlexOption {
  const FlexOption({
    required this.exerciseId,
    required this.name,
    required this.primary,
    required this.unit,
    required this.equipment,
    required this.kitHere,
    required this.todays,
    required this.custom,
    this.lastLine,
    this.bestReps,
  });
  final String exerciseId;
  final String name;
  final List<String> primary;
  final LoadUnit unit;

  /// Names of the kit it uses; empty for bodyweight.
  final String equipment;

  /// The kit it needs is ticked at this gym. Shown when not, never a block.
  final bool kitHere;
  final bool todays;
  final bool custom;

  /// His last sets of it at any gym; null = never done.
  final String? lastLine;

  /// Most reps in one set without added weight; bodyweight lifts only.
  final int? bestReps;
}

class SessionPlan {
  const SessionPlan({
    required this.gymId,
    required this.muscles,
    required this.items,
    required this.uncovered,
    required this.estimatedMinutes,
    this.typeId,
    this.timeCapped = false,
  });

  final String gymId;
  final String? typeId;
  final List<String> muscles;
  final List<PlannedItem> items;

  /// Picked muscles with no valid exercise at this gym.
  final List<String> uncovered;
  final int estimatedMinutes;

  /// Program path only (P2): the time budget cut sets or lifts. Pass it to
  /// `ProgramFinish.timeCapped`; the ledger entry is then tagged
  /// `time_capped` (plan 1.6, 1.7). Always false without a ProgramDay.
  final bool timeCapped;
}

/// The loads this gym has for one exercise, ascending, in grams.
class LoadSteps {
  const LoadSteps(this.unit, this.loadsG);
  final LoadUnit unit;
  final List<int> loadsG;

  /// Next load up; null at the gym's top weight.
  int? next(int? currentG) {
    if (loadsG.isEmpty) return null;
    if (currentG == null) return loadsG.first;
    for (final l in loadsG) {
      if (l > currentG) return l;
    }
    return null;
  }

  /// Next load down; null at the bottom.
  int? prev(int? currentG) {
    if (currentG == null) return null;
    for (final l in loadsG.reversed) {
      if (l < currentG) return l;
    }
    return null;
  }
}

/// How a barbell lift is loaded at a gym (0.3 P1): the bar and the plate
/// pairs it really has. Every load in [LoadSteps] for the lift is makeable
/// from this.
class BarSetup {
  const BarSetup({required this.barG, this.pairs});

  /// The bar's own weight, grams.
  final int barG;

  /// Plate size (grams) to pairs on hand; null = unlimited standard plates
  /// (the gym has not said what it has).
  final Map<int, int>? pairs;
}

/// What he did last time with this exercise at this gym.
class LastTime {
  const LastTime({
    required this.workoutUuid,
    required this.atMs,
    required this.sets,
  });
  final String workoutUuid;
  final int atMs;

  /// Done sets only, in ordinal order.
  final List<PlannedSet> sets;
}

/// A personal best set in a workout.
class Pb {
  const Pb({
    required this.exerciseId,
    required this.name,
    required this.kind,
    required this.loadG,
    required this.reps,
    this.wasLoadG,
    this.wasReps,
  });

  final String exerciseId;
  final String name;

  /// `load` (heaviest load), `reps` (most reps at a load already lifted).
  final String kind;
  final int? loadG;
  final int reps;

  /// The previous best; null when this is the first time.
  final int? wasLoadG;
  final int? wasReps;
}

class WorkoutSummary {
  const WorkoutSummary({
    required this.uuid,
    required this.volumeKg,
    required this.volumeDeltaPct,
    required this.setCount,
    required this.setsPerMuscle,
    required this.musclesLit,
    required this.pbs,
    required this.weeklyStreak,
    required this.durationMs,
  });

  final String uuid;
  final double volumeKg;

  /// Against the last workout of the same type (any gym); null if none.
  final double? volumeDeltaPct;
  final int setCount;

  /// Weighted: primary 1.0, secondary 0.5.
  final Map<String, double> setsPerMuscle;
  final List<String> musclesLit;
  final List<Pb> pbs;

  /// Consecutive weeks with 2+ sessions (plan 18), as of this workout.
  final int weeklyStreak;
  final int durationMs;
}

class HistoryRow {
  const HistoryRow({
    required this.uuid,
    required this.startedAtMs,
    required this.tzOffsetMin,
    required this.gymId,
    required this.gymName,
    required this.typeId,
    required this.durationMs,
    required this.volumeKg,
    required this.setCount,
  });

  final String uuid;
  final int startedAtMs;
  final int tzOffsetMin;
  final String gymId;
  final String gymName;
  final String? typeId;
  final int durationMs;
  final double volumeKg;
  final int setCount;
}

/// Filters for [GymApi.historySearch]; every part left empty matches all.
class HistoryQuery {
  const HistoryQuery({
    this.text = '',
    this.typeId,
    this.mixedOnly = false,
    this.gymId,
    this.sinceMs,
  });

  /// Words to find in an exercise name of the workout (case-insensitive; every
  /// word must appear in the same exercise name). Only done sets count.
  final String text;

  /// Only workouts of this type ("push"...). Ignored when [mixedOnly].
  final String? typeId;

  /// Only workouts with no single type.
  final bool mixedOnly;

  /// Only workouts at this gym.
  final String? gymId;

  /// Only workouts that started at or after this instant.
  final int? sinceMs;

  bool get isEmpty =>
      text.trim().isEmpty &&
      typeId == null &&
      !mixedOnly &&
      gymId == null &&
      sinceMs == null;
}

/// The gate counters (plan 3, R7). Derived from rows.
class Counters {
  const Counters({
    required this.sessionsTotal,
    required this.sessionsLast14Days,
    required this.firstSessionAtMs,
    required this.doneSets,
    required this.tapUnchangedSets,
    required this.coldStartSets,
    required this.appVersions,
    this.medianSwapsPerSession = 0,
    this.workoutsDeleted = 0,
  });

  final int sessionsTotal;
  final int sessionsLast14Days;
  final int? firstSessionAtMs;
  final int doneSets;
  final int tapUnchangedSets;
  final int coldStartSets;

  /// Sessions per app version.
  final Map<String, int> appVersions;

  /// Gate: median swaps per session (plan 3).
  final double medianSwapsPerSession;

  /// Workouts deleted from history (0.2.1). Not in any count above.
  final int workoutsDeleted;

  /// Plan 3: tap_unchanged over all reps sets except cold_start.
  double get oneTapRate {
    final n = doneSets - coldStartSets;
    return n <= 0 ? 0 : tapUnchangedSets / n;
  }

  /// Shown beside it: the same over every reps set.
  double get oneTapRateInclCold =>
      doneSets == 0 ? 0 : tapUnchangedSets / doneSets;
}

class ExportFiles {
  const ExportFiles({required this.json, required this.csv});

  /// JSON bundle (schema version, app version, counters, everything). The
  /// app hands it to `port.shareFile(name, mime, content)`; Kotlin writes it.
  final String json;

  /// CSV, one row per logged set (CRLF, RFC 4180).
  final String csv;

  static const jsonMime = 'application/json';
  static const csvMime = 'text/csv';
}

/// What to do with a journal found on open (B1, ruling 4).
enum RecoveryAction {
  /// No journal, or nothing in it decoded.
  none,

  /// Already stored: just delete the journal.
  deleteJournal,

  /// Finished (e.g. from the lock screen) but not stored: [GymApi.recover]
  /// has upserted it; delete the journal.
  savedThenDelete,

  /// Unfinished and not stored: offer Resume with the snapshot.
  offerResume,
}

/// One change to a stored workout's sets ([GymApi.editWorkout], 0.2.1 D1).
/// `set_id` never changes.
sealed class WorkoutEdit {
  const WorkoutEdit(this.setId);

  /// New load and reps for a done reps set. [reps] >= 1; [loadG] >= 0 or
  /// null (bodyweight / no load). A loaded lift's load cannot be cleared or
  /// zeroed. `completion` and `source` stay as logged.
  /// Refused for timed and skipped sets.
  const factory WorkoutEdit.setValues(
    String setId, {
    required int? loadG,
    required int reps,
  }) = SetValuesEdit;

  /// Deletes the set; that exercise's remaining sets (skipped ones too) are
  /// renumbered 1..n in their order. Allowed for every kind.
  const factory WorkoutEdit.removeSet(String setId) = RemoveSetEdit;

  final String setId;
}

final class SetValuesEdit extends WorkoutEdit {
  const SetValuesEdit(super.setId, {required this.loadG, required this.reps});
  final int? loadG;
  final int reps;
}

final class RemoveSetEdit extends WorkoutEdit {
  const RemoveSetEdit(super.setId);
}

/// What [GymApi.deleteWorkout] did; pass [rotationBefore] to
/// [GymApi.undoDelete].
class DeletedWorkout {
  const DeletedWorkout({
    required this.uuid,
    required this.deletedAtMs,
    this.rotationBefore,
    this.ledgerEntryBefore,
  });

  final String uuid;
  final int deletedAtMs;

  /// The rotation before the delete moved it back; null when it did not.
  final Rotation? rotationBefore;

  /// The program ledger entry the delete removed (JSON); null when it had
  /// none. Pass it back to [GymApi.undoDelete].
  final String? ledgerEntryBefore;
}

/// What [GymApi.finishWorkout] did with the program (P2).
enum ProgramWrite {
  /// No program input, or this is not a program type (push/pull/legs).
  none,

  /// Program off: nothing stored, or the block ended (plain session).
  inactive,

  /// A program blob is unreadable: nothing program-related was written
  /// (the raw text went to its `_bak` key once).
  corrupt,

  /// The ledger already had this workout (a retry): nothing written again.
  already,

  /// Working out the entry failed (a program bug, not a store error): the
  /// workout and rotation are saved, the program part is skipped.
  failed,

  /// Ledger entry and program written.
  written,
}

/// The engine's face to the app. One instance per open database.
abstract interface class GymApi {
  // Gyms (item 1).
  List<Gym> gyms();
  Gym? gym(String id);

  /// A new gym pre-ticked from a preset (plan 4.3). Not saved until [saveGym].
  Gym gymFromPreset(String presetId, {String? name});
  void saveGym(Gym gym);
  void deleteGym(String id);

  Settings settings();
  void saveSettings(Settings settings);

  // Picker (item 2).
  /// [forPlan]: as the app plans with it. A lift he added to a planned workout
  /// that trains none of its muscles is then left out (engine built with
  /// `extrasLeavePlan`; otherwise the same as without).
  Map<String, MuscleStatus> muscleStatus({
    required String gymId,
    bool forPlan = false,
  });

  // Suggested session (item 3).
  SessionPlan suggest({
    required String gymId,
    required List<String> muscleIds,
    int? minutes,
    String? typeId,
    int seed,
    ProgramDay? program,
  });

  /// Today's program plan for [typeId] at [gymId] (P2), or null for a plain
  /// suggestion: program off or unreadable, not a push/pull/legs type, or
  /// the block has ended. [variant] overrides the owed variant (run swap).
  /// Pass the result to [suggest] as `program`.
  ProgramDay? programDay({
    required String gymId,
    required String typeId,
    Variant? variant,
  });

  // Live logging helpers (item 4).
  LoadSteps loadSteps({required String gymId, required String exerciseId});

  /// Last time at this gym. With [variant] (program on), only sessions of
  /// that variant count; with none, a pre-program session, its reps capped
  /// at the variant's range top. A session of the other variant never.
  LastTime? lastTime({
    required String gymId,
    required String exerciseId,
    Variant? variant,
  });

  /// Rest-screen planner: lifts that could go into [session] next at
  /// [gymId], by kit, equipment and muscle scope, best first. See
  /// [PlanNextFilter]; never more than `filter.limit`.
  List<PlanCandidate> planNextCandidates({
    required String gymId,
    required SessionSnapshot session,
    PlanNextFilter filter = const PlanNextFilter(),
  });

  /// Shaping a plan before Start (F9): lifts that could replace [exerciseId]
  /// in [plan] at its gym: same primary muscle, the kit allows it, not
  /// already in the plan, closest first (at most [limit]).
  List<PlanCandidate> planSwapOptions({
    required SessionPlan plan,
    required String exerciseId,
    int limit = 8,
  });

  /// Lifts that could be added to [plan]: its muscles, the kit allows them,
  /// not already in it (at most [limit]). Same ranking as the rest planner.
  List<PlanCandidate> planAddOptions({
    required SessionPlan plan,
    int limit = 12,
  });

  /// Equipment at [gymId] (taxonomy order, bodyweight first) that unlocks at
  /// least one plannable lift: the planner's filter chips.
  List<Equipment> planNextEquipment({required String gymId});

  /// The prescription for adding [exerciseId] to a running session at
  /// [gymId]: 3 sets, rep range and load as suggest would give (last time,
  /// else starting weight, else none). Null for a lift the catalog does not
  /// know or a timed one.
  PlannedAdd? plannedAdd({
    required String gymId,
    required String exerciseId,
    List<String> muscles = const [],
    int sets = 3,
    bool openReps = false,
  });

  /// Every exercise he can add himself (flag `flex`), the ones this gym's kit
  /// can do first. [muscles]: today's, for [FlexOption.todays].
  List<FlexOption> flexOptions({
    required String gymId,
    List<String> muscles = const [],
  });

  /// The bar and plates behind a barbell lift's loads; null for any other
  /// lift (0.3 P1).
  BarSetup? barSetup({required String gymId, required String exerciseId});

  // Starting weights (0.3 S1): typed once per lift, used only while the lift
  // has no logged history. Never history: no workout, PB or streak.

  /// Every stored starting weight by exercise id (grams; per hand for
  /// dumbbells), used or not.
  Map<String, int> startingWeights();

  /// Whether history only counts at the same gym for [exerciseId]'s starting
  /// weight (a stack/machine lift; by the catalogue, not a snapshot).
  bool startingWeightGymScoped(String exerciseId);

  /// Stores [loadG] for [exerciseId]; null clears it. Throws ArgumentError
  /// for an exercise the catalog does not know, a bodyweight or timed lift,
  /// or a weight outside 1 g..500 kg.
  void setStartingWeight(String exerciseId, int? loadG);

  /// The load a first session starts [exerciseId] at, from its starting
  /// weight snapped down to a load [gymId] has; null when the lift has
  /// logged history (any gym) or no starting weight.
  int? startingLoad({required String gymId, required String exerciseId});

  /// The starting-weights screen: the loaded lifts his next session of each
  /// type in his rotation (else push, pull, legs) plans at [gymId] (typeId
  /// set), then every other loaded lift the gym has and any lift that
  /// already has a starting weight, by name (typeId null).
  List<StartingWeightLift> startingWeightLifts({required String gymId});

  // Finish and resume (item 5, B1).
  /// Upsert by workout uuid in one transaction, with HR samples (R2). Safe to
  /// call twice.
  void saveFinished(SessionSnapshot snapshot, {List<HrSample> hr});

  /// The finish (B5): stores the workout, then with [rotation]
  /// (`Features.rotation`) advances the rotation, then with [program]
  /// writes the program ledger entry and the program, all in ONE store
  /// transaction: if any write throws, none of them stays. Each step is
  /// idempotent on its own (the workout by uuid, the rotation by
  /// `rotation_last_uuid`, ledger and program together by the ledger entry),
  /// so a retry or the recovery path completes what is missing and never
  /// applies anything twice. A deleted workout moves neither. An unreadable
  /// program blob never blocks the save: the program part is skipped.
  ProgramWrite finishWorkout(
    SessionSnapshot snapshot, {
    List<HrSample> hr,
    bool rotation,
    ProgramFinish? program,
  });
  bool isStored(String workoutUuid);

  /// [hrText] is the service's `hr.jsonl`, stored in the same transaction
  /// on the save path (R2).
  ({RecoveryAction action, SessionSnapshot? snapshot}) recover(
    String? journalText, {
    String? hrText,
  });

  // Post-workout and history (items 6, 7).
  WorkoutSummary summary(String workoutUuid);

  /// [summary], or null when the uuid is unknown or deleted (0.2.1: a
  /// screen still open on a workout he just deleted).
  WorkoutSummary? summaryOrNull(String workoutUuid);

  /// Summary-card insights computed as of that workout (earlier = workouts
  /// before it, deleted excluded); null for an unknown or deleted uuid.
  SessionInsights? insightsOrNull(String workoutUuid);
  List<HistoryRow> history({int limit, int offset});

  /// [history] through [query]; newest first, then [offset] / [limit] applied
  /// to the matches (so paging never skips or repeats a match).
  List<HistoryRow> historySearch(HistoryQuery query, {int limit, int offset});
  Counters counters();

  // Delete and edit history (0.2.1 D1).
  /// Soft-deletes a stored workout: every stat, history, ghost and export
  /// leaves it out from now on; its rows stay for undo. With [rotation]
  /// (`Features.rotation`), applies `rotationAfterDelete`; if that throws,
  /// the delete stands and `rotationBefore` is null. Null when the uuid is
  /// unknown or already deleted (nothing changes). Its program ledger entry,
  /// if any, is removed in the same transaction as the soft delete (P2); an
  /// unreadable ledger is left alone and never blocks the delete.
  DeletedWorkout? deleteWorkout(String uuid, {bool rotation});

  /// Undoes [deleteWorkout]. [rotationBefore] (from its result) is saved
  /// back only while the rotation is still what the delete left; a change he
  /// made since is kept. False when the uuid is not deleted (nothing
  /// changes, the rotation included). A rotation error never fails the
  /// restore. [ledgerEntryBefore] (from its result) puts the program ledger
  /// entry back when the ledger is readable and has none for [uuid].
  bool undoDelete(
    String uuid, {
    Rotation? rotationBefore,
    String? ledgerEntryBefore,
  });

  /// Applies [edits] in order, all or nothing, and stamps `edited_at_ms`.
  /// Keeps HR and the as-finished `snapshot_json`. Throws [ArgumentError]
  /// (nothing written) for an unknown or deleted uuid, an unknown set id,
  /// or a value the edit refuses. An empty list changes nothing. Returns the
  /// stored record.
  WorkoutRecord editWorkout(String uuid, List<WorkoutEdit> edits);

  // Export (item 10).
  ExportFiles export({required String appVersion, Map<String, int> native});

  // Import (0.3 I1).
  /// What [importBundle] would do with [text], writing nothing (the
  /// confirm). Throws [ImportRefused] for a file it would refuse.
  ImportCounts previewImport(String text);

  /// Imports an export bundle (`export_format` 1, 2 or 3) in one transaction:
  /// all of it or, on [ImportRefused], none of it. Idempotent by workout
  /// uuid: a stored uuid, deleted or not, is skipped and left as it is.
  /// Unknown gym ids are added with their kit; known ones are kept as they
  /// are here. Settings are filled in only while this phone has the
  /// defaults. The export carries no HR (a 1 Hz strap would outgrow the
  /// 8 MiB picker cap in months); an optional per-workout `hr` list of
  /// `[t_ms, bpm]` is read when present.
  /// Refuses a newer export format, database or snapshot schema, and any
  /// malformed or truncated file.
  ImportCounts importBundle(String text);
}

/// One heart-rate sample (R2). Not written in cut 1 but the table exists.
class HrSample {
  const HrSample(this.tMs, this.bpm);
  final int tMs;
  final int bpm;
}
