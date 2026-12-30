import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'app/db_probe.dart';
import 'app/diagnostics_screen.dart';
import 'app/e2e_driver.dart';
import 'app/feature_flags.dart';
import 'app/flavor.dart';
import 'app/screen_awake.dart';
import 'app/sibling_backfill.dart';
import 'app/sibling_signal.dart';
import 'app/services.dart';
import 'app/workout_port.dart';
import 'platform/deep_links.dart';
import 'platform/health_app.dart';
import 'platform/hs_brief.dart';
import 'platform/platform_api.g.dart' show VoiceApi, voiceEvents;
import 'screens/flows/flows.dart';
import 'screens/voice_hold.dart' show VoiceLink;
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Light theme (spec v2 section 7): dark system-bar icons on the bg colour,
  // including screens with no AppBar.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Ledger.bg,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Ledger.bg,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  // ignore: avoid_print
  print(probeSqlite());
  // ignore: avoid_print
  print(featuresLogLine());
  final AppServices services;
  try {
    services = await bootstrap();
  } on Object catch (e, st) {
    // A blank app is the worst outcome: show what broke and how to report it.
    // ignore: avoid_print
    print('GymSupreme/boot failed: $e\n$st');
    runApp(BootErrorApp(error: '$e'));
    return;
  }
  runApp(GymSupremeApp(services: services));
}

/// Shown when the app cannot start (e.g. a database from a newer build, or
/// a full disk). Offers to share the error text; nothing is deleted.
class BootErrorApp extends StatelessWidget {
  const BootErrorApp({super.key, required this.error, this.port});

  final String error;
  final WorkoutPort? port;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: gymAppTheme(),
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Gym Supreme couldn't start",
                  key: const Key('boot.error'),
                  style: RunSoloType.title28.copyWith(color: Lit.ink),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Your workouts have not been deleted. Share this error with '
                  'support, then try again after the next update.',
                ),
                const SizedBox(height: 12),
                SelectableText(error, style: TextStyle(color: Lit.inkQuiet)),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => (port ?? PigeonWorkoutPort())
                      .shareFile(
                        'gym-supreme-boot-error.txt',
                        'text/plain',
                        '$buildLabel\n$error',
                      )
                      .catchError((Object _) {}),
                  child: const Text('Share error'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class GymSupremeApp extends StatefulWidget {
  const GymSupremeApp({super.key, required this.services});

  final AppServices services;

  @override
  State<GymSupremeApp> createState() => _GymSupremeAppState();
}

class _GymSupremeAppState extends State<GymSupremeApp> {
  late final AppLifecycleListener _life;
  final _nav = GlobalKey<NavigatorState>();
  final _healthBrief = HsBriefReader();
  final _links = ChannelLinkSource();

  @override
  void initState() {
    super.initState();
    // WAL checkpoint whenever the app leaves the screen (plan 7, B6).
    _life = AppLifecycleListener(
      // onHide always precedes onPause on Android; one snapshot per backgrounding.
      onHide: widget.services.persist,
      onResume: () {
        _takeLaunchCommand();
        _importWeights();
        // Re-reads whether Health Supreme is installed, then drains.
        unawaited(widget.services.strainSync?.start());
        _backfillSiblings();
        unawaited(widget.services.coachSync?.sync());
        unawaited(widget.services.bestSync?.sync());
      },
    );
    _takeLaunchCommand();
    _importWeights();
    // Health Supreme's session strain: what arrived while the app was closed.
    unawaited(widget.services.strainSync?.start());
    _backfillSiblings();
    unawaited(widget.services.coachSync?.sync());
    unawaited(widget.services.bestSync?.sync());
  }

  /// Health Supreme learns of workouts finished before it could be told: the
  /// last 30 days, once per Health Supreme install (a cheap status read on
  /// every other start and resume). Fire and forget.
  void _backfillSiblings() {
    // A restore is pending: the store is a temporary empty one, and finding
    // nothing in it must not count as "done for this install".
    if (widget.services.restorePending) return;
    unawaited(
      SiblingBackfill.run(
        signal: SiblingSignal(),
        store: widget.services.store,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// 0.4.1: new Health Connect weights into the profile, on start and on
  /// resume. Fire and forget: the UI never waits and a failure is only counted.
  void _importWeights() {
    final h = widget.services.health;
    if (h == null) return;
    unawaited(
      h.importWeights().then((changed) {
        if (changed != null) widget.services.persist();
      }),
    );
  }

  /// CI e2e hook (dogfood/debug only; the native side returns null on play).
  Future<void> _takeLaunchCommand() async {
    final host = widget.services.host;
    if (host == null || !showDiagnostics) return;
    String? cmd;
    try {
      cmd = await host.takeLaunchCommand();
    } on Object {
      return;
    }
    if (cmd != null) await E2eDriver(widget.services).run(cmd);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    return MaterialApp(
      title: 'Gym Supreme',
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      theme: gymAppTheme(),
      builder: s.restorePending
          ? (context, child) => Column(
              children: [
                const _RestorePendingBanner(),
                Expanded(child: child ?? const SizedBox()),
              ],
            )
          : null,
      home: GymRoot(
        deps: GymDeps(
          engine: s.engine,
          port: s.port,
          catalog: s.catalog,
          appVersion: s.appVersion,
          // Cut 2: history for ghost + rotation (hidden while flags are off).
          store: s.store,
          notifications: s.notifications,
          screenAwake: s.host == null ? null : HostScreenAwake(s.host!),
          // Delete, undo and every edit refresh the backup snapshot.
          persist: s.persist,
          // 0.3 H1: finish, edit, delete and undo keep Health Connect in step.
          health: s.health,
          // Health Supreme sibling signal: start/end/edit/delete, quiet without it.
          sibling: SiblingSignal(),
          // V-ui: built only when a live screen opens with the flag on.
          voiceLink: () => VoiceLink(api: VoiceApi(), events: voiceEvents()),
          // coach_nl: null unless the build has the flag.
          nlClient: s.nl?.client,
          nlLink: s.nl?.link,
          coachSync: s.coachSync,
          bestSync: s.bestSync,
          // Health Supreme session strain (band-scored; hidden when absent).
          strain: s.strain,
          // Health Supreme's cached brief (Today's Health row), opening it,
          // and gymsupreme:// links into this app.
          healthBrief: _healthBrief,
          openHealth: HealthApp.openLink,
          links: _links,
        ),
        onOpenDiagnostics: showDiagnostics
            ? () => _nav.currentState!.push(
                MaterialPageRoute<void>(
                  builder: (_) => DiagnosticsScreen(services: s),
                ),
              )
            : null,
      ),
    );
  }
}

/// Shown when the backup snapshot could not be restored this launch: the app
/// runs on a temporary store, so nothing logged now is kept.
class _RestorePendingBanner extends StatelessWidget {
  const _RestorePendingBanner();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Lit.card2,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            "Your backed-up workouts didn't load. Swipe Gym Supreme away "
            "from Recents and open it again before you log anything: "
            "workouts logged now won't be kept.",
            key: const Key('restore.pending'),
            style: TextStyle(color: Lit.ink),
          ),
        ),
      ),
    );
  }
}
