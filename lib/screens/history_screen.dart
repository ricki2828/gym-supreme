import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show SetPip, SetPipState;
import 'package:supreme_ui/supreme_ui.dart';

import '../app/session_strain.dart' show SessionStrain;
import '../widgets/strain_chip.dart';
import '../widgets/lit_widgets.dart';
import 'view_models.dart';
import '../theme/kit_look.dart';
import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';

class HistoryRowView {
  const HistoryRowView({
    required this.uuid,
    required this.startedAt,
    required this.gymName,
    required this.type,
    required this.durationS,
    required this.volumeKg,
    required this.setCount,
    this.strain,
  });
  final String uuid;

  /// Local wall time of the start (UTC plus the stored offset).
  final DateTime startedAt;
  final String gymName;
  final WorkoutType? type;
  final int durationS;
  final double volumeKg;
  final int setCount;

  /// What Health Supreme scored from band heart rate; null hides the chip.
  final SessionStrain? strain;
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "Tue 24 Nov".
String shortDate(DateTime d) =>
    '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// Finished workouts, newest first (plan item 6 list).
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.rows, this.onOpen});
  final List<HistoryRowView> rows;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        child: rows.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(SupremeShapes.gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('HISTORY', style: LitType.display(48)),
                    const SizedBox(height: 12),
                    Text(
                      'Nothing logged yet. Your first session shows up here '
                      'when you finish it.',
                      style: LitType.body(16, Ledger.text3),
                    ),
                    const SizedBox(height: 24),
                    const Center(child: SupremeSpotArt(SupremeArt.gymMascot)),
                  ],
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(SupremeShapes.gutter),
                itemCount: rows.length + 1,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text('HISTORY', style: LitType.display(48)),
                    );
                  }
                  return HistoryRowTile(
                    row: rows[i - 1],
                    onOpen: onOpen,
                    carded: true,
                  );
                },
              ),
      ),
    );
  }
}

class HistoryRowTile extends StatelessWidget {
  const HistoryRowTile({
    super.key,
    required this.row,
    this.onOpen,
    this.onDelete,
    this.carded = false,
  });
  final HistoryRowView row;

  /// A flat bordered card (the history lists); else a ruled row (Today).
  final bool carded;
  final ValueChanged<String>? onOpen;

  /// Long-press: delete this workout (the caller confirms, then offers Undo).
  final ValueChanged<String>? onDelete;

  @override
  Widget build(BuildContext context) {
    final type = row.type;
    final label = type?.label ?? 'Mixed';
    final volume = row.volumeKg.round();
    final strain = row.strain;
    return Semantics(
      button: onOpen != null,
      label:
          '$label, ${shortDate(row.startedAt)}, ${row.gymName}, '
          '${row.durationS ~/ 60} minutes, ${row.setCount} sets, $volume kilograms'
          '${strain == null ? '' : ', strain ${strainSpoken(strain)}'}',
      excludeSemantics: true,
      onTap: onOpen == null ? null : () => onOpen!(row.uuid),
      onLongPress: onDelete == null ? null : () => onDelete!(row.uuid),
      customSemanticsActions: {
        if (onDelete != null)
          const CustomSemanticsAction(label: 'Delete workout'): () =>
              onDelete!(row.uuid),
      },
      child: _frame(
        InkWell(
          onTap: onOpen == null ? null : () => onOpen!(row.uuid),
          onLongPress: onDelete == null ? null : () => onDelete!(row.uuid),
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: EdgeInsets.symmetric(
              vertical: 10,
              horizontal: carded ? 12 : 0,
            ),
            decoration: carded
                ? null
                : const BoxDecoration(
                    border: Border(top: BorderSide(color: Ledger.divider)),
                  ),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 44,
                  decoration: BoxDecoration(
                    color: type?.colour ?? Lit.ink,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 14),
                // Two lines: type and volume, then date / gym on the left and
                // sets / time on the right. The left side wraps (max 2 lines)
                // and keeps 8 px from the right; the numbers never shrink.
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Expanded(
                            child: Text(
                              label.toUpperCase(),
                              style: LitType.display(28),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${thousands(volume)} KG',
                            style: LitType.display(24),
                          ),
                        ],
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              '${shortDate(row.startedAt)} · ${row.gymName}',
                              key: const Key('history.row.where'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: LitType.body(14, Lit.inkSecondary),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${row.setCount} sets · ${clock(row.durationS)}',
                            key: const Key('history.row.sets'),
                            style: LitType.body(14, Lit.inkSecondary),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (strain != null) ...[
                  const SizedBox(width: 8),
                  StrainChip(strain: strain),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _frame(Widget child) => !carded
      ? child
      : Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Ledger.card,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SupremeShapes.rMd),
              side: const BorderSide(color: Ledger.divider),
            ),
            child: child,
          ),
        );
}

/// "LEGS, LIFT 3 OF 6 · Paused Sunday. Pick it up at set 2." (b-home).
/// Shown when a journal exists on open that is not yet stored (plan 7).
class ResumeCard extends StatelessWidget {
  const ResumeCard({
    super.key,
    required this.type,
    required this.lift,
    required this.lifts,
    required this.set,
    required this.pausedWhen,
    this.finishedUnsaved = false,
    this.addNext = false,
    this.onResume,
    this.onDiscard,
  });
  final WorkoutType? type;
  final int lift, lifts, set;

  /// "Sunday", "today", "an hour ago": composed by the caller.
  final String pausedWhen;

  /// Finished (e.g. from the lock screen) but not saved yet: Resume saves it.
  final bool finishedUnsaved;

  /// His own workout, paused with nothing left to do: he adds a lift next.
  final bool addNext;
  final VoidCallback? onResume;

  /// Throws the workout away (the caller confirms first).
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final accent = supremeAccent(type);
    const ink = Ledger.text;
    final name = (type?.label ?? 'Session').toUpperCase();
    // Design A: the session's lane colour as one field. Only the large title
    // and the Resume label sit on it; the small copy and the lift strip sit on
    // a white plate (white on the field is under 4.5:1 for small text).
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const Key('today.resume'),
            padding: const EdgeInsets.all(SupremeShapes.cardPad),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(SupremeShapes.rLg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    addNext
                        ? 'YOUR OWN WORKOUT'
                        : '$name, LIFT $lift OF $lifts',
                    style: LitType.display(40, Ledger.card),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  key: const Key('today.resume.plate'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Ledger.card,
                    borderRadius: BorderRadius.circular(SupremeShapes.rMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        finishedUnsaved
                            ? 'Finished but not saved yet. Resume to save it.'
                            : addNext
                            ? 'Paused $pausedWhen. Add your next exercise.'
                            : 'Paused $pausedWhen. Pick it up at set $set.',
                        style: LitType.body(15, ink, FontWeight.w700),
                      ),
                      if (lifts > 1 && !finishedUnsaved && !addNext) ...[
                        const SizedBox(height: 10),
                        ExcludeSemantics(
                          child: Row(
                            key: const Key('today.resume.strip'),
                            children: [
                              for (var i = 1; i <= lifts; i++)
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: i == lifts ? 0 : 4,
                                    ),
                                    child: SetPip(
                                      number: i,
                                      slim: true,
                                      look: gymKitLook.copyWith(accent: accent),
                                      state: i < lift
                                          ? SetPipState.done
                                          : i == lift
                                          ? SetPipState.now
                                          : SetPipState.todo,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                BigButton(
                  label: 'Resume',
                  colour: Ledger.card,
                  ink: ink,
                  height: 64,
                  fontSize: 30,
                  radius: 32,
                  onTap: onResume,
                ),
              ],
            ),
          ),
          if (onDiscard != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onDiscard,
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  minimumSize: const Size(48, 48),
                ),
                child: Text(
                  'Discard workout',
                  style: LitType.body(14, ink, FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
