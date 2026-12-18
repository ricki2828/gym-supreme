import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../app/session_strain.dart' show SessionStrain;
import '../widgets/strain_chip.dart';
import '../widgets/lit_widgets.dart';
import 'history_screen.dart' show shortDate;
import 'live_screen.dart' show askNumber;
import 'view_models.dart';
import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';

class DetailSet {
  const DetailSet({
    required this.loadG,
    required this.reps,
    this.skipped = false,
    this.timed = false,
    this.setId = '',
  });

  /// The stored set's id (edits address sets by it).
  final String setId;
  final int? loadG;

  /// Reps, or seconds when [timed].
  final int? reps;
  final bool skipped;
  final bool timed;
}

/// D2: one line of the halve card: "Dumbbell bench press / logged 3 × 10 at
/// 40 kg" and, on the right, "→ 20 kg each hand".
class HalveLineView {
  const HalveLineView({
    required this.name,
    required this.logged,
    required this.to,
  });
  final String name;
  final String logged;
  final String to;
}

class DetailLift {
  const DetailLift({
    required this.name,
    required this.unit,
    required this.sets,
  });
  final String name;
  final LoadUnit unit;
  final List<DetailSet> sets;
}

class WorkoutDetailView {
  const WorkoutDetailView({
    required this.type,
    required this.startedAt,
    required this.gymName,
    required this.durationS,
    required this.volumeKg,
    required this.lifts,
    this.uuid = '',
    this.edited = false,
    this.strain,
    this.strainWaiting = false,
  });
  final String uuid;

  /// Edited after it was logged (`edited_at_ms` set).
  final bool edited;
  final WorkoutType? type;
  final DateTime startedAt;
  final String gymName;
  final int durationS;
  final double volumeKg;
  final List<DetailLift> lifts;

  /// Band-scored strain from Health Supreme; null hides it.
  final SessionStrain? strain;

  /// No value yet, but Health Supreme is installed and the workout is under
  /// 24 hours old: the screen says it is waiting for the band.
  final bool strainWaiting;

  int get setCount =>
      lifts.fold(0, (a, l) => a + l.sets.where((s) => !s.skipped).length);

  /// Every stored set, skipped ones too.
  int get storedSetCount => lifts.fold(0, (a, l) => a + l.sets.length);
}

const _danger = SupremeColors.err;

/// "Delete this workout?" True when he confirms. Shared by the detail screen
/// and the long-press on a history row.
Future<bool> askDeleteWorkout(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete this workout?'),
      content: const Text(
        'It leaves your history and your stats. You can undo for 10 seconds.',
      ),
      actions: [
        TextButton(
          key: const Key('delete.keep'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep it'),
        ),
        TextButton(
          key: const Key('delete.confirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          style: TextButton.styleFrom(foregroundColor: _danger),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return ok == true;
}

enum _SetAction { reps, load, remove }

/// One finished workout from history (review P2: rows did not open; the
/// only way to see old numbers was "Last time" mid-workout).
class WorkoutDetailScreen extends StatelessWidget {
  const WorkoutDetailScreen({
    super.key,
    required this.view,
    this.onDelete,
    this.onEditSet,
    this.onRemoveSet,
    this.onSummary,
    this.halveLines,
    this.onHalve,
    this.onKeep,
  });
  final WorkoutDetailView view;

  /// D2: the "Check your dumbbell weights" card; null = no card.
  final List<HalveLineView>? halveLines;

  /// "Halve these" (the only thing that writes) and "They're right".
  final VoidCallback? onHalve;
  final VoidCallback? onKeep;

  /// Delete the workout (asked for here, confirmed here). Null: read-only.
  final VoidCallback? onDelete;

  /// One set's new load (grams, null = none) and reps. Null: read-only.
  final void Function(String setId, int? loadG, int reps)? onEditSet;

  /// Remove one set (confirmed here).
  final void Function(String setId)? onRemoveSet;

  /// Opens the session summary (flag `summary`); hidden when null.
  final VoidCallback? onSummary;

  bool get _editable => onEditSet != null || onRemoveSet != null;

  Future<void> _editSet(
    BuildContext context,
    DetailLift lift,
    int index,
  ) async {
    final s = lift.sets[index];
    final canValues =
        onEditSet != null && !s.skipped && !s.timed && s.reps != null;
    final canLoad =
        canValues && (lift.unit == LoadUnit.kg || lift.unit == LoadUnit.kgEach);
    final action = await showModalBottomSheet<_SetAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  '${lift.name.toUpperCase()} · SET ${index + 1}',
                  style: LitType.display(26),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  _setText(s, lift.unit),
                  style: LitType.body(
                    15,
                    SupremeColors.ink600,
                    FontWeight.w600,
                  ),
                ),
              ),
              if (canValues)
                ListTile(
                  key: const Key('edit.reps'),
                  minTileHeight: 56,
                  title: const Text('Change reps'),
                  onTap: () => Navigator.of(ctx).pop(_SetAction.reps),
                ),
              if (canLoad)
                ListTile(
                  key: const Key('edit.load'),
                  minTileHeight: 56,
                  title: const Text('Change load'),
                  onTap: () => Navigator.of(ctx).pop(_SetAction.load),
                ),
              if (onRemoveSet != null)
                ListTile(
                  key: const Key('edit.remove'),
                  minTileHeight: 56,
                  title: const Text(
                    'Remove set',
                    style: TextStyle(color: _danger),
                  ),
                  onTap: () => Navigator.of(ctx).pop(_SetAction.remove),
                ),
            ],
          ),
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _SetAction.reps:
        final v = await askNumber(
          context,
          title: 'Reps',
          unit: 'reps',
          initial: s.reps,
          max: 200,
        );
        if (v != null && v >= 1) onEditSet!(s.setId, s.loadG, v.round());
      case _SetAction.load:
        final v = await askNumber(
          context,
          title: 'Load',
          unit: lift.unit == LoadUnit.kgEach ? 'kg each hand' : 'kg',
          initial: s.loadG == null ? null : s.loadG! / 1000,
          decimals: true,
          max: 500,
        );
        if (v != null) {
          final g = (v * 1000).round();
          if (g > 0 || g == s.loadG) {
            onEditSet!(s.setId, g, s.reps!);
          } else if (context.mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text('A loaded lift needs more than 0 kg.'),
              ),
            );
          }
        }
      case _SetAction.remove:
        await _confirmRemove(context, lift, index);
    }
  }

  Future<void> _confirmRemove(
    BuildContext context,
    DetailLift lift,
    int index,
  ) async {
    final s = lift.sets[index];
    // Removing the last LOGGED set (skipped sets do not count) would leave a
    // workout with nothing logged: offer Delete instead.
    final loggedLeft = view.setCount - (s.skipped ? 0 : 1);
    final only = loggedLeft == 0 && onDelete != null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(only ? 'Delete this workout?' : 'Remove set ${index + 1}?'),
        content: Text(
          only
              ? 'It is the last logged set, so removing it would leave a '
                    'workout with nothing logged. You can undo for 10 seconds.'
              : '${lift.name}, ${_setText(s, lift.unit)}. The later sets of '
                    'this lift renumber.',
        ),
        actions: [
          TextButton(
            key: const Key('remove.keep'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            key: const Key('remove.confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: _danger),
            child: Text(only ? 'Delete workout' : 'Remove'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (only) {
      onDelete!();
    } else {
      onRemoveSet!(s.setId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = view.type;
    final label = (type?.label ?? 'Mixed').toUpperCase();
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      appBar: AppBar(
        title: Text(label, style: LitType.display(32)),
        actions: [
          if (onSummary != null)
            TextButton(
              key: const Key('detail.summary'),
              onPressed: onSummary,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: Text(
                'Summary',
                style: LitType.body(16, SupremeColors.ink900, FontWeight.w800),
              ),
            ),
          if (onDelete != null)
            PopupMenuButton<String>(
              key: const Key('detail.menu'),
              tooltip: 'More',
              onSelected: (_) async {
                if (await askDeleteWorkout(context)) onDelete!();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  key: Key('detail.delete'),
                  value: 'delete',
                  child: Text('Delete workout'),
                ),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SupremeHeroCard(
            accent: supremeAccent(type),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${shortDate(view.startedAt)} · ${view.gymName}'
                  '${view.edited ? ' · edited' : ''}',
                  style: LitType.body(
                    16,
                    SupremeColors.ink600,
                    FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 28,
                  runSpacing: 8,
                  children: [
                    _Stat('${thousands(view.volumeKg.round())} KG', 'volume'),
                    _Stat('${view.setCount}', 'sets'),
                    _Stat(clock(view.durationS), 'time'),
                  ],
                ),
                if (view.strain != null) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: StrainChip(strain: view.strain!),
                  ),
                ] else if (view.strainWaiting) ...[
                  const SizedBox(height: 10),
                  const StrainWaitingNote(),
                ],
              ],
            ),
          ),
          if (halveLines != null && halveLines!.isNotEmpty)
            _HalveCard(lines: halveLines!, onHalve: onHalve, onKeep: onKeep),
          if (view.lifts.isEmpty)
            Text(
              'No sets were logged in this workout.',
              style: LitType.body(15, SupremeColors.ink600),
            ),
          for (final l in view.lifts)
            _LiftBlock(
              lift: l,
              onTapSet: _editable ? (i) => _editSet(context, l, i) : null,
            ),
        ],
      ),
    );
  }
}

class _HalveCard extends StatelessWidget {
  const _HalveCard({required this.lines, this.onHalve, this.onKeep});
  final List<HalveLineView> lines;
  final VoidCallback? onHalve;
  final VoidCallback? onKeep;

  Widget _button(String label, VoidCallback? onTap, Key key, bool primary) =>
      Expanded(
        child: Semantics(
          button: true,
          enabled: onTap != null,
          label: label,
          excludeSemantics: true,
          onTap: onTap,
          child: InkWell(
            key: key,
            onTap: onTap,
            customBorder: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SupremeShapes.rPill),
            ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: ShapeDecoration(
                color: primary ? SupremeColors.ink900 : SupremeColors.bgStone,
                shape: const StadiumBorder(),
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: LedgerType.bodyText(
                  primary ? SupremeColors.bgCard : SupremeColors.ink900,
                ).copyWith(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final body = LedgerType.bodyText(SupremeColors.ink900)
        .copyWith(height: 1.35);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        key: const Key('halve.card'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: SupremeColors.bgCard,
          borderRadius: BorderRadius.circular(SupremeShapes.rMd),
          border: Border.all(color: SupremeColors.warn, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CHECK YOUR DUMBBELL WEIGHTS',
              style: LedgerType.kicker(Ledger.warning),
            ),
            const SizedBox(height: 8),
            Text(
              'Dumbbell weights are per hand. If you logged both dumbbells '
              "together on this day, halve them here. Your other workouts "
              "don't change.",
              style: body.copyWith(fontSize: 16),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < lines.length; i++)
              Container(
                key: Key('halve.line.$i'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : const Border(
                          top: BorderSide(color: SupremeColors.line200),
                        ),
                ),
                child: Semantics(
                  container: true,
                  excludeSemantics: true,
                  label:
                      '${lines[i].name}, ${lines[i].logged}, '
                      'becomes ${lines[i].to}',
                  child: Builder(
                    builder: (context) {
                      final stacked =
                          MediaQuery.textScalerOf(context).scale(16) / 16 >=
                              1.15 ||
                          MediaQuery.sizeOf(context).width < 340;
                      final top = Row(
                        children: [
                          Expanded(
                            flex: stacked ? 1 : 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  lines[i].name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: body.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  lines[i].logged,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: body.copyWith(
                                    fontSize: 13,
                                    color: SupremeColors.ink600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!stacked) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: Row(
                                key: Key('halve.result.$i'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: stacked
                                    ? MainAxisAlignment.start
                                    : MainAxisAlignment.end,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 3),
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 16,
                                      color: SupremeColors.ink900,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      lines[i].to,
                                      maxLines: stacked ? null : 2,
                                      style: body.copyWith(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      );
                      if (!stacked) return top;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          top,
                          const SizedBox(height: 4),
                          Row(
                            key: Key('halve.result.$i'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: stacked
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.end,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 3),
                                child: Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 16,
                                  color: SupremeColors.ink900,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  lines[i].to,
                                  maxLines: stacked ? null : 2,
                                  style: body.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                _button(
                  'HALVE THESE',
                  onHalve,
                  const Key('halve.confirm'),
                  true,
                ),
                const SizedBox(width: 8),
                _button(
                  "THEY'RE RIGHT",
                  onKeep,
                  const Key('halve.keep'),
                  false,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Or one set at a time: tap any set below to edit it.',
              style: body.copyWith(fontSize: 13, color: SupremeColors.ink600),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(value, style: LitType.display(36)),
      Text(label, style: LitType.body(14, SupremeColors.ink600)),
    ],
  );
}

String _setText(DetailSet s, LoadUnit unit) {
  if (s.skipped) return 'skipped';
  return setText(s.reps ?? 0, s.loadG, s.timed ? LoadUnit.timed : unit);
}

class _LiftBlock extends StatelessWidget {
  const _LiftBlock({required this.lift, this.onTapSet});
  final DetailLift lift;

  /// Index of the tapped set; null = read-only rows.
  final ValueChanged<int>? onTapSet;

  String _set(DetailSet s) => _setText(s, lift.unit);

  Widget _row(BuildContext context, int i) {
    final s = lift.sets[i];
    final setStyled = _set(s).toUpperCase();
    final setStyle = LitType.display(
      24,
      s.skipped ? SupremeColors.ink600 : SupremeColors.ink900,
    );
    final row = Row(
      children: [
        SizedBox(
          width: 28,
          child: Text(
            '${i + 1}',
            style: LitType.body(14, SupremeColors.ink600, FontWeight.w700),
          ),
        ),
        Expanded(
          // One line: a long set shrinks a little rather than wrap. At a large
          // text size (over 1.15x, as on Health) it wraps instead, so the size he chose is kept.
          child: MediaQuery.textScalerOf(context).scale(1) > 1.15
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text(
                    // "EACH HAND" wraps as a pair, never one word alone.
                    setStyled.replaceAll('EACH HAND', 'EACH\u00a0HAND'),
                    style: setStyle,
                  ),
                )
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(setStyled, style: setStyle),
                ),
        ),
        if (onTapSet != null)
          const Icon(
            Icons.edit_outlined,
            size: 18,
            color: SupremeColors.ink600,
          ),
      ],
    );
    final tap = onTapSet;
    if (tap == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: row,
      );
    }
    return Semantics(
      button: true,
      label: '${lift.name}, set ${i + 1}, ${_set(s)}, edit',
      excludeSemantics: true,
      onTap: () => tap(i),
      child: InkWell(
        key: Key('set.${s.setId.isEmpty ? '$i' : s.setId}'),
        onTap: () => tap(i),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(alignment: Alignment.centerLeft, child: row),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final block = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: SupremeShapes.cardGap),
      padding: const EdgeInsets.all(12),
      decoration: supremeCard(),
      // Set rows are InkWells: they need a Material above the card's fill.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lift.name,
              style: LitType.body(17, SupremeColors.ink900, FontWeight.w800),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < lift.sets.length; i++) _row(context, i),
          ],
        ),
      ),
    );
    // Read-only: one label per lift. Editable: each set row is its own button.
    if (onTapSet != null) return block;
    return Semantics(
      label:
          '${lift.name}: '
          '${[for (var i = 0; i < lift.sets.length; i++) 'set ${i + 1} ${_set(lift.sets[i])}'].join(', ')}',
      excludeSemantics: true,
      child: block,
    );
  }
}
