import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/app/feature_flags.dart';
import 'package:gym_supreme/screens/body_screen.dart';
import 'package:gym_supreme/screens/flows/flows.dart';
import 'package:gym_supreme/screens/history_screen.dart';
import 'package:gym_supreme/screens/live_screen.dart';
import 'package:gym_supreme/screens/notification_access.dart';
import 'package:gym_supreme/screens/picker_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/weight_list_screen.dart';
import 'package:gym_supreme/screens/workout_detail_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIconLap, LaneKitGallery;

import 'fixtures.dart';
import 'flaky_port.dart';
import 'nav_helpers.dart';
import 'progress_fixtures.dart';

/// docs/design/gym-nav-map.md, row by row: from a tab root, each screen is
/// at most two taps away, and a key (or type) on the target proves it. Every
/// test counts its taps in a comment. Flag-gated rows skip when their flag
/// is off (CI runs this file both ways).
///
/// Not asserted here, on purpose (in-session screens, see the map): Timer
/// picker (Live > menu), Post-workout and Session summary (Finish). They sit
/// behind a running session, so "two taps from a tab" does not apply; the
/// loop that reaches them is tested in flows_test.dart.
class _FakeNotifications implements NotificationAccess {
  final calls = <String>[];
  @override
  Future<bool> enabled() async => true;
  @override
  Future<bool> request() async => true;
  @override
  Future<void> openSettings() async => calls.add('settings');
  @override
  Future<bool> askedBefore() async => true;
  @override
  Future<void> markAsked() async {}
}

void main() {
  late eng.GymEngine engine;
  late eng.MemoryStore store;
  late FlakyPort port;
  late _FakeNotifications notifications;
  late GymDeps deps;
  late String gymId;
  var diagnosticsOpened = 0;

  setUp(() {
    diagnosticsOpened = 0;
    progressRunner = buildProgressInline;
    // The lift page (flag liftpage) analyses on an isolate by default, which
    // never completes under fake async: run it inline, as lift_detail_test.
    liftDetailRunner = buildLiftDetailInline;
    addTearDown(() {
      progressRunner = (i) => compute(buildProgressFrom, i);
      liftDetailRunner = (i) => compute(buildLiftDetailFrom, i);
    });
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: progressCatalog,
      store: store,
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      random: Random(5),
    );
    var gym = engine.gymFromPreset('condo');
    // A gym with plates, for the Plates row (flag `plates`).
    if (Features.plateMath) gym = gym.toggle('plates');
    engine.saveGym(gym);
    gymId = gym.id;
    for (var i = 0; i < 8; i++) {
      store.upsertWorkout(
        workout(
          'w$i',
          40 - i * 5,
          [
            set(bench, 1, 40, 8),
            set(bench, 2, 60 + i * 2.5, 5),
            set(bench, 3, 60 + i * 2.5, 5),
          ],
          gym: gymId,
          type: 'push',
        ),
      );
    }
    port = FlakyPort();
    notifications = _FakeNotifications();
    deps = GymDeps(
      engine: engine,
      port: port,
      catalog: progressCatalog,
      appVersion: 'test',
      nowMs: () => progressNow,
      tzOffsetMin: () => 0,
      store: store,
      notifications: notifications,
    );
  });

  Future<void> pumpRoot(WidgetTester tester) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: GymRoot(
          deps: deps,
          onOpenDiagnostics: () async => diagnosticsOpened++,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(Key(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('Today: the launch screen (0 taps)', (tester) async {
    await pumpRoot(tester);
    expect(find.text('GYM SUPREME'), findsOneWidget);
    // The history list moved off Today; the last workout stays as a card.
    expect(find.byType(HistoryRowTile), findsNothing);
    await revealKey(tester, 'today.last_workout');
    expect(find.byKey(const Key('today.last_workout')), findsOneWidget);
  });

  testWidgets('Today: no Diagnostics button (G5)', (tester) async {
    await pumpRoot(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home.diagnostics')), findsNothing);
  });

  testWidgets('Picker: Today > Pick muscles (1 tap)', (tester) async {
    await pumpRoot(tester);
    final entry = find.text(kPickEntry);
    await tester.ensureVisible(entry.first);
    await tester.pumpAndSettle();
    await tester.tap(entry.first);
    await tester.pumpAndSettle();
    expect(find.byType(PickerScreen), findsOneWidget);
  });

  testWidgets('Resume card and Live: Today (0 taps), Resume (1 tap)', (
    tester,
  ) async {
    // Start a session through the picker, pause it, then "restart" the app:
    // the journal on disk comes back as the Resume card.
    await pumpRoot(tester);
    final entry = find.text(kPickEntry);
    await tester.ensureVisible(entry.first);
    await tester.pumpAndSettle();
    await tester.tap(entry.first);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Chest, ')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('START PUSH'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await pumpRoot(tester);
    expect(find.textContaining('LIFT 1 OF'), findsOneWidget);
    final resume = find.text('Resume');
    await tester.ensureVisible(resume.first);
    await tester.pumpAndSettle();
    await tester.tap(resume.first);
    await tester.pumpAndSettle();
    expect(find.byType(LiveScreen), findsOneWidget);
    // Leave through Pause so the controller's ticker is disposed.
    await tester.tap(find.byKey(const Key('live.pause')));
    await tester.pumpAndSettle();
  });

  testWidgets('History: tab (1 tap)', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'History');
    expect(find.text('HISTORY'), findsOneWidget);
    expect(find.byKey(const Key('today.history_all')), findsOneWidget);
  });

  testWidgets('Last workout card opens History (1 tap)', (tester) async {
    await pumpRoot(tester);
    await revealKey(tester, 'today.last_workout');
    await tester.tap(find.byKey(const Key('today.last_workout')));
    await tester.pumpAndSettle();
    expect(find.text('HISTORY'), findsOneWidget);
  });

  testWidgets('History search: History > Search (2 taps)', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'History');
    await tapKey(tester, 'today.history_all');
    expect(find.byKey(const Key('history.search')), findsOneWidget);
  });

  testWidgets('Workout detail: History > row (2 taps)', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'History');
    await tester.tap(find.byType(HistoryRowTile).first);
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutDetailScreen), findsOneWidget);
  });

  testWidgets('Progress: tab (1 tap)', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'Progress');
    expect(find.text('PROGRESS'), findsOneWidget);
  });

  // Stats tidy: lifts sit in their muscle group. 2 taps when the group is
  // the one open on arrival, 3 when it is closed (tab, group, lift).
  testWidgets('Lift page: Progress > group > lift (at most 3 taps)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openTab(tester, 'Progress');
    await revealKey(tester, 'progress.groupHeader.Push');
    if (find.byKey(const Key('progress.group.Push')).evaluate().isEmpty) {
      await tapKey(tester, 'progress.groupHeader.Push');
    }
    await revealKey(tester, 'progress.lift.$bench');
    await tapKey(tester, 'progress.lift.$bench');
    expect(
      find.byKey(Key(Features.liftPage ? 'lift.page' : 'progress.sheet')),
      findsOneWidget,
    );
  });

  // Stats tidy C: Home's recency card opens Progress at the muscle that has
  // waited longest, its group open and the row on screen (1 tap).
  testWidgets('Muscle: Today recency card > Progress at that muscle (1 tap)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await revealKey(tester, 'today.longest');
    final line = tester
        .widget<Text>(find.byKey(const Key('today.longest')))
        .data!;
    await tapKey(tester, 'today.longest');
    // On Progress, scrolled to the muscle: "Longest without: lats, ..." →
    // the Lats row inside its open group, on screen.
    final name = line.split(': ')[1].split(',').first;
    final row = find.descendant(
      of: find.byKey(const Key('progress.groups')),
      matching: find.text(name[0].toUpperCase() + name.substring(1)),
    );
    expect(row, findsOneWidget);
    final r = tester.getRect(row);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.bottom, lessThanOrEqualTo(screen.height));
    // Used once: back to Today and into Progress again opens at the top,
    // not scrolled to the muscle.
    await openTab(tester, 'Today');
    await openTab(tester, 'Progress');
    expect(tester.takeException(), isNull);
    expect(find.text('PROGRESS'), findsOneWidget);
    final pos = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ProgressScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(pos.pixels, 0);
  });

  testWidgets('Body map: Progress > BODY section (1 scroll, 1 tap)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openTab(tester, 'Progress');
    // Scroll to the section itself, not its heading: the list is lazy and
    // the heading can be built a step before the section.
    final body = find.byType(BodySection);
    await tester.scrollUntilVisible(
      body,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(body, findsOneWidget);
  });

  testWidgets('Settings: tab (1 tap) and its rows', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    expect(find.text('SETTINGS'), findsOneWidget);
    for (final k in [
      'settings.profile',
      'settings.gyms',
      'settings.starting_weights',
      'settings.notifications',
      'home.diagnostics',
    ]) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
  });

  testWidgets('Diagnostics: Settings > Diagnostics (2 taps)', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    await tapKey(tester, 'home.diagnostics');
    expect(diagnosticsOpened, 1);
  });

  testWidgets('Diagnostics row is hidden when not wired (release)', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: GymRoot(deps: deps),
      ),
    );
    await tester.pumpAndSettle();
    await openTab(tester, 'Settings');
    expect(find.byKey(const Key('home.diagnostics')), findsNothing);
    expect(find.byKey(const Key('settings.design_kit')), findsNothing);
  });

  testWidgets('Design kit preview: Settings > last row (2 taps)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    await tapKey(tester, 'settings.design_kit');
    expect(find.byType(LaneKitGallery), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs: the selected icon alone has its lane on', (tester) async {
    await pumpRoot(tester);
    List<bool> on() => [
      for (final i in tester.widgetList<LaneIconLap>(find.byType(LaneIconLap)))
        i.on,
    ];
    expect(on(), [true, false, false, false]);
    await openTab(tester, 'Progress');
    expect(on(), [false, false, true, false]);
  });

  testWidgets('Profile: Settings > Profile (2 taps with the tab)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    await tapKey(tester, 'settings.profile');
    expect(find.byKey(const Key('profile.year')), findsOneWidget);
  });

  testWidgets('Profile: also from the Progress nudge (2 taps)', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'Progress');
    await tapKey(tester, 'progress.profile');
    expect(find.byKey(const Key('profile.year')), findsOneWidget);
  });

  testWidgets('Gyms editor: Settings > Gyms (2 taps with the tab)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openGymsEditor(tester);
    expect(find.textContaining('ON THE FLOOR'), findsOneWidget);
    expect(find.byKey(const Key('gym.back')), findsOneWidget);
  });

  testWidgets('Weight list: Settings > Gyms > Dumbbells (3 with the tab)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openGymsEditor(tester);
    final row = find.bySemanticsLabel(RegExp(r'^Dumbbells, \d'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.runAsync(
      () => Scrollable.ensureVisible(tester.element(row), alignment: 0.5),
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(WeightListScreen), findsOneWidget);
  });

  testWidgets('Starting weights: Settings > Starting weights (2 taps)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    await tapKey(tester, 'settings.starting_weights');
    expect(find.byKey(const Key('start.list')), findsOneWidget);
  });

  testWidgets('Plate pairs: Settings > Plates (2 taps), flag plates', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    await tapKey(tester, 'settings.plates');
    expect(find.byType(PlatePairsScreen), findsOneWidget);
  }, skip: !Features.plateMath);

  testWidgets('Plates row hidden without the flag', (tester) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    expect(find.byKey(const Key('settings.plates')), findsNothing);
  }, skip: Features.plateMath);

  testWidgets('Notification access: Settings > Notifications (2 taps)', (
    tester,
  ) async {
    await pumpRoot(tester);
    await openTab(tester, 'Settings');
    await tapKey(tester, 'settings.notifications');
    // An OS page, not a screen of ours: the host call is the proof.
    expect(notifications.calls, ['settings']);
  });

  testWidgets('tab labels are 13 and stay on one line at 1.3x, 360 wide', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: GymRoot(deps: deps),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Today', 'History', 'Progress', 'Settings']) {
      final p = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      expect(p.text.style?.fontSize, 13, reason: label);
      // One line is 13 x 1.3 x (18 / 13) = 23.4 high; two would be 46.8.
      expect(p.size.height, lessThan(30), reason: '$label wrapped');
    }
  });
}
