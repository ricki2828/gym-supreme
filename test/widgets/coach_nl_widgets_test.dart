import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/theme/app_theme.dart';
import 'package:gym_supreme/widgets/coach_nl_widgets.dart';

/// The sentence box's widgets are plain widgets over plain data. Synthetic
/// copy only.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: child,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  group('consent sheet', () {
    testWidgets('has Allow and Not now, and says it is a draft', (t) async {
      var allow = 0, no = 0;
      await pump(
        t,
        NlConsentBody(onAllow: () => allow++, onNotNow: () => no++),
      );
      expect(find.text(nlConsentDraftMarker), findsOneWidget);
      await t.tap(find.byKey(const Key('nl.allow')));
      await t.tap(find.byKey(const Key('nl.notnow')));
      expect([allow, no], [1, 1]);
    });

    test('the DRAFT marker cannot go without an approval comment', () {
      final src = File('lib/widgets/coach_nl_widgets.dart').readAsStringSync();
      final approved = RegExp(
        r'^\s*//\s*CONSENT-COPY-APPROVED:\s*\S+',
        multiLine: true,
      ).hasMatch(src);
      final marked =
          src.contains("const String nlConsentDraftMarker =\n    '") ||
          src.contains("const String nlConsentDraftMarker = '");
      // Either the marker is still there, or someone wrote who approved it.
      expect(
        marked || approved,
        isTrue,
        reason:
            'consent copy is a placeholder: keep nlConsentDraftMarker or add '
            '// CONSENT-COPY-APPROVED: <who, when>',
      );
      expect(nlConsentDraftMarker, isNotEmpty);
      expect(nlConsentBody, startsWith('Placeholder:'));
    });
  });

  group('card', () {
    testWidgets('Send is off while empty; examples fill the box', (t) async {
      final c = TextEditingController();
      var sent = 0;
      await pump(
        t,
        NlCoachCard(
          controller: c,
          onSend: () => sent++,
          onExample: (s) => c.text = s,
        ),
      );
      await t.tap(find.byKey(const Key('nl.send')));
      expect(sent, 0);
      expect(find.byKey(const Key('nl.revoke')), findsNothing);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(Key('nl.example.$i')), findsOneWidget);
      }
      await t.tap(find.byKey(const Key('nl.example.1')));
      await t.pump();
      expect(c.text, nlExamples[1]);
      await t.tap(find.byKey(const Key('nl.send')));
      expect(sent, 1);
    });

    testWidgets('the box stops at 280 characters', (t) async {
      final c = TextEditingController();
      await pump(
        t,
        NlCoachCard(controller: c, onSend: () {}, onExample: (_) {}),
      );
      await t.enterText(find.byKey(const Key('nl.input')), 'x' * 400);
      expect(c.text.length, eng.nlMaxSentence);
    });
  });

  group('privacy copy', () {
    test('says what is sent, and is marked DRAFT', () {
      expect(nlPrivacyLine, startsWith('DRAFT'));
      expect(nlPrivacyLine, contains('gym names'));
      expect(nlPrivacyLine, contains('lists of blocks and equipment'));
      expect(nlPrivacyLine, contains('Never your workouts'));
      expect(nlConsentBody, contains('gym names'));
      expect(nlConsentBody, contains('blocks and equipment'));
    });
  });

  group('card link state', () {
    testWidgets('unlinked: Link coach, no Send', (t) async {
      var linked = 0;
      await pump(
        t,
        NlCoachCard(
          controller: TextEditingController(text: 'add core'),
          linked: false,
          onLink: () => linked++,
          onSend: () {},
          onExample: (_) {},
        ),
      );
      expect(find.byKey(const Key('nl.send')), findsNothing);
      await t.tap(find.byKey(const Key('nl.link')));
      expect(linked, 1);
    });

    testWidgets('linked: Unlink and Undo last show only when given', (t) async {
      var unlink = 0, undo = 0;
      await pump(
        t,
        NlCoachCard(
          controller: TextEditingController(),
          onSend: () {},
          onExample: (_) {},
          onUnlink: () => unlink++,
          onUndoLast: () => undo++,
        ),
      );
      await t.tap(find.byKey(const Key('nl.unlink')));
      await t.tap(find.byKey(const Key('nl.undo.last')));
      expect([unlink, undo], [1, 1]);
    });

    testWidgets('Send works at exactly 280 code points', (t) async {
      var sent = 0;
      await pump(
        t,
        NlCoachCard(
          controller: TextEditingController(text: 'a' * 280),
          onSend: () => sent++,
          onExample: (_) {},
        ),
      );
      await t.tap(find.byKey(const Key('nl.send')));
      expect(sent, 1);
    });

    testWidgets('Send stays off at 281 code points', (t) async {
      var sent = 0;
      await pump(
        t,
        NlCoachCard(
          controller: TextEditingController(text: 'a' * 281),
          onSend: () => sent++,
          onExample: (_) {},
        ),
      );
      await t.tap(find.byKey(const Key('nl.send')), warnIfMissed: false);
      expect(sent, 0);
    });
  });

  group('preview', () {
    final edits = <eng.NlEdit>[
      const eng.NlAddBlock('core', day: 'Thursday', minutes: 15),
      const eng.NlAddEquipment('Condo gym', 'cable-stack'),
    ];

    testWidgets('a switch per edit; Apply counts what is on', (t) async {
      var on = [true, true];
      var applied = 0;
      late StateSetter set;
      await pump(
        t,
        StatefulBuilder(
          builder: (_, s) {
            set = s;
            return NlPreviewBody(
              sentence: 'add core on Thursdays',
              edits: edits,
              enabled: on,
              onToggle: (i, v) => set(() => on = [...on]..[i] = v),
              onApply: () => applied++,
              onCancel: () {},
              dropped: 2,
            );
          },
        ),
      );
      expect(find.text('Apply all'), findsOneWidget);
      expect(find.byKey(const Key('nl.dropped')), findsOneWidget);
      await t.tap(find.byKey(const Key('nl.toggle.1')));
      await t.pumpAndSettle();
      expect(find.text('Apply 1'), findsOneWidget);
      await t.tap(find.byKey(const Key('nl.apply')));
      expect(applied, 1);
      await t.tap(find.byKey(const Key('nl.toggle.0')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('nl.apply')));
      expect(applied, 1, reason: 'nothing on: Apply does nothing');
    });

    testWidgets('says day and length are not saved', (t) async {
      await pump(
        t,
        NlPreviewBody(
          sentence: 's',
          edits: edits,
          enabled: const [true, true],
          onToggle: (_, _) {},
          onApply: () {},
          onCancel: () {},
        ),
      );
      expect(find.textContaining('not saved yet'), findsOneWidget);
      expect(find.textContaining('Never your workouts'), findsOneWidget);
    });
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('nothing overflows at text scale $scale', (t) async {
      final c = TextEditingController();
      await pump(
        t,
        Column(
          children: [
            NlCoachCard(
              controller: c,
              onSend: () {},
              onExample: (_) {},
              revoke: () {},
            ),
            NlConsentBody(onAllow: () {}, onNotNow: () {}),
            NlDoneBody(
              lines: const ['+ Core block', '+ New gym: Garage gym: 3 items'],
              skipped: 1,
              onUndo: () {},
              onDone: () {},
            ),
            NlOfflineCard(
              title: 'Coach is offline',
              message: 'No connection. Use the editor instead.',
              onEditor: () {},
              onRetry: () {},
            ),
            NlEditorBody(
              edits: const [eng.NlAddBlock('core')],
              onAddBlock: () {},
              onGymEquipment: () {},
              onAddGym: () {},
              onRemove: (_) {},
              onReview: () {},
            ),
            NlChecklistBody(
              title: 'Garage gym',
              badge: 'new',
              nameController: TextEditingController(text: 'Garage gym'),
              items: const [('dumbbells', 'Dumbbells'), ('bike', 'Bike')],
              ticked: const {'bike'},
              onToggle: (_, _) {},
              onSave: () {},
              onCancel: () {},
            ),
          ],
        ),
        textScale: scale,
      );
    });
  }
}
