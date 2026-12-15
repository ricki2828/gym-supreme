/// The on-device coach's three surfaces, as plain widgets over plain data:
/// the Today chip, the Progress suggestion row and the plan-edit review
/// sheet. Nothing here knows about the engine; flows.dart owns the state.
/// Everything the coach proposes is an Accept / Skip (Apply / Not now) and
/// can be undone; nothing changes a plan on its own.
library;

import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';
import 'package:supreme_visuals/supreme_visuals.dart';

import '../theme/supreme_theme.dart';
import '../theme/visual_look.dart';
import 'lit_widgets.dart';

/// "Everything stays on this phone": the same line on every coach surface
/// that proposes a change.
const String coachPrivacyLine = 'Everything stays on this phone';

/// One line of a plan in the review sheet: "Bench press 3 x 8". [tag] marks
/// a changed line ("new", "+1 set").
class CoachLine {
  const CoachLine(this.text, {this.tag});
  final String text;
  final String? tag;
}

class _Btn extends StatelessWidget {
  const _Btn({
    super.key,
    required this.label,
    required this.onTap,
    this.filled = false,
  });
  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: filled ? SupremeColors.ink900 : Colors.transparent,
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
          // widthFactor: as wide as the label, not the whole row.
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

BoxDecoration _coachCard() => BoxDecoration(
  color: SupremeColors.bgCard,
  borderRadius: BorderRadius.circular(SupremeShapes.rMd),
  // No magenta outline: the coach is one calm card, marked by its kicker dot.
  border: Border.all(color: SupremeColors.line200),
);

/// "• COACH": a gym-pink dot (a mark, 4.21:1 on white) and the label in ink700
/// (8.19:1). The label itself was gym pink, which fails 4.5:1 for small text.
class _CoachKicker extends StatelessWidget {
  const _CoachKicker(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(right: 8),
        decoration: const BoxDecoration(
          color: SupremeColors.gym,
          shape: BoxShape.circle,
        ),
      ),
      Flexible(
        child: Text(text, style: LedgerType.kicker(SupremeColors.ink700)),
      ),
    ],
  );
}

/// Today: one proposal under the next-workout card. Accept puts it in the
/// plan (and opens the review); Skip puts it aside for the day.
class CoachChip extends StatelessWidget {
  const CoachChip({
    super.key,
    required this.title,
    required this.why,
    required this.onAccept,
    required this.onSkip,
  });
  final String title;
  final String why;
  final VoidCallback onAccept;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('coach.chip'),
    padding: const EdgeInsets.all(SupremeShapes.cardPad),
    decoration: _coachCard(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _CoachKicker('COACH'),
        const SizedBox(height: 6),
        Text(
          title,
          style: LitType.body(17, SupremeColors.ink900, FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text('Why: $why', style: LitType.body(14, SupremeColors.ink600)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _Btn(
              key: const Key('coach.accept'),
              label: 'Accept',
              filled: true,
              onTap: onAccept,
            ),
            _Btn(key: const Key('coach.skip'), label: 'Skip', onTap: onSkip),
          ],
        ),
      ],
    ),
  );
}

/// After Accept: what was added, with the way back. Not a new proposal, so
/// it does not count against the one chip a day.
class CoachAdded extends StatelessWidget {
  const CoachAdded({
    super.key,
    required this.text,
    required this.onUndo,
    this.onReview,
  });
  final String text;
  final VoidCallback onUndo;

  /// Opens the before / after again; null hides the link.
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('coach.added'),
    padding: const EdgeInsets.fromLTRB(SupremeShapes.cardPad, 8, 8, 8),
    decoration: _coachCard(),
    child: Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: onReview,
            behavior: HitTestBehavior.opaque,
            child: Text(
              text,
              style: LitType.body(15, SupremeColors.ink900, FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _Btn(key: const Key('coach.undo'), label: 'Undo', onTap: onUndo),
      ],
    ),
  );
}

/// Progress: the suggestion under the insight headline, with the numbers it
/// comes from: the lane's weekly sets against the other lanes' usual.
class CoachSuggestionRow extends StatelessWidget {
  const CoachSuggestionRow({
    super.key,
    required this.title,
    required this.why,
    required this.evidenceLabel,
    required this.values,
    required this.usual,
    required this.onApply,
    required this.onNotNow,
    this.chip = 'below usual',
    this.play = true,
  });
  final String title;
  final String why;

  /// "LEG SETS · 4 WEEKS".
  final String evidenceLabel;

  /// The lane's hard sets per judged week, oldest first.
  final List<int> values;
  final double? usual;
  final VoidCallback onApply;
  final VoidCallback onNotNow;
  final String chip;
  final bool play;

  @override
  Widget build(BuildContext context) {
    final look = GymVisualLook.card;
    return Container(
      key: const Key('coach.row'),
      margin: const EdgeInsets.only(bottom: SupremeShapes.cardGap),
      padding: const EdgeInsets.all(SupremeShapes.cardPad),
      decoration: _coachCard(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: _CoachKicker('COACH SUGGESTS')),
              DeltaChip(text: chip, tone: DeltaTone.neutral, look: look),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: LitType.body(18, SupremeColors.ink900, FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(why, style: LitType.body(14, SupremeColors.ink600)),
          if (values.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(evidenceLabel, style: LedgerType.kicker(SupremeColors.ink600)),
            const SizedBox(height: 6),
            UsualLineColumns(
              values: [for (final v in values) v.toDouble()],
              usual: usual,
              usualLabel: usual == null ? null : 'USUAL ${usual!.round()}',
              highlight: values.length - 1,
              height: 64,
              play: play,
              look: look,
              semanticLabel:
                  '$evidenceLabel: ${values.join(', ')}'
                  '${usual == null ? '' : ', usual ${usual!.round()}'}.',
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _Btn(
                key: const Key('coach.apply'),
                label: 'Apply',
                filled: true,
                onTap: onApply,
              ),
              _Btn(
                key: const Key('coach.notnow'),
                label: 'Not now',
                onTap: onNotNow,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Progress, before there is enough to say: how long until the coach starts.
class CoachEmpty extends StatelessWidget {
  const CoachEmpty({super.key, required this.days, required this.needed});
  final int days;
  final int needed;

  @override
  Widget build(BuildContext context) {
    final left = needed - days;
    return Container(
      key: const Key('coach.empty'),
      margin: const EdgeInsets.only(bottom: SupremeShapes.cardGap),
      padding: const EdgeInsets.all(SupremeShapes.cardPad),
      decoration: BoxDecoration(
        color: SupremeColors.bgCard,
        borderRadius: BorderRadius.circular(SupremeShapes.rMd),
        border: Border.all(color: SupremeColors.line200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('COACH', style: LedgerType.kicker(SupremeColors.ink600)),
          const SizedBox(height: 6),
          Text(
            'Needs ${needed ~/ 7} weeks of sessions to suggest anything.',
            style: LitType.body(16, SupremeColors.ink900, FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            days <= 0
                ? 'Log a session to start.'
                : '$days ${days == 1 ? 'day' : 'days'} so far, '
                      '$left to go.',
            style: LitType.body(14, SupremeColors.ink600),
          ),
        ],
      ),
    );
  }
}

/// The review: the plan before and after, one changed line marked. Returns
/// true when he taps Undo, false or null otherwise (Done, or dismissed).
Future<bool?> showCoachReview(
  BuildContext context, {
  required String kicker,
  required List<CoachLine> before,
  required String beforeMinutes,
  required List<CoachLine> after,
  required String afterMinutes,
  String? minutesDelta,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: SupremeColors.bgPaper,
  builder: (ctx) => CoachReview(
    kicker: kicker,
    before: before,
    beforeMinutes: beforeMinutes,
    after: after,
    afterMinutes: afterMinutes,
    minutesDelta: minutesDelta,
    onDone: () => Navigator.of(ctx).pop(false),
    onUndo: () => Navigator.of(ctx).pop(true),
  ),
);

/// The body of the review sheet (a widget on its own so goldens can draw
/// it without a route).
class CoachReview extends StatelessWidget {
  const CoachReview({
    super.key,
    required this.kicker,
    required this.before,
    required this.beforeMinutes,
    required this.after,
    required this.afterMinutes,
    required this.onDone,
    required this.onUndo,
    this.minutesDelta,
  });
  final String kicker;
  final List<CoachLine> before;
  final String beforeMinutes;
  final List<CoachLine> after;
  final String afterMinutes;
  final String? minutesDelta;
  final VoidCallback onDone;
  final VoidCallback onUndo;

  Widget _lines(List<CoachLine> lines, {required bool changed}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final l in lines)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: l.tag == null
              ? const EdgeInsets.symmetric(vertical: 4)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: l.tag == null
              ? null
              : BoxDecoration(
                  color: SupremeColors.bgCard,
                  borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                  border: Border.all(color: SupremeColors.gym, width: 2),
                ),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                l.text,
                style: LitType.body(
                  16,
                  changed ? SupremeColors.ink900 : SupremeColors.ink600,
                  l.tag == null ? FontWeight.w600 : FontWeight.w800,
                ),
              ),
              if (l.tag != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: SupremeColors.ok.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(SupremeShapes.rPill),
                  ),
                  child: Text(
                    l.tag!,
                    style: LitType.body(
                      13,
                      SupremeColors.okText,
                      FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      key: const Key('coach.sheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kicker, style: LedgerType.kicker(SupremeColors.ink600)),
          const SizedBox(height: 4),
          Text(
            'REVIEW CHANGE',
            style: LitType.display(40, SupremeColors.ink900),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(SupremeShapes.cardPad),
            decoration: BoxDecoration(
              color: SupremeColors.bgCard,
              borderRadius: BorderRadius.circular(SupremeShapes.rMd),
              border: Border.all(color: SupremeColors.line200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('BEFORE', style: LedgerType.kicker(SupremeColors.ink900)),
                const SizedBox(height: 4),
                _lines(before, changed: false),
                const SizedBox(height: 6),
                Text(
                  beforeMinutes,
                  style: LitType.body(
                    16,
                    SupremeColors.ink900,
                    FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(SupremeShapes.cardPad),
            decoration: BoxDecoration(
              color: SupremeColors.gymSoft,
              borderRadius: BorderRadius.circular(SupremeShapes.rMd),
              border: Border.all(
                color: SupremeColors.gym.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AFTER', style: LedgerType.kicker(SupremeColors.ink900)),
                const SizedBox(height: 4),
                _lines(after, changed: true),
                const SizedBox(height: 6),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      afterMinutes,
                      style: LitType.body(
                        16,
                        SupremeColors.ink900,
                        FontWeight.w800,
                      ),
                    ),
                    if (minutesDelta != null)
                      Text(
                        minutesDelta!,
                        style: LitType.body(
                          14,
                          SupremeColors.okText,
                          FontWeight.w800,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(
                Icons.smartphone_outlined,
                color: SupremeColors.ink600,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  coachPrivacyLine,
                  style: LitType.body(15, SupremeColors.ink600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _Btn(
                key: const Key('coach.done'),
                label: 'Done',
                filled: true,
                onTap: onDone,
              ),
              _Btn(
                key: const Key('coach.sheet.undo'),
                label: 'Undo',
                onTap: onUndo,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
