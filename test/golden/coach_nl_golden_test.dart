import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/theme/supreme_theme.dart';
import 'package:gym_supreme/widgets/coach_nl_widgets.dart';

import 'ledger_fixture.dart';

/// The sentence box's screens at 360 wide, text scale 1.0 and 1.3: Settings
/// card, consent sheet, preview, done, offline + editor, add-a-gym checklist.
/// Synthetic copy only. New goldens are red on the first CI run by design;
/// commit `goldens-pr-<N>`. Names: coach_nl_*.png.
void main() {
  Future<void> shot(
    WidgetTester tester,
    String name,
    Widget Function() build, {
    double textScale = 1.0,
    double height = 640,
  }) async {
    ledgerPhone(tester, textScale: textScale, height: height);
    await tester.pumpWidget(
      ledgerWrap(
        Scaffold(
          backgroundColor: SupremeColors.bgPaper,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: build(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  void both(String name, Widget Function() build, {double height = 640}) {
    testWidgets(
      '$name at 1.0',
      (t) => shot(t, '${name}_1', build, height: height),
    );
    testWidgets(
      '$name at 1.3',
      (t) => shot(t, '${name}_13', build, textScale: 1.3, height: height),
    );
  }

  both(
    'coach_nl_card',
    () => NlCoachCard(
      controller: TextEditingController(text: 'add plyos on Thursdays'),
      onSend: () {},
      onExample: (_) {},
      revoke: () {},
    ),
    height: 760,
  );

  both(
    'coach_nl_consent',
    () => NlConsentBody(onAllow: () {}, onNotNow: () {}),
    height: 760,
  );

  both(
    'coach_nl_preview',
    () => NlPreviewBody(
      sentence: 'add plyos on Thursdays, Condo gym got a cable stack',
      edits: const [
        eng.NlAddBlock('core', day: 'Thursday', minutes: 15),
        eng.NlAddEquipment('Condo gym', 'cable-stack', itemName: 'Cable stack'),
        eng.NlAddGym('Garage gym', ['dumbbells', 'bike']),
      ],
      enabled: const [true, true, false],
      onToggle: (_, _) {},
      onApply: () {},
      onCancel: () {},
      dropped: 1,
    ),
    height: 1100,
  );

  both(
    'coach_nl_done',
    () => NlDoneBody(
      lines: const ['+ Core block', '+ New gym: Garage gym: 2 items'],
      skipped: 1,
      onUndo: () {},
      onDone: () {},
    ),
    height: 560,
  );

  both(
    'coach_nl_offline',
    () => Column(
      children: [
        NlOfflineCard(
          title: 'Coach is offline',
          message: 'No connection. Use the editor instead.',
          onEditor: () {},
          onRetry: () {},
        ),
        const SizedBox(height: 20),
        NlEditorBody(
          edits: const [eng.NlAddBlock('core')],
          onAddBlock: () {},
          onGymEquipment: () {},
          onAddGym: () {},
          onRemove: (_) {},
          onReview: () {},
        ),
      ],
    ),
    height: 1000,
  );

  both(
    'coach_nl_gym',
    () => NlChecklistBody(
      title: 'Garage gym',
      badge: 'new',
      nameController: TextEditingController(text: 'Garage gym'),
      items: const [
        ('dumbbells', 'Dumbbells'),
        ('barbell', 'Barbell'),
        ('flat-bench', 'Flat bench'),
        ('cable-stack', 'Cable stack'),
        ('pull-up-bar', 'Pull-up bar'),
        ('leg-press', 'Leg press'),
      ],
      ticked: const {'dumbbells', 'barbell', 'flat-bench'},
      onToggle: (_, _) {},
      onSave: () {},
      onCancel: () {},
    ),
    height: 1000,
  );

  both(
    'coach_nl_wait',
    () => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NlLoadingBody(onCancel: () {}, animate: false),
        const SizedBox(height: 24),
        NlPreviewBody(
          sentence: 'add plyos and core',
          edits: const [
            eng.NlUnsupported('plyometrics'),
            eng.NlAddBlock('core'),
          ],
          enabled: const [false, true],
          onToggle: (_, _) {},
          onApply: () {},
          onCancel: () {},
        ),
      ],
    ),
    height: 1300,
  );

  both(
    'coach_nl_link',
    () => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NlLinkBody(
          stage: NlLinkStage.waiting,
          nonce: 'a1b2c3d4',
          link: 'https://t.me/coach_bot?start=a1b2c3d4',
          codeController: TextEditingController(),
          onStart: () {},
          onConfirm: () {},
          onClose: () {},
        ),
        const SizedBox(height: 32),
        NlLinkBody(
          stage: NlLinkStage.code,
          nonce: 'a1b2c3d4',
          message: 'Wrong code. Check Telegram and try again.',
          codeController: TextEditingController(text: '123'),
          onStart: () {},
          onConfirm: () {},
          onClose: () {},
        ),
      ],
    ),
    height: 1700,
  );

  both(
    'coach_nl_card_unlinked',
    () => NlCoachCard(
      controller: TextEditingController(text: 'add core to my rotation'),
      linked: false,
      onLink: () {},
      onSend: () {},
      onExample: (_) {},
    ),
    height: 760,
  );
}
