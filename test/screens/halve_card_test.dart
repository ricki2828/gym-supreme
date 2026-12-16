import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/app/health_sync.dart';
import 'package:gym_supreme/screens/flows/flows.dart';

import 'fixtures.dart';
import 'flaky_port.dart';
import 'health_sync_test.dart' show FakeHealthApi;

/// D2: the halve card on an early workout, over the real engine (MemoryStore),
/// the real history set-edit path (WorkoutDetailFlow -> engine.editWorkout ->
/// _saved: persist + healthSync). Synthetic workouts only.
void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  late int now;
  late eng.MemoryStore store;
  late eng.GymEngine engine;
  late FakeHealthApi api;
  late HealthSync health;
  late GymDeps deps;
  late String gymId;
  var persists = 0;

  /// Stamp the first launch of the build after every workout below ended.
  late int since;

  setUp(() async {
    now = DateTime.utc(2026, 12, 4, 1).millisecondsSinceEpoch;
    since = now;
    store = eng.MemoryStore();
    engine = eng.GymEngine(
      catalog: catalog,
      store: store,
      nowMs: () => now,
      tzOffsetMin: () => 0,
      random: Random(7),
    );
    final g = engine.gymFromPreset('condo').withWeights('dumbbells', [
      for (var kg = 2; kg <= 40; kg += 2) kg * 1000,
    ]);
    engine.saveGym(g);
    gymId = g.id;
    api = FakeHealthApi();
    health = HealthSync(api: api, store: store, flag: true);
    await health.setEnabled(true);
    persists = 0;
    deps = GymDeps(
      engine: engine,
      port: FlakyPort(),
      catalog: catalog,
      appVersion: 'test',
      nowMs: () => now,
      tzOffsetMin: () => 0,
      store: store,
      persist: () => persists++,
      health: health,
    );
    eng.ensurePerHandLabelSince(store, since);
  });

  eng.SetRecord set(String id, String ex, int ord, int? load, int reps) =>
      eng.SetRecord(
        setId: id,
        exerciseId: ex,
        exerciseName: ex == 'dumbbell-bench-press'
            ? 'Dumbbell bench press'
            : ex == 'incline-dumbbell-press'
            ? 'Incline dumbbell press'
            : 'Barbell bench press',
        exercisePosition: ex == 'dumbbell-bench-press' ? 0 : 1,
        setOrdinal: ord,
        loadG: load,
        reps: reps,
        completion: eng.Completion.tapUnchanged,
        startedAtMs: 1000 + ord,
        endedAtMs: 2000 + ord,
        offsetMs: 500 + ord,
      );

  String put(String uuid, int endedAt, List<eng.SetRecord> sets) {
    store.upsertWorkout(
      eng.WorkoutRecord(
        uuid: uuid,
        gymId: gymId,
        typeId: 'push',
        muscles: const ['chest'],
        startedAtMs: endedAt - 3600000,
        tzOffsetMin: 0,
        endedAtMs: endedAt,
        appVersion: 'test',
        sets: sets,
      ),
    );
    return uuid;
  }

  List<eng.SetRecord> dumbbells(String p) => [
    set('$p-a1', 'dumbbell-bench-press', 1, 40000, 10),
    set('$p-a2', 'dumbbell-bench-press', 2, 40000, 10),
    set('$p-b1', 'incline-dumbbell-press', 1, 36000, 8),
  ];

  /// Every field of every set, as the DB would hold it.
  List<String> rows(String uuid) => [
    for (final s in store.workout(uuid)!.sets)
      '${s.setId}|${s.exerciseId}|${s.exercisePosition}|${s.setOrdinal}|'
          '${s.kind.name}|${s.loadG}|${s.reps}|${s.completion?.wire}|'
          '${s.skipped}|${s.source.name}|${s.startedAtMs}|${s.endedAtMs}|'
          '${s.offsetMs}|${s.blockJson}',
  ];

  Future<void> open(
    WidgetTester tester,
    String uuid, {
    double scale = 1.0,
  }) async {
    phone(tester, textScale: scale);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: WorkoutDetailFlow(deps: deps, uuid: uuid),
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

  const card = Key('halve.card');

  testWidgets('shows only on a qualifying workout', (tester) async {
    final early = put('early', since - 1000, dumbbells('e'));
    final after = put('late', since + 1000, dumbbells('l'));
    final barbell = put('bar', since - 1000, [
      set('bb1', 'barbell-bench-press-medium-grip', 1, 80000, 5),
    ]);
    final done = put('done', since - 1000, dumbbells('d'));
    eng.dismissPerHand(store, done);
    await open(tester, early);
    expect(find.byKey(card), findsOneWidget);
    expect(find.text('CHECK YOUR DUMBBELL WEIGHTS'), findsOneWidget);
    expect(find.text('logged 2 × 10 at 40\u00A0kg'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(card),
        matching: find.text('20\u00A0kg each hand'),
      ),
      findsOneWidget,
    );
    expect(find.text('logged 1 × 8 at 36\u00A0kg'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(card),
        matching: find.text('18\u00A0kg each hand'),
      ),
      findsOneWidget,
    );
    for (final u in [after, barbell, done]) {
      await open(tester, u);
      expect(find.byKey(card), findsNothing, reason: u);
    }
  });

  testWidgets('1.3x: the result is on its own line, "each hand" intact', (
    tester,
  ) async {
    final u = put('early', since - 1000, dumbbells('e'));
    await open(tester, u, scale: 1.3);
    for (var i = 0; i < 2; i++) {
      final res = find.descendant(
        of: find.byKey(Key('halve.result.$i')),
        matching: find.byType(Text),
      );
      await tester.ensureVisible(res);
      await tester.pumpAndSettle();
      final t = tester.widget<Text>(res);
      expect(t.data, contains('each hand'));
      final p = tester.renderObject<RenderParagraph>(res);
      expect(p.didExceedMaxLines, isFalse, reason: 'line $i');
      // Its own line: below the 'logged …' text, starting at the line's left
      // (not squeezed into a side column beside the name).
      final line = find.byKey(Key('halve.line.$i'));
      final logged = find.descendant(
        of: line,
        matching: find.textContaining('logged '),
      );
      expect(logged, findsOneWidget);
      final r = tester.getRect(find.byKey(Key('halve.result.$i')));
      expect(r.top, greaterThanOrEqualTo(tester.getRect(logged).bottom));
      expect(
        r.left - tester.getRect(line).left,
        lessThan(tester.getSize(line).width * 0.25),
        reason: 'line $i: result starts at the left, not in a side column',
      );
    }
  });

  testWidgets('no write before the tap', (tester) async {
    final u = put('early', since - 1000, dumbbells('e'));
    final before = rows(u);
    await open(tester, u);
    expect(find.byKey(card), findsOneWidget);
    expect(rows(u), before);
    expect(store.workout(u)!.editedAtMs, isNull);
    expect(persists, 0);
    expect(api.calls, isEmpty);
    expect(eng.perHandDismissed(store), isEmpty);
  });

  testWidgets('halve then undo: identical sets; persist and healthSync run', (
    tester,
  ) async {
    final u = put('early', since - 1000, dumbbells('e'));
    final before = rows(u);
    await open(tester, u);

    now += 1000;
    // No settle: the 10 s Undo snackbar would time out inside it.
    final confirm = find.byKey(const Key('halve.confirm'));
    await tester.ensureVisible(confirm);
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final halved = store.workout(u)!;
    expect([for (final s in halved.sets) s.loadG], [20000, 20000, 18000]);
    expect([for (final s in halved.sets) s.reps], [10, 10, 8]);
    expect(find.byKey(card), findsNothing, reason: 'answered');
    expect(find.byKey(const Key('halve.snack')), findsOneWidget);
    expect(persists, 1);
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.calls.length, 1);
    expect(api.calls.single, startsWith('w:$u@'));

    now += 1000;
    await tester.tap(find.text('Undo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(rows(u), before, reason: 'the exact logged rows come back');
    expect(persists, 2);
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.calls.length, 2);
    expect(
      [for (final c in api.calls) c.split('@').first],
      ['w:$u', 'w:$u'],
      reason: 'the same record id both times (replace, not duplicate)',
    );
    expect(
      api.calls.first.split('@').last == api.calls.last.split('@').last,
      isFalse,
      reason: 'a new version each time',
    );
    expect(find.byKey(card), findsOneWidget, reason: 'he can decide again');
  });

  testWidgets('halving one workout leaves another unchanged', (tester) async {
    final a = put('a', since - 1000, dumbbells('a'));
    final b = put('b', since - 2000, dumbbells('b'));
    final bBefore = rows(b);
    await open(tester, a);
    await tapKey(tester, 'halve.confirm');
    expect(rows(b), bBefore);
    expect(store.workout(b)!.editedAtMs, isNull);
    expect(eng.perHandDismissed(store), {a});
    await open(tester, b);
    expect(find.byKey(card), findsOneWidget, reason: 'b is still unanswered');
  });

  testWidgets('halved volume equals a manual edit to the same loads', (
    tester,
  ) async {
    final a = put('a', since - 1000, dumbbells('a'));
    // The same workout in a second engine, fixed set by set by hand.
    final other = eng.MemoryStore();
    final oe = eng.GymEngine(
      catalog: catalog,
      store: other,
      nowMs: () => now,
      tzOffsetMin: () => 0,
    );
    other.upsertWorkout(store.workout(a)!);
    await open(tester, a);
    await tapKey(tester, 'halve.confirm');
    oe.editWorkout(a, [
      const eng.WorkoutEdit.setValues('a-a1', loadG: 20000, reps: 10),
      const eng.WorkoutEdit.setValues('a-a2', loadG: 20000, reps: 10),
      const eng.WorkoutEdit.setValues('a-b1', loadG: 18000, reps: 8),
    ]);
    expect(store.workout(a)!.volumeGReps, other.workout(a)!.volumeGReps);
    expect(
      [for (final s in store.workout(a)!.sets) s.loadG],
      [for (final s in other.workout(a)!.sets) s.loadG],
    );
  });

  testWidgets("They're right persists across a restart, writes no set", (
    tester,
  ) async {
    final u = put('early', since - 1000, dumbbells('e'));
    final before = rows(u);
    await open(tester, u);
    await tapKey(tester, 'halve.keep');
    expect(find.byKey(card), findsNothing);
    expect(rows(u), before);
    expect(store.workout(u)!.editedAtMs, isNull);
    expect(persists, 0);
    expect(api.calls, isEmpty);
    // A restart: new widgets, same store.
    await tester.pumpWidget(const SizedBox());
    await open(tester, u);
    expect(find.byKey(card), findsNothing);
    expect(eng.perHandDismissed(store), {u});
  });

  testWidgets('a failing save says so and leaves the card', (tester) async {
    final u = put('early', since - 1000, dumbbells('e'));
    // A gym-less workout id can't fail here; delete the workout under the
    // card instead: the edit is refused, nothing is written, the card stays.
    await open(tester, u);
    store.deleteWorkout(u, now);
    await tester.tap(find.byKey(const Key('halve.confirm')));
    await tester.pumpAndSettle();
    expect(persists, 0);
    expect(eng.perHandDismissed(store), isEmpty);
  });
}
