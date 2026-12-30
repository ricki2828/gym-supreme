/// Cut-2 features ship dark in APK 0.1 (t3x, 23-Nov): timers, ghost session,
/// rotation, plate math. Turn them on per build with
/// `--dart-define=GS_FEATURES=timers,ghost,rotation,plates` (or `all`); the
/// later flags below (`lockdone`, `health`, `program`, `planner`) use the same
/// list.
/// The lane building them (gym2-features) adds code behind these checks;
/// lane A owns this file and decides what each APK enables.
const String _features = String.fromEnvironment('GS_FEATURES');

// `all` only as the whole string, exactly like Kotlin FeatureSet, Gradle's
// BuildConfig parsing and the CI shell checks (one contract, review of #91).
bool _on(String name) =>
    _features == 'all' ||
    _features.split(',').map((s) => s.trim()).contains(name);

abstract final class Features {
  static bool get timers => _on('timers');
  static bool get ghost => _on('ghost');
  static bool get rotation => _on('rotation');
  static bool get plateMath => _on('plates');

  /// 0.3 native cuts. Kotlin reads the same GS_FEATURES (from Gradle's
  /// dart-defines, `android/app/build.gradle.kts`) into `BuildConfig`; these
  /// Dart getters exist so both sides log and test the same names.
  static bool get lockDone => _on('lockdone');
  static bool get health => _on('health');

  /// Voice logging (hold to talk, on-device speech only). Kotlin reads the same
  /// flag (`Features.voice`); RECORD_AUDIO is merged only with it. Not in
  /// [featuresLogLine] (the emulator smoke compares that line with Kotlin's).
  static bool get voice => _on('voice');

  /// 0.4.1 coach-mode programs (plan gym-supreme-programs.md). Off = today's
  /// behaviour byte-identical. Not in [featuresLogLine] yet (the emulator
  /// smoke checks that line).
  static bool get program => _on('program');

  /// F3 in-session log: a LOG pill on the live screen opens "THIS SESSION"
  /// (every set, edit reps and load, add or delete a set). Dart only, so not
  /// in [featuresLogLine].
  static bool get sessionLog => _on('sessionlog');

  /// F5 lift page: a tap on a lift in Progress opens the full lift page
  /// (KPIs, e1RM trend, rep maxes, every session) instead of the left-out
  /// sheet. Dart only, so not in [featuresLogLine].
  static bool get liftPage => _on('liftpage');

  /// Session summary card: a dark summary screen after a workout and from
  /// History. Dart only, so not in [featuresLogLine].
  static bool get summary => _on('summary');

  /// F2 rest-screen planner (Plan Next on the rest screen; slice 1 is the
  /// engine + LiveController only, the UI is slice 2). Dart only, so not in
  /// [featuresLogLine] (the emulator smoke compares that line with Kotlin's).
  static bool get planner => _on('planner');

  /// The on-device rules coach: a core finisher chip on Today, a lane-balance
  /// suggestion on Progress, a review sheet with Undo. No network, no model;
  /// proposals only (Accept / Skip). Dart only, so not in [featuresLogLine].
  /// Opt-in only (name it in GS_FEATURES, e.g. `...,coach`): `all` does not
  /// turn it on, because it adds a card to Today and a row to Progress, which
  /// moves everything below them.
  static bool get coach =>
      _features.split(',').map((s) => s.trim()).contains('coach');

  /// The sentence box ("Tell the coach" in Settings): the one feature that
  /// sends anything off the phone (your sentence and exercise names, after he
  /// taps Allow). Opt-in only: `all` does not turn it on, because it merges
  /// the INTERNET permission (android/app/src/nl/AndroidManifest.xml) and
  /// tools/check_manifest_permissions.sh only allows that with this flag.
  /// Dart only, so not in [featuresLogLine].
  static bool get coachNl => _named('coach_nl');

  /// Finished sessions go to the coach ("Coach" in Settings; off until he
  /// turns it on). Opt-in only, for the same reason: it merges INTERNET.
  static bool get coachSync => _named('coach_sync');

  /// Daily bench press and pull-up bests go to the desk deck ("Desk deck" in
  /// Settings; off until turned on). Opt-in only, for the same reason: it
  /// merges INTERNET.
  static bool get bestSync => _named('best_sync');

  static bool _named(String flag) =>
      _features.split(',').map((s) => s.trim()).contains(flag);

  /// His own workout setup: add any exercise at the start or end of a workout
  /// and keep it there, empty and saved workouts, his own exercises, and best
  /// set / all reps for reps-only lifts. With it on, lifts he adds do not
  /// change what the app suggests next. Opt-in only: `all` does not turn it on.
  static bool get flex => _named('flex');

  /// F4 set screen in zones (top bar, stage, NEXT strip; Finish in the menu).
  /// Opt-in only: `all` does not turn it on, because the set screen loses its
  /// pinned Finish bar and name it in GS_FEATURES (e.g. `...,zones`).
  static bool get zones =>
      _features.split(',').map((s) => s.trim()).contains('zones');

  /// Stats for the lift on the rest screen. Opt-in only: `all` does not turn
  /// it on, because it moves everything below the card on the rest screen.
  static bool get restStats =>
      _features.split(',').map((s) => s.trim()).contains('reststats');
}

/// One startup log line (`GymSupreme/features ghost=1 ...`); the CI emulator
/// smoke checks it against the GS_FEATURES the build was given.
String featuresLogLine() =>
    'GymSupreme/features timers=${Features.timers ? 1 : 0} '
    'ghost=${Features.ghost ? 1 : 0} rotation=${Features.rotation ? 1 : 0} '
    'plates=${Features.plateMath ? 1 : 0} '
    'lockdone=${Features.lockDone ? 1 : 0} health=${Features.health ? 1 : 0}';
