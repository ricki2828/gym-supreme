# gym_engine API changes

API v0 (C1, 23-Nov-2026): `lib/src/api.dart` (`GymApi` + view types), `GymEngine` over `HistoryStore` (`MemoryStore` fake; `SqliteStore` follows), `Session` transitions, `SessionSnapshot` schema 1.

Breaking changes after C1 are listed here, newest first, with an hc ping to t5t and the UI lane.

## Rest-screen planner, F2 slice 1 (additive; no schema change)
- `Session.insertNext(s, item, {loadKind})` (right after the current exercise) and `Session.queueEnd(...)` (end of queue): one rev each; `insertNext` puts the lift in FRONT of the current exercise when nothing of that exercise is logged and no timer block runs on it (the rest between exercises: it is the next set), else right after it; a lift that still has sets to do is a no-op; a lift already done is extended in its own block (ordinals continue) and moved, never a second block.
- `GymApi.planNextCandidates({gymId, session, filter})` -> `List<PlanCandidate>` (kit, equipment any-of, `PlanScope.todays|anyRested`, `includePlanned`, `limit`), `planNextEquipment({gymId})`, `plannedAdd({gymId, exerciseId, muscles})` -> `PlannedAdd(item, loadKind)` (3 sets, as suggest prescribes). Types in `plan_next.dart`.

## 0.4.1 programs P2: engine wiring (additive API; no schema change)
- `GymApi.finishWorkout(snapshot, {hr, rotation, program})` → `ProgramWrite`: save + rotation + program ledger + program in ONE store transaction (B5); each step idempotent per workout uuid. Both finish call sites (`LiveController._complete`, `flows` recovery) use it; `saveFinished` and `rotationAfterFinish` stay for other callers. A rotation write failure now fails the finish (rolled back, Finish retries) instead of being swallowed.
- `GymApi.programDay({gymId, typeId, variant})` → `ProgramDay?`; `suggest(..., program: ProgramDay?)`: Heavy main first (warm-ups, top set, back-offs, 180 s rest, never trimmed), variant rep ranges, ramp set targets, each picked muscle a primary lift when time allows. `program: null` = unchanged (goldens byte-identical).
- `lastTime(..., variant:)`: same-variant sessions, else pre-program ("any", reps capped at the variant's range top), never the other variant. `progress(..., variant:)`, `repRange(e, variant:)`.
- `PlannedSet.warmup` (default false). `DeletedWorkout.ledgerEntryBefore`; `undoDelete(..., ledgerEntryBefore:)` puts the entry back.
- `Session.replan(s, {setId: (loadG:, reps:)})`: plan + target of many pending sets, one rev.
- Program ledger entries may carry an optional `main` map (slot → `{s10, miss, tm_move_g}`), written only when non-empty.
- Export `export_format` 3: top-level `program` and `program_ledger` (raw stored text or null). Import reads 1, 2 and 3; restores both keys only when the phone has neither (`ImportCounts.programRestored`); an unreadable program in the file is skipped (`programUnreadable`), the rest imports.
- Cut 2 barrel: `program_store.dart` (setting keys, `ProgramState`, `planProgramDay`, `programAfterFinish`, `triggerExposures`, `historyForVariant`, `variantGhostsForSession`).

## 0.3 S1: starting weights (additive API; no schema change)
- `GymApi.startingWeights()`, `setStartingWeight(exerciseId, loadG?)` (null clears; ArgumentError for an unknown, bodyweight or timed lift, or outside 1 g..500 kg), `startingLoad({gymId, exerciseId})`, `startingWeightLifts({gymId})` → `List<StartingWeightLift>`.
- Stored as the setting row `starting_weights` (`{"<exercise id>": grams}`): no table, no migration, schema stays v2, so 0.2.x can still open the db and the install-over is unchanged.
- Used only while the lift has no done, non-skipped, non-timed set in any workout that is not deleted, at any gym: `suggest` seeds the first session from it (snapped down to a load the gym has); `lastTime` is unchanged (never fake "last time").
- Cut 2: `ghostsForSession(..., startingWeights:)`; `ExerciseGhost.baseline` / `ExerciseGhost.startingWeight`, `SetGhostLine.baseline` (always `pending`, never in `sessionTotal`); `ghostSetText` reads "Starting weight 20 kg".
- Export: optional top-level `starting_weights` list (`{exercise_id, load_g}`) inside `export_format` 2, no bump (0.2.x imports ignore it). Import adds lifts without one here, keeps his own: `ImportCounts.startingWeightsAdded` / `startingWeightsKept`; `isNoOp` is false when one is added.

## 0.2.1 D1: soft delete, edit, export v2 (additive API; schema v2)
- Schema v2: `workout.deleted_at_ms`, `workout.edited_at_ms`. 0.2.0 refuses a v2 db: fix-forward only.
- `HistoryStore.deleteWorkout(uuid, atMs)`, `restoreWorkout(uuid)`, `deletedWorkoutUuids()`. `workout()` / `workouts()` now hide deleted rows; `hasWorkout()` (and `GymApi.isStored`) stays true for them, so recovery never re-saves one.
- `GymApi.deleteWorkout(uuid, {rotation})` → `DeletedWorkout?`, `undoDelete(uuid, {rotationBefore})`, `editWorkout(uuid, List<WorkoutEdit>)`; `WorkoutEdit.setValues` / `.removeSet` (renumbers the exercise's sets 1..n).
- `WorkoutRecord.editedAtMs`, `Counters.workoutsDeleted`.
- Cut 2: `rotationAfterDelete(store, uuid, typeId)`; `rotationAfterFinish` is a no-op for a deleted uuid.
- Export `export_format` 2: deleted workouts left out, `deleted_workout_uuids`, per-workout `edited_at_ms`, `counters.workouts_deleted`.

## Additive (PR #9)
- `SqliteStore` (`package:gym_engine/sqlite_store.dart`), `HistoryStore.setting/saveSetting`, `HistoryStore.hrSamples`.
- `SnapshotSet.copyWith(block:)`, `Session.replaceSet(s, setId, f)` for cut-2 timers (t61).

## In-session log edits, F3 (additive; no schema change)
- `Session.editDoneSet(s, setId, {loadG, reps})`: fixes a done reps set, one rev, resume-safe; marks it `typed` (a first-time `cold_start` stays); carries forward like Done (later pending sets planned alike that still hold the old value take the new one; stepped and done sets are left alone). No-op for finished, unknown, pending, skipped or timed sets and for unchanged values; throws `ArgumentError` for reps < 1, load < 0, or no load on a loaded lift.
- `Session.deleteDoneSet(s, setId, {required nowMs})`: removes a done set (not a lift's only set), renumbers the lift, ends a rest that set owned (the next set is then ready at `nowMs`); one rev.
