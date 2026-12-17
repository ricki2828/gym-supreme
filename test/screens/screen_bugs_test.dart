import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/app/nl_link.dart';
import 'package:gym_supreme/screens/coach_nl_link.dart';
import 'package:gym_supreme/screens/picker_screen.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/progress_screen.dart';
import 'package:gym_supreme/screens/settings_profile.dart';
import 'package:gym_supreme/screens/weight_list_screen.dart';
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';

import 'fixtures.dart';
import 'progress_fixtures.dart';

/// A link whose calls can throw, as a dropped socket or a full disk does.
class _ThrowingLink implements NlLinkApi {
  Object? startError;
  Object? statusError;
  Object? confirmError;
  @override
  bool get linked => false;
  @override
  Future<NlEnrolStart?> start() async {
    if (startError != null) throw startError!;
    return NlEnrolStart(
      nonce: 'abc123',
      pollSecret: 'ps',
      link: Uri.parse('https://t.me/bot?start=abc123'),
    );
  }

  @override
  Future<NlEnrolPhase> status(NlEnrolStart e) async {
    final err = statusError;
    statusError = null;
    if (err != null) throw err;
    return NlEnrolPhase.awaitingCode;
  }

  @override
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code) async {
    if (confirmError != null) throw confirmError!;
    return NlConfirmOutcome.ok;
  }

  @override
  Future<bool> unlink() async => true;
}

void main() {
  test('bests older than 90 days still show on Progress', () {
    final v = buildProgressFrom(
      ProgressInput(
        workouts: sixWeeks(),
        catalog: progressCatalog,
        gymNames: gymNames,
        profile: const Profile(),
        nowMs: progressNow + 200 * dayMs,
        tzOffsetMin: 0,
      ),
    );
    expect(v.pbs, isNotEmpty);
    expect(v.isEmpty, isFalse);
  });

  testWidgets('Progress draws when only old bests are left', (t) async {
    final v = buildProgressFrom(
      ProgressInput(
        workouts: sixWeeks(),
        catalog: progressCatalog,
        gymNames: gymNames,
        profile: const Profile(),
        nowMs: progressNow + 200 * dayMs,
        tzOffsetMin: 0,
      ),
    );
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        home: ProgressScreen(
          view: v,
          onOpenProfile: () {},
          onOpenLift: (_) {},
          onConfirm: (_) {},
        ),
      ),
    );
    await t.pumpAndSettle();
    // No lift in the 90-day window: the bests still show, as best-only rows
    // in their group (the first group with one opens on arrival).
    expect(v.cards, isEmpty);
    expect(v.pbs, isNotEmpty);
    final best = find.textContaining('Best set');
    await t.scrollUntilVisible(
      best.first,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(best, findsWidgets);
  });

  group('coach link', () {
    const poll = Duration(milliseconds: 50);

    Future<void> open(WidgetTester t, NlLinkApi link) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(
          theme: gymAppTheme(),
          home: NlLinkScreen(link: link, pollEvery: poll),
        ),
      );
      await t.tap(find.byKey(const Key('nl.link.start')));
      await t.pump();
      await t.pump();
    }

    testWidgets('a status call that throws does not stop the polling', (
      t,
    ) async {
      await open(t, _ThrowingLink()..statusError = StateError('socket'));
      await t.pump(poll);
      t.takeException();
      await t.pump(poll);
      await t.pump(poll);
      final code = find.byKey(const Key('nl.link.code')).evaluate().length;
      await t.pumpWidget(const SizedBox());
      expect(code, 1);
    });

    testWidgets('a confirm that throws leaves a way on', (t) async {
      await open(t, _ThrowingLink()..confirmError = StateError('disk full'));
      await t.pump(poll * 2);
      await t.enterText(find.byType(TextField), '123456');
      final button = find.byKey(const Key('nl.link.confirm'));
      await t.ensureVisible(button);
      await t.pump();
      await t.tap(button);
      await t.pump();
      await t.pump();
      t.takeException();
      expect(find.textContaining('save the link'), findsOneWidget);
      expect(find.byKey(const Key('nl.link.start')), findsOneWidget);
    });

    testWidgets('a start that throws says so', (t) async {
      await open(t, _ThrowingLink()..startError = StateError('boom'));
      t.takeException();
      expect(find.textContaining('Could not reach the coach'), findsOneWidget);
    });
  });

  testWidgets('large text, nothing picked: the gym can still be changed', (
    t,
  ) async {
    phone(t, textScale: 1.3);
    await t.pumpWidget(
      MaterialApp(
        home: PickerScreen(
          gym: condo,
          days: storyDays,
          selected: const {},
          plan: null,
          sheetExtra: const Text('ROTATION'),
        ),
      ),
    );
    expect(find.byType(GymChip), findsOneWidget);
    expect(find.text('ROTATION'), findsOneWidget);
  });

  const row = WeightRow(
    id: 'dumbbells',
    name: 'Dumbbells',
    weightsG: [10000, 12000, 14000],
    perHand: true,
  );

  testWidgets('weight chips sit side by side', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: WeightListScreen(row: row)));
    expect(t.getCenter(find.text('12')).dy, t.getCenter(find.text('10')).dy);
  });

  testWidgets('a weight that rounds to nothing is not added', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: WeightListScreen(row: row)));
    await t.tap(find.text('Add one'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('live.keypad')), '0.0004');
    await t.tap(find.byKey(const Key('live.keypad.set')));
    await t.pumpAndSettle();
    expect(find.text('SAVE · 3'), findsOneWidget);
  });

  testWidgets('filling a per-hand range says each hand', (t) async {
    phone(t);
    await t.pumpWidget(const MaterialApp(home: WeightListScreen(row: row)));
    await t.tap(find.text('Fill a range'));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.byKey(const Key('live.keypad')));
    expect(field.decoration!.suffixText, 'kg each hand');
  });

  testWidgets('the number pad keeps room for the number at 360 dp', (t) async {
    phone(t);
    t.view.physicalSize = const Size(360 * 2.625, 800 * 2.625);
    await t.pumpWidget(const MaterialApp(home: WeightListScreen(row: row)));
    await t.tap(find.text('Fill a range'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(EditableText)).width, greaterThan(90));
  });

  testWidgets('a birth year of two digits is refused out loud', (t) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        home: SettingsProfileScreen(
          initial: const Profile(),
          today: '2026-11-26',
          onSave: (_) => true,
        ),
      ),
    );
    await t.enterText(find.byKey(const Key('profile.year')), '19');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(find.textContaining('Enter a year'), findsOneWidget);
  });
}
