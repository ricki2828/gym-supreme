/// The sentence box ("Tell the coach", flag `coach_nl`) as plain widgets over
/// plain data: the Settings card, the first-use consent sheet, the preview
/// with a switch per edit, the done card, the offline card and the guided
/// editor's pieces. No engine, no network: lib/screens/coach_nl_flow.dart
/// owns the state.
library;

import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart';
import 'lit_widgets.dart';

/// What goes over the network, said once, on every surface that sends. DRAFT
/// like the consent copy: Ricki traces it to the code later. It must match
/// [eng.buildNlRequest]: the sentence, the gym names, and the app's own block
/// and equipment lists. Never workouts, dates, weights or body data.
const String nlPrivacyLine =
    'DRAFT: Your sentence, your gym names and the app\'s lists of blocks and '
    'equipment are sent. Never your workouts.';

/// The three example sentences under the box.
const List<String> nlExamples = [
  'Add core to my rotation',
  'Condo gym got a cable stack',
  'Add a new gym',
];

/// CONSENT COPY IS A PLACEHOLDER. Ricki traces the real copy against the
/// code and the provider's terms later. test/widgets/coach_nl_widgets_test.dart
/// fails if this marker disappears from the sheet without a comment in this
/// file starting `CONSENT-COPY-APPROVED:` saying who approved the final text.
const String nlConsentDraftMarker =
    'DRAFT COPY, NOT APPROVED, CLAIMS UNVERIFIED';

const String nlConsentTitle = 'Send sentences to the coach?';
const String nlConsentBody =
    'Placeholder: your sentence, your gym names and the app\'s lists of '
    'blocks and equipment go to an AI service to work out the change. Your '
    'workouts and body data stay on this phone.';

BoxDecoration _card({Color border = SupremeColors.gym, Color? fill}) =>
    BoxDecoration(
      color: fill ?? SupremeColors.gymSoft,
      borderRadius: BorderRadius.circular(SupremeShapes.rMd),
      border: Border.all(color: border, width: 2),
    );

class NlButton extends StatelessWidget {
  const NlButton({
    super.key,
    required this.label,
    required this.onTap,
    this.filled = false,
  });
  final String label;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: filled
          ? (onTap == null ? SupremeColors.ink600 : SupremeColors.ink900)
          : Colors.transparent,
      shape: StadiumBorder(
        side: filled
            ? BorderSide.none
            : const BorderSide(color: SupremeColors.ink600, width: 1.5),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: LitType.body(
                16,
                filled ? SupremeColors.bgCard : SupremeColors.ink900,
                FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Settings: the box, Send, and three example chips. [busy] disables Send.
class NlCoachCard extends StatelessWidget {
  const NlCoachCard({
    super.key,
    required this.controller,
    required this.onSend,
    required this.onExample,
    this.revoke,
    this.linked = true,
    this.onLink,
    this.onUnlink,
    this.onUndoLast,
  });
  final TextEditingController controller;
  final VoidCallback onSend;
  final ValueChanged<String> onExample;

  /// Shown once he has allowed sending; turns it off again.
  final VoidCallback? revoke;

  /// A device token is stored. Without it Send is replaced by Link coach.
  final bool linked;
  final VoidCallback? onLink;
  final VoidCallback? onUnlink;

  /// The last Apply can still be taken back (also after a restart).
  final VoidCallback? onUndoLast;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        key: const Key('nl.card'),
        padding: const EdgeInsets.all(SupremeShapes.cardPad),
        decoration: _card(border: SupremeColors.gymSoft),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('COACH', style: LedgerType.kicker(SupremeColors.gym)),
            const SizedBox(height: 4),
            Text('TELL THE COACH', style: LedgerType.title()),
            const SizedBox(height: 12),
            TextField(
              key: const Key('nl.input'),
              controller: controller,
              maxLength: eng.nlMaxSentence,
              maxLines: 3,
              minLines: 3,
              textInputAction: TextInputAction.newline,
              style: LitType.body(17, SupremeColors.ink900),
              decoration: InputDecoration(
                hintText: 'Type a change in your own words',
                filled: true,
                fillColor: SupremeColors.bgCard,
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                  borderSide: const BorderSide(
                    color: SupremeColors.ink900,
                    width: 2,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, v, _) => linked
                    ? NlButton(
                        key: const Key('nl.send'),
                        label: 'Send',
                        filled: true,
                        onTap:
                            v.text.trim().isEmpty ||
                                v.text.trim().runes.length > eng.nlMaxSentence
                            ? null
                            : onSend,
                      )
                    : NlButton(
                        key: const Key('nl.link'),
                        label: 'Link coach',
                        filled: true,
                        onTap: onLink,
                      ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text('TRY ONE', style: LedgerType.kicker()),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < nlExamples.length; i++)
            Semantics(
              button: true,
              label: nlExamples[i],
              excludeSemantics: true,
              child: Material(
                color: Colors.transparent,
                shape: const StadiumBorder(
                  side: BorderSide(color: SupremeColors.gym, width: 1.5),
                ),
                child: InkWell(
                  key: Key('nl.example.$i'),
                  customBorder: const StadiumBorder(),
                  onTap: () => onExample(nlExamples[i]),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        nlExamples[i],
                        style: LitType.body(
                          15,
                          SupremeColors.gym,
                          FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      if (revoke != null || onUnlink != null || onUndoLast != null) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            if (onUndoLast != null)
              NlButton(
                key: const Key('nl.undo.last'),
                label: 'Undo last coach change',
                onTap: onUndoLast,
              ),
            if (revoke != null)
              NlButton(
                key: const Key('nl.revoke'),
                label: 'Stop sending sentences',
                onTap: revoke,
              ),
            if (onUnlink != null)
              NlButton(
                key: const Key('nl.unlink'),
                label: 'Unlink coach',
                onTap: onUnlink,
              ),
          ],
        ),
      ],
    ],
  );
}

/// First use: Allow or Not now. The feature stays off until Allow.
class NlConsentBody extends StatelessWidget {
  const NlConsentBody({
    super.key,
    required this.onAllow,
    required this.onNotNow,
  });
  final VoidCallback onAllow;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      key: const Key('nl.consent'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(nlConsentTitle.toUpperCase(), style: LedgerType.title()),
          const SizedBox(height: 10),
          Container(
            key: const Key('nl.consent.draft'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3C4),
              borderRadius: BorderRadius.circular(SupremeShapes.rSm),
              border: Border.all(color: SupremeColors.warn, width: 1.5),
            ),
            child: Text(
              nlConsentDraftMarker,
              style: LedgerType.kicker(SupremeColors.ink900),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            nlConsentBody,
            style: LitType.body(16, SupremeColors.ink900, FontWeight.w500),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              NlButton(
                key: const Key('nl.allow'),
                label: 'Allow',
                filled: true,
                onTap: onAllow,
              ),
              NlButton(
                key: const Key('nl.notnow'),
                label: 'Not now',
                onTap: onNotNow,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Change this any time in Settings.',
            style: LitType.body(14, SupremeColors.ink600),
          ),
        ],
      ),
    ),
  );
}

/// One row of the preview: [edit] with an on/off switch.
class NlPreviewBody extends StatelessWidget {
  const NlPreviewBody({
    super.key,
    required this.sentence,
    required this.edits,
    required this.enabled,
    required this.onToggle,
    required this.onApply,
    required this.onCancel,
    this.note,
    this.dropped = 0,
  });
  final String sentence;
  final List<eng.NlEdit> edits;
  final List<bool> enabled;
  final void Function(int index, bool on) onToggle;
  final VoidCallback onApply;
  final VoidCallback onCancel;
  final String? note;
  final int dropped;

  @override
  Widget build(BuildContext context) {
    final can = edits.where((e) => e is! eng.NlUnsupported).length;
    final on = [
      for (var i = 0; i < edits.length; i++)
        if (edits[i] is! eng.NlUnsupported && enabled[i]) i,
    ].length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('COACH · PREVIEW', style: LedgerType.kicker()),
        const SizedBox(height: 4),
        Text("HERE IS WHAT I'LL CHANGE", style: LedgerType.title()),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(SupremeShapes.cardPad),
          decoration: _card(border: SupremeColors.line200, fill: Colors.white),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('YOU SAID', style: LedgerType.kicker()),
              const SizedBox(height: 4),
              Text(
                '"$sentence"',
                key: const Key('nl.said'),
                style: LitType.body(17, SupremeColors.ink900),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: SupremeShapes.cardPad,
            vertical: 6,
          ),
          decoration: _card(border: SupremeColors.gymSoft),
          child: Column(
            children: [
              for (var i = 0; i < edits.length; i++)
                MergeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                edits[i].title,
                                style: LitType.body(
                                  17,
                                  enabled[i] && edits[i] is! eng.NlUnsupported
                                      ? SupremeColors.ink900
                                      : SupremeColors.ink600,
                                  FontWeight.w800,
                                ),
                              ),
                              if (edits[i].detail != null)
                                Text(
                                  edits[i].detail!,
                                  style: LitType.body(14, SupremeColors.ink600),
                                ),
                            ],
                          ),
                        ),
                        if (edits[i] is! eng.NlUnsupported)
                          Switch(
                            key: Key('nl.toggle.$i'),
                            value: enabled[i],
                            onChanged: (v) => onToggle(i, v),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 10),
          Text(
            note!,
            key: const Key('nl.note'),
            style: LitType.body(15, SupremeColors.ink900),
          ),
        ],
        if (dropped > 0) ...[
          const SizedBox(height: 6),
          Text(
            dropped == 1
                ? '1 suggestion was ignored.'
                : '$dropped suggestions were ignored.',
            key: const Key('nl.dropped'),
            style: LitType.body(14, SupremeColors.ink600),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            NlButton(
              key: const Key('nl.apply'),
              label: on == can ? 'Apply all' : 'Apply $on',
              filled: true,
              onTap: on == 0 ? null : onApply,
            ),
            NlButton(
              key: const Key('nl.cancel'),
              label: 'Cancel',
              onTap: onCancel,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'You can undo this after.\n$nlPrivacyLine',
          style: LitType.body(14, SupremeColors.ink600),
        ),
      ],
    );
  }
}

/// After Apply: what changed, with Undo.
class NlDoneBody extends StatelessWidget {
  const NlDoneBody({
    super.key,
    required this.lines,
    required this.onUndo,
    required this.onDone,
    this.skipped = 0,
  });
  final List<String> lines;
  final VoidCallback onUndo;
  final VoidCallback onDone;
  final int skipped;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('COACH · DONE', style: LedgerType.kicker()),
      const SizedBox(height: 4),
      Text('ALL SET', style: LedgerType.title()),
      const SizedBox(height: 12),
      Container(
        key: const Key('nl.done'),
        width: double.infinity,
        padding: const EdgeInsets.all(SupremeShapes.cardPad),
        decoration: _card(border: SupremeColors.gymSoft),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  l,
                  style: LitType.body(
                    17,
                    SupremeColors.ink900,
                    FontWeight.w700,
                  ),
                ),
              ),
            if (skipped > 0)
              Text(
                '$skipped already there, left as is.',
                style: LitType.body(14, SupremeColors.ink600),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          NlButton(
            key: const Key('nl.done.ok'),
            label: 'Done',
            filled: true,
            onTap: onDone,
          ),
          NlButton(key: const Key('nl.undo'), label: 'Undo', onTap: onUndo),
        ],
      ),
    ],
  );
}

/// Offline or failed: the editor is the way forward.
class NlOfflineCard extends StatelessWidget {
  const NlOfflineCard({
    super.key,
    required this.title,
    required this.message,
    required this.onEditor,
    required this.onRetry,
  });
  final String title;
  final String message;
  final VoidCallback onEditor;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('nl.offline'),
    width: double.infinity,
    padding: const EdgeInsets.all(SupremeShapes.cardPad),
    decoration: _card(
      border: SupremeColors.warn,
      fill: const Color(0xFFFFFAE8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: LitType.body(20, SupremeColors.ink900, FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(message, style: LitType.body(15, SupremeColors.ink600)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            NlButton(
              key: const Key('nl.editor'),
              label: 'Open editor',
              filled: true,
              onTap: onEditor,
            ),
            NlButton(
              key: const Key('nl.retry'),
              label: 'Try again',
              onTap: onRetry,
            ),
          ],
        ),
      ],
    ),
  );
}

/// The guided editor: three entry points and the edits made so far.
class NlEditorBody extends StatelessWidget {
  const NlEditorBody({
    super.key,
    required this.edits,
    required this.onAddBlock,
    required this.onGymEquipment,
    required this.onAddGym,
    required this.onRemove,
    required this.onReview,
  });
  final List<eng.NlEdit> edits;
  final VoidCallback onAddBlock;
  final VoidCallback onGymEquipment;
  final VoidCallback onAddGym;
  final ValueChanged<int> onRemove;
  final VoidCallback onReview;

  Widget _row(Key k, String label, VoidCallback onTap) => Semantics(
    button: true,
    child: InkWell(
      key: k,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            Expanded(child: Text(label, style: LedgerType.bodyL())),
            const Icon(Icons.chevron_right, color: Ledger.text3),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('COACH · EDITOR', style: LedgerType.kicker()),
      const SizedBox(height: 4),
      Text('MAKE THE CHANGE YOURSELF', style: LedgerType.title()),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: SupremeShapes.cardPad),
        decoration: _card(border: SupremeColors.line200, fill: Colors.white),
        child: Column(
          children: [
            _row(const Key('nl.ed.block'), 'Add block', onAddBlock),
            const Divider(height: 1),
            _row(const Key('nl.ed.equip'), 'Gym equipment', onGymEquipment),
            const Divider(height: 1),
            _row(const Key('nl.ed.gym'), 'Add gym', onAddGym),
          ],
        ),
      ),
      if (edits.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text('YOUR CHANGES', style: LedgerType.kicker()),
        const SizedBox(height: 6),
        for (var i = 0; i < edits.length; i++)
          Row(
            children: [
              Expanded(
                child: Text(
                  edits[i].detail == null
                      ? edits[i].title
                      : '${edits[i].title}: ${edits[i].detail}',
                  style: LitType.body(
                    16,
                    SupremeColors.ink900,
                    FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                key: Key('nl.ed.remove.$i'),
                tooltip: 'Remove',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.close),
                onPressed: () => onRemove(i),
              ),
            ],
          ),
        const SizedBox(height: 10),
        NlButton(
          key: const Key('nl.ed.review'),
          label: 'Review changes',
          filled: true,
          onTap: onReview,
        ),
      ],
    ],
  );
}

/// A name box plus "Tick what it has": the add-a-gym checklist (also used
/// to tick pieces of kit for an existing gym when [nameField] is false).
class NlChecklistBody extends StatelessWidget {
  const NlChecklistBody({
    super.key,
    required this.title,
    required this.items,
    required this.ticked,
    required this.onToggle,
    required this.onSave,
    required this.onCancel,
    this.nameController,
    this.badge,
  });
  final String title;

  /// (equipment id, name).
  final List<(String, String)> items;
  final Set<String> ticked;
  final void Function(String id, bool on) onToggle;
  final VoidCallback? onSave;
  final VoidCallback onCancel;
  final TextEditingController? nameController;
  final String? badge;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(title.toUpperCase(), style: LedgerType.title())),
          if (badge != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: SupremeColors.ok.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(SupremeShapes.rPill),
              ),
              child: Text(
                badge!,
                style: LitType.body(13, SupremeColors.okText, FontWeight.w800),
              ),
            ),
        ],
      ),
      if (nameController != null) ...[
        const SizedBox(height: 10),
        TextField(
          key: const Key('nl.gym.name'),
          controller: nameController,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Gym name',
            counterText: '',
            border: OutlineInputBorder(),
          ),
        ),
      ],
      const SizedBox(height: 6),
      Text('Tick what it has', style: LitType.body(15, SupremeColors.ink600)),
      for (final (id, name) in items)
        CheckboxListTile(
          key: Key('nl.item.$id'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(name, style: LitType.body(17, SupremeColors.ink900)),
          value: ticked.contains(id),
          onChanged: (v) => onToggle(id, v ?? false),
        ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          NlButton(
            key: const Key('nl.save'),
            label: 'Save',
            filled: true,
            onTap: onSave,
          ),
          NlButton(
            key: const Key('nl.checklist.cancel'),
            label: 'Cancel',
            onTap: onCancel,
          ),
        ],
      ),
    ],
  );
}

/// Waiting for the server (it can take up to ~35 s): progress and a way out.
class NlLoadingBody extends StatelessWidget {
  const NlLoadingBody({super.key, required this.onCancel, this.animate = true});
  final VoidCallback onCancel;

  /// False draws a still bar (goldens: an endless animation never settles).
  final bool animate;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('nl.loading'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('COACH', style: LedgerType.kicker(SupremeColors.gym)),
      const SizedBox(height: 4),
      Text('WORKING IT OUT', style: LedgerType.title()),
      const SizedBox(height: 16),
      LinearProgressIndicator(value: animate ? null : 0.4),
      const SizedBox(height: 12),
      Text(
        'This can take up to 40 seconds.',
        style: LitType.body(15, SupremeColors.ink600),
      ),
      const SizedBox(height: 16),
      NlButton(
        key: const Key('nl.cancel.loading'),
        label: 'Cancel',
        onTap: onCancel,
      ),
    ],
  );
}

/// Linking this phone to the coach (Settings, "Link coach"): send the
/// code word in Telegram, type the 6-digit code that comes back.
enum NlLinkStage { idle, starting, waiting, code, confirming, failed }

class NlLinkBody extends StatelessWidget {
  const NlLinkBody({
    super.key,
    required this.stage,
    required this.onStart,
    required this.onConfirm,
    required this.onClose,
    required this.codeController,
    this.nonce,
    this.link,
    this.message,
  });
  final NlLinkStage stage;
  final String? nonce;
  final String? link;
  final String? message;
  final TextEditingController codeController;
  final VoidCallback onStart;
  final VoidCallback onConfirm;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('nl.link.body'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('COACH', style: LedgerType.kicker(SupremeColors.gym)),
      const SizedBox(height: 4),
      Text('LINK THIS PHONE', style: LedgerType.title()),
      const SizedBox(height: 12),
      Text(
        'Links this phone to your coach so it can read your sentences. The '
        'key stays on this phone only. You can unlink any time.',
        style: LitType.body(16, SupremeColors.ink900),
      ),
      const SizedBox(height: 16),
      if (stage == NlLinkStage.idle || stage == NlLinkStage.failed)
        NlButton(
          key: const Key('nl.link.start'),
          label: stage == NlLinkStage.failed ? 'Try again' : 'Start',
          filled: true,
          onTap: onStart,
        ),
      if (stage == NlLinkStage.starting)
        const LinearProgressIndicator(key: Key('nl.link.progress')),
      if (stage == NlLinkStage.waiting ||
          stage == NlLinkStage.code ||
          stage == NlLinkStage.confirming) ...[
        Text(
          'In Telegram, send this to the coach bot:',
          style: LitType.body(15, SupremeColors.ink600),
        ),
        const SizedBox(height: 6),
        SelectableText(
          '/start $nonce',
          key: const Key('nl.link.nonce'),
          style: LitType.body(18, SupremeColors.ink900, FontWeight.w800),
        ),
        if (link != null) ...[
          const SizedBox(height: 6),
          SelectableText(
            link!,
            key: const Key('nl.link.url'),
            style: LitType.body(14, SupremeColors.ink600),
          ),
        ],
        const SizedBox(height: 14),
      ],
      if (stage == NlLinkStage.waiting)
        Text(
          'Waiting for Telegram...',
          key: const Key('nl.link.waiting'),
          style: LitType.body(15, SupremeColors.ink600),
        ),
      if (stage == NlLinkStage.code || stage == NlLinkStage.confirming) ...[
        TextField(
          key: const Key('nl.link.code'),
          controller: codeController,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(
            labelText: '6-digit code from the bot',
            counterText: '',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        NlButton(
          key: const Key('nl.link.confirm'),
          label: 'Link',
          filled: true,
          onTap: stage == NlLinkStage.confirming ? null : onConfirm,
        ),
      ],
      if (message != null) ...[
        const SizedBox(height: 10),
        Text(
          message!,
          key: const Key('nl.link.message'),
          style: LitType.body(15, SupremeColors.ink900, FontWeight.w700),
        ),
      ],
      const SizedBox(height: 14),
      NlButton(key: const Key('nl.link.close'), label: 'Close', onTap: onClose),
    ],
  );
}
