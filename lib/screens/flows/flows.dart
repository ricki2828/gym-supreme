import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:gym_engine/cut2.dart' as c2;
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../app/feature_flags.dart';
import '../../app/health_brief.dart';
import '../../app/health_sync.dart';
import '../../app/health_weight.dart';
import '../../app/best_sync.dart';
import '../../app/coach_sync.dart';
import '../../app/nl_link.dart' show NlLinkApi;
import '../../app/session_strain.dart';
import '../../app/sibling_signal.dart';
import '../../app/workout_port.dart';
import '../../platform/deep_links.dart';
import '../../platform/hs_brief.dart';
import '../../theme/app_theme.dart';
import '../../theme/supreme_theme.dart';
import '../../theme/supreme_widgets.dart';
import '../../widgets/cut2/amrap_entry.dart';
import '../../widgets/cut2/ghost_lines.dart';
import '../../widgets/cut2/live_extras.dart';
import '../../widgets/cut2/rotation_chip.dart';
import '../../widgets/coach_widgets.dart';
import '../../widgets/cut2/rotation_hero.dart';
import '../../widgets/session_log_sheet.dart';
import '../cut2/rotation_screen.dart';
import '../cut2/timer_picker_screen.dart';
import '../body_screen.dart';
import '../coach_support.dart';
import '../engine_adapter.dart';
import '../gym_setup_screen.dart';
import '../history_screen.dart';
import '../history_search_screen.dart';
import '../lift_history.dart';
import '../lift_detail_screen.dart';
import '../live_controller.dart';
import '../live_screen.dart';
import '../notification_access.dart';
import '../picker_screen.dart';
import '../post_workout_screen.dart';
import '../session_summary_screen.dart';
import '../session_summary_view.dart';
import '../progress_model.dart';
import '../progress_screen.dart';
import '../screen_awake.dart';
import '../settings_profile.dart';
import '../settings_screen.dart';
import '../starting_weights_screen.dart';
import '../swap_model.dart';
import '../swap_sheet.dart';
import '../flex/add_exercise_screen.dart';
import '../flex/exercises_sheet.dart';
import '../flex/flex_flow.dart';
import '../flex/own_workout_panel.dart';
import '../view_models.dart';
import '../voice_hold.dart';
import '../weight_list_screen.dart';
import '../workout_detail_screen.dart';
import '../../widgets/exercise_demo/exercise_demo_catalog.dart';
import '../../widgets/exercise_demo/exercise_demo_repository.dart';
import '../../widgets/exercise_demo/exercise_form_sheet.dart';
import '../../widgets/health_row.dart';
import '../../widgets/home_stats.dart';
import '../../widgets/ledger/ledger_widgets.dart';
import '../../widgets/lit_widgets.dart';
import '../../widgets/live_clock.dart';
import '../../widgets/rest_planner.dart';
import '../../widgets/rest_stats_card.dart';
import '../../widgets/lift_stats_sheet.dart';
import '../../widgets/rest_stats_full.dart';
import '../../widgets/tab_glide.dart';

/// What every flow needs. Built once by the app shell (lib/app, t5t).
class GymDeps {
  GymDeps({
    required this.engine,
    required this.port,
    required this.catalog,
    this.appVersion = '',
    int Function()? nowMs,
    int Function()? tzOffsetMin,
    this.store,
    this.notifications,
    this.persist,
    this.health,
    this.sibling,
    this.screenAwake,
    this.voiceLink,
    this.nlClient,
    this.nlLink,
    this.coachSync,
    this.bestSync,
    this.strain,
    this.healthBrief,
    this.openHealth,
    this.links,
  }) : nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       tzOffsetMin =
           tzOffsetMin ?? (() => DateTime.now().timeZoneOffset.inMinutes);

  /// Health Supreme's cached readiness brief (Today's Health row). Null:
  /// no row.
  final HsBriefReader? healthBrief;

  /// Opens Health Supreme on a link. Null: nothing there is tappable.
  final Future<void> Function(String? link)? openHealth;

  /// `gymsupreme://` links that open a screen. Null: none arrive.
  final LinkSource? links;

  /// A tap on [uuid]'s strain.
  VoidCallback? openStrain(String uuid) {
    final open = openHealth;
    return open == null ? null : () => unawaited(open(healthSessionLink(uuid)));
  }

  final restStatsSide = RestStatsSide();
  final eng.GymApi engine;
  final WorkoutPort port;
  final eng.Catalog catalog;
  final String appVersion;
  final int Function() nowMs;
  final int Function() tzOffsetMin;

  /// History for the cut-2 ghost and rotation (lib/app passes the same
  /// store as the engine's). Null hides both even with their flags on.
  final eng.HistoryStore? store;

  /// Notification permission for the rest alert; null (tests, play build
  /// without the host call) skips the ask and the banner.
  final NotificationAccess? notifications;

  /// Keeps the screen on during a session (0.3 X1); null in tests.
  final ScreenAwake? screenAwake;

  /// Voice logging (V-ui): builds the VoiceApi + event stream. Called only
  /// when the `voice` flag is on and a live screen opens, so with the flag
  /// off no recogniser, channel or microphone request ever exists.
  final VoiceLink Function()? voiceLink;

  /// POST /gym/edit for the sentence box (flag `coach_nl`). Null = offline:
  /// the guided editor opens instead. Never used without the flag.
  final eng.NlClient? nlClient;

  /// Link / unlink this phone to the coach (flag `coach_nl`).
  final NlLinkApi? nlLink;

  /// Finished sessions to the coach (flag `coach_sync`); null without it.
  final CoachSync? coachSync;

  /// Daily bench press and pull-up bests to the desk deck (flag `best_sync`);
  /// null without it.
  final BestSync? bestSync;

  /// History changed: send what differs. Never blocks or throws.
  void _tellCoach() {
    unawaited(coachSync?.sync());
    unawaited(bestSync?.sync());
  }

  /// Writes the backup snapshot (AppServices.persist). Called after a delete,
  /// an undo and every edit, so the backup matches the history. Null in tests
  /// that do not care.
  final VoidCallback? persist;

  /// Health Connect write (0.3 H1); null unless the `health` flag is on and
  /// the store is real (and in tests that do not care).
  final HealthSync? health;

  /// Health Supreme sibling signal (start/end/edit/delete); null in tests
  /// that do not care. A quiet no-op without Health Supreme installed.
  final SiblingSignal? sibling;

  DateTime _at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  /// A session began.
  void siblingStarted(String uuid, int startedAtMs) {
    final s = sibling;
    if (s != null) unawaited(s.start(uuid, _at(startedAtMs)));
  }

  /// A finished workout is in history (also after recovery or an undo).
  void siblingEnded(String uuid) {
    _tellCoach();
    final s = sibling;
    if (s == null) return;
    try {
      final w = store?.workout(uuid);
      if (w != null) {
        unawaited(s.end(uuid, _at(w.startedAtMs), _at(w.endedAtMs)));
      }
    } on Object {
      // Signal only: never disturbs the save flow.
    }
  }

  /// A history edit: the workout's current times.
  void siblingEdited(String uuid) {
    _tellCoach();
    final s = sibling;
    if (s == null) return;
    try {
      final w = store?.workout(uuid);
      if (w != null) {
        unawaited(s.edit(uuid, _at(w.startedAtMs), _at(w.endedAtMs)));
      }
    } on Object {
      // As above.
    }
  }

  /// The workout's times, read before it leaves history; null when there is
  /// no signal to send or the read failed.
  ({int startedAtMs, int endedAtMs})? siblingTimesOf(String uuid) {
    if (sibling == null) return null;
    try {
      final w = store?.workout(uuid);
      return w == null
          ? null
          : (startedAtMs: w.startedAtMs, endedAtMs: w.endedAtMs);
    } on Object {
      return null;
    }
  }

  /// A delete: the original times, read before the workout leaves history.
  void siblingDeleted(String uuid, ({int startedAtMs, int endedAtMs})? times) {
    _tellCoach();
    final s = sibling;
    if (s == null || times == null) return;
    try {
      unawaited(s.delete(uuid, _at(times.startedAtMs), _at(times.endedAtMs)));
    } on Object {
      // Signal only.
    }
  }

  /// A session thrown away before saving: close what Health opened.
  void siblingDiscarded(String uuid, int startedAtMs) {
    final s = sibling;
    if (s != null) unawaited(s.delete(uuid, _at(startedAtMs), _at(nowMs())));
  }

  /// Fire and forget: brings [uuid]'s Health Connect session in line with
  /// history after a finish, edit, delete or undo. Never blocks or throws.
  void healthSync(String uuid) {
    final h = health;
    if (h != null) unawaited(h.sync(uuid));
  }

  LiveController liveController() => LiveController(
    awake: screenAwake,
    plateMath: Features.plateMath,
    restStatsCatalog: Features.restStats ? catalog : null,
    restStatsSide: restStatsSide,
    store: store,
    engine: engine,
    port: port,
    nowMs: nowMs,
    tzOffsetMin: tzOffsetMin(),
    appVersion: appVersion,
    onStored: (u) {
      siblingEnded(u);
      if (health != null) healthSync(u);
    },
    onStarted: siblingStarted,
    onDiscarded: siblingDiscarded,
  );

  /// Health Supreme's band-scored strain per workout (its own store, not the
  /// workout schema); null in tests that do not care.
  final SessionStrainStore? strain;

  /// The value for workout [uuid], or null (nothing scored yet, or no store).
  SessionStrain? strainOf(String uuid) => strain?.of(uuid);

  /// Fires when a value arrives, changes or is removed.
  Listenable get strainChanges => strain ?? _noStrainChanges;

  /// "waiting for band": no value, Health Supreme installed, workout under a
  /// day old. Age is from the stored end time, not the (offset) view time.
  bool strainWaitingFor(String uuid) {
    final w = store?.workout(uuid);
    if (w == null) return false;
    return strainWaiting(
      strain: strainOf(uuid),
      hsInstalled: strain?.hsInstalled ?? false,
      endedAtMs: w.endedAtMs,
      nowMs: nowMs(),
    );
  }
}

final Listenable _noStrainChanges = Listenable.merge(const []);

/// Repaints a screen's State when a strain value changes.
mixin _StrainRepaint<T extends StatefulWidget> on State<T> {
  GymDeps get _strainDeps;

  SessionStrainStore? _subscribed;

  void _subscribe() {
    final now = _strainDeps.strain;
    if (identical(now, _subscribed)) return;
    _subscribed?.removeListener(_onStrain);
    now?.addListener(_onStrain);
    _subscribed = now;
  }

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(T old) {
    super.didUpdateWidget(old);
    _subscribe();
  }

  @override
  void dispose() {
    _subscribed?.removeListener(_onStrain);
    _subscribed = null;
    super.dispose();
  }

  void _onStrain() {
    if (mounted) setState(() {});
  }
}

/// The app's root: journal recovery on open (plan 7, B1), first run, then
/// Today / Body / Gyms. The shell sets this as `home`.
class GymRoot extends StatefulWidget {
  const GymRoot({
    super.key,
    required this.deps,
    this.onOpenDiagnostics,
    this.todayHero,
  });
  final GymDeps deps;

  /// Tests only: stands in for the rotation hero on Today (the flag is
  /// compile-time, so goldens drawn flags-off inject it). Null in the app.
  final Widget? todayHero;

  /// Dogfood/debug only; null hides the entry.
  /// Opens Diagnostics and completes when he comes back. Today rebuilds
  /// then: an import there may have added workouts and gyms (0.3 I1).
  final Future<void> Function()? onOpenDiagnostics;

  @override
  State<GymRoot> createState() => _GymRootState();
}

class _GymRootState extends State<GymRoot> {
  eng.GymApi get _engine => widget.deps.engine;
  String? _gymId;
  eng.SessionSnapshot? _pending;
  bool _recovering = true;
  Object? _recoveryError;
  int _tab = 0;
  // False until the first tab change: the opening tab does not fade in.
  bool _swapped = false;

  HealthBrief? _health;

  /// A live workout is on screen: links do nothing.
  bool _live = false;

  /// A link that arrived before the workout in progress was restored.
  GymLink? _queuedLink;

  void _onLink(String? raw) {
    final link = parseGymLink(raw);
    if (link == null || !mounted) return;
    if (_recovering) {
      _queuedLink = link;
      return;
    }
    _openLink(link);
  }

  /// Only opens a screen. Never during a live workout or first-run setup, and
  /// only workout pages opened this way (or from History) are ever closed.
  void _openLink(GymLink link) {
    if (_live || _gymId == null) return;
    final nav = Navigator.of(context);
    bool keep(Route<Object?> r) => r.settings.name != _workoutRoute;
    switch (link) {
      case GymTodayLink():
        nav.popUntil(keep);
        if (_tab != 0) _goTab(0);
      case GymWorkoutLink(:final id):
        if (widget.deps.store?.workout(id) == null) return;
        nav.popUntil(keep);
        nav
            .push(
              MaterialPageRoute<void>(
                settings: const RouteSettings(name: _workoutRoute),
                builder: (_) => WorkoutDetailFlow(
                  deps: widget.deps,
                  uuid: id,
                  onChanged: _historyChanged,
                ),
              ),
            )
            .then((_) => _historyChanged());
    }
  }

  void _goTab(int i) => setState(() {
    _swapped = true;
    _tab = i;
  });
  bool _notificationsOff = false;
  late final AppLifecycleListener _life;

  /// Home's map opens Progress at a muscle (stats tidy C).
  final _progressFocus = MuscleFocus();

  @override
  void initState() {
    super.initState();
    // D2: stamp the first launch of the build that says "each hand", once.
    // Nothing else; no data is read or changed here.
    final st = widget.deps.store;
    if (st != null) eng.ensurePerHandLabelSince(st, widget.deps.nowMs());
    final links = widget.deps.links;
    if (links != null) {
      links.onLink = _onLink;
      unawaited(links.take().then(_onLink));
    }
    final reader = widget.deps.healthBrief;
    if (reader != null) {
      _health = HealthBrief(
        reader,
        () => DateTime.fromMillisecondsSinceEpoch(widget.deps.nowMs()),
      );
      unawaited(_health!.refresh());
    }
    _recover();
    _checkNotifications();
    // Back from the settings page: drop the banner once they are on.
    _life = AppLifecycleListener(
      onResume: () {
        _checkNotifications();
        _health?.resumed();
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    widget.deps.links?.onLink = null;
    _health?.dispose();
    _progressFocus.dispose();
    super.dispose();
  }

  Future<void> _checkNotifications() async {
    final n = widget.deps.notifications;
    if (n == null) return;
    bool off;
    try {
      off = !await n.enabled();
    } on Object {
      return; // unknown: no banner rather than a wrong one
    }
    if (mounted && off != _notificationsOff) {
      setState(() => _notificationsOff = off);
    }
  }

  /// The one-time ask, just before the first Start. Never blocks the start.
  Future<void> _askNotifications() async {
    final n = widget.deps.notifications;
    if (n == null) return;
    try {
      final on = await askNotificationsOnce(n);
      if (mounted) setState(() => _notificationsOff = !on);
    } on Object {
      // The workout starts anyway; the banner check runs again on resume.
    }
  }

  /// A journal on open is either already stored (delete it), finished but
  /// not stored (the engine saves it, then delete), or unfinished (offer
  /// Resume). Delete only after the engine has the workout.
  Future<void> _recover() async {
    final port = widget.deps.port;
    eng.SessionSnapshot? pending;
    try {
      final text = await port.readPendingJournal();
      final r = _engine.recover(text);
      switch (r.action) {
        case eng.RecoveryAction.deleteJournal:
        case eng.RecoveryAction.savedThenDelete:
          // The workout is stored either way; a failed delete only leaves a
          // journal that the next open deletes. Not a restore failure.
          final uuid = r.snapshot?.workoutUuid;
          // A workout finished while the app was dead (lock screen) still
          // moves the rotation and the program ledger (P2, B5): one
          // transaction, each step idempotent per workout uuid. A failure
          // here is not retried (the journal is deleted below): only the
          // rotation pointer stays a step behind.
          // `program` stays null until P4 can tell a ProgramDay session
          // apart after process death.
          final snap = r.snapshot;
          if (snap != null && snap.finished) {
            try {
              _engine.finishWorkout(snap, rotation: Features.rotation);
            } on Object {
              // The workout is stored (recover saved it); the rotation just
              // stays a step behind. Recovery still finishes: Health Connect
              // and the journal delete below run.
            }
          }
          // H1: a workout finished while the app was dead goes to Health
          // Connect now; an already-stored one is a no-op (same version).
          if (uuid != null && snap != null && snap.finished) {
            widget.deps.healthSync(uuid);
            widget.deps.siblingEnded(uuid);
          }
          if (uuid != null) {
            try {
              await port.deleteJournal(uuid);
            } on Object {
              // Retried on the next open.
            }
          }
        case eng.RecoveryAction.offerResume:
          pending = r.snapshot;
        case eng.RecoveryAction.none:
          break;
      }
    } on Object catch (e) {
      // Port refusal, storage error, a catalog that no longer knows an
      // exercise: the journal stays on disk untouched for the next open, and
      // the app still opens.
      _recoveryError = e;
    } finally {
      if (mounted) {
        setState(() {
          _pending = pending;
          _recovering = false;
          _gymId = _pickGym();
        });
        final link = _queuedLink;
        _queuedLink = null;
        // After the frame that leaves the blank recovery screen.
        if (link != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openLink(link);
          });
        }
      }
    }
  }

  String? _pickGym() {
    final gyms = _engine.gyms();
    if (gyms.isEmpty) return null;
    final keep = gyms.where((g) => g.id == _gymId);
    return keep.isNotEmpty ? _gymId : gyms.first.id;
  }

  /// After a save, the saved gym becomes the current one.
  void _refresh([String? gymId]) => setState(() {
    _gymId = gymId;
    _gymId = _pickGym();
  });

  Future<void> _openPicker() async {
    final gym = _engine.gym(_gymId!)!;
    final plan = await Navigator.of(context).push<eng.SessionPlan>(
      MaterialPageRoute(
        builder: (_) => PickerFlow(
          deps: widget.deps,
          gym: gym,
          onGymChanged: (id) {
            if (mounted) setState(() => _gymId = id);
          },
        ),
      ),
    );
    if (plan == null || !mounted) return;
    await _startPlan(plan);
  }

  /// Switch the gym Today plans for (the hero's chip).
  Future<void> _switchGym() async {
    final id = await showGymSwitcher(context, _engine.gyms(), _gymId!);
    if (id == null || id == _gymId || !mounted) return;
    setState(() => _gymId = id);
  }

  /// Start a session from a plan: the picker's Start, or the hero's.
  Future<void> _startPlan(eng.SessionPlan plan) async {
    // A double tap must not start twice (the second start is refused, or
    // the notification prompt shows twice).
    if (_starting) return;
    _starting = true;
    try {
      await _startPlanOnce(plan);
    } finally {
      _starting = false;
    }
  }

  bool _starting = false;

  Future<void> _startPlanOnce(eng.SessionPlan plan) async {
    await _askNotifications();
    if (!mounted) return;
    final c = widget.deps.liveController();
    try {
      await c.start(plan);
    } on Object catch (e) {
      // e.g. finish_pending / already_running: a journal is still on disk.
      c.dispose();
      _say(
        _reason(e) == 'finish_pending' || _reason(e) == 'already_running'
            ? 'A workout is still waiting to be saved. Close and reopen the '
                  'app; if this keeps happening, see Diagnostics.'
            : 'Could not start: ${_reason(e)}. Reopen the app to recover it.',
      );
      return;
    }
    if (!mounted) {
      c.dispose();
      return;
    }
    await _runLive(c);
  }

  bool _resuming = false;

  Future<void> _resume() async {
    if (_resuming) return;
    _resuming = true;
    try {
      await _resumeOnce();
    } finally {
      _resuming = false;
    }
  }

  Future<void> _resumeOnce() async {
    final p = _pending;
    if (p == null) return;
    final c = widget.deps.liveController();
    try {
      if (!await c.resume(p)) throw c.lastError ?? 'not saved';
    } on Object catch (e) {
      c.dispose();
      _say('Could not resume: ${_reason(e)}. Your sets are still saved.');
      return;
    }
    if (!mounted) {
      c.dispose();
      return;
    }
    setState(() => _pending = null);
    await _runLive(c);
  }

  /// Resume card: throw the paused workout away. Confirm first; the card
  /// stays if the journal cannot be deleted. Nothing is written to SQLite
  /// and the rotation does not move.
  Future<void> _discardPending() async {
    final p = _pending;
    if (p == null || p.finished) return;
    final sets = [
      for (final e in p.exercises)
        for (final s in e.sets)
          if (s.state == eng.SetState.done) s,
    ].length;
    if (!await askDiscard(context, sets) || !mounted) return;
    try {
      await widget.deps.port.deleteJournal(p.workoutUuid);
    } on Object catch (e) {
      _say('Could not discard: ${_reason(e)}. The workout is still paused.');
      return;
    }
    widget.deps.siblingDiscarded(p.workoutUuid, p.startedAtMs);
    if (!mounted) return;
    setState(() => _pending = null);
    _say('Workout discarded.');
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));
  }

  /// See [_Today.scrollEpoch].
  int _todayEpoch = 0;

  /// Bumped when history changes (delete, edit): the hero rebuilds its plans.
  int _historyEpoch = 0;

  Future<void> _runLive(LiveController c) async {
    _live = true;
    final uuid = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => LiveTheme(
          child: LiveFlow(
            controller: c,
            catalog: widget.deps.catalog,
            voice: voiceLinkFor(widget.deps),
            onSaved: widget.deps.persist,
          ),
        ),
      ),
    );
    _live = false;
    // Anything not stored stays offered as Resume (paused, or a finish that
    // failed half way: its journal is still on disk).
    final paused = c.finishedUuid == null ? c.snapshot : null;
    final discardFailed =
        c.discardFailed && c.snapshot?.state == eng.SessionState.paused
        ? c.lastError
        : null;
    c.dispose();
    // B11: a stored workout is in the backup snapshot at once.
    if (uuid != null) widget.deps.persist?.call();
    if (!mounted) return;
    if (discardFailed != null) {
      _say(
        'Could not discard: ${_reason(discardFailed)}. The workout is '
        'paused; discard it from the Resume card.',
      );
    }
    if (uuid != null) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PostWorkoutFlow(deps: widget.deps, uuid: uuid),
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _pending = paused;
      _todayEpoch++;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_recovering) {
      return const Scaffold(backgroundColor: Lit.ground, body: SizedBox());
    }
    if (_gymId == null) {
      return GymFlow(deps: widget.deps, firstRun: true, onSaved: _refresh);
    }
    final gym = _engine.gym(_gymId!)!;
    // Today / History / Progress / Settings (G0). Each tab rebuilds on every
    // visit (KeyedSubtree), so Today, History and Progress stay fresh; the
    // gym editor is a pushed route from Settings (B28 guard lives there).
    final tabs = <Widget>[
      _Today(
        scrollEpoch: _todayEpoch,
        historyEpoch: _historyEpoch,
        deps: widget.deps,
        gym: gym,
        health: _health,
        heroOverride: widget.todayHero,
        pending: _pending,
        onStart: _openPicker,
        onStartPlan: _startPlan,
        onSwitchGym: _switchGym,
        onResume: _resume,
        onDiscard: _discardPending,
        onHistoryChanged: _historyChanged,
        onOpenHistory: () => _goTab(1),
        onOpenMuscle: (id) {
          _progressFocus.focus(id);
          _goTab(2);
        },
        recoveryError: _recoveryError,
        notificationsOff: _notificationsOff,
        onOpenNotificationSettings: widget.deps.notifications == null
            ? null
            : () => widget.deps.notifications!.openSettings(),
      ),
      _HistoryTab(
        deps: widget.deps,
        historyEpoch: _historyEpoch,
        onHistoryChanged: _historyChanged,
      ),
      ProgressTab(deps: widget.deps, gymId: gym.id, focus: _progressFocus),
      SettingsTab(
        deps: widget.deps,
        gym: gym,
        onOpenProfile: () => openProfileScreen(context, widget.deps),
        onOpenGyms: _openGyms,
        onOpenStartingWeights: () async {
          await openStartingWeights(context, widget.deps, gym.id);
          _historyChanged();
        },
        onOpenDiagnostics: widget.onOpenDiagnostics == null
            ? null
            : () async {
                await widget.onOpenDiagnostics!();
                if (mounted) setState(() {});
              },
      ),
    ];
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: KeyedSubtree(
        key: ValueKey(_tab),
        child: TabFadeIn(first: !_swapped, child: tabs[_tab]),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Ledger.divider)),
        ),
        child: GlideNavBar(
          selectedIndex: _tab,
          onSelected: _goTab,
          destinations: laneTabs(_tab),
        ),
      ),
    );
  }

  void _historyChanged() {
    if (mounted) setState(() => _historyEpoch++);
  }

  /// Settings > Gyms: the gym editor as a pushed route. Its Save makes the
  /// saved gym the current one ([_refresh]) and closes it.
  Future<void> _openGyms() async {
    final gym = _engine.gym(_gymId!);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GymFlow(
          deps: widget.deps,
          gym: gym,
          onSaved: _refresh,
          asRoute: true,
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

/// Today: Resume if a session is waiting, start a new one, and a card for
/// the last workout (the full list lives on the History tab).
class _Today extends StatefulWidget {
  /// Bumped after each workout so Today opens at the top again (the hero
  /// is tall; a kept scroll offset hid the header and the new card).
  final int scrollEpoch;
  final int historyEpoch;

  final HealthBrief? health;

  const _Today({
    this.health,
    this.scrollEpoch = 0,
    this.historyEpoch = 0,
    required this.deps,
    required this.gym,
    required this.pending,
    required this.onStart,
    required this.onResume,
    this.onStartPlan,
    this.onSwitchGym,
    this.onDiscard,
    this.onHistoryChanged,
    this.onOpenHistory,
    this.onOpenMuscle,
    this.heroOverride,
    this.recoveryError,
    this.notificationsOff = false,
    this.onOpenNotificationSettings,
  });

  /// The last open could not read or store a journal; it is kept on disk.
  final Object? recoveryError;

  /// Home's recency map: open Progress at this muscle.
  final ValueChanged<String>? onOpenMuscle;

  /// Plan 6.2: a standing banner while notifications are denied.
  final bool notificationsOff;
  final VoidCallback? onOpenNotificationSettings;
  final GymDeps deps;
  final eng.Gym gym;
  final eng.SessionSnapshot? pending;
  final VoidCallback onStart;
  final VoidCallback onResume;

  /// F1: start straight from the rotation hero's plan.
  final Future<void> Function(eng.SessionPlan plan)? onStartPlan;
  final VoidCallback? onSwitchGym;
  final VoidCallback? onDiscard;

  /// A workout was deleted, restored or edited: rebuild Today.
  final VoidCallback? onHistoryChanged;

  /// The Last workout card: switch to the History tab.
  final VoidCallback? onOpenHistory;

  /// See [GymRoot.todayHero].
  final Widget? heroOverride;

  @override
  State<_Today> createState() => _TodayState();
}

class _TodayState extends State<_Today> {
  /// Home's stats, kept here so scrolling them off and back does not run
  /// the progress analysis again.
  final HomeStatsCache _stats = HomeStatsCache();

  @override
  void dispose() {
    _stats.dispose();
    super.dispose();
  }

  GymDeps get deps => widget.deps;
  eng.Gym get gym => widget.gym;
  eng.SessionSnapshot? get pending => widget.pending;
  VoidCallback get onStart => widget.onStart;
  VoidCallback get onResume => widget.onResume;
  Future<void> Function(eng.SessionPlan plan)? get onStartPlan =>
      widget.onStartPlan;
  VoidCallback? get onSwitchGym => widget.onSwitchGym;
  VoidCallback? get onDiscard => widget.onDiscard;
  VoidCallback? get onHistoryChanged => widget.onHistoryChanged;
  Object? get recoveryError => widget.recoveryError;
  bool get notificationsOff => widget.notificationsOff;
  VoidCallback? get onOpenNotificationSettings =>
      widget.onOpenNotificationSettings;

  /// Today without the rotation hero: what is rested.
  Widget _readiness(Map<String, eng.MuscleStatus> status) {
    final r = _readinessAt(deps, gym.id, status);
    return SupremeHeroCard(
      key: const Key('today.readiness'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Nothing to act on here: a wash, a big title, plain copy.
          Text('TODAY', style: LedgerType.kicker(Ledger.text2)),
          const SizedBox(height: 6),
          Text(
            r.headline.toUpperCase(),
            style: LitType.display(56, Ledger.text),
          ),
          const SizedBox(height: 4),
          Text(r.detail, style: LitType.body(15, Ledger.text2)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final newest = deps.engine.history(limit: 1);
    final last = newest.isEmpty ? null : historyRowOf(newest.first);
    final p = pending;
    final pv = p == null ? null : liveViewOf(p, nowMs: deps.nowMs());
    // F1: with rotation on and nothing paused, Today leads with the next
    // workout; anything the hero cannot show falls back to the old button.
    final hero = p != null
        ? null
        : widget.heroOverride ??
              (onStartPlan != null && deps.store != null
                  ? RotationHero.maybe(
                      deps: deps,
                      gym: gym,
                      onStartPlan: onStartPlan!,
                      onPickMuscles: onStart,
                      onChanged: onHistoryChanged,
                      historyEpoch: widget.historyEpoch,
                    )
                  : null);
    const side = SupremeShapes.gutter;
    _stats.ensure(
      widget.historyEpoch + widget.scrollEpoch,
      () => progressRunner(progressInputOf(deps)),
    );
    // Read once per build: readiness and the recency card share it.
    final status = deps.engine.muscleStatus(gymId: gym.id);
    return SupremeSurface(
      child: SafeArea(
        child: ListView(
          key: ValueKey('today-list-${widget.scrollEpoch}'),
          padding: const EdgeInsets.fromLTRB(side, 20, side, 20),
          children: [
            // Long gym names ellipsize inside the chip (at most 45% of the
            // row) so nothing overflows at large text.
            LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('GYM SUPREME', style: LedgerType.title()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: c.maxWidth * 0.45),
                    child: GymChip(
                      name: gym.name,
                      onTap: deps.engine.gyms().length > 1 ? onSwitchGym : null,
                      dark: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Stats tidy C (card b_dd409e3762a9 D2): the week in one line,
            // above the fold.
            ValueListenableBuilder<ProgressView?>(
              valueListenable: _stats.view,
              builder: (context, v, _) => HomeStatStrip(view: v),
            ),
            if (notificationsOff) ...[
              Container(
                key: const Key('today.notifications_off'),
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                decoration: BoxDecoration(
                  color: Lit.card2,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        // t5v: the alert uses Vibrator + ToneGenerator directly,
                        // not the channel; untested with notifications denied.
                        'Notifications are off, so the rest timer won\'t show '
                        'on the lock screen. You should still get the buzz '
                        'and tone.',
                        style: LitType.body(14, Lit.ink, FontWeight.w600),
                      ),
                    ),
                    if (onOpenNotificationSettings != null)
                      TextButton(
                        onPressed: onOpenNotificationSettings,
                        style: TextButton.styleFrom(
                          foregroundColor: Lit.ink,
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(
                          'Turn on',
                          style: LitType.body(15, Lit.ink, FontWeight.w800)
                              .copyWith(
                                decoration: TextDecoration.underline,
                                decorationColor: Lit.ink,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (recoveryError != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Lit.card2,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'A workout in progress could not be restored '
                  '(${_reason(recoveryError!)}). It is kept on the phone; '
                  'export from Diagnostics to keep a copy.',
                  style: LitType.body(14, Lit.ink, FontWeight.w600),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (p != null && pv != null) ...[
              ResumeCard(
                type: workoutTypeOf(p.typeId),
                lift: pv.lift,
                lifts: pv.lifts,
                set: pv.set,
                finishedUnsaved: p.finished,
                pausedWhen: _when(p.pausedAtMs ?? p.startedAtMs, deps.nowMs()),
                addNext: pv.open && pv.allDone,
                onResume: onResume,
                // A finished journal is saved by Resume, not thrown away.
                onDiscard: p.finished ? null : onDiscard,
              ),
              const SizedBox(height: 16),
            ],
            if (hero == null && p == null && last != null) _readiness(status),
            if (hero != null)
              hero
            else
              BigButton(
                label: 'LIGHT SOMETHING UP',
                colour: Ledger.text,
                ink: Ledger.card,
                height: 72,
                fontSize: 36,
                radius: 36,
                onTap: p == null ? onStart : null,
                semanticLabel: p == null
                    ? 'Pick muscles and start a session'
                    : 'Finish or resume the paused session first',
              ),
            const SizedBox(height: 12),
            // Health Supreme, below the start action; information only.
            if (widget.health case final health?)
              ListenableBuilder(
                listenable: health,
                builder: (context, _) => HealthRow(
                  brief: health.brief,
                  now: DateTime.fromMillisecondsSinceEpoch(deps.nowMs()),
                  onTap: () =>
                      unawaited(deps.openHealth?.call(healthTodayLink)),
                ),
              ),
            // How recently each muscle was trained (replaces the swiping
            // card, D2). Nothing for a new lifter.
            HomeRecencyCard(
              days: {
                for (final m in deps.catalog.muscles)
                  m.id: status[m.id]?.daysSince,
              },
              names: {for (final m in deps.catalog.muscles) m.id: m.name},
              noKit: {
                for (final e in status.entries)
                  if (e.value.uncoveredAtGym) e.key,
              },
              onOpenMuscle: widget.onOpenMuscle,
            ),
            if (last != null)
              _LastWorkoutCard(row: last, onTap: widget.onOpenHistory)
            else ...[
              const Align(
                alignment: Alignment.centerLeft,
                child: SupremeSpotArt(SupremeArt.gymMascot),
              ),
              const LedgerQuiet(
                'Nothing logged yet. Your first session shows up here when '
                'you finish it.',
              ),
              // 0.3 S1: no history to start from, so offer starting weights.
              LedgerButton(
                key: const Key('today.starting_weights'),
                onTap: () async {
                  await openStartingWeights(context, deps, gym.id);
                  onHistoryChanged?.call();
                },
                label: deps.engine.startingWeights().isEmpty
                    ? 'Set starting weights'
                    : 'Starting weights: '
                          '${deps.engine.startingWeights().length} set',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The verdict Today and Progress share, limited to what the hero can offer:
/// the rotation's order and the types this gym has lifts for.
Readiness _readinessAt(
  GymDeps deps,
  String gymId,
  Map<String, eng.MuscleStatus> status,
) {
  final st = deps.store;
  final upcoming = Features.rotation && st != null
      ? c2.loadRotation(st).upcoming
      : const <String>[];
  final gym = deps.engine.gyms().where((g) => g.id == gymId).firstOrNull;
  return readinessOf(
    status,
    upcoming: upcoming,
    plannable: gym == null
        ? null
        : {
            for (final id in const ['push', 'pull', 'legs', 'core'])
              if (_heroPlan(deps, gym, id) != null) id,
          },
  );
}

/// Today's "Last workout" card: the newest session in one line, a tap
/// opens the History tab.
class _LastWorkoutCard extends StatelessWidget {
  const _LastWorkoutCard({required this.row, this.onTap});
  final HistoryRowView row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final type = row.type;
    final label = (type?.label ?? 'Mixed').toUpperCase();
    return Semantics(
      button: onTap != null,
      onTap: onTap,
      label:
          'Last workout, $label, ${shortDate(row.startedAt)}, '
          '${row.gymName}. Opens history',
      excludeSemantics: true,
      child: LedgerCard(
        key: const Key('today.last_workout'),
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LedgerKicker('LAST WORKOUT'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (type != null) ...[
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: ledgerTypeColour(type),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(label, style: LedgerType.displayS()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${shortDate(row.startedAt)} · ${row.gymName}',
                    style: LedgerType.caption(),
                  ),
                  Text(
                    '${row.setCount} sets · ${row.durationS ~/ 60} min',
                    style: LedgerType.caption(),
                  ),
                ],
              ),
            ),
            const LaneIcon(LaneIcons.chevronRight, color: Ledger.text3),
          ],
        ),
      ),
    );
  }
}

/// Route name of a stored workout's page: the only pages a link may close.
const String _workoutRoute = 'workout';

/// History page size: the list grows by this many rows per "Load more" (B39).
const int _historyPage = 50;

/// The History tab: every finished workout, newest first, paged, with the
/// search entry. A row opens the workout; long-press deletes (with Undo).
class _HistoryTab extends StatefulWidget {
  const _HistoryTab({
    required this.deps,
    required this.historyEpoch,
    required this.onHistoryChanged,
  });
  final GymDeps deps;
  final int historyEpoch;
  final VoidCallback onHistoryChanged;

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab>
    with _StrainRepaint<_HistoryTab> {
  /// How many rows are shown; grows by [_historyPage] on Load more.
  int _limit = _historyPage;

  GymDeps get deps => widget.deps;
  @override
  GymDeps get _strainDeps => deps;
  VoidCallback get onHistoryChanged => widget.onHistoryChanged;

  @override
  Widget build(BuildContext context) {
    // One extra row tells whether anything lies beyond this page.
    final fetched = deps.engine.history(limit: _limit + 1);
    final hasMore = fetched.length > _limit;
    final rows = [
      for (final r in fetched.take(_limit))
        historyRowOf(r, strain: deps.strainOf(r.uuid)),
    ];
    final side = ledgerSide(context);
    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(side, 20, side, 20),
        children: [
          Row(
            children: [
              Expanded(child: Text('HISTORY', style: LedgerType.title())),
              if (rows.isNotEmpty && deps.store != null) ...[
                const SizedBox(width: 12),
                LedgerButton(
                  key: const Key('today.history_all'),
                  label: 'Search',
                  onTap: () => _openAllHistory(context),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (rows.isEmpty)
            const LedgerQuiet(
              'Nothing logged yet. Your first session shows up here when '
              'you finish it.',
            )
          else
            for (final r in rows)
              HistoryRowTile(
                row: r,
                // Opens the workout's lifts and sets (review P2). Needs the
                // store; without it the row stays read-only.
                onOpen: deps.store == null
                    ? null
                    : (uuid) => _openDetail(context, uuid),
                onDelete: deps.store == null
                    ? null
                    : (uuid) => _confirmDelete(context, uuid),
              ),
          if (hasMore)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Center(
                child: LedgerButton(
                  key: const Key('today.history_more'),
                  label: 'Load more',
                  onTap: () => setState(() => _limit += _historyPage),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Bumped on a change made from the search route, which does not rebuild
  /// with this tab (delete, then UNDO, left the row missing).
  final _searchEpoch = ValueNotifier<int>(0);

  @override
  void dispose() {
    _searchEpoch.dispose();
    super.dispose();
  }

  /// F19: the searchable, filterable, paged history.
  Future<void> _openAllHistory(BuildContext context) async {
    final changed = _searchEpoch;
    void onChanged() {
      onHistoryChanged();
      // A late UNDO can arrive after the tab is gone.
      if (mounted) changed.value++;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ListenableBuilder(
          listenable: changed,
          builder: (_, _) => HistorySearchScreen(
            nowMs: deps.nowMs(),
            gyms: [
              for (final g in deps.engine.gyms()) (id: g.id, name: g.name),
            ],
            fetch: (q, limit, offset) => [
              for (final r in deps.engine.historySearch(
                q,
                limit: limit,
                offset: offset,
              ))
                historyRowOf(r, strain: deps.strainOf(r.uuid)),
            ],
            onOpen: (uuid) async {
              final w = deps.store?.workout(uuid);
              if (w == null) return;
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  settings: const RouteSettings(name: _workoutRoute),
                  builder: (_) => WorkoutDetailFlow(
                    deps: deps,
                    uuid: uuid,
                    onChanged: onChanged,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    onHistoryChanged();
  }

  void _openDetail(BuildContext context, String uuid) {
    final w = deps.store!.workout(uuid);
    if (w == null) return;
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: _workoutRoute),
            builder: (_) => WorkoutDetailFlow(
              deps: deps,
              uuid: uuid,
              onChanged: onHistoryChanged,
            ),
          ),
        )
        .then((_) => onHistoryChanged());
  }

  /// Long-press a history row: confirm, delete, offer Undo.
  Future<void> _confirmDelete(BuildContext context, String uuid) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await askDeleteWorkout(context)) return;
    deleteWorkoutWithUndo(deps, messenger, uuid, onHistoryChanged);
  }
}

/// `_Today._when` equivalent for the Resume card.
String _when(int atMs, int nowMs) => whenLabel(atMs, nowMs);

/// "just now" / "today" / "yesterday" / a date, for the Resume card.
String whenLabel(int atMs, int nowMs) {
  final mins = (nowMs - atMs) ~/ 60000;
  if (mins < 60) return mins <= 1 ? 'just now' : '$mins minutes ago';
  final at = DateTime.fromMillisecondsSinceEpoch(atMs);
  final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
  // `at` and `now` are device-local fields; they are rebuilt as UTC dates only
  // so the subtraction is whole calendar days even across a 23 h or 25 h DST
  // day (B32).
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return 'on ${shortDate(at).split(' ').first}';
  return 'on ${shortDate(at)}';
}

/// The Progress tab over the engine: reads finished workouts once per open
/// (and after a profile or confirm change), never inside `build`.
/// What the Progress analysis reads, from the app's stores.
ProgressInput progressInputOf(GymDeps d) {
  final st = d.store;
  return ProgressInput(
    workouts: st == null ? const [] : st.workouts(),
    catalog: d.catalog,
    gymNames: {for (final g in d.engine.gyms()) g.id: g.name},
    profile: Profile.load(st),
    nowMs: d.nowMs(),
    tzOffsetMin: d.tzOffsetMin(),
    legacyBodyweightG: d.engine.settings().bodyweightG,
    confirmed: loadConfirmed(st),
    ignoredFlags: loadIgnored(st),
    repsLifts: Features.flex,
    // null = coach off: the lane check is not even run.
    coachTypes: !Features.coach
        ? null
        : Features.rotation && st != null
        ? c2.loadRotation(st).order.toSet()
        : const {'push', 'pull', 'legs'},
  );
}

/// F5: the lift page over the stores. Loads off the UI thread.
class LiftPageFlow extends StatefulWidget {
  const LiftPageFlow({super.key, required this.deps, required this.liftKey});
  final GymDeps deps;
  final String liftKey;
  @override
  State<LiftPageFlow> createState() => _LiftPageFlowState();
}

class _LiftPageFlowState extends State<LiftPageFlow> {
  LiftDetailView? _view;
  LiftTarget? _next;
  bool _failed = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final gen = ++_gen;
    try {
      final v = await liftDetailRunner(
        LiftDetailInput(progressInputOf(widget.deps), widget.liftKey),
      );
      if (!mounted || gen != _gen) return;
      LiftTarget? next;
      try {
        next = v == null ? null : _target(v);
      } on Object {
        // The page stands without a target.
      }
      setState(() {
        _view = v;
        _next = next;
        _failed = v == null;
      });
    } on Object {
      if (mounted && gen == _gen) setState(() => _failed = true);
    }
  }

  /// The next target at the gym the lift belongs to (a machine) or was last
  /// done at: the engine's own plan. Null when it has nothing to say.
  LiftTarget? _target(LiftDetailView v) {
    final d = widget.deps;
    final at = widget.liftKey.indexOf('@');
    final ex = at < 0 ? widget.liftKey : widget.liftKey.substring(0, at);
    final gymId = at < 0 ? v.lastGymId : widget.liftKey.substring(at + 1);
    final gym = d.engine.gyms().where((g) => g.id == gymId).firstOrNull;
    if (gym == null) return null;
    final last = d.engine.lastTime(gymId: gym.id, exerciseId: ex);
    return liftTargetOf(
      plan: d.engine.plannedAdd(gymId: gym.id, exerciseId: ex),
      last: last,
      nowMs: d.nowMs(),
      tzOffsetMin: d.tzOffsetMin(),
      hold: v.holds[last?.workoutUuid] ?? TypoHold.none,
      gymName: gym.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = _view;
    if (v == null) {
      return Scaffold(
        backgroundColor: Lit.ground,
        appBar: AppBar(backgroundColor: Lit.ground, elevation: 0),
        body: Center(
          child: _failed
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not load this lift',
                      key: const Key('lift.error'),
                      style: LitType.body(16, Lit.ink, FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      key: const Key('lift.retry'),
                      onPressed: () {
                        setState(() => _failed = false);
                        _load();
                      },
                      child: const Text('Retry'),
                    ),
                  ],
                )
              : const CircularProgressIndicator(color: Lit.ink),
        ),
      );
    }
    return LiftDetailScreen(
      view: v,
      target: _next,
      demo: exerciseDemoInfoById(widget.deps.catalog, widget.liftKey),
    );
  }
}

/// The Health Connect weight row of the profile screen; null without the flag.
WeightImportControl? _weightControlOf(GymDeps d) {
  final h = d.health;
  if (h == null) return null;
  return WeightImportControl(
    status: h.refreshWeight,
    setEnabled: h.setWeightImport,
    imported: h.weightsImported,
    importNow: () async {
      final p = await h.importWeights();
      if (p != null) d.persist?.call();
    },
  );
}

/// The profile screen (birth year, sex, bodyweight log), pushed. Opened from
/// Settings and from the Progress nudge; completes when he comes back.
Future<void> openProfileScreen(BuildContext context, GymDeps deps) async {
  final st = deps.store;
  if (st == null) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SettingsProfileScreen(
        initial: Profile.load(st),
        today: todayIso(deps.nowMs(), deps.tzOffsetMin()),
        onSave: (p) {
          try {
            p.save(st);
          } on Object {
            return false;
          }
          deps.persist?.call();
          return true;
        },
        weight: _weightControlOf(deps),
        loadFresh: () => Profile.load(st),
      ),
    ),
  );
}

class ProgressTab extends StatefulWidget {
  const ProgressTab({super.key, required this.deps, this.gymId, this.focus});
  final GymDeps deps;

  /// Shared with Home (its map opens Progress at a muscle); the tab makes its
  /// own when null.
  final MuscleFocus? focus;

  /// The gym the body map reads (days since, by muscle). Null: the first gym.
  final String? gymId;
  @override
  State<ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<ProgressTab> {
  ProgressView? _view;
  bool _failed = false;
  int _gen = 0;

  /// The coach's state and how many days of history there are (Features.coach).
  eng.CoachState _coach = eng.CoachState.empty;
  int _coachDay = 0;
  int _coachHistoryDays = 0;
  bool _coachOk = true;
  bool _coachBusy = false;

  /// A tap on the body map (or Home's) opens and scrolls to that muscle's
  /// group.
  final _ownFocus = MuscleFocus();
  MuscleFocus get _muscleFocus => widget.focus ?? _ownFocus;

  @override
  void initState() {
    super.initState();
    widget.deps.health?.weightsImported.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    widget.deps.health?.weightsImported.removeListener(_reload);
    _ownFocus.dispose();
    super.dispose();
  }

  /// The gym the muscle status is read for and that status; null when there
  /// is no gym to read.
  (String, Map<String, eng.MuscleStatus>)? get _muscleStatus {
    var gymId = widget.gymId;
    if (gymId == null) {
      final gyms = widget.deps.engine.gyms();
      if (gyms.isEmpty) return null;
      gymId = gyms.first.id;
    }
    return (gymId, widget.deps.engine.muscleStatus(gymId: gymId));
  }

  /// Reads the stored workouts here (the database lives on this isolate),
  /// then runs the analysis off the UI thread. A late result from an older
  /// reload is dropped.
  Future<void> _reload() async {
    final d = widget.deps;
    final gen = ++_gen;
    _readCoach();
    try {
      final input = progressInputOf(d);
      final v = await progressRunner(input);
      if (mounted && gen == _gen) {
        setState(() {
          _view = v;
          _failed = false;
        });
      }
    } on Object {
      if (mounted && gen == _gen) setState(() => _failed = true);
    }
  }

  void _say(String t) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(t)));

  void _readCoach() {
    final d = widget.deps;
    final st = d.store;
    if (!Features.coach || st == null) return;
    // The coach never gets in the way of Progress: a store that cannot be
    // read means no coach row, not a failed screen.
    try {
      final nowMs = d.nowMs();
      final tz = d.tzOffsetMin();
      _coachDay = eng.coachDay(nowMs, tz);
      final ws = st.workouts();
      _coach = eng
          .loadCoach(st)
          .pruned(workouts: ws, day: _coachDay, nowMs: nowMs);
      // The same read of the history as Today's chip, so the two agree on
      // when the coach starts.
      _coachHistoryDays = eng
          .coreHistory(
            workouts: ws,
            catalog: d.catalog,
            nowMs: nowMs,
            tzOffsetMin: tz,
          )
          .historyDays;
      _coachOk = true;
    } on Object {
      _coachOk = false;
    }
  }

  bool _coachSave(eng.CoachState next) {
    final st = widget.deps.store;
    if (st == null) return false;
    try {
      eng.saveCoach(st, next);
    } on Object {
      _say('Could not save that. Try again.');
      return false;
    }
    widget.deps.persist?.call();
    setState(() => _coach = next);
    return true;
  }

  /// The gym the coach's plans are built for (the body map's gym).
  eng.Gym? get _coachGym {
    final id = widget.gymId;
    final gyms = widget.deps.engine.gyms();
    if (gyms.isEmpty) return null;
    return (id == null ? null : widget.deps.engine.gym(id)) ?? gyms.first;
  }

  /// Under the insight headline: the lane suggestion, what it added, or why
  /// there is nothing yet. Null with the coach off or nothing to say.
  Widget? _coachRow(ProgressView v) {
    if (!Features.coach || widget.deps.store == null || !_coachOk) return null;
    if (_coachHistoryDays < eng.coachMinHistoryDays) {
      return CoachEmpty(
        days: _coachHistoryDays,
        needed: eng.coachMinHistoryDays,
      );
    }
    for (final e in _coach.accepted) {
      if (e.kind == eng.CoachKind.extraSet) {
        final lane = eng.workoutType(e.typeId)?.name ?? 'next';
        return CoachAdded(
          text: 'Extra set added to your next $lane day.',
          onUndo: () => _coachSave(_coach.undo(e.id, day: _coachDay)),
        );
      }
    }
    final s = v.coachLane;
    if (s == null || _coach.hiddenToday(s.id, _coachDay)) return null;
    return CoachSuggestionRow(
      title: s.title,
      why: s.why,
      evidenceLabel: s.evidence.label,
      values: s.evidence.values,
      usual: s.evidence.usual,
      onApply: () => _coachApply(s),
      onNotNow: () => _coachSave(_coach.dismiss(s.id, day: _coachDay)),
    );
  }

  Future<void> _coachApply(eng.CoachSuggestion s) async {
    final d = widget.deps;
    final gym = _coachGym;
    final typeId = s.typeId;
    if (gym == null || typeId == null) return;
    if (_coachBusy) return;
    final base = _heroPlan(d, gym, typeId);
    if (base == null) {
      _say('No lifts fit this gym for that day.');
      return;
    }
    // What Today would show: his other accepted edits are already in it.
    final withKept = _keptPlan(d, gym, base);
    final kept = withKept.placed.keys.toSet();
    final before = eng.applyCoachEdits(
      withKept.plan,
      [
        for (final e in _coach.accepted)
          if (e.id != s.id) e,
      ],
      build: (id) => _coachItemFor(d, gym.id, id),
      kept: kept,
    );
    final next = _coach.accept(s, nowMs: d.nowMs(), day: _coachDay);
    final after = eng.applyCoachEdits(
      before,
      [next.accepted.last],
      build: (id) => _coachItemFor(d, gym.id, id),
      kept: kept,
    );
    if (identical(after, before)) {
      _say('Nothing there to add a set to.');
      return;
    }
    if (!_coachSave(next)) return;
    _coachBusy = true;
    try {
      final diff = coachDiff(before, after);
      final name = eng.workoutType(typeId)?.name ?? '';
      final undo = await showCoachReview(
        context,
        kicker: 'PLAN EDIT · ${name.toUpperCase()} DAY',
        before: diff.before,
        beforeMinutes: diff.beforeMinutes,
        after: diff.after,
        afterMinutes: diff.afterMinutes,
        minutesDelta: diff.delta,
      );
      if (undo == true && mounted) {
        _coachSave(_coach.undo(s.id, day: _coachDay));
      }
    } finally {
      _coachBusy = false;
    }
  }

  void _confirm(IgnoredSet set) {
    final st = widget.deps.store;
    final c = set.confirmation;
    if (st == null || c == null) return;
    try {
      saveConfirmed(st, [
        for (final x in loadConfirmed(st))
          if (x.setId != c.setId) x,
        c,
      ]);
    } on Object {
      _say('Could not save that. Try again.');
      return;
    }
    widget.deps.persist?.call();
    _reload();
  }

  /// Keep the flagged set out of the numbers and drop its banner row.
  void _ignore(IgnoredSet set) {
    final st = widget.deps.store;
    final c = set.confirmation;
    if (st == null || c == null) return;
    try {
      saveIgnored(st, [
        for (final x in loadIgnored(st))
          if (x.setId != c.setId) x,
        c,
      ]);
    } on Object {
      _say('Could not save that. Try again.');
      return;
    }
    widget.deps.persist?.call();
    _reload();
  }

  /// Open the set's workout so a typo can be fixed there.
  Future<void> _editFlag(IgnoredSet set) async {
    final uuid = set.workoutUuid;
    if (uuid == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: _workoutRoute),
        builder: (_) => WorkoutDetailFlow(deps: widget.deps, uuid: uuid),
      ),
    );
    if (mounted) _reload();
  }

  /// F5: the full lift page (flag `liftpage`).
  Future<void> _openLiftPage(LiftCard c) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LiftPageFlow(deps: widget.deps, liftKey: c.key),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openProfile() async {
    await openProfileScreen(context, widget.deps);
    if (mounted) _reload();
  }

  /// The body map section (G4); null when there is no gym to read.
  Widget? _bodySection((String, Map<String, eng.MuscleStatus>)? read) {
    if (read == null) return null;
    final (gymId, status) = read;
    final d = widget.deps;
    // Colour = the workout type that owns the muscle by default (plan 4.2).
    WorkoutType? home(String m) {
      for (final t in eng.workoutTypes) {
        if (t.muscles.contains(m)) return workoutTypeOf(t.id);
      }
      return null;
    }

    return BodySection(
      muscles: bodyMusclesOf(d.catalog.muscles, status, lastTypeOf: home),
      // Nothing to judge before the first workout.
      verdict: (_view?.isEmpty ?? true) ? null : _readinessAt(d, gymId, status),
      collapseList: true,
      // Stats tidy (card b_dd409e3762a9 D3): recency colours, taps scroll.
      recency: true,
      noKit: {
        for (final e in status.entries)
          if (e.value.uncoveredAtGym) e.key,
      },
      onTapMuscle: _muscleFocus.focus,
      // The consistency section has the streak when the dashboard is on.
      showStreak: !Features.liftPage,
      // One streak rule, shared with the Progress consistency section.
      weeklyStreak: bodyStreakOf(
        d.store?.workouts() ?? const [],
        nowMs: d.nowMs(),
        tzOffsetMin: d.tzOffsetMin(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _lifts(context);

  Widget _lifts(BuildContext context) {
    final v = _view;
    if (v == null && _failed) {
      return Scaffold(
        backgroundColor: Lit.ground,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PROGRESS', style: LitType.display(44)),
                const SizedBox(height: 12),
                Text(
                  'Could not load progress',
                  key: const Key('progress.error'),
                  style: LitType.body(16, Lit.ink, FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your workouts are safe. Try again.',
                  style: LitType.body(14, Lit.inkSecondary),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton(
                      key: const Key('progress.retry'),
                      // Theme minimumSize is infinite-width: unsafe in a Row.
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(64, 56),
                      ),
                      onPressed: () {
                        setState(() => _failed = false);
                        _reload();
                      },
                      child: const Text('Retry'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      key: const Key('progress.profile'),
                      onPressed: _openProfile,
                      child: const Text('Profile'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (v == null) {
      return const Scaffold(
        backgroundColor: Lit.ground,
        body: Center(child: CircularProgressIndicator(color: Lit.ink)),
      );
    }
    final read = _muscleStatus;
    return ProgressScreen(
      bodySection: _bodySection(read),
      // No gym to read: no recency on the rows (not "never trained").
      muscleDays: read == null
          ? const {}
          : {
              for (final m in widget.deps.catalog.muscles)
                m.id: read.$2[m.id]?.daysSince,
            },
      noKit: {
        for (final e
            in read?.$2.entries ?? <MapEntry<String, eng.MuscleStatus>>[])
          if (e.value.uncoveredAtGym) e.key,
      },
      focus: _muscleFocus,
      coachRow: _coachRow(v),
      view: v,
      onOpenProfile: _openProfile,
      showDashboard: Features.liftPage,
      onOpenLift: (c) => Features.liftPage
          ? _openLiftPage(c)
          : showLiftSheet(
              context,
              card: c,
              onConfirm: (s) {
                Navigator.of(context).pop();
                _confirm(s);
              },
            ),
      // The lift page has no left-out list: all of them are reviewed here.
      onReviewLeftOut: !Features.liftPage
          ? null
          : () => showLeftOutSheet(
              context,
              cards: v.cards,
              onConfirm: (s) {
                Navigator.of(context).pop();
                _confirm(s);
              },
            ),
      onConfirm: _confirm,
      onEditFlag: _editFlag,
      onIgnoreFlag: _ignore,
    );
  }
}

/// Today's rotation hero (F1). [maybe] is null (so Today keeps its button)
/// when the flag is off, the rotation is empty, or the type has no lifts here.
class RotationHero extends StatefulWidget {
  const RotationHero._({
    required this.deps,
    required this.gym,
    required this.onStartPlan,
    required this.onPickMuscles,
    this.onChanged,
    this.historyEpoch = 0,
  });
  final int historyEpoch;
  final GymDeps deps;
  final eng.Gym gym;
  final Future<void> Function(eng.SessionPlan plan) onStartPlan;
  final VoidCallback onPickMuscles;
  final VoidCallback? onChanged;

  static Widget? maybe({
    required GymDeps deps,
    required eng.Gym gym,
    required Future<void> Function(eng.SessionPlan plan) onStartPlan,
    required VoidCallback onPickMuscles,
    VoidCallback? onChanged,
    int historyEpoch = 0,
  }) {
    final st = deps.store;
    if (!Features.rotation || st == null) return null;
    final id = c2.loadRotation(st).nextId;
    // No lifts for the next type at this gym: the old Today, chip included.
    if (id == null || _heroPlan(deps, gym, id) == null) return null;
    return RotationHero._(
      deps: deps,
      gym: gym,
      onStartPlan: onStartPlan,
      onPickMuscles: onPickMuscles,
      onChanged: onChanged,
      historyEpoch: historyEpoch,
    );
  }

  @override
  State<RotationHero> createState() => _RotationHeroState();
}

/// The plan the picker would build for [typeId]'s muscles (same minutes rule
/// and seed), or null when the type has no muscles or nothing fits the gym.
eng.SessionPlan? _heroPlan(
  GymDeps deps,
  eng.Gym gym,
  String typeId, {
  int? minutes,
}) {
  final t = eng.workoutType(typeId);
  if (t == null || t.muscles.isEmpty) return null;
  final e = deps.engine;
  final plan = e.suggest(
    gymId: gym.id,
    muscleIds: t.muscles,
    typeId: t.id,
    minutes: minutes ?? _nearestBudget(e.settings().defaultMinutes),
    seed: e.counters().sessionsTotal + 1,
  );
  return plan.items.isEmpty ? null : plan;
}

/// [plan] with the lifts he keeps in it (Features.flex); as it is without.
eng.KeptPlan _keptPlan(GymDeps deps, eng.Gym gym, eng.SessionPlan plan) {
  final st = deps.store;
  if (!Features.flex || st == null) {
    return eng.KeptPlan(plan, const {}, const []);
  }
  return eng.planWithKept(
    plan,
    eng.keptFor(
      eng.loadKeptLifts(st),
      plan.typeId,
      eng.coachDay(deps.nowMs(), deps.tzOffsetMin()),
    ),
    catalog: deps.catalog,
    kit: gym.equipmentIds,
    build: (k) => deps.engine
        .plannedAdd(
          gymId: gym.id,
          exerciseId: k.exerciseId,
          muscles: plan.muscles,
          sets: k.sets,
          openReps: true,
        )
        ?.item,
  );
}

/// Opens a planned lift's stats before the workout starts (Today and the
/// muscle picker); null with the flag off or no history to read. Read only:
/// no session exists and none is made.
ValueChanged<String>? _plannedStats(
  BuildContext context,
  GymDeps deps,
  String gymId,
) {
  final store = deps.store;
  if (!Features.restStats || store == null) return null;
  return (exerciseId) {
    final ex = deps.catalog.exercise(exerciseId);
    if (ex == null) return;
    final now = deps.nowMs();
    final tz = deps.tzOffsetMin();
    eng.RestStats? stats;
    try {
      stats = LiftHistory.read(store).stats(
        exerciseId,
        // Nothing done yet: today is an empty session at this gym.
        today: eng.WorkoutRecord(
          uuid: '',
          gymId: gymId,
          startedAtMs: now,
          tzOffsetMin: tz,
          endedAtMs: now,
          sets: const [],
        ),
        catalog: deps.catalog,
      );
    } on Object {
      // Stats are extra: the sheet says they could not be read.
    }
    unawaited(
      showLiftStatsSheet(
        context,
        repsBest: Features.flex,
        nowMs: deps.nowMs,
        tzOffsetMin: tz,
        view: () => (name: ex.name, unit: unitOfKind(ex.load), stats: stats),
      ),
    );
  };
}

/// The plan item for a coach finisher lift at [gymId]; null for a lift the
/// engine cannot plan (a timed one) or one this gym's kit cannot do (an
/// accepted finisher follows him to another gym only if the lift fits there).
eng.PlannedItem? _coachItemFor(GymDeps deps, String gymId, String exerciseId) {
  final gym = deps.engine.gym(gymId);
  final ex = deps.catalog.exercise(exerciseId);
  if (gym == null || ex == null || !ex.availableWith(gym.equipmentIds)) {
    return null;
  }
  return deps.engine.plannedAdd(gymId: gymId, exerciseId: exerciseId)?.item;
}

/// The coach's read when Today was last built: what he accepted and skipped
/// (already expired against the history), and how much core he has done.
class _CoachCtx {
  const _CoachCtx({
    required this.state,
    required this.core,
    required this.day,
    required this.nowMs,
  });
  final eng.CoachState state;
  final eng.CoreHistory core;
  final int day;
  final int nowMs;
}

/// A coach edit that is in a cached plan: the lift it went on and how many
/// sets that lift had once it was added.
class _CoachApplied {
  const _CoachApplied(this.edit, this.exerciseId, this.sets);
  final eng.CoachEdit edit;
  final String exerciseId;
  final int sets;

  /// Still in [plan] as it was added.
  bool inPlan(eng.SessionPlan plan) => plan.items.any(
    (i) =>
        i.exerciseId == exerciseId &&
        (edit.kind == eng.CoachKind.coreFinisher || i.sets.length == sets),
  );
}

class _RotationHeroState extends State<RotationHero> {
  /// "Do X instead": shown for [_forNext]; resets when the pointer moves.
  String? _override;
  String? _forNext;

  /// F9: the budget he picked on the chips. Kept only while Today is up (not
  /// stored): a new day or a restart goes back to his default.
  int? _minutes;

  /// Shape mode: swap / remove / add on the lifts.
  bool _editing = false;

  /// The plans built, per type, for the current [_baseKey]. A new budget, gym
  /// (or its kit), finished/edited workout or starting weight clears them;
  /// switching type keeps each type's edits. Edits replace the entry through
  /// the pure plan functions. START passes [_plan].
  String? _baseKey;
  String? _planKey;
  final Map<String, eng.SessionPlan?> _plans = {};
  final Map<String, List<String>> _baseIds = {};
  final ValueNotifier<int> _sheetTick = ValueNotifier<int>(0);

  @override
  void dispose() {
    _sheetTick.dispose();
    super.dispose();
  }

  /// The coach's read of the history for the current [_baseKey] (null with
  /// the coach off), and its finisher proposal per type.
  _CoachCtx? _coachCtx;
  final Map<String, eng.CoachSuggestion?> _coachSuggestions = {};

  eng.SessionPlan? get _plan => _plans[_planKey];

  eng.GymApi get _engine => widget.deps.engine;

  @override
  void didUpdateWidget(RotationHero old) {
    super.didUpdateWidget(old);
    if (old.historyEpoch != widget.historyEpoch) _baseKey = null;
  }

  /// Everything a plan depends on besides the type: budget, gym, finished
  /// workouts and his starting weights (setting them after the first-run pill
  /// must rebuild, or START would hand out cold-start sets).
  String _baseKeyNow(int minutes) {
    final w = _engine.startingWeights().entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final fp = [for (final e in w) '${e.key}=${e.value}'].join(',');
    final kit = [
      for (final e in widget.gym.kit.entries)
        '${e.key}:${e.value.weightsG.join('/')}',
    ]..sort();
    // Not the coach's answers: those change the plans in place (see
    // [_coachKeyNow]), so his own removed / swapped / added lifts survive them.
    // A "just today" lift goes at midnight.
    final day = Features.flex ? '$_today|' : '';
    return '$day$minutes|${widget.gym.id}|${kit.join(',')}|'
        '${_engine.counters().sessionsTotal}|$fp';
  }

  /// The coach's side of the plans: the local day (skips and expiry turn over
  /// at midnight) and what is stored (an answer here or on Progress).
  String _coachKeyNow() => Features.coach
      ? '${eng.coachDay(widget.deps.nowMs(), widget.deps.tzOffsetMin())}|'
            '${widget.deps.store?.setting(eng.coachSettingKey)}'
      : '';

  _CoachCtx? _readCoach() {
    final st = widget.deps.store;
    if (!Features.coach || st == null) return null;
    // The coach never gets in the way of Today: a store that cannot be read
    // means no coach, not a broken card.
    try {
      final nowMs = widget.deps.nowMs();
      final tz = widget.deps.tzOffsetMin();
      final day = eng.coachDay(nowMs, tz);
      final ws = st.workouts();
      return _CoachCtx(
        state: eng.loadCoach(st).pruned(workouts: ws, day: day, nowMs: nowMs),
        core: eng.coreHistory(
          workouts: ws,
          catalog: widget.deps.catalog,
          nowMs: nowMs,
          tzOffsetMin: tz,
        ),
        day: day,
        nowMs: nowMs,
      );
    } on Object {
      return null;
    }
  }

  eng.PlannedItem? _coachItem(String exerciseId) =>
      _coachItemFor(widget.deps, widget.gym.id, exerciseId);

  eng.SessionPlan? _planFor(String typeId) {
    final minutes =
        _minutes ?? _nearestBudget(_engine.settings().defaultMinutes);
    final base = _baseKeyNow(minutes);
    if (base != _baseKey) {
      _baseKey = base;
      _plans.clear();
      _baseIds.clear();
      _coachSuggestions.clear();
      _coachApplied.clear();
      _coachCtx = _readCoach();
      _coachKeySeen = _coachKeyNow();
    } else if (_coachKeyNow() != _coachKeySeen) {
      // Only his coach answers changed: re-read them and change the plans
      // already built in place, so his own edits to them stay.
      _coachKeySeen = _coachKeyNow();
      _coachSuggestions.clear();
      _coachCtx = _readCoach();
      for (final id in _plans.keys.toList()) {
        final p = _plans[id];
        if (p != null) _plans[id] = _withCoach(id, p);
      }
    }
    _planKey = typeId;
    return _plans.putIfAbsent(typeId, () {
      final p = _heroPlan(widget.deps, widget.gym, typeId, minutes: minutes);
      if (p == null) return null;
      _baseIds[typeId] = [for (final i in p.items) i.exerciseId];
      final kept = _keptPlan(widget.deps, widget.gym, p);
      final withCoach = _withCoach(typeId, kept.plan);
      final st = widget.deps.store;
      final baseFp = _shapeFingerprint(typeId);
      var plan = withCoach;
      if (Features.flex && st != null && baseFp != null) {
        final shape = eng.loadTodayShape(
          st,
          today: _today,
          gymId: widget.gym.id,
          typeId: typeId,
          minutes: minutes,
          baseIds: baseFp,
        );
        if (shape != null) {
          final shaped = eng.applyTodayShape(
            plan,
            shape,
            build: (id, sets, openReps) {
              if (widget.deps.catalog.isHidden(id)) return null;
              return _engine
                  .plannedAdd(
                    gymId: widget.gym.id,
                    exerciseId: id,
                    muscles: plan.muscles,
                    sets: sets,
                    openReps: openReps,
                  )
                  ?.item;
            },
          );
          if (shaped != null) plan = shaped;
        }
      }
      return plan;
    });
  }

  /// The edits actually in the cached plan of each type, with the lift each
  /// went on.
  final Map<String, List<_CoachApplied>> _coachApplied = {};
  String? _coachKeySeen;

  /// Guards the review sheet: a second tap while one is open does nothing.
  bool _coachBusy = false;

  /// [plan] with exactly what he has accepted: edits taken back since are
  /// removed from it, new ones added, the rest left alone. Only what he
  /// accepted is applied, only to the plan it belongs to, and only if it can
  /// be (a lift this gym's kit lacks is skipped, and not claimed as added).
  eng.SessionPlan _withCoach(String typeId, eng.SessionPlan plan) {
    final want = _coachCtx?.state.accepted ?? const <eng.CoachEdit>[];
    final had = _coachApplied[typeId] ?? const <_CoachApplied>[];
    bool same(eng.CoachEdit a, eng.CoachEdit b) =>
        a.id == b.id && a.atMs == b.atMs;
    var p = plan;
    final now = <_CoachApplied>[];
    for (final a in had) {
      if (want.any((w) => same(w, a.edit))) {
        now.add(a);
        continue;
      }
      // Taken back: only if that lift is still there as it was added (he may
      // have removed or swapped it himself).
      if (!a.inPlan(p)) continue;
      p = a.edit.kind == eng.CoachKind.coreFinisher
          ? eng.planWithout(p, a.exerciseId)
          : eng.planWithoutExtraSet(p, exerciseId: a.exerciseId);
    }
    for (final e in want) {
      if (had.any((h) => same(h.edit, e))) continue;
      final q = eng.applyCoachEdits(
        p,
        [e],
        build: _coachItem,
        kept: _keptIds(typeId),
      );
      if (identical(q, p)) continue;
      final String? lift;
      if (e.kind == eng.CoachKind.coreFinisher) {
        lift = e.exerciseId;
      } else {
        lift = [
          for (var i = 0; i < p.items.length; i++)
            if (q.items[i].sets.length != p.items[i].sets.length)
              p.items[i].exerciseId,
        ].firstOrNull;
      }
      p = q;
      if (lift == null) continue;
      now.add(
        _CoachApplied(
          e,
          lift,
          p.items.firstWhere((i) => i.exerciseId == lift).sets.length,
        ),
      );
    }
    _coachApplied[typeId] = now;
    return p;
  }

  void _coachSay(String t) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(t)));

  /// What sits under the plan: what the coach added (with Undo), else one
  /// proposal, else nothing. At most one chip a day.
  Widget? _coachWidget(eng.SessionPlan plan, String typeName) {
    final ctx = _coachCtx;
    if (ctx == null) return null;
    // Only what is really in this plan, as it was added, is claimed (not a
    // lift he removed or swapped himself since).
    final mine = [
      for (final a in _coachApplied[plan.typeId] ?? const <_CoachApplied>[])
        if (a.inPlan(plan)) a.edit,
    ];
    if (mine.isNotEmpty) {
      final e = mine.first;
      return CoachAdded(
        text: e.kind == eng.CoachKind.coreFinisher
            ? 'Added to your next session: core finisher at the end.'
            : 'Added to your next session: one extra set.',
        onUndo: () => _coachUndo(e.id),
      );
    }
    if (ctx.state.chipSpentToday(ctx.day)) return null;
    // Accepted for this kind of day but not applicable at this gym: say
    // nothing and propose nothing on top of it.
    if (ctx.state.accepted.any(
      (e) =>
          e.kind == eng.CoachKind.coreFinisher ||
          (e.kind == eng.CoachKind.extraSet && e.typeId == plan.typeId),
    )) {
      return null;
    }
    final sug = _coachSuggestions.putIfAbsent(
      _planKey ?? '',
      () => eng.coreFinisherSuggestion(
        plan: plan,
        history: ctx.core,
        catalog: widget.deps.catalog,
        kit: widget.gym.equipmentIds,
        build: _coachItem,
      ),
    );
    if (sug == null || ctx.state.hiddenToday(sug.id, ctx.day)) return null;
    return CoachChip(
      title: sug.title,
      why: sug.why,
      onAccept: () => _coachAccept(sug, plan, typeName),
      onSkip: () => _coachSkip(sug),
    );
  }

  bool _coachSave(eng.CoachState next) {
    final st = widget.deps.store;
    if (st == null) return false;
    try {
      eng.saveCoach(st, next);
    } on Object {
      _coachSay('Could not save that. Try again.');
      return false;
    }
    widget.deps.persist?.call();
    return true;
  }

  Future<void> _coachAccept(
    eng.CoachSuggestion s,
    eng.SessionPlan before,
    String typeName,
  ) async {
    final ctx = _coachCtx;
    if (ctx == null || _coachBusy) return;
    final next = ctx.state.accept(s, nowMs: ctx.nowMs, day: ctx.day);
    final after = eng.applyCoachEdits(
      before,
      [next.accepted.last],
      build: _coachItem,
      kept: _keptIds(before.typeId),
    );
    // Nothing would change (the lift is already in the plan): say nothing was
    // added rather than showing an empty review.
    if (identical(after, before)) {
      _coachSay('That is already in the plan.');
      return;
    }
    if (!_coachSave(next)) return;
    _coachBusy = true;
    setState(() {});
    try {
      final d = coachDiff(before, after);
      final undo = await showCoachReview(
        context,
        kicker: 'PLAN EDIT · ${typeName.toUpperCase()} DAY',
        before: d.before,
        beforeMinutes: d.beforeMinutes,
        after: d.after,
        afterMinutes: d.afterMinutes,
        minutesDelta: d.delta,
      );
      if (undo == true && mounted) await _coachUndo(s.id);
    } finally {
      _coachBusy = false;
    }
  }

  Future<void> _coachUndo(String id) async {
    final ctx = _coachCtx;
    if (ctx == null) return;
    if (!_coachSave(ctx.state.undo(id, day: ctx.day))) return;
    if (mounted) setState(() {});
  }

  void _coachSkip(eng.CoachSuggestion s) {
    final ctx = _coachCtx;
    if (ctx == null) return;
    if (!_coachSave(ctx.state.dismiss(s.id, day: ctx.day))) return;
    setState(() {});
  }

  Future<eng.PlanCandidate?> _pick(
    String title,
    List<eng.PlanCandidate> opts,
  ) => showModalBottomSheet<eng.PlanCandidate>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final muscleNames = {
        for (final m in widget.deps.catalog.muscles) m.id: m.name,
      };
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.75,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(title, style: LitType.display(26)),
              ),
              if (opts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Nothing else here fits.'),
                ),
              for (final o in opts) ...[
                const Divider(height: 1),
                ListTile(
                  key: Key('plan.pick.${o.exerciseId}'),
                  minTileHeight: 56,
                  title: Text(o.name),
                  subtitle: Text(
                    [
                      o.primary.map((m) => muscleNames[m] ?? m).join(', '),
                      o.equipment,
                      o.lastLine == null ? 'New' : 'Last ${o.lastLine}',
                    ].join(' · '),
                  ),
                  onTap: () => Navigator.of(ctx).pop(o),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );

  Future<void> _swap(String exerciseId, String name) async {
    final plan = _plan;
    if (plan == null) return;
    final picked = await _pick(
      'SWAP ${name.toUpperCase()}',
      _engine.planSwapOptions(plan: plan, exerciseId: exerciseId),
    );
    final now = _plan;
    if (picked == null || !mounted || now == null) return;
    if (now.typeId != plan.typeId) return;
    final add = _engine.plannedAdd(
      gymId: widget.gym.id,
      exerciseId: picked.exerciseId,
      muscles: now.muscles,
    );
    if (add == null) return;
    setState(
      () => _plans[_planKey!] = eng.planWithSwap(now, exerciseId, add.item),
    );
  }

  // ---- his own setup (Features.flex) ---------------------------------------

  bool _busy = false;

  /// One sheet or screen at a time: a second quick tap would stack another.
  Future<void> _once(Future<void> Function() run) async {
    if (_busy) return;
    _busy = true;
    try {
      await run();
    } finally {
      _busy = false;
    }
  }

  int get _today =>
      eng.coachDay(widget.deps.nowMs(), widget.deps.tzOffsetMin());

  /// The lifts he keeps in a plan of [typeId], by exercise id.
  Map<String, eng.KeptLift> _kept(String? typeId) {
    final st = widget.deps.store;
    if (!Features.flex || st == null) return const {};
    return {
      for (final k in eng.keptFor(eng.loadKeptLifts(st), typeId, _today))
        if (!widget.deps.catalog.isHidden(k.exerciseId)) k.exerciseId: k,
    };
  }

  Set<String> _keptIds(String? typeId) => _kept(typeId).keys.toSet();

  Map<String, String> _keptTags(eng.SessionPlan plan) {
    final kept = _kept(plan.typeId);
    return {
      for (final i in plan.items)
        if (kept[i.exerciseId] case final k?) i.exerciseId: keptTag(k),
    };
  }

  String? _keptNote(String typeId) {
    final kit = widget.gym.equipmentIds;
    final out = [
      for (final k in _kept(typeId).values)
        if (widget.deps.catalog.exercise(k.exerciseId) case final e?
            when !e.availableWith(kit) && !k.gymIds.contains(widget.gym.id))
          e.name,
    ];
    return out.isEmpty
        ? null
        : 'Left out: ${out.join(', ')}. The equipment is not ticked at '
              'this gym.';
  }

  /// Writes to the store; false (and said so) when it could not.
  bool _flexSave(void Function(eng.HistoryStore st) write) {
    try {
      write(widget.deps.store!);
    } on Object {
      _coachSay('Could not save that. Try again.');
      return false;
    }
    widget.deps.persist?.call();
    return true;
  }

  /// Plans of the other types are built again; the shown one keeps his edits.
  void _forgetOthers() {
    _plans.removeWhere((k, _) => k != _planKey);
    _coachApplied.removeWhere((k, _) => k != _planKey);
  }

  /// Fresh fingerprint for today's shape matching: base suggested lifts +
  /// currently active kept lifts + current gym kit + active coach edits.
  List<String>? _shapeFingerprint(String typeId) {
    final base = _baseIds[typeId];
    if (base == null) return null;
    final kept = _kept(typeId).values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final kit = widget.gym.equipmentIds.toList()..sort();
    return [
      ...base,
      '|kept',
      for (final k in kept) '${k.id}:${k.sets}:${k.atStart}',
      '|kit',
      ...kit,
      '|coach',
      for (final a in _coachApplied[typeId] ?? const <_CoachApplied>[])
        '${a.edit.id}:${a.exerciseId}:${a.sets}',
    ];
  }

  void _persistTodayShape(eng.SessionPlan plan) {
    final st = widget.deps.store;
    final typeId = plan.typeId;
    final baseFp = typeId == null ? null : _shapeFingerprint(typeId);
    if (!Features.flex || st == null || typeId == null || baseFp == null) {
      return;
    }
    final minutes =
        _minutes ?? _nearestBudget(_engine.settings().defaultMinutes);
    _flexSave(
      (s) => eng.saveTodayShape(
        s,
        eng.TodayPlanShape(
          day: _today,
          gymId: widget.gym.id,
          typeId: typeId,
          minutes: minutes,
          baseIds: baseFp,
          items: [
            for (final i in plan.items)
              (
                exerciseId: i.exerciseId,
                sets: i.sets.length,
                openReps: i.openReps,
              ),
          ],
        ),
      ),
    );
  }

  /// Opens the one unified "EDIT EXERCISES" sheet for Today's planned day.
  Future<void> _openEditExercises(String typeName) async {
    final plan = _plan;
    if (plan == null) return;
    final accent = supremeAccent(workoutTypeOf(plan.typeId));
    final stats = _plannedStats(context, widget.deps, widget.gym.id);
    await showExercisesSheet(
      context,
      listenable: _sheetTick,
      view: () {
        final cur = _plan;
        if (cur == null) return null;
        final tags = _keptTags(cur);
        final v = planViewOf(cur, muscleNames: const []);
        return ExercisesSheetView(
          accent: accent,
          subtitle:
              '${v.items.length} ${v.items.length == 1 ? 'lift' : 'lifts'} '
              '\u00b7 ${v.minutes} min \u00b7 ${widget.gym.name}',
          footerNote:
              'Changes apply to this workout \u00b7 Pin additions for future '
              'days inside Add',
          items: [
            for (final item in v.items)
              ExercisesSheetItem(
                exerciseId: item.exerciseId,
                name: item.name,
                prescription: prescription(item),
                tag: tags[item.exerciseId],
                canReorder: v.items.length > 1,
                canSwap: true,
                canRemove: v.items.length > 1,
                canStats: stats != null && item.unit != LoadUnit.timed,
              ),
          ],
        );
      },
      onReorder: (from, to) {
        final now = _plan;
        if (now == null) return;
        final next = eng.planWithReorder(now, from, to);
        if (identical(next, now)) return;
        setState(() => _plans[_planKey!] = next);
        _persistTodayShape(next);
        _sheetTick.value++;
      },
      onMoveItem: (id, delta) {
        final now = _plan;
        if (now == null) return;
        final i = now.items.indexWhere((x) => x.exerciseId == id);
        final to = i + delta;
        if (i < 0 || to < 0 || to >= now.items.length) return;
        final next = eng.planWithReorder(now, i, to);
        if (identical(next, now)) return;
        setState(() => _plans[_planKey!] = next);
        _persistTodayShape(next);
        _sheetTick.value++;
      },
      onSwap: (id) => _swapRich(id),
      onRemove: (id) async {
        final before = _plan;
        await _remove(id);
        if (!mounted) return;
        final after = _plan;
        if (after != null && !identical(after, before)) {
          _persistTodayShape(after);
        }
        _sheetTick.value++;
      },
      onAdd: () async {
        await _addAny(typeName, disableInPlan: true);
        if (mounted) _sheetTick.value++;
      },
      onStats: stats == null ? null : (id) async => stats(id),
    );
  }

  /// Rich SwapSheet (demos, muscle coverage, weight basis) used on Today too.
  Future<void> _swapRich(String exerciseId) async {
    final plan = _plan;
    if (plan == null) return;
    final index = plan.items.indexWhere((i) => i.exerciseId == exerciseId);
    if (index < 0) return;
    final picked = await showSwapSheet(
      context,
      swapViewForPlan(
        engine: _engine,
        catalog: widget.deps.catalog,
        plan: plan,
        index: index,
        guard: TypoGuard(
          store: widget.deps.store,
          catalog: widget.deps.catalog,
          nowMs: widget.deps.nowMs(),
        ),
        nowMs: widget.deps.nowMs(),
        tzOffsetMin: widget.deps.tzOffsetMin(),
      ),
    );
    final now = _plan;
    if (picked == null || !mounted || now == null) return;
    if (now.typeId != plan.typeId) return;
    final next = eng.planWithSwap(now, exerciseId, picked.item);
    setState(() => _plans[_planKey!] = next);
    _persistTodayShape(next);
    if (mounted) _sheetTick.value++;
  }

  Future<void> _addAny(String typeName, {bool disableInPlan = false}) async {
    final plan = _plan;
    final st = widget.deps.store;
    if (plan == null || st == null) return;
    final catalog = widget.deps.catalog;
    Set<String> usable() => {
      for (final e in catalog.exercises)
        if (!catalog.isHidden(e.id)) e.id,
    };
    Set<String> plannable() => {for (final e in catalog.plannable) e.id};
    final before = plannable(), listed = usable();
    final pick = await openAddExercise(
      context,
      engine: _engine,
      store: st,
      catalog: widget.deps.catalog,
      gymId: widget.gym.id,
      muscles: plan.muscles,
      place: AddPlace.plan,
      typeName: typeName,
      allowKeep: true,
      disableInPlan: disableInPlan,
      inPlan: {for (final i in plan.items) i.exerciseId},
      onSaved: widget.deps.persist,
    );
    if (!mounted) return;
    _ownChanged(
      gone: before.difference(plannable()),
      changed: !setEquals(before, plannable()) || !setEquals(listed, usable()),
    );
    // Null when what he took away was the whole plan: it is built again, with
    // this lift in it.
    final now = _plan;
    if (pick == null || now != null && now.typeId != plan.typeId) return;
    final add = _engine.plannedAdd(
      gymId: widget.gym.id,
      exerciseId: pick.exerciseId,
      muscles: plan.muscles,
      sets: pick.sets,
      openReps: true,
    );
    if (add == null) return;
    final saved = _flexSave(
      (st) => eng.keepLift(
        st,
        eng.KeptLift(
          exerciseId: pick.exerciseId,
          scope: pick.scope,
          typeId: pick.scope == eng.KeptScope.all ? null : plan.typeId,
          day: pick.scope == eng.KeptScope.today ? _today : null,
          atStart: pick.atStart,
          sets: pick.sets,
          gymIds: {widget.gym.id},
        ),
        today: _today,
      ),
    );
    if (!saved) return;
    eng.SessionPlan? updated;
    setState(() {
      if (now != null) {
        updated = eng.planWithPlaced(now, add.item, atStart: pick.atStart);
        _plans[_planKey!] = updated;
      }
      _forgetOthers();
    });
    if (updated != null) _persistTodayShape(updated!);
  }

  /// He switched planning on or off for an own exercise, or took it off the
  /// list: plans not shown are built again; the shown one keeps his edits and
  /// loses only what he took away.
  void _ownChanged({required Set<String> gone, required bool changed}) {
    if (!changed) return;
    final catalog = widget.deps.catalog;
    final kept = _keptIds(_plan?.typeId);
    setState(() {
      _forgetOthers();
      final plan = _plan;
      if (plan == null) return;
      final out = [
        for (final i in plan.items)
          if (catalog.isHidden(i.exerciseId) ||
              gone.contains(i.exerciseId) && !kept.contains(i.exerciseId))
            i.exerciseId,
      ];
      if (out.isEmpty) return;
      if (out.length == plan.items.length) {
        // Nothing of it is left: build it again.
        _plans.remove(_planKey);
        _coachApplied.remove(_planKey);
        return;
      }
      _plans[_planKey!] = out.fold<eng.SessionPlan>(plan, eng.planWithout);
    });
  }

  Future<void> _remove(String exerciseId) async {
    final plan = _plan;
    if (plan == null) return;
    final k = _kept(plan.typeId)[exerciseId];
    if (k != null) {
      // Below "just today" there can be a wider choice that would bring it
      // back: ask about that one.
      final wider = eng.widestKept(
        eng.loadKeptLifts(widget.deps.store!),
        exerciseId,
        plan.typeId,
      );
      var stop = wider == null;
      if (wider != null) {
        final how = await askKeptRemoval(
          context,
          name: widget.deps.catalog.exercise(exerciseId)?.name ?? '',
          tag: keptTag(wider),
        );
        if (how == null || !mounted) return;
        stop = how == KeptRemoval.stop;
      }
      final saved = _flexSave(
        (st) => stop
            ? eng.stopKeepingIn(st, exerciseId, plan.typeId, today: _today)
            : k.scope == eng.KeptScope.today
            ? eng.stopKeeping(st, k.id)
            : null,
      );
      if (!saved) return;
    }
    final now = _plan;
    if (now == null || now.typeId != plan.typeId) return;
    setState(() {
      _plans[_planKey!] = eng.planWithout(now, exerciseId);
      if (k != null) _forgetOthers();
    });
  }

  Future<void> _emptyWorkout() async {
    final st = widget.deps.store;
    if (st == null) return;
    var plan = eng.emptyWorkout(widget.gym.id);
    if (eng.loadSavedWorkouts(st).isNotEmpty) {
      final pick = await pickOwnWorkout(
        context,
        saved: () => eng.loadSavedWorkouts(st),
        nameOf: (id) => widget.deps.catalog.exercise(id)?.name ?? id,
        onRemove: (id) => _flexSave((s) => eng.removeSavedWorkout(s, id)),
        onEdit: (ctx, w) => _editSavedWorkout(ctx, st, w),
      );
      if (pick == null || !mounted) return;
      if (pick.saved case final w?) {
        plan = eng.savedWorkoutPlan(
          w,
          widget.gym.id,
          build: (id, sets) => _engine
              .plannedAdd(
                gymId: widget.gym.id,
                exerciseId: id,
                sets: sets,
                openReps: true,
              )
              ?.item,
        );
      }
    }
    await widget.onStartPlan(plan);
  }

  /// Edits a saved workout's exercise list using the exact same unified
  /// `ExercisesSheet` (drag reorder, rich Swap, remove, + Add exercise).
  Future<void> _editSavedWorkout(
    BuildContext sheetContext,
    eng.HistoryStore st,
    eng.SavedWorkout workout,
  ) async {
    var items = [...workout.items];
    final tick = ValueNotifier<int>(0);
    eng.SessionPlan currentPlan() => eng.savedWorkoutPlan(
      eng.SavedWorkout(id: workout.id, name: workout.name, items: items),
      widget.gym.id,
      build: (id, sets) => _engine
          .plannedAdd(
            gymId: widget.gym.id,
            exerciseId: id,
            sets: sets,
            openReps: true,
          )
          ?.item,
    );
    void persist() {
      _flexSave((s) => eng.updateSavedWorkout(s, workout.id, items));
      tick.value++;
    }

    try {
      await showExercisesSheet(
        sheetContext,
        listenable: tick,
        view: () {
          final p = currentPlan();
          final v = planViewOf(p, muscleNames: const []);
          return ExercisesSheetView(
            subtitle:
                '${workout.name} \u00b7 ${v.items.length} '
                '${v.items.length == 1 ? 'lift' : 'lifts'}',
            footerNote: 'Changes update ${workout.name} right away',
            items: [
              for (final item in v.items)
                ExercisesSheetItem(
                  exerciseId: item.exerciseId,
                  name: item.name,
                  prescription: prescription(item),
                  canReorder: v.items.length > 1,
                  canSwap: true,
                  canRemove: v.items.length > 1,
                ),
            ],
          );
        },
        onReorder: (from, to) {
          final visible = [for (final i in currentPlan().items) i.exerciseId];
          if (from < 0 ||
              to < 0 ||
              from >= visible.length ||
              to >= visible.length ||
              from == to) {
            return;
          }
          final fromIdx = items.indexWhere(
            (x) => x.exerciseId == visible[from],
          );
          final toIdx = items.indexWhere((x) => x.exerciseId == visible[to]);
          if (fromIdx < 0 || toIdx < 0 || fromIdx == toIdx) return;
          final next = [...items];
          next.insert(toIdx, next.removeAt(fromIdx));
          items = next;
          persist();
        },
        onMoveItem: (id, delta) {
          final visible = [for (final i in currentPlan().items) i.exerciseId];
          final vFrom = visible.indexOf(id);
          final vTo = vFrom + delta;
          if (vFrom < 0 || vTo < 0 || vTo >= visible.length) return;
          final fromIdx = items.indexWhere((x) => x.exerciseId == id);
          final toIdx = items.indexWhere((x) => x.exerciseId == visible[vTo]);
          if (fromIdx < 0 || toIdx < 0 || fromIdx == toIdx) return;
          final next = [...items];
          next.insert(toIdx, next.removeAt(fromIdx));
          items = next;
          persist();
        },
        onSwap: (id) async {
          final p = currentPlan();
          final idx = p.items.indexWhere((x) => x.exerciseId == id);
          if (idx < 0) return;
          final picked = await showSwapSheet(
            sheetContext,
            swapViewForPlan(
              engine: _engine,
              catalog: widget.deps.catalog,
              plan: p,
              index: idx,
              guard: TypoGuard(
                store: st,
                catalog: widget.deps.catalog,
                nowMs: widget.deps.nowMs(),
              ),
              nowMs: widget.deps.nowMs(),
              tzOffsetMin: widget.deps.tzOffsetMin(),
            ),
          );
          if (picked == null || !sheetContext.mounted) return;
          final i = items.indexWhere((x) => x.exerciseId == id);
          if (i < 0) return;
          items = [...items]
            ..[i] = (exerciseId: picked.item.exerciseId, sets: items[i].sets);
          persist();
        },
        onRemove: (id) async {
          if (currentPlan().items.length <= 1) return;
          items = [
            for (final x in items)
              if (x.exerciseId != id) x,
          ];
          persist();
        },
        onAdd: () async {
          final pick = await openAddExercise(
            sheetContext,
            engine: _engine,
            store: st,
            catalog: widget.deps.catalog,
            gymId: widget.gym.id,
            muscles: const [],
            place: AddPlace.plan,
            allowKeep: false,
            disableInPlan: true,
            inPlan: {for (final i in items) i.exerciseId},
            onSaved: widget.deps.persist,
          );
          if (pick == null || !sheetContext.mounted) return;
          final entry = (exerciseId: pick.exerciseId, sets: pick.sets);
          items = pick.atStart ? [entry, ...items] : [...items, entry];
          persist();
        },
      );
    } finally {
      tick.dispose();
    }
  }

  Future<void> _addLift() async {
    final plan = _plan;
    if (plan == null) return;
    final picked = await _pick(
      'ADD AN EXERCISE',
      _engine.planAddOptions(plan: plan),
    );
    final now = _plan;
    if (picked == null || !mounted || now == null) return;
    final add = _engine.plannedAdd(
      gymId: widget.gym.id,
      exerciseId: picked.exerciseId,
      muscles: now.muscles,
    );
    if (add == null) return;
    setState(() => _plans[_planKey!] = eng.planWithAdded(now, add.item));
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.deps.store!;
    final r = c2.loadRotation(st);
    if (_forNext != r.nextId) {
      _forNext = r.nextId;
      _override = null;
    }
    final order = r.order;
    var shown = _override != null && order.contains(_override)
        ? _override!
        : r.nextId!;
    var plan = _planFor(shown);
    if (plan == null && shown != r.nextId) {
      shown = r.nextId!;
      plan = _planFor(shown);
    }
    final t = eng.workoutType(shown);
    final vt = workoutTypeOf(shown);
    if (plan == null || t == null || vt == null) return _fallback();
    final names = {for (final m in widget.deps.catalog.muscles) m.id: m.name};
    // One plannable set per build (same budget as the plan shown), used by
    // the warning's suggestion and the "Do X instead" pills alike.
    final minutes =
        _minutes ?? _nearestBudget(_engine.settings().defaultMinutes);
    final plannable = {
      for (final id in order)
        if (id == shown ||
            _heroPlan(widget.deps, widget.gym, id, minutes: minutes) != null)
          id,
    };
    final warn = shown == r.nextId
        ? c2.rotationWarning(
            upcoming: r.upcoming,
            status: _engine.muscleStatus(gymId: widget.gym.id, forPlan: true),
            plannable: plannable,
          )
        : null;
    final tired = warn == null
        ? null
        : [for (final m in warn.muscleIds.take(2)) names[m] ?? m].join(' · ');
    // `resting` is under 48 h since the workout ended, while daysSince counts
    // calendar days: only 0 and 1 have a plain word.
    final when = warn == null
        ? ''
        : warn.daysSince == 0
        ? 'today'
        : warn.daysSince == 1
        ? 'yesterday'
        : 'in the last 48 h';
    final suggest = warn?.suggestId == null
        ? null
        : eng.workoutType(warn!.suggestId!)?.name;
    // Say the rest only when nothing in this type is resting.
    final status = _engine.muscleStatus(gymId: widget.gym.id, forPlan: true);
    final rested = warn != null || typeResting(status, shown)
        ? null
        : daysSinceType(status, shown);
    final ago = rested == null ? null : restedAgo(rested);
    return RotationHeroCard(
      coach: _coachWidget(plan, t.name),
      readyLine: ago == null ? null : 'Rested: last trained $ago.',
      warning: warn == null
          ? null
          : suggest == null
          ? '$tired trained $when'
          : '$tired trained $when — do $suggest instead?',
      onWarningAccept: suggest == null
          ? null
          : () => setState(() => _override = warn!.suggestId),
      type: vt,
      title: t.name,
      dayLine: 'ROTATION · DAY ${order.indexOf(shown) + 1} OF ${order.length}',
      muscleLine: [for (final m in t.muscles) names[m] ?? m].join(' · '),
      plan: planViewOf(
        plan,
        muscleNames: [for (final m in plan.uncovered) names[m] ?? m],
      ),
      alternatives: [
        for (final id in order)
          if (id != shown && plannable.contains(id))
            (id, eng.workoutType(id)!.name),
      ],
      onStart: () => widget.onStartPlan(plan!),
      addAlways: false,
      keptTags: _keptTags(plan),
      keptNote: _keptNote(shown),
      onEmptyWorkout: Features.flex ? () => _once(_emptyWorkout) : null,
      minutes: minutes,
      onMinutes: (m) => setState(() => _minutes = m),
      editing: Features.flex ? false : _editing,
      onEditExercises: Features.flex
          ? () => _once(() => _openEditExercises(t.name))
          : null,
      onToggleEdit: Features.flex
          ? null
          : () => setState(() => _editing = !_editing),
      onSwapItem: Features.flex
          ? null
          : (id) => _once(
              () => _swap(
                id,
                plan!.items.firstWhere((i) => i.exerciseId == id).name,
              ),
            ),
      onRemoveItem: Features.flex ? null : (id) => _once(() => _remove(id)),
      onAddItem: Features.flex ? null : _addLift,
      onStats: _plannedStats(context, widget.deps, widget.gym.id),
      onAlternative: (id) => setState(() => _override = id),
      onPickMuscles: widget.onPickMuscles,
      onStartingWeights:
          _engine.history(limit: 1).isEmpty && _engine.startingWeights().isEmpty
          ? () async {
              await openStartingWeights(context, widget.deps, widget.gym.id);
              if (mounted) setState(() {});
              widget.onChanged?.call();
            }
          : null,
      onRotation: () async {
        await openRotationEditor(context, st);
        if (mounted) setState(() => _override = null);
        widget.onChanged?.call();
      },
    );
  }

  Widget _fallback() => BigButton(
    label: 'LIGHT SOMETHING UP',
    colour: Lit.ink,
    ink: Ledger.bg,
    height: 72,
    fontSize: 36,
    radius: 20,
    onTap: widget.onPickMuscles,
    semanticLabel: 'Pick muscles and start a session',
  );
}

/// The chip closest to his default, so one is always selected.
int _nearestBudget(int m) =>
    const [30, 45, 60].reduce((a, b) => (a - m).abs() <= (b - m).abs() ? a : b);

/// "SWITCH GYM" sheet (U16): the saved gyms, a tick on the current one.
/// Pops the chosen gym id, or null.
Future<String?> showGymSwitcher(
  BuildContext context,
  List<eng.Gym> gyms,
  String currentId,
) => showModalBottomSheet<String>(
  context: context,
  builder: (ctx) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Text('SWITCH GYM', style: LitType.display(24, Lit.ink)),
          ),
          for (final g in gyms)
            ListTile(
              key: Key('gym_switch.${g.id}'),
              minVerticalPadding: 12,
              title: Text(
                g.name,
                style: LitType.body(16, Lit.ink, FontWeight.w700),
              ),
              trailing: g.id == currentId
                  ? const LaneIcon(LaneIcons.check, color: Lit.ink)
                  : null,
              onTap: () => Navigator.of(ctx).pop(g.id),
            ),
        ],
      ),
    ),
  ),
);

/// Muscle picker over the engine: selection order (first = lead muscle),
/// suggestion on every change, local reorder before Start.
class PickerFlow extends StatefulWidget {
  const PickerFlow({
    super.key,
    required this.deps,
    required this.gym,
    this.onGymChanged,
  });
  final GymDeps deps;
  final eng.Gym gym;

  /// The chip switched gyms: the app's current gym follows.
  final void Function(String gymId)? onGymChanged;
  @override
  State<PickerFlow> createState() => _PickerFlowState();
}

class _PickerFlowState extends State<PickerFlow> {
  final List<String> _picked = [];

  /// The gym this plan is for; the chip can switch it (U16).
  late eng.Gym _gym = widget.gym;

  Future<void> _switchGym() async {
    final id = await showGymSwitcher(context, _engine.gyms(), _gym.id);
    if (id == null || id == _gym.id || !mounted) return;
    final g = _engine.gym(id);
    if (g == null) return;
    // A new gym is a new plan: his drag order no longer applies.
    setState(() {
      _gym = g;
      _order = null;
      _shapedPlan = null;
    });
    widget.onGymChanged?.call(g.id);
  }

  /// Exercise ids in the order he dragged them; null = engine order.
  List<String>? _order;

  /// Unified Edit exercises override for the current picker selection.
  eng.SessionPlan? _shapedPlan;
  final ValueNotifier<int> _sheetTick = ValueNotifier<int>(0);
  bool _editOpen = false;

  @override
  void dispose() {
    _sheetTick.dispose();
    super.dispose();
  }

  /// Time budget; starts at his default (settings), 45 unless changed.
  late int _minutes = _nearestBudget(_engine.settings().defaultMinutes);

  /// Variety seed (t61, item 4): the stored workout count + 1, fixed while
  /// this picker is open so the list never reshuffles on a tap. It only
  /// breaks ties between lifts with no history and rotates one slot.
  late final int _seed = _engine.counters().sessionsTotal + 1;

  eng.GymApi get _engine => widget.deps.engine;

  /// Session type of the pick, by picker rows: the engine's majority rule
  /// (review P1-3).
  String? _typeId() => eng.typeForGroups([
    for (final g in MuscleGroup.picker) g.muscleIds.where(_picked.contains),
  ]);

  eng.SessionPlan? _plan() {
    if (_picked.isEmpty) return null;
    if (_shapedPlan != null) return _shapedPlan;
    final suggested = _engine.suggest(
      gymId: _gym.id,
      muscleIds: _picked,
      typeId: _typeId(),
      minutes: _minutes,
      seed: _seed,
    );
    // Nothing fits this gym: a kept lift alone is not that workout.
    final p = suggested.items.isEmpty
        ? suggested
        : _keptPlan(widget.deps, _gym, suggested).plan;
    final order = _order;
    if (order == null) return p;
    // Dragged lifts first in his order, anything new after in engine order.
    final rank = {for (var i = 0; i < order.length; i++) order[i]: i};
    int key(int i) => rank[p.items[i].exerciseId] ?? order.length + i;
    final idx = List.generate(p.items.length, (i) => i)
      ..sort((a, b) => key(a).compareTo(key(b)));
    final items = [for (final i in idx) p.items[i]];
    return eng.SessionPlan(
      gymId: p.gymId,
      typeId: p.typeId,
      muscles: p.muscles,
      items: items,
      uncovered: p.uncovered,
      estimatedMinutes: p.estimatedMinutes,
    );
  }

  void _toggle(MuscleGroup g) => setState(() {
    final on = g.muscleIds.every(_picked.contains);
    if (on) {
      _picked.removeWhere(g.muscleIds.contains);
    } else {
      for (final m in g.muscleIds) {
        if (!_picked.contains(m)) _picked.add(m);
      }
    }
    _order = null;
    _shapedPlan = null;
  });

  Future<void> _openEditExercises() async {
    if (_editOpen) return;
    final initial = _plan();
    if (initial == null || initial.items.isEmpty) return;
    _editOpen = true;
    try {
      _shapedPlan ??= initial;
      final stats = _plannedStats(context, widget.deps, _gym.id);
      await showExercisesSheet(
        context,
        listenable: _sheetTick,
        view: () {
          final cur = _plan();
          if (cur == null) return null;
          final v = planViewOf(cur, muscleNames: const []);
          return ExercisesSheetView(
            accent: supremeAccent(workoutTypeOf(cur.typeId)),
            subtitle:
                '${v.items.length} ${v.items.length == 1 ? 'lift' : 'lifts'} '
                '\u00b7 ${v.minutes} min \u00b7 ${_gym.name}',
            footerNote: 'Changes apply to this workout',
            items: [
              for (final item in v.items)
                ExercisesSheetItem(
                  exerciseId: item.exerciseId,
                  name: item.name,
                  prescription: prescription(item),
                  canReorder: v.items.length > 1,
                  canSwap: true,
                  canRemove: v.items.length > 1,
                  canStats: stats != null && item.unit != LoadUnit.timed,
                ),
            ],
          );
        },
        onReorder: (from, to) {
          final cur = _plan();
          if (cur == null) return;
          setState(() => _shapedPlan = eng.planWithReorder(cur, from, to));
          _sheetTick.value++;
        },
        onMoveItem: (id, delta) {
          final cur = _plan();
          if (cur == null) return;
          final i = cur.items.indexWhere((x) => x.exerciseId == id);
          final to = i + delta;
          if (i < 0 || to < 0 || to >= cur.items.length) return;
          setState(() => _shapedPlan = eng.planWithReorder(cur, i, to));
          _sheetTick.value++;
        },
        onSwap: (id) async {
          final cur = _plan();
          if (cur == null) return;
          final idx = cur.items.indexWhere((x) => x.exerciseId == id);
          if (idx < 0) return;
          final picked = await showSwapSheet(
            context,
            swapViewForPlan(
              engine: _engine,
              catalog: widget.deps.catalog,
              plan: cur,
              index: idx,
              guard: TypoGuard(
                store: widget.deps.store,
                catalog: widget.deps.catalog,
                nowMs: widget.deps.nowMs(),
              ),
              nowMs: widget.deps.nowMs(),
              tzOffsetMin: widget.deps.tzOffsetMin(),
            ),
          );
          final now = _plan();
          if (picked == null || !mounted || now == null) return;
          setState(() => _shapedPlan = eng.planWithSwap(now, id, picked.item));
          _sheetTick.value++;
        },
        onRemove: (id) async {
          final cur = _plan();
          if (cur == null || cur.items.length <= 1) return;
          setState(() => _shapedPlan = eng.planWithout(cur, id));
          _sheetTick.value++;
        },
        onAdd: () async {
          final cur = _plan();
          if (cur == null) return;
          final pick = await openAddExercise(
            context,
            engine: _engine,
            store: widget.deps.store,
            catalog: widget.deps.catalog,
            gymId: _gym.id,
            muscles: cur.muscles,
            place: AddPlace.plan,
            allowKeep: false,
            disableInPlan: true,
            inPlan: {for (final i in cur.items) i.exerciseId},
            onSaved: widget.deps.persist,
          );
          final now = _plan();
          if (pick == null || !mounted || now == null) return;
          final add = _engine.plannedAdd(
            gymId: _gym.id,
            exerciseId: pick.exerciseId,
            muscles: now.muscles,
            sets: pick.sets,
            openReps: true,
          );
          if (add == null) return;
          setState(
            () => _shapedPlan = eng.planWithPlaced(
              now,
              add.item,
              atStart: pick.atStart,
            ),
          );
          if (mounted) _sheetTick.value++;
        },
        onStats: stats == null ? null : (id) async => stats(id),
      );
    } finally {
      _editOpen = false;
    }
  }

  void _reorder(int from, int to, List<eng.PlannedItem> shown) => setState(() {
    final o = [for (final i in shown) i.exerciseId];
    o.insert(to, o.removeAt(from));
    _order = o;
  });

  @override
  Widget build(BuildContext context) {
    final status = _engine.muscleStatus(gymId: _gym.id);
    final plan = _plan();
    final names = {for (final m in widget.deps.catalog.muscles) m.id: m.name};
    final legs = ['quads', 'hamstrings', 'glutes', 'calves'];
    final legsResting = legs.every((m) => status[m]?.resting ?? false);
    return PickerScreen(
      gym: GymView(id: _gym.id, name: _gym.name, kit: _gym.equipmentIds),
      onGymTap: _engine.gyms().length > 1 ? _switchGym : null,
      days: muscleDaysOf(status),
      selected: _picked.toSet(),
      plan: plan == null
          ? null
          : planViewOf(
              plan,
              muscleNames: [for (final m in plan.uncovered) names[m] ?? m],
            ),
      restNote: legsResting ? 'Legs are still resting.' : null,
      onToggleGroup: _toggle,
      onReorder: Features.flex || plan == null
          ? null
          : (a, b) => _reorder(a, b, plan.items),
      onEditExercises: Features.flex && plan != null && plan.items.isNotEmpty
          ? _openEditExercises
          : null,
      onStart: plan == null || plan.items.isEmpty
          ? null
          : () => Navigator.of(context).pop(plan),
      onClose: () => Navigator.of(context).pop(),
      minutes: _minutes,
      // A new budget is a new plan: his drag order no longer applies.
      onMinutes: (m) => setState(() {
        _minutes = m;
        _order = null;
        _shapedPlan = null;
      }),
      sheetExtra: _rotationChip(),
      onStats: _plannedStats(context, widget.deps, _gym.id),
    );
  }

  // ---- cut 2: rotation (Features.rotation) ----------------------------------

  static final Map<String, String> _typeNames = {
    for (final t in eng.workoutTypes) t.id: t.name,
  };
  static const Map<String, Color> _typeColours = {
    'push': Lit.push,
    'pull': Lit.pull,
    'legs': Lit.legs,
    'core': Lit.core,
    'engine': Lit.engine,
  };

  Widget? _rotationChip() {
    final st = widget.deps.store;
    if (!Features.rotation || st == null) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: RotationChip(
        rotation: c2.loadRotation(st),
        names: _typeNames,
        onTap: () => _editRotation(st),
      ),
    );
  }

  Future<void> _editRotation(eng.HistoryStore st) async {
    await openRotationEditor(context, st);
    if (mounted) setState(() {});
  }
}

/// The rotation editor over the stored rotation (picker chip and Today hero).
Future<void> openRotationEditor(BuildContext context, eng.HistoryStore st) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatefulBuilder(
          // Re-read from the store on every change: never a stale copy.
          builder: (context, setLocal) => RotationScreen(
            rotation: c2.loadRotation(st),
            names: _PickerFlowState._typeNames,
            colours: _PickerFlowState._typeColours,
            onChanged: (r) => setLocal(() => c2.saveRotation(st, r)),
          ),
        ),
      ),
    );

/// The voice seam for a live screen: the factory's link when the `voice`
/// flag is on, else null WITHOUT calling the factory (no recogniser, channel
/// or microphone request exists with the flag off).
VoiceLink? voiceLinkFor(GymDeps deps) =>
    Features.voice ? deps.voiceLink?.call() : null;

/// The live screen over a [LiveController]. Pops with the workout uuid on
/// finish, or null when paused.
class LiveFlow extends StatefulWidget {
  const LiveFlow({
    super.key,
    required this.controller,
    required this.catalog,
    this.voice,
    this.onSaved,
  });

  /// Something of his own setup was stored: back it up.
  final VoidCallback? onSaved;
  final LiveController controller;
  final eng.Catalog catalog;

  /// Voice logging (V-ui); null = no HOLD TO SAY.
  final VoiceLink? voice;
  @override
  State<LiveFlow> createState() => _LiveFlowState();
}

class _LiveFlowState extends State<LiveFlow> with WidgetsBindingObserver {
  LiveController get c => widget.controller;
  VoiceHold? _voice;
  int? _equipRev;
  List<eng.Equipment> _equip = const [];

  /// The error whose banner he dismissed; a new failure shows again.
  Object? _dismissedError;

  @override
  void initState() {
    super.initState();
    c.addListener(_changed);
    final link = widget.voice;
    if (link != null) {
      WidgetsBinding.instance.addObserver(this);
      final hold = VoiceHold(link: link, controller: c)
        ..addListener(_voiceChanged);
      _voice = hold;
      unawaited(hold.refresh());
    }
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    final v = _voice;
    if (v != null) {
      WidgetsBinding.instance.removeObserver(this);
      v.removeListener(_voiceChanged);
      v.dispose(); // cancels a hold in flight
    }
    super.dispose();
  }

  void _voiceChanged() {
    if (mounted) setState(() {});
  }

  /// App pause cancels listening at once; resume asks availability again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final v = _voice;
    if (v == null) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(v.refresh());
    } else {
      v.cancel(lifecycle: true);
    }
  }

  void _changed() {
    if (!mounted) return;
    _voice?.sync();
    // Completed elsewhere (cut 2: lock-screen Finish, picked up on resync):
    // leave with the uuid so post-workout shows.
    final done = c.finishedUuid;
    if (done != null && !_leaving) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave(done));
    }
    setState(() {});
  }

  /// One exit only: a second Back/Pause/Finish during the first one's await
  /// or exit animation would pop GymRoot itself.
  bool _leaving = false;

  bool _left = false;
  int _leaveTries = 0;

  void _leave([String? uuid]) {
    if (!mounted || _left) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (!route.isCurrent) {
      // A sheet or dialog is over the live screen (a lock-screen Finish landed
      // under it): close down to this route, then leave on the next frame.
      if (_leaveTries++ > 5) return;
      Navigator.of(context).popUntil((r) => r == route);
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave(uuid));
      return;
    }
    _left = true;
    Navigator.of(context).pop(uuid);
  }

  Future<void> _finish() async {
    if (_leaving) return;
    _leaving = true;
    final uuid = await c.finish();
    if (uuid != null) {
      _leave(uuid);
    } else {
      _leaving = false; // failed: stay, banner shows, Finish can retry
    }
  }

  /// F3: "THIS SESSION": every set so far and still to come, edit reps and
  /// load, add or delete a set. Stays live with the controller.
  Future<void> _openLog() {
    final accent = c.view()?.type?.colour ?? Lit.push;
    return showSessionLogSheet(
      context,
      listenable: Listenable.merge([c, c.clock]),
      accent: accent,
      view: () {
        final s = c.snapshot;
        return s == null
            ? const SessionLogView(
                groups: [],
                doneSets: 0,
                totalSets: 0,
                minutes: 0,
              )
            : sessionLogViewOf(s, elapsedS: c.view()?.elapsedS ?? 0);
      },
      onSave: (id, reps, loadG) => c.editDoneSet(id, reps: reps, loadG: loadG),
      onDelete: c.deleteDoneSet,
      onAddSet: (id, name) async {
        final r = await c.addSetTo(id);
        if (!r.ok) return 'Could not add a set. Try again.';
        return r.after == null ? null : '$name: 1 more set after ${r.after}';
      },
      stepLoad: c.stepLoadFor,
    );
  }

  // ---- cut 2 (each entry gated by its Features flag) ----------------------

  /// Under the current set: the timer panel on a timer block, else the
  /// ghost line. Null when both features are off.
  Widget? _setExtra() {
    final block = c.currentTimer;
    if (Features.timers && block != null) {
      return liveTimerExtra(
        block: block,
        elapsedAt: c.timerElapsedMs,
        running: c.timerRunning,
        nowMs: c.nowMs,
        onStart: c.startTimer,
        onRound: c.markRound,
        onFinish: () => _finishTimer(block),
      );
    }
    if (Features.ghost) {
      final g = c.currentGhost();
      if (g != null) return liveGhostExtra(line: g, perHand: c.currentPerHand);
    }
    return null;
  }

  /// F2: the rest screen's "Plan next" section; null (the classic rest
  /// screen) with the flag off or no session.
  Widget? _restPlanner() {
    final s = c.snapshot;
    if (!Features.planner || s == null || s.finished) return null;
    // The kit list only changes with the session (a gym never changes
    // mid-workout): once per rev, not on every clock tick.
    if (_equipRev != s.rev) {
      _equipRev = s.rev;
      _equip = c.planEquipment();
    }
    return RestPlanner(
      revision: s.rev,
      equipment: _equip,
      candidates: c.candidates,
      onNext: c.slotNext,
      onQueue: c.queueEnd,
      onSwap: (replaceId, newId) async =>
          c.swapIn(replaceId, newId, item: _swapOffer(replaceId, newId)?.item),
      swapWeight: (replaceId, newId) => _swapOffer(replaceId, newId)?.said,
      nextExerciseId: s.current == null
          ? null
          : s.exercises[s.current!.exercise].exerciseId,
    );
  }

  /// The trend card; null with the flag off or nothing done yet.
  Widget? _restStats() => _statsOf(
    (stats, name, unit) => RestStatsCard(
      stats: stats,
      name: name,
      unit: unit,
      nowMs: c.nowMs(),
      tzOffsetMin: c.tzOffsetMin,
      // STATS lives on the planner layout only.
      onTap: Features.planner ? () => c.showRestStats(true) : null,
      named: _movedOn(stats),
    ),
  );

  Widget? _restStatsFull() => _statsOf(
    (stats, name, unit) => RestStatsFull(
      repsBest: Features.flex,
      stats: stats,
      name: name,
      unit: unit,
      nowMs: c.nowMs(),
      tzOffsetMin: c.tzOffsetMin,
    ),
  );

  Widget? _statsOf(
    Widget Function(eng.RestStats stats, String name, LoadUnit unit) build,
  ) {
    final stats = c.restStats();
    // A timer block is its own entry under the same exercise id.
    final ex = c.snapshot?.exercises
        .where(
          (e) =>
              e.exerciseId == stats?.exerciseId &&
              !e.sets.any((x) => x.kind == eng.SetKind.timed),
        )
        .firstOrNull;
    if (stats == null || ex == null) return null;
    return build(stats, ex.name, unitOfKind(ex.loadKind));
  }

  /// The rest screen has no numbers for the lift that comes next: its STATS
  /// side is about another lift, or is not there (after a timer).
  bool _nextNeedsStats() {
    final stats = c.restStats();
    return stats == null || _movedOn(stats);
  }

  /// The screen's current lift is no longer the one [stats] is about.
  bool _movedOn(eng.RestStats stats) {
    final s = c.snapshot;
    final at = s?.current;
    return at != null &&
        s!.exercises[at.exercise].exerciseId != stats.exerciseId;
  }

  /// DONE on a timer set: start an armed block, else log it (AMRAP asks for
  /// rounds). Any other set: a plain Done.
  bool _doneBusy = false;

  Future<bool> _onDone(String? setId) async {
    if (_doneBusy) return false;
    _doneBusy = true;
    try {
      return await _onDoneOnce(setId);
    } finally {
      _doneBusy = false;
    }
  }

  Future<bool> _onDoneOnce(String? setId) async {
    final block = c.currentTimer;
    if (block == null) return c.logDone(setId: setId);
    if (!c.timerRunning && c.timerElapsedMs(c.nowMs()) == 0) {
      await c.startTimer();
    } else {
      await _finishTimer(block);
    }
    return false;
  }

  Future<void> _addTimer() async {
    if (_leaving) return;
    final block = await Navigator.of(context).push(
      MaterialPageRoute<c2.TimerBlock>(
        // Opened from the workout, so it keeps the workout's theme.
        builder: (_) => const LiveTheme(child: TimerPickerScreen()),
      ),
    );
    if (block != null && mounted && !_leaving) await c.addTimer(block);
  }

  Future<void> _finishTimer(c2.TimerBlock block) async {
    if (_leaving) return;
    if (block.type == c2.TimerType.amrap) {
      final r = await askAmrapResult(context);
      if (r == null || !mounted || _leaving) return;
      await c.finishTimer(amrapRounds: r.rounds, amrapExtraReps: r.extraReps);
    } else {
      await c.finishTimer();
    }
  }

  /// Swap the current exercise for one that trains the same muscles with
  /// this gym's kit (P1-5).
  Future<void> _swap() async {
    final cur = c.snapshot?.current;
    if (cur == null) return;
    await _swapAt(cur.exercise, current: true);
  }

  /// Swap the lift that follows this one, from the rest screen.
  Future<void> _swapThen(String exerciseId) async {
    final i = c.snapshot?.exercises.indexWhere(
      (e) => e.exerciseId == exerciseId && !e.anyLogged,
    );
    if (i == null || i < 0) return;
    await _swapAt(i, current: false);
  }

  TypoGuard _typoGuard() =>
      TypoGuard(store: c.store, catalog: widget.catalog, nowMs: c.nowMs());

  /// The planner's "Swap in": the same offer as on the swap screen.
  SwapOffer? _swapOffer(String replaceId, String newId) {
    final s = c.snapshot;
    return s == null
        ? null
        : swapOfferOf(
            engine: c.engine,
            catalog: widget.catalog,
            s: s,
            replaceId: replaceId,
            newId: newId,
            guard: _typoGuard(),
            nowMs: c.nowMs(),
            tzOffsetMin: c.tzOffsetMin,
          );
  }

  Future<void> _swapAt(int index, {required bool current}) async {
    final s = c.snapshot;
    if (s == null || _leaving) return;
    final ex = s.exercises[index];
    final picked = await showSwapSheet(
      context,
      swapViewOf(
        engine: c.engine,
        catalog: widget.catalog,
        s: s,
        index: index,
        guard: _typoGuard(),
        nowMs: c.nowMs(),
        tzOffsetMin: c.tzOffsetMin,
      ),
    );
    // A workout finished elsewhere while the sheet was up: leave now (its
    // first _leave found the sheet, not this route, on top).
    final done = c.finishedUuid;
    if (done != null && mounted) {
      _leave(done);
      return;
    }
    if (picked == null || !mounted || _leaving) return;
    const started = 'Not swapped: that exercise has a set logged now.';
    const changed = 'Not swapped: the workout changed. Try again.';
    // A save failure shows the error banner; these are the cases it is silent
    // about, where the session moved on under the sheet.
    bool quiet() => c.lastError == null || c.lastError is StaleRevException;
    String? say;
    if (current) {
      final r = await c.swapCurrent(picked.item, replacingId: ex.exerciseId);
      if (r == SwapResult.moved) say = started;
      if (r == SwapResult.failed && quiet()) say = changed;
    } else {
      final r = await c.swapIn(
        ex.exerciseId,
        picked.item.exerciseId,
        item: picked.item,
      );
      if (r == PlanResult.unchanged) say = started;
      if (r == PlanResult.failed && quiet()) say = changed;
    }
    if (say != null && mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(say)));
    }
  }

  /// "Up next · Change order": the reorder sheet over the live screen. It
  /// reads the controller again on every change, so a move shows at once.
  Future<void> _changeOrder() => showReorderSheet(
    context,
    listenable: c,
    view: c.view,
    onMove: c.reorderQueue,
    onMoveItem: c.moveQueueItem,
    onStats: c.canPreviewStats ? _openStats : null,
  );

  bool _editSheetOpen = false;

  /// Unified "EDIT EXERCISES" sheet over the live screen (flag `flex`):
  /// drag reorder, rich Swap with demos, remove unstarted lifts, and + Add
  /// exercise (with "How often" pinning on planned workout types).
  Future<void> _openEditExercises() async {
    if (_leaving || _editSheetOpen) return;
    _editSheetOpen = true;
    try {
      await showExercisesSheet(
        context,
        listenable: c,
        view: () {
          final s = c.snapshot;
          final v = c.view();
          if (s == null || v == null || s.finished) return null;
          final st = c.store;
          final today = eng.coachDay(c.nowMs(), c.tzOffsetMin);
          final keptMap = st == null || s.typeId == null
              ? const <String, eng.KeptLift>{}
              : {
                  for (final k in eng.keptFor(
                    eng.loadKeptLifts(st),
                    s.typeId,
                    today,
                  ))
                    if (!widget.catalog.isHidden(k.exerciseId)) k.exerciseId: k,
                };
          final done = <ExercisesDoneItem>[
            for (final e in s.exercises)
              if (e.anyLogged &&
                  !e.sets.any((x) => x.state == eng.SetState.pending))
                ExercisesDoneItem(
                  exerciseId: e.exerciseId,
                  name: e.name,
                  summary: _setsLine(e),
                ),
          ];
          final pend = pendingExercises(s);
          final anyLogged = s.exercises.any((e) => e.anyLogged);
          final gymName = c.engine.gym(s.gymId)?.name ?? '';
          return ExercisesSheetView(
            accent: supremeAccent(v.type),
            subtitle: [
              if (done.isNotEmpty) '${done.length} done',
              '${pend.length} left',
              if (gymName.isNotEmpty) gymName,
            ].join(' \u00b7 '),
            footerNote: s.typeId == null
                ? 'Changes apply to this workout'
                : 'Changes apply to this workout \u00b7 Pin additions for future '
                      'days inside Add',
            done: done,
            items: [
              for (var pos = 0; pos < pend.length; pos++)
                () {
                  final ex = s.exercises[pend[pos]];
                  final item = queueItemOf(ex);
                  final lockedBlock = pos == 0 && v.timerBlock;
                  final canRemove =
                      !ex.anyLogged &&
                      !lockedBlock &&
                      (s.typeId == null || anyLogged || pend.length > 1);
                  return ExercisesSheetItem(
                    exerciseId: ex.exerciseId,
                    name: ex.name,
                    prescription: prescription(item),
                    tag: keptMap[ex.exerciseId] == null
                        ? null
                        : keptTag(keptMap[ex.exerciseId]!),
                    isNow: pos == 0,
                    canReorder: !lockedBlock,
                    canSwap: !ex.anyLogged && !lockedBlock,
                    canRemove: canRemove,
                    canStats:
                        c.canPreviewStats &&
                        unitOfKind(ex.loadKind) != LoadUnit.timed,
                  );
                }(),
            ],
          );
        },
        onReorder: c.reorderQueue,
        onMoveItem: c.moveQueueItem,
        onSwap: (id) async {
          final s = c.snapshot;
          if (s == null || _leaving) return;
          final i = s.exercises.indexWhere(
            (e) => e.exerciseId == id && !e.anyLogged,
          );
          if (i < 0) return;
          await _swapAt(i, current: i == s.current?.exercise);
        },
        onRemove: (id) => _removeExercise(id),
        onAdd: _addExercise,
        onStats: c.canPreviewStats ? _openStats : null,
      );
    } finally {
      _editSheetOpen = false;
    }
  }

  Future<void> _removeExercise(String exerciseId) async {
    final s = c.snapshot;
    if (s == null || _over) return;
    final st = c.store;
    var stopKept = false;
    if (st != null && s.typeId != null) {
      final wider = eng.widestKept(eng.loadKeptLifts(st), exerciseId, s.typeId);
      if (wider != null) {
        final how = await askKeptRemoval(
          context,
          name: widget.catalog.exercise(exerciseId)?.name ?? '',
          tag: keptTag(wider),
        );
        final done = c.finishedUuid;
        if (done != null && mounted) {
          _leave(done);
          return;
        }
        if (how == null || !mounted || _over) return;
        stopKept = how == KeptRemoval.stop;
      }
    }
    final r = await c.removeExercise(exerciseId);
    if (!mounted || _over) return;
    if (r == PlanResult.moved && stopKept && st != null) {
      try {
        eng.stopKeepingIn(
          st,
          exerciseId,
          s.typeId,
          today: eng.coachDay(c.nowMs(), c.tzOffsetMin),
        );
        widget.onSaved?.call();
      } on Object {
        _say('Removed for today, but could not update future workouts.');
      }
    } else if (r == PlanResult.unchanged) {
      final logged =
          c.snapshot?.exercises.any(
            (e) => e.exerciseId == exerciseId && e.anyLogged,
          ) ??
          false;
      _say(
        logged
            ? 'Not removed: that exercise has a set logged now.'
            : 'Not removed: cannot remove this exercise right now.',
      );
    } else if (r == PlanResult.failed &&
        (c.lastError == null || c.lastError is StaleRevException)) {
      _say('Not removed: the workout changed. Try again.');
    }
  }

  /// The current lift's demo, or null for a lift outside the catalog (no Form
  /// button then).
  ExerciseDemoInfo? get _formInfo {
    final id = c.view()?.queue.firstOrNull?.exerciseId;
    return id == null ? null : exerciseDemoInfoById(widget.catalog, id);
  }

  /// A lift's form guide (animated demo, target muscles & coaching cue),
  /// opened on demand over the live screen.
  Future<void> _openForm() async {
    if (_leaving) return;
    final info = _formInfo;
    if (info == null) return;
    await showExerciseFormSheet(context, info: info);
    final done = c.finishedUuid;
    if (done != null && mounted && !_leaving) {
      _leave(done);
    }
  }

  /// A lift's stats before (or during) it, over the live screen. Looking
  /// only: no transition is asked for.
  Future<void> _openStats(String exerciseId) async {
    final ex = widget.catalog.exercise(exerciseId);
    if (ex == null || _leaving) return;
    await showLiftStatsSheet(
      context,
      repsBest: Features.flex,
      listenable: c,
      nowMs: c.nowMs,
      tzOffsetMin: c.tzOffsetMin,
      view: () => (
        name: ex.name,
        // The catalog's, not the session's: a timer block sits in the session
        // under its lift's id with a timed load.
        unit: unitOfKind(ex.load),
        stats: c.statsFor(exerciseId),
      ),
    );
  }

  /// Pause, then delete the journal; leaves with no uuid (nothing to
  /// summarise). If the delete fails the workout stays paused and Today
  /// offers it as Resume (the failure is said there).
  Future<void> _discard() async {
    if (_leaving) return;
    _leaving = true;
    await c.discard();
    // A lock-screen finish that landed mid-discard stored the workout: show
    // its summary, as _changed would have (it skips while _leaving).
    final done = c.finishedUuid;
    if (done != null) {
      _leave(done);
      return;
    }
    // Leave when the journal is gone, or when it is safely paused and only
    // the delete failed (Today then offers Resume and says so). A refused
    // pause leaves the workout running: stay, the error banner shows.
    final paused = c.snapshot?.state == eng.SessionState.paused;
    if (c.discardedUuid != null || (c.discardFailed && paused)) {
      _leave();
    } else {
      _leaving = false;
    }
  }

  Future<void> _pause() async {
    if (_leaving) return;
    _leaving = true;
    final paused = await c.pause();
    final done = c.finishedUuid;
    if (done != null) {
      _leave(done);
    } else if (paused) {
      _leave();
    } else {
      _leaving = false;
    }
  }

  // ---- his own setup (Features.flex) ---------------------------------------

  /// A sheet or screen of the add or save flow is up.
  bool _flexBusy = false;

  /// The workout ended meanwhile (the lock screen can finish it).
  bool get _over =>
      _leaving || c.finishedUuid != null || (c.snapshot?.finished ?? true);

  Future<void> _addExercise() async {
    if (_flexBusy) return;
    _flexBusy = true;
    try {
      await _addExerciseOnce();
    } finally {
      _flexBusy = false;
    }
  }

  Future<void> _addExerciseOnce() async {
    final s = c.snapshot;
    if (_leaving || s == null || s.finished) return;
    final todo = pendingExercises(s);
    final typeName = s.typeId == null ? null : eng.workoutType(s.typeId!)?.name;
    final pick = await openAddExercise(
      context,
      engine: c.engine,
      store: c.store,
      catalog: widget.catalog,
      gymId: s.gymId,
      muscles: s.muscles,
      place: todo.isEmpty ? AddPlace.open : AddPlace.running,
      typeName: typeName,
      allowKeep: s.typeId != null,
      disableInPlan: Features.flex,
      inPlan: {for (final i in todo) s.exercises[i].exerciseId},
      onSaved: widget.onSaved,
      wrap: (w) => LiveTheme(child: w),
    );
    final done = c.finishedUuid;
    if (done != null && mounted) {
      _leave(done);
      return;
    }
    if (pick == null || !mounted || _over) return;
    final r = await c.addLift(
      pick.exerciseId,
      sets: pick.sets,
      atEnd: !pick.atStart,
    );
    if (!mounted || _over) return;
    if (r == PlanResult.added &&
        pick.scope != eng.KeptScope.today &&
        c.store != null) {
      try {
        eng.keepLift(
          c.store!,
          eng.KeptLift(
            exerciseId: pick.exerciseId,
            scope: pick.scope,
            typeId: pick.scope == eng.KeptScope.all ? null : s.typeId,
            atStart: pick.atStart,
            sets: pick.sets,
            gymIds: {s.gymId},
          ),
          today: eng.coachDay(c.nowMs(), c.tzOffsetMin),
        );
        widget.onSaved?.call();
      } on Object {
        _say('Added for today, but could not save for future workouts.');
      }
    } else if (r == PlanResult.unchanged) {
      final name = widget.catalog.exercise(pick.exerciseId)?.name ?? '';
      final now = c.snapshot;
      final i = now?.current?.exercise;
      _say(
        i != null && now!.exercises[i].exerciseId == pick.exerciseId
            ? '$name is the lift you are on.'
            : '$name is already there.',
      );
    } else if (r == PlanResult.failed &&
        (c.lastError == null || c.lastError is StaleRevException)) {
      _say('Not added: the workout changed. Try again.');
    }
  }

  void _say(String t) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(t)));

  OwnWorkoutPanel _ownPanel() {
    final s = c.snapshot!;
    final st = c.store;
    final next = st == null || !Features.rotation
        ? null
        : eng.workoutType(c2.loadRotation(st).nextId ?? '')?.name;
    return OwnWorkoutPanel(
      done: [
        for (final e in s.exercises)
          if (e.sets.any((x) => x.state == eng.SetState.done))
            (e.name, _setsLine(e)),
      ],
      onAdd: _addExercise,
      savedName: st == null ? null : eng.savedNameOf(st, s.workoutUuid),
      onSaveToRepeat: st == null ? null : (on) => _saveToRepeat(st, s, on),
      nextLine: next == null ? null : '$next stays next in your rotation.',
    );
  }

  /// "6, 5, 4 reps" or "10 × 40 kg, 8 × 40 kg".
  static String _setsLine(eng.SnapshotExercise e) {
    final sets = [
      for (final x in e.sets)
        if (x.state == eng.SetState.done) x,
    ];
    final unit = unitOfKind(e.loadKind);
    if (sets.every((x) => (x.loadG ?? 0) == 0 && x.block == null)) {
      return '${sets.map((x) => x.reps ?? 0).join(', ')} '
          '${sets.length == 1 && sets.first.reps == 1 ? 'rep' : 'reps'}';
    }
    return sets
        .map(
          (x) =>
              x.block == null ? setText(x.reps ?? 0, x.loadG, unit) : 'timer',
        )
        .join(', ');
  }

  Future<void> _saveToRepeat(
    eng.HistoryStore st,
    eng.SessionSnapshot s,
    bool on,
  ) async {
    String? name;
    if (on) {
      if (_flexBusy) return;
      _flexBusy = true;
      try {
        name = await askWorkoutName(
          context,
          'My workout ${eng.loadSavedWorkouts(st).length + 1}',
        );
      } finally {
        _flexBusy = false;
      }
      if (name == null || !mounted) return;
    }
    try {
      eng.setSaveToRepeat(st, s.workoutUuid, name);
      // It ended while he typed the name: it is already stored.
      eng.settleSavedWorkouts(st);
      widget.onSaved?.call();
    } on Object {
      _say('Could not save that. Try again.');
    }
    if (mounted) setState(() {});
  }

  /// HOLD TO SAY builder for the set screen; null when voice is off, not
  /// available on this phone, or no reps set is up.
  Widget Function(bool, double)? _voiceButton() {
    final hold = _voice;
    if (hold == null || !hold.visible) return null;
    return (stacked, height) => VoiceButton(
      listening: hold.listening,
      onDown: () => unawaited(hold.press()),
      onUp: () => unawaited(hold.release()),
      onToggle: () => unawaited(hold.toggle()),
      height: height,
      stacked: stacked,
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = c.view();
    if (v == null) {
      return const Scaffold(backgroundColor: Lit.ground, body: SizedBox());
    }
    // A route or sheet over this screen cancels listening.
    if (_voice != null && ModalRoute.of(context)?.isCurrent == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _voice?.cancel());
    }
    final showErr =
        c.lastError != null &&
        c.lastError is! StaleRevException &&
        !identical(c.lastError, _dismissedError);
    return PopScope(
      // Back = pause, so a stray back gesture never loses the session.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_pause());
      },
      child: ColoredBox(
        // The screen's own canvas, so no stripe shows round the banner.
        color: Ledger.bg,
        child: Column(
          children: [
            Expanded(
              // With the banner under it, the banner already sits on the bottom
              // inset: LiveScreen must not pad for it a second time.
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: showErr,
                child: LiveClockScope(
                  clock: c.clock,
                  child: LiveScreen(
                    view: v,
                    onReps: (d) => c.reps(d, setId: v.setId),
                    onLoad: (d) => c.load(d, setId: v.setId),
                    onTypeReps: (v, id) => c.setReps(v, setId: id),
                    onTypeLoad: (g, id) => c.setLoad(g, setId: id),
                    onDone: () => _onDone(v.setId),
                    onSlideLoad: (g, id) => c.loadTo(g, setId: id),
                    onSkipSet: () => c.skipSet(setId: v.setId),
                    onRestDelta: c.restDelta,
                    onRestPlanDelta: c.restPlanDelta,
                    onSkipRest: c.skipRest,
                    onReorder: c.reorderQueue,
                    onDoLater: c.doLater,
                    onPickNext: c.pickNow,
                    onMoveItem: c.moveQueueItem,
                    onChangeOrder: Features.flex
                        ? _openEditExercises
                        : _changeOrder,
                    onPause: _pause,
                    onFinish: _finish,
                    onDiscard: c.active ? _discard : null,
                    onUndo: c.undoLast,
                    onEasier: (use) => c.easierNext(use, setId: v.setId),
                    onSwap: _swap,
                    onSwapThen: _swapThen,
                    onForm: _formInfo == null ? null : _openForm,
                    onAddSet: c.addSet,
                    onOpenLog: Features.sessionLog && c.active
                        ? _openLog
                        : null,
                    setExtra: _setExtra(),
                    restPlanner: Features.flex ? null : _restPlanner(),
                    restStats: _restStats(),
                    restStatsFull: _restStatsFull(),
                    restStatsOpen: c.restStatsOpen,
                    onRestStatsOpen: c.showRestStats,
                    onStats: c.canPreviewStats ? _openStats : null,
                    restNextStats: _nextNeedsStats(),
                    zones: Features.zones,
                    unifiedEdit: Features.flex,
                    voiceButton: _voiceButton(),
                    onAddExercise: Features.flex && c.active
                        ? _addExercise
                        : null,
                    ownWorkout: Features.flex && v.open && v.allDone
                        ? _ownPanel()
                        : null,
                    onAddTimer:
                        Features.timers &&
                            c.active &&
                            c.snapshot?.currentSet != null &&
                            c.currentTimer == null
                        ? _addTimer
                        : null,
                    actions: [
                      if (Features.timers &&
                          c.active &&
                          c.snapshot?.currentSet != null &&
                          c.currentTimer == null)
                        liveAddTimerButton(onTap: _addTimer),
                    ],
                  ),
                ),
              ),
            ),
            if (_voice != null)
              VoiceBanner(
                note: _voice!.note,
                partial: _voice!.listening ? _voice!.partial : null,
                onUndo: () => unawaited(_voice!.undo()),
              ),
            if (showErr)
              // In the layout below the screen, not over it: an overlay hid
              // Finish at the bottom and Pause in the header (B7).
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Material(
                  key: const Key('live.error_banner'),
                  color: Lit.card,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'That did not go through (${_reason(c.lastError!)}). '
                            'Your sets so far are safe; try again.',
                            style: LitType.body(14, Lit.ink, FontWeight.w600),
                          ),
                        ),
                        IconButton(
                          key: const Key('live.error_dismiss'),
                          tooltip: 'Dismiss',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const LaneIcon(LaneIcons.close, color: Lit.ink),
                          onPressed: () =>
                              setState(() => _dismissedError = c.lastError),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PostWorkoutFlow extends StatelessWidget {
  const PostWorkoutFlow({super.key, required this.deps, required this.uuid});
  final GymDeps deps;
  final String uuid;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: deps.strainChanges,
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final e = deps.engine;
    final strain = deps.strainOf(uuid);
    final rows = e.history(limit: 60);
    // Deleted (or older than the list) while this route was up: no summary.
    final row = rows.where((r) => r.uuid == uuid).firstOrNull;
    final summary = e.summaryOrNull(uuid);
    if (row == null || summary == null) return const _WorkoutGone();
    final units = {
      for (final x in deps.catalog.exercises) x.id: unitOfKind(x.load),
    };
    final tz = deps.tzOffsetMin();
    final insights = Features.summary ? e.insightsOrNull(uuid) : null;
    if (insights != null) {
      return SessionSummaryScreen(
        view: sessionSummaryViewOf(
          insights,
          summary,
          type: workoutTypeOf(row.typeId),
          startedAt: localOf(row.startedAtMs, row.tzOffsetMin),
          gymName: row.gymName,
          weekTypes: weekTypesOf(rows, localOf(deps.nowMs(), tz)),
          unitByExercise: units,
          strain: strain,
        ),
        ghostTotal: _ghostTotal(),
        onOpenStrain: deps.openStrain(uuid),
        onDone: () => Navigator.of(context).pop(),
      );
    }
    return PostWorkoutScreen(
      view: postWorkoutViewOf(
        summary,
        row: row,
        weekTypes: weekTypesOf(rows, localOf(deps.nowMs(), tz)),
        unitByExercise: units,
        strain: strain,
      ),
      totalExtra: _ghostTotal(),
      onOpenStrain: deps.openStrain(uuid),
      onDone: () => Navigator.of(context).pop(),
    );
  }

  /// Cut 2 (Features.ghost): this workout against last time. Null hides it.
  Widget? _ghostTotal() {
    final st = deps.store;
    if (!Features.ghost || st == null) return null;
    final all = st.workouts();
    final mine = [
      for (final w in all)
        if (w.uuid == uuid) w,
    ];
    if (mine.isEmpty) return null;
    final t = c2.ghostTotalForRecord(mine.first, all);
    return t == null ? null : GhostTotalLine(total: t);
  }
}

/// "This workout is no longer in your history." with a Back button.
class _WorkoutGone extends StatelessWidget {
  const _WorkoutGone();
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Lit.ground,
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'This workout is no longer in your history.',
                textAlign: TextAlign.center,
                style: LitType.body(17, Lit.ink, FontWeight.w700),
              ),
              const SizedBox(height: 16),
              TextButton(
                key: const Key('post.gone.back'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Back'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The session summary for a stored workout, opened from its History detail
/// (flag `summary`). Looks the workout up by uuid (stored record, engine
/// summary and insights), so sessions older than the recent list work.
class SessionSummaryFlow extends StatefulWidget {
  const SessionSummaryFlow({super.key, required this.deps, required this.uuid});
  final GymDeps deps;
  final String uuid;
  @override
  State<SessionSummaryFlow> createState() => _SessionSummaryFlowState();
}

class _SessionSummaryFlowState extends State<SessionSummaryFlow>
    with _StrainRepaint<SessionSummaryFlow> {
  @override
  GymDeps get _strainDeps => widget.deps;

  /// Looked up once; null = unknown or deleted (the gone screen). Production
  /// always has a store (AppServices.store is required); a null one only
  /// happens in tests and reads as "not found".
  SessionSummaryView? _view;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The view is built from the stored workout; again when a strain value
  /// arrives.
  @override
  void _onStrain() {
    if (mounted) setState(_load);
  }

  void _load() {
    _view = null;
    final deps = widget.deps;
    final e = deps.engine;
    final store = deps.store;
    final w = store?.workout(widget.uuid);
    final summary = e.summaryOrNull(widget.uuid);
    final insights = e.insightsOrNull(widget.uuid);
    if (store == null || w == null || summary == null || insights == null) {
      return;
    }
    final units = {
      for (final x in deps.catalog.exercises) x.id: unitOfKind(x.load),
    };
    final startedAt = localOf(w.startedAtMs, w.tzOffsetMin);
    _view = sessionSummaryViewOf(
      insights,
      summary,
      type: workoutTypeOf(w.typeId),
      startedAt: startedAt,
      gymName: e.gym(w.gymId)?.name ?? '',
      weekTypes: weekTypesAsOf(store.workouts(), widget.uuid, startedAt),
      unitByExercise: units,
      mode: SummaryMode.history,
      strain: deps.strainOf(widget.uuid),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    if (view == null) return const _WorkoutGone();
    return SessionSummaryScreen(
      view: view,
      onOpenStrain: widget.deps.openStrain(widget.uuid),
      onDone: () => Navigator.of(context).pop(),
    );
  }
}

/// Gym setup over the engine: a working copy, saved on Save. First run
/// starts from the condo preset (plan 4.3, Q14).
/// "Gym N" with the lowest N not already used (B30): deleting one gym and
/// adding another never repeats a name.
String nextGymName(Iterable<String> existing) {
  final used = existing.toSet();
  var n = 1;
  while (used.contains('Gym $n')) {
    n++;
  }
  return 'Gym $n';
}

class GymFlow extends StatefulWidget {
  const GymFlow({
    super.key,
    required this.deps,
    this.gym,
    this.firstRun = false,
    required this.onSaved,
    this.asRoute = false,
  });
  final GymDeps deps;
  final eng.Gym? gym;
  final bool firstRun;

  /// Pushed from Settings (B28): a back button, and a guard before leaving
  /// with unsaved kit ticks. False for the first-run root and in tests that
  /// mount the editor directly.
  final bool asRoute;

  /// The saved gym's id; the root makes it the current gym.
  final ValueChanged<String> onSaved;
  @override
  State<GymFlow> createState() => _GymFlowState();
}

class _GymFlowState extends State<GymFlow> {
  late eng.Gym _gym;

  void _use(eng.Gym g) => _gym = g;

  /// The kit a never-stored gym started with (its preset). Ticks only count
  /// as unsaved when they differ from this.
  Set<String> _startKit = {};

  void _start(eng.Gym g) {
    _use(g);
    _startKit = {...g.equipmentIds};
  }

  @override
  void initState() {
    super.initState();
    _start(widget.gym ?? widget.deps.engine.gymFromPreset('condo'));
  }

  /// Loads with a weight list he can edit (P1-2), by catalog load kind.
  static const _listed = {'dumbbell', 'stack'};

  /// Equipment some exercise actually loads (a stack nothing uses, like the
  /// condo's bench with overhead cable today, gets no weights row).
  late final Set<String> _loaded = {
    for (final x in widget.deps.catalog.exercises)
      for (final set in x.equipmentSets)
        for (final id in set) id,
  };

  List<WeightRow> _weightRows() {
    final cat = widget.deps.catalog;
    return [
      for (final e in cat.equipment)
        if (_listed.contains(e.load) &&
            _gym.has(e.id) &&
            _loaded.contains(e.id))
          () {
            final own = _gym.kit[e.id]?.weightsG ?? const <int>[];
            return WeightRow(
              id: e.id,
              name: e.name,
              weightsG: own.isNotEmpty
                  ? own
                  : eng.defaultWeightsFor(e.id, e.load),
              // Pairs only for dumbbells; a wall ball or kettlebell is one.
              perHand: e.id == 'dumbbells',
              fromDefaults: own.isEmpty,
            );
          }(),
    ];
  }

  Future<void> _editWeights(String id) async {
    final row = _weightRows().firstWhere((r) => r.id == id);
    final list = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute(builder: (_) => WeightListScreen(row: row)),
    );
    if (list == null || list.isEmpty || !mounted) return;
    // The editor's Save keeps: a gym already stored gets the list at once
    // (review of #39: leaving via Today or another gym lost it). A new gym
    // (first run) is stored by its own Save, with the list in it.
    final stored = widget.deps.engine.gym(_gym.id);
    // Only for kit already stored: an unsaved tick waits for the floor Save.
    if (stored != null && stored.has(id)) {
      widget.deps.engine.saveGym(stored.withWeights(id, list));
      widget.deps.persist?.call();
    }
    setState(() => _gym = _gym.withWeights(id, list));
  }

  /// The saved copy of the gym being edited, or null (first run, new gym).
  eng.Gym? get _stored => widget.deps.engine.gym(_gym.id);

  /// Kit ticks, presets and a new gym wait for Save; weights, plates and
  /// rename are written at once. So "unsaved" = the kit differs from the
  /// stored gym, or the gym is not stored yet.
  bool get _hasUnsaved {
    final s = _stored;
    if (s == null) return true;
    final a = _gym.equipmentIds;
    final b = s.equipmentIds;
    return a.length != b.length || !a.containsAll(b);
  }

  /// Ticks that a gym switch or add would drop: a never-saved gym counts
  /// when its kit differs from the preset it started from; a saved one when its kit differs from the stored.
  bool get _hasUnsavedTicks {
    if (_stored != null) return _hasUnsaved;
    final a = _gym.equipmentIds;
    return a.length != _startKit.length || !a.containsAll(_startKit);
  }

  Future<bool> _askLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('Your kit changes are not saved yet.'),
        actions: [
          TextButton(
            key: const Key('gym.guard.keep'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            key: const Key('gym.guard.discard'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Ledger.error),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return leave == true;
  }

  /// Rename now, for a saved gym: only the name is written (an unsaved kit
  /// tick waits for the floor Save), so history shows the new name at once.
  Future<void> _rename() async {
    final text = TextEditingController(text: _gym.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename gym'),
        content: TextField(
          key: const Key('gym.rename.field'),
          controller: text,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('gym.rename.save'),
            onPressed: () => Navigator.of(ctx).pop(text.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    // Not disposed here: the dialog is still animating out (as askNumber).
    final next = name?.trim();
    if (next == null || next.isEmpty || next == _gym.name || !mounted) return;
    final stored = _stored;
    if (stored != null) {
      widget.deps.engine.saveGym(stored.copyWith(name: next));
      widget.deps.persist?.call();
    }
    setState(() => _gym = _gym.copyWith(name: next));
  }

  /// Delete a saved gym after a confirm. Its workouts stay in history (with
  /// "Deleted gym" where its name was). Never the last gym.
  Future<void> _delete() async {
    final stored = _stored;
    final others = [
      for (final g in widget.deps.engine.gyms())
        if (g.id != _gym.id) g,
    ];
    if (stored == null || others.isEmpty) return;
    // A paused (or unfinished) workout still points at this gym and would
    // resume onto a gym that is gone: finish or discard it first.
    String? blocked;
    try {
      final text = await widget.deps.port.readPendingJournal();
      final head = text == null ? null : eng.readJournal(text).last;
      if (head != null && head.gymId == stored.id) {
        blocked = 'Finish or discard the paused workout first';
      }
    } on Object {
      blocked = 'Could not check for a paused workout. Try again';
    }
    if (!mounted) return;
    if (blocked != null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Can\u2019t delete ${stored.name} yet'),
          content: Text('$blocked.'),
          actions: [
            TextButton(
              key: const Key('gym.delete.blocked'),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${stored.name}?'),
        content: const Text(
          'Its kit list and weights go. Workouts you logged here stay in '
          'your history.',
        ),
        actions: [
          TextButton(
            key: const Key('gym.delete.keep'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            key: const Key('gym.delete.confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Ledger.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    widget.deps.engine.deleteGym(stored.id);
    widget.deps.persist?.call();
    // Back to the gym the tab opened on if it is still there.
    final next = others.firstWhere(
      (g) => g.id == widget.gym?.id,
      orElse: () => others.first,
    );
    setState(() => _use(next));
    widget.onSaved(next.id);
  }

  /// Bar weight and plate pairs rows (0.3 P1), only with the flag on and the
  /// kit ticked: a bar shows its weight, the plates their pairs.
  List<PlateRow> _plateRows() {
    if (!Features.plateMath) return const [];
    final cat = widget.deps.catalog;
    return [
      for (final e in cat.equipment)
        if (_gym.has(e.id) && (e.load == 'barbell' || e.id == 'plates'))
          () {
            final own = _gym.kit[e.id]?.weightsG ?? const <int>[];
            if (e.id == 'plates') {
              return PlateRow(
                id: e.id,
                name: e.name,
                summary: platePairsSummary(own),
                fromDefaults: own.isEmpty,
              );
            }
            final bar = own.isNotEmpty && own.first > 0
                ? own.first
                : c2.standardBarG;
            return PlateRow(
              id: e.id,
              name: '${e.name} bar',
              summary: '${kg(bar)} kg',
              fromDefaults: own.isEmpty,
            );
          }(),
    ];
  }

  Future<void> _editPlates(String id) async {
    final own = _gym.kit[id]?.weightsG ?? const <int>[];
    List<int>? list;
    if (id == 'plates') {
      list = await Navigator.of(context).push<List<int>>(
        MaterialPageRoute(builder: (_) => PlatePairsScreen(pairsG: own)),
      );
    } else {
      final v = await askNumber(
        context,
        title: 'Bar weight',
        unit: 'kg',
        decimals: true,
        initial: (own.isNotEmpty ? own.first : c2.standardBarG) / 1000,
        max: 60,
      );
      if (v != null && v > 0) list = [(v * 1000).round()];
    }
    final chosen = list;
    if (chosen == null || !mounted) return;
    // Saved at once for a stored gym, as for the weight lists.
    final stored = widget.deps.engine.gym(_gym.id);
    if (stored != null && stored.has(id)) {
      widget.deps.engine.saveGym(stored.withWeights(id, chosen));
      widget.deps.persist?.call();
    }
    setState(() => _gym = _gym.withWeights(id, chosen));
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.deps.catalog;
    final gyms = widget.deps.engine.gyms();
    final screen = GymSetupScreen(
      gyms: [
        // Stored order, with the edited copy in its own place (B29); a new
        // unsaved gym goes last.
        for (final g in gyms)
          g.id == _gym.id
              ? GymView(id: _gym.id, name: _gym.name, kit: _gym.equipmentIds)
              : GymView(id: g.id, name: g.name, kit: g.equipmentIds),
        if (!gyms.any((g) => g.id == _gym.id))
          GymView(id: _gym.id, name: _gym.name, kit: _gym.equipmentIds),
      ],
      currentGymId: _gym.id,
      kit: _gym.equipmentIds,
      equipment: [
        for (final e in cat.equipment)
          if (e.id != eng.bodyweight) KitItem(e.id, e.name),
      ],
      presets: [for (final p in cat.presets) PresetView(p.id, p.name)],
      weights: _weightRows(),
      plateRows: _plateRows(),
      onEditPlates: _editPlates,
      firstRun: widget.firstRun,
      onToggle: (id) => setState(() => _gym = _gym.toggle(id)),
      // A preset only pre-ticks (plan 4.3): it adds its kit, and everything
      // he already set (ticks, dumbbell pairs, stack weights) is kept.
      onPreset: (id) => setState(() {
        final fresh = widget.deps.engine.gymFromPreset(id);
        _use(_gym.copyWith(kit: {...fresh.kit, ..._gym.kit}));
      }),
      onEditWeights: _editWeights,
      // 0.3 S1: only for a gym already saved (its kit decides the lifts).
      onStartingWeights:
          widget.firstRun || widget.deps.engine.gym(_gym.id) == null
          ? null
          : () => openStartingWeights(context, widget.deps, _gym.id),
      onRename: _stored == null ? null : _rename,
      onDelete: _stored == null || gyms.length < 2 ? null : _delete,
      onPickGym: (id) async {
        // Switching gym would drop unsaved ticks: ask first.
        if (_hasUnsavedTicks && !await _askLeave()) return;
        if (!mounted) return;
        setState(() => _use(widget.deps.engine.gym(id) ?? _gym));
      },
      // A new gym starts from the condo preset; he fixes what differs.
      onAddGym: () async {
        if (_hasUnsavedTicks && !await _askLeave()) return;
        if (!mounted) return;
        setState(
          () => _start(
            widget.deps.engine.gymFromPreset(
              'condo',
              name: nextGymName(gyms.map((g) => g.name)),
            ),
          ),
        );
      },
      onSave: () {
        widget.deps.engine.saveGym(_gym);
        // B11: the backup snapshot follows the save, not only app hide.
        widget.deps.persist?.call();
        widget.onSaved(_gym.id);
        // Pushed from Settings: Save closes the editor.
        if (widget.asRoute && mounted) Navigator.of(context).pop();
      },
    );
    if (!widget.asRoute) return screen;
    return PopScope(
      // System back and the back button both land here (maybePop); Save
      // closes with pop(), which does not ask.
      canPop: !_hasUnsaved,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _askLeave() && mounted) nav.pop();
      },
      child: Scaffold(
        backgroundColor: Ledger.bg,
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  key: const Key('gym.back'),
                  tooltip: 'Back',
                  icon: const LaneIcon(LaneIcons.back, color: Ledger.text),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: screen,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the starting weights for [gymId] (0.3 S1); every change persists
/// the backup snapshot.
Future<void> openStartingWeights(
  BuildContext context,
  GymDeps deps,
  String gymId,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => StartingWeightsFlow(
      engine: deps.engine,
      gymId: gymId,
      persist: deps.persist,
    ),
  ),
);

/// A short reason for a banner: the port's refusal code, else the type.
String _reason(Object e) =>
    e is WorkoutPortException ? e.code : e.runtimeType.toString();

/// Deletes [uuid] from history and offers Undo for 10 seconds on the ROOT
/// ScaffoldMessenger [messenger] (captured before any pop, so the snackbar
/// outlives the route that asked). Returns false when nothing was deleted.
/// Rotation moves back only when the flag is on; UNDO hands the engine the
/// rotation it returned. Every change persists the backup snapshot.
bool deleteWorkoutWithUndo(
  GymDeps deps,
  ScaffoldMessengerState messenger,
  String uuid,
  VoidCallback? onChanged,
) {
  final eng.DeletedWorkout? d;
  final before = deps.siblingTimesOf(uuid);
  try {
    d = deps.engine.deleteWorkout(uuid, rotation: Features.rotation);
  } on Object catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Could not delete: ${_reason(e)}.')),
    );
    return false;
  }
  if (d == null) return false;
  // The value goes with the workout; UNDO puts it back (Health Supreme does
  // not resend an unchanged score).
  final removedStrain = deps.strain?.remove(uuid);
  deps.persist?.call();
  deps.healthSync(uuid);
  deps.siblingDeleted(uuid, before);
  onChanged?.call();
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: const Text('Workout deleted'),
        duration: const Duration(seconds: 10),
        // An action keeps a snackbar up until dismissed unless told not to.
        persist: false,
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () {
            try {
              final ok = deps.engine.undoDelete(
                uuid,
                rotationBefore: d!.rotationBefore,
                ledgerEntryBefore: d.ledgerEntryBefore,
              );
              deps.persist?.call();
              if (ok) {
                deps.healthSync(uuid);
                if (removedStrain != null) {
                  unawaited(
                    removedStrain
                        .then((r) => r == null ? false : deps.strain!.apply(r))
                        .catchError((Object e) {
                          debugPrint('session strain: restore failed ($e)');
                          return false;
                        }),
                  );
                }
                deps.siblingEnded(uuid);
              }
              onChanged?.call();
              if (!ok) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Nothing to undo.')),
                );
              }
            } on Object catch (e) {
              messenger.showSnackBar(
                SnackBar(content: Text('Could not undo: ${_reason(e)}.')),
              );
            }
          },
        ),
      ),
    );
  return true;
}

/// One stored workout: its sets (tap one to change reps or load, or remove
/// it) and Delete. Every save is one engine.editWorkout; the totals are read
/// back from the store, so they cannot drift from what was saved.
class WorkoutDetailFlow extends StatefulWidget {
  const WorkoutDetailFlow({
    super.key,
    required this.deps,
    required this.uuid,
    this.onChanged,
  });
  final GymDeps deps;
  final String uuid;

  /// Called after a delete, undo or edit (Today rebuilds its list).
  final VoidCallback? onChanged;

  @override
  State<WorkoutDetailFlow> createState() => _WorkoutDetailFlowState();
}

class _WorkoutDetailFlowState extends State<WorkoutDetailFlow>
    with _StrainRepaint<WorkoutDetailFlow> {
  GymDeps get _deps => widget.deps;
  @override
  GymDeps get _strainDeps => _deps;

  void _saved() {
    _deps.persist?.call();
    _deps.healthSync(widget.uuid);
    _deps.siblingEdited(widget.uuid);
    widget.onChanged?.call();
    if (mounted) setState(() {});
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));
  }

  void _edit(String setId, int? loadG, int reps) {
    try {
      _deps.engine.editWorkout(widget.uuid, [
        eng.WorkoutEdit.setValues(setId, loadG: loadG, reps: reps),
      ]);
      _saved();
    } on Object catch (e) {
      _say('Could not save: ${_failure(e)}.');
    }
  }

  /// D2: "Halve these". One engine.editWorkout (the history set-edit path),
  /// then the same _saved() as a manual edit (persist + healthSync). The
  /// card is answered for this workout; Undo puts the exact loads back
  /// through the same path and lets the card show again.
  void _halve(List<eng.HalveLine> lines) {
    final st = _deps.store;
    if (st == null) return;
    final edits = eng.halveEdits(lines);
    // Answer first: if the dismiss write fails nothing is halved, and if the
    // edit fails the answer is taken back, so a retry can never halve twice.
    try {
      eng.dismissPerHand(st, widget.uuid);
    } on Object catch (e) {
      _say('Could not save: ${_failure(e)}.');
      return;
    }
    try {
      _deps.engine.editWorkout(widget.uuid, edits);
    } on Object catch (e) {
      try {
        eng.restorePerHand(st, widget.uuid);
      } on Object catch (_) {
        // Best effort: the edit failed, so nothing was halved either way.
      }
      _say('Could not save: ${_failure(e)}.');
      return;
    }
    try {
      _saved();
      if (!mounted) return;
      final n = edits.length;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            key: const Key('halve.snack'),
            content: Text('Halved $n ${n == 1 ? 'set' : 'sets'}.'),
            duration: const Duration(seconds: 10),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => _undoHalve(lines),
            ),
          ),
        );
    } on Object catch (e) {
      _say('Could not save: ${_failure(e)}.');
    }
  }

  void _undoHalve(List<eng.HalveLine> lines) {
    final st = _deps.store;
    if (st == null) return;
    try {
      _deps.engine.editWorkout(widget.uuid, eng.undoHalveEdits(lines));
      eng.restorePerHand(st, widget.uuid);
      _saved();
    } on Object catch (e) {
      _say('Could not undo: ${_failure(e)}.');
    }
  }

  /// "They're right": the card never shows for this workout again. Writes
  /// only the dismissed flag, never his sets.
  void _keep() {
    final st = _deps.store;
    if (st == null) return;
    eng.dismissPerHand(st, widget.uuid);
    if (mounted) setState(() {});
  }

  void _remove(String setId) {
    try {
      _deps.engine.editWorkout(widget.uuid, [eng.WorkoutEdit.removeSet(setId)]);
      _saved();
    } on Object catch (e) {
      _say('Could not remove: ${_failure(e)}.');
    }
  }

  static String _failure(Object e) =>
      e is ArgumentError ? '${e.message}' : _reason(e);

  void _delete() {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    if (deleteWorkoutWithUndo(
      _deps,
      messenger,
      widget.uuid,
      widget.onChanged,
    )) {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _deps.store?.workout(widget.uuid);
    if (w == null) {
      // Deleted or unknown: nothing to show (a delete pops this route).
      return const Scaffold(backgroundColor: Lit.ground, body: SizedBox());
    }
    final gymName = _deps.engine.gym(w.gymId)?.name ?? '';
    final card = eng.halveCardFor(
      w,
      _deps.catalog,
      _deps.store!,
      (id) => _deps.engine.loadSteps(gymId: w.gymId, exerciseId: id).loadsG,
    );
    return WorkoutDetailScreen(
      view: workoutDetailOf(
        w,
        gymName: gymName,
        catalog: _deps.catalog,
        strain: _deps.strainOf(widget.uuid),
        strainWaiting: _deps.strainWaitingFor(widget.uuid),
      ),
      halveLines: card == null
          ? null
          : [
              for (final l in card)
                HalveLineView(name: l.name, logged: l.loggedText, to: l.toText),
            ],
      onHalve: card == null ? null : () => _halve(card),
      onKeep: card == null ? null : _keep,
      onOpenStrain: _deps.openStrain(widget.uuid),
      onDelete: _delete,
      onEditSet: _edit,
      onRemoveSet: _remove,
      onSummary: Features.summary
          ? () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    SessionSummaryFlow(deps: _deps, uuid: widget.uuid),
              ),
            )
          : null,
    );
  }
}
