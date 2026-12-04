// Pigeon definitions for the Flutter <-> Kotlin channel contract (plan 6.1).
// Regenerate with: dart run pigeon --input pigeons/platform_api.dart
// Generated files are committed; CI fails if they drift. This file belongs to lane A:
// other lanes send the lines they need.
@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/platform/platform_api.g.dart',
    dartOptions: DartOptions(),
    kotlinOut:
        'android/app/src/main/kotlin/app/gymsupreme/platform/PlatformApi.g.kt',
    kotlinOptions: KotlinOptions(package: 'app.gymsupreme.platform'),
    dartPackageName: 'gym_supreme',
  ),
)
library;

import 'package:pigeon/pigeon.dart';

/// Device facts for the diagnostics page and the spike log.
class HostInfo {
  HostInfo({
    required this.sdkInt,
    required this.model,
    required this.versionCode,
    required this.release,
    required this.notificationsEnabled,
    required this.batterySaver,
  });

  int sdkInt;
  String model;
  int versionCode;

  /// Android release name, e.g. "15".
  String release;

  /// False: rest alerts only buzz and beep; Diagnostics and the live screen
  /// show the standing banner (plan 6.2).
  bool notificationsEnabled;

  /// Battery saver on right now.
  bool batterySaver;
}

@HostApi()
abstract class GymHostApi {
  HostInfo getHostInfo();

  /// Opens this app's notification settings (the banner's "Turn on").
  void openNotificationSettings();

  /// CI e2e (phase-1 exit): the `gym_e2e` string extra of the latest launch
  /// intent (onCreate or onNewIntent), returned once and then cleared. Dogfood
  /// and debug builds only; always null on play. Dart calls it on start and on
  /// every resume.
  String? takeLaunchCommand();

  /// Asks for POST_NOTIFICATIONS through the current activity (API 33+) and
  /// returns whether notifications are now on. Below 33 there is no runtime
  /// permission and it returns the current notificationsEnabled. If the
  /// permission is already granted it returns notificationsEnabled without a
  /// dialog. Android stops showing the dialog after two refusals, so false
  /// means: offer openNotificationSettings. A second call while one is pending
  /// fails with code `already_pending`. If the activity goes away while a
  /// dialog is open, the call returns false.
  @async
  bool requestNotificationPermission();

  /// Import (I1): opens the system file picker (ACTION_OPEN_DOCUMENT; no
  /// storage permission) and returns the picked file's text, decoded as
  /// strict UTF-8, or null when the user backs out. Nothing is written on
  /// either side: Dart parses and imports the text. Refusals: `already_pending`
  /// (a pick is already open), `too_large` (file over 8 MiB), `io_error` (the
  /// file cannot be read or is not UTF-8). If the activity goes away while the
  /// picker is open, the call returns null.
  @async
  String? pickImportFile();

  /// Keep the screen on while a workout is being logged (0.3 X1): adds or
  /// clears FLAG_KEEP_SCREEN_ON on the activity window. Dart turns it on when
  /// a session starts or resumes and off when it pauses, finishes or is
  /// discarded (and when the controller goes away). Needs no permission and
  /// never fails; it logs `keep_screen_on` with `on` for CI. Calls with the
  /// current value are fine (idempotent).
  void setKeepScreenOn(bool on);
}

/// Cut-1 live workout contract (t3x decision 23-Nov, integration doc ruling 1).
///
/// Dart runs the session transitions (gym_engine) and sends every change whole.
/// Kotlin's WorkoutService is the only journal writer and the rev authority:
/// it rejects a stale `baseRev` (PlatformException code `stale_rev`), appends
/// one fsync'd journal line, drives the rest alert and the notification, and
/// echoes the accepted snapshot on [WorkoutEvents.snapshots]. Snapshots are
/// JSON strings in the schema of contracts/session_snapshot.md (one schema for
/// the channel, the journal line and the finish payload).
///
/// Revs: Dart writes `rev` into every snapshot it sends: 0 in [startSession],
/// baseRev + 1 in [submitSnapshot]. The service validates it (a mismatch is
/// `bad_snapshot`) and stores and echoes the JSON as sent, so every journal
/// line, event and finish payload carries its rev.
///
/// Resume (after pause, crash, force-stop or reboot): never [startSession].
/// Read the pending journal (rev R) and [submitSnapshot] with baseRev R; the
/// service accepts it against the journal head and runs again (re-arming a
/// rest still due). [startSession] while any journal exists is refused:
/// `already_running` (unfinished) or `finish_pending` (finished).
///
/// Refusals are PlatformException codes: `stale_rev`, `wrong_workout`,
/// `finished`, `not_running`, `already_running`, `finish_pending` (a finished
/// journal not yet deleted at start), `still_running` (delete while active),
/// `bad_snapshot`, `bad_schema`, `bad_file_name`, `io_error` (a real I/O
/// failure, e.g. [deleteJournal]; counted natively as journal_delete_failed).
///
/// Ordering: the service applies calls one at a time in the order received.
/// Dart awaits each submit before the next call (finish included); there is
/// no concurrent submit.
///
/// A submitted snapshot with `state: paused` or `finished: true` stops the
/// service; `state: active` (re)starts it.
/// [finishSession]: if Dart already submitted the finished snapshot (the
/// preferred path) it is returned unchanged; otherwise the service stamps
/// `finished: true` and rev + 1 (folding in a pause). `not_running` when
/// there is no journal. The finished snapshot is emitted on
/// [WorkoutEvents.snapshots] either way.
/// [pauseSession] is idempotent while an unfinished journal exists;
/// `not_running` when there is none or it is finished.
/// Snapshots are listened to by rev: the preferred finish path emits the
/// finished snapshot twice (submit, then finishSession), so ignore a rev
/// already seen. `state` is required (schema 1).
/// [deleteJournal] on a paused, unfinished journal discards that workout;
/// `still_running` only while the service is active for that uuid.
@HostApi()
abstract class WorkoutApi {
  /// Starts the foreground service from the visible activity with rev 0.
  /// Returns the accepted rev (0).
  @async
  int startSession(String snapshotJson);

  /// Replaces the live snapshot. Returns the new rev; `stale_rev` if
  /// [baseRev] is not the current rev.
  @async
  int submitSnapshot(String snapshotJson, int baseRev);

  /// Stops the service and keeps the journal (resume on next open).
  @async
  void pauseSession();

  /// Writes the final snapshot with `finished: true`, fsyncs, stops the
  /// service and returns that snapshot. Dart then upserts it into SQLite and
  /// only after that calls [deleteJournal].
  @async
  String finishSession();

  /// The last good journal snapshot on disk (torn tail ignored), or null.
  @async
  String? readPendingJournal();

  /// Deletes the journal for [workoutUuid] (after the SQLite upsert).
  @async
  void deleteJournal(String workoutUuid);

  /// Writes [content] to files/export/[fileName] (a plain name, no slashes;
  /// refused with `bad_file_name` otherwise) and opens the Android share
  /// sheet for it (export).
  @async
  void shareFile(String fileName, String mimeType, String content);

  /// Native counters for the export: journals_lost, journal_corrupt_lines,
  /// journal_torn_tails, rest_alerts_fired, rest_alerts_late (>1 s),
  /// rest_alerts_missed, rest_alert_max_late_ms, rest_alerts_audio_failed.
  Map<String, int> getNativeCounters();
}

/// Whether this build and phone can write to Health Connect (0.3 H1).
enum HealthAvailability {
  /// Health Connect is there and this build declares the permission.
  available,

  /// Android 13 and older without the Health Connect app.
  notInstalled,

  /// The Health Connect app needs an update first.
  needsUpdate,

  /// Android 14+ where Health Connect is not supported.
  unsupported,

  /// This build does not declare `WRITE_EXERCISE` (play flavour, or a build
  /// without the `health` flag).
  notDeclared,

  /// The `health` feature flag is off in this build.
  flagOff,
}

class HealthStatus {
  HealthStatus({
    required this.availability,
    required this.granted,
    required this.enabled,
  });

  HealthAvailability availability;

  /// `WRITE_EXERCISE` is granted.
  bool granted;

  /// His switch (off by default; kept on the phone, not in the backup).
  /// Writes happen only while it is on and [granted] is true.
  bool enabled;
}

/// What a workout counts as in Health Connect.
enum HealthExerciseKind {
  /// Push, Pull, Legs, Core and mixed picks: `EXERCISE_TYPE_STRENGTH_TRAINING`.
  strength,

  /// The Engine type (EMOM, AMRAP, intervals):
  /// `EXERCISE_TYPE_HIGH_INTENSITY_INTERVAL_TRAINING`, so it never counts
  /// toward Body Age's strength factor.
  conditioning,
}

/// One finished workout as a Health Connect exercise session.
class HealthSession {
  HealthSession({
    required this.clientRecordId,
    required this.version,
    required this.title,
    required this.startEpochMs,
    required this.endEpochMs,
    required this.utcOffsetSeconds,
    required this.kind,
  });

  /// The workout uuid: writing it again replaces the record (upsert).
  String clientRecordId;

  /// `edited_at_ms ?? 0`: an edit raises it, so the rewrite wins; the same
  /// version again is ignored by Health Connect (idempotent backfill).
  int version;
  String title;
  int startEpochMs;
  int endEpochMs;

  /// The workout's own UTC offset (tz_offset_min * 60).
  int utcOffsetSeconds;
  HealthExerciseKind kind;
}

enum HealthOutcome {
  /// Written or deleted.
  ok,

  /// Health Connect missing, needs an update, or not declared.
  notAvailable,

  /// `WRITE_EXERCISE` not granted (or revoked).
  permissionDenied,

  /// His switch is off, or the `health` flag is off: nothing was sent.
  disabled,

  /// Health Connect threw; [HealthResult.detail] says what.
  failed,
}

class HealthResult {
  HealthResult({required this.outcome, required this.count, this.detail});

  HealthOutcome outcome;

  /// Records written or deleted.
  int count;
  String? detail;
}

/// One bodyweight reading from Health Connect (0.4.1).
class WeightSample {
  WeightSample({required this.epochMs, required this.grams});

  /// When it was measured (UTC epoch ms).
  int epochMs;
  int grams;
}

/// Bodyweight import state (0.4.1): his import switch (kept on the phone,
/// like the write switch) and whether `READ_WEIGHT` is granted.
class WeightStatus {
  WeightStatus({
    required this.availability,
    required this.granted,
    required this.enabled,
  });

  /// Same meaning as [HealthStatus.availability]. [HealthAvailability.notDeclared]
  /// also covers a build without `READ_WEIGHT`.
  HealthAvailability availability;

  /// `READ_WEIGHT` is granted.
  bool granted;
  bool enabled;
}

/// Health Connect write of finished sessions (0.3 H1, flag `health`). The
/// only read is bodyweight (0.4.1, `READ_WEIGHT`). Never throws for a Health
/// Connect problem: it answers with a [HealthOutcome]. Logcat
/// `GymSupreme/service` lines: `health_status`, `health_permission_shown`,
/// `health_permission`, `health_write`, `health_delete`.
@HostApi()
abstract class HealthApi {
  @async
  HealthStatus status();

  /// Turning it on asks for `WRITE_EXERCISE` on Health Connect's own screen
  /// when it is not granted yet; it stays off when he refuses or Health
  /// Connect is not available. Off never asks. Refusal code
  /// `already_pending` while a permission screen is open.
  @async
  HealthStatus setEnabled(bool enabled);

  /// Upserts by `clientRecordId`, in batches. [HealthOutcome.disabled] while
  /// the switch is off.
  @async
  HealthResult writeSessions(List<HealthSession> sessions);

  /// Deletes by `clientRecordId` (an id with no record is fine).
  @async
  HealthResult deleteSessions(List<String> clientRecordIds);

  /// Bodyweight import (0.4.1). Never asks for anything.
  @async
  WeightStatus weightStatus();

  /// On asks for `READ_WEIGHT` on Health Connect's screen when it is not
  /// granted yet; it stays off when he refuses or Health Connect is not
  /// available. Off never asks. Refusal code `already_pending` while a
  /// permission screen is open.
  @async
  WeightStatus setWeightImport(bool enabled);

  /// Weight records measured at or after [sinceEpochMs], oldest first. An
  /// empty list means Health Connect has no such records. When the flag, his
  /// switch, Health Connect or the permission is missing, or Health Connect
  /// throws, it fails (error code = the reason), so Dart never mistakes a
  /// failed read for "no weights".
  @async
  List<WeightSample> readWeights(int sinceEpochMs);
}

@EventChannelApi()
abstract class WorkoutEvents {
  /// Every snapshot the service accepted, as JSON; each carries its own
  /// `rev`. No replay: a late subscriber starts from the next change and
  /// reads the current state with [WorkoutApi.readPendingJournal].
  String snapshots();

  /// Voice recogniser events for the current hold (flag `voice`; see
  /// [VoiceApi]). No replay. Pigeon allows one event-channel API per file, so
  /// it lives here.
  VoiceEvent voiceEvents();
}

// ---- Voice logging, Android side (flag `voice`) ----------------------------
// On-device speech only: no audio leaves the phone and nothing falls back to a
// network recogniser. With the flag off every method answers "unavailable" /
// does nothing and never touches Android's SpeechRecognizer. The heard words
// travel only on [VoiceEvents]; they are never written to a release log.

/// Why voice is (not) usable right now.
class VoiceAvailability {
  VoiceAvailability({required this.onDevice, required this.reason});

  /// True only when Android can recognise speech on this phone, offline.
  /// False hides the hold-to-talk button; there is no network fallback.
  bool onDevice;

  /// `ok`, `flag_off`, `api_below_31` (Android 12 is the first release with a
  /// guaranteed on-device recogniser) or `no_on_device_pack`.
  String reason;
}

/// Answer to [VoiceApi.startListening].
class VoiceStart {
  VoiceStart({required this.started, required this.reason});

  /// True: the recogniser is listening; events follow on [VoiceEvents].
  bool started;

  /// `ok`, or why not: `flag_off`, `busy` (already listening),
  /// `not_on_device` (nothing was created and nothing listens),
  /// `no_permission` (RECORD_AUDIO is not granted).
  String reason;
}

enum VoiceEventType {
  /// The recogniser is listening.
  ready,

  /// Partial words; [VoiceEvent.alternatives] has one entry.
  partial,

  /// The final result after release; up to five alternatives, best first.
  /// (Named `finalResult`: `final` is a Dart keyword.)
  finalResult,

  /// [VoiceEvent.errorCode] says what.
  error,
}

class VoiceEvent {
  VoiceEvent({required this.type, required this.alternatives, this.errorCode});

  VoiceEventType type;
  List<String> alternatives;

  /// For [VoiceEventType.error]: `not_on_device`, `no_permission`,
  /// `no_match`, `speech_timeout`, `audio`, `client`, `busy`,
  /// `language_unavailable`, `network` (never expected: the recogniser is
  /// on-device), `server`, `unknown`.
  String? errorCode;
}

@HostApi()
abstract class VoiceApi {
  /// Whether voice can work here. Creates no recogniser.
  VoiceAvailability voiceAvailable();

  /// Asks for RECORD_AUDIO on first use and answers whether it is granted.
  /// It asks once; after a refusal that Android will not show again it
  /// answers false without asking (the UI points to settings). Flag off:
  /// false, nothing asked.
  @async
  bool requestMicPermission();

  /// Press: start listening. Refuses (see [VoiceStart.reason]) instead of
  /// ever using a network recogniser, and also emits an error event.
  VoiceStart startListening();

  /// Release: stop listening; the final result follows as an event.
  void stopListening();

  /// Drop the utterance; no final result follows.
  void cancel();

  /// Two short buzzes: logged.
  void voiceLogged();

  /// One long buzz: not caught.
  void voiceMissed();

  /// Speaks [text] only when the audio output is a headset (wired, USB or
  /// Bluetooth). Never on the speaker. Returns whether it was spoken.
  bool speakIfHeadset(String text);
}
