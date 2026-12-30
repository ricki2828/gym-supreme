import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, LaneIconData, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../theme/supreme_theme.dart';
import '../../widgets/ledger/ledger_widgets.dart';
import '../../widgets/lit_widgets.dart' show liftProxy;
import 'add_exercise_screen.dart' show FlexBigButton;

/// One completed exercise shown locked at the top of [ExercisesSheet].
class ExercisesDoneItem {
  const ExercisesDoneItem({
    required this.exerciseId,
    required this.name,
    required this.summary,
  });
  final String exerciseId;
  final String name;
  final String summary;
}

/// One editable exercise row in [ExercisesSheet].
class ExercisesSheetItem {
  const ExercisesSheetItem({
    required this.exerciseId,
    required this.name,
    required this.prescription,
    this.tag,
    this.isNow = false,
    this.canReorder = true,
    this.canSwap = true,
    this.canRemove = true,
    this.canStats = false,
  });

  final String exerciseId;
  final String name;
  final String prescription;

  /// Kept tag ("every workout", "every Push day", "just today"); null if none.
  final String? tag;

  /// Live workout only: the exercise currently on screen.
  final bool isNow;

  /// False for a running timer block.
  final bool canReorder;

  /// False once a set is logged or while a timer block runs.
  final bool canSwap;

  /// False once a set is logged, while a timer block runs, or when removing
  /// would break the minimum count.
  final bool canRemove;

  /// True when tapping the lift name opens its stats sheet.
  final bool canStats;
}

/// Live data shown by [ExercisesSheet], re-read on every [Listenable] change.
class ExercisesSheetView {
  const ExercisesSheetView({
    required this.items,
    this.done = const [],
    this.accent = Ledger.accent,
    this.subtitle,
    this.footerNote,
    this.canAdd = true,
  });

  final List<ExercisesSheetItem> items;
  final List<ExercisesDoneItem> done;
  final Color accent;
  final String? subtitle;
  final String? footerNote;
  final bool canAdd;
}

/// Opens the one unified "EDIT EXERCISES" sheet over any screen (Today, Pick
/// muscles, Live set, Live rest, Saved workouts). Rebuilds whenever
/// [listenable] notifies so reorders, swaps, removals, additions and
/// lock-screen updates appear at once.
Future<void> showExercisesSheet(
  BuildContext context, {
  required Listenable listenable,
  required ExercisesSheetView? Function() view,
  required void Function(int from, int to) onReorder,
  void Function(String exerciseId, int delta)? onMoveItem,
  Future<void> Function(String exerciseId)? onSwap,
  Future<void> Function(String exerciseId)? onRemove,
  Future<void> Function()? onAdd,
  Future<void> Function(String exerciseId)? onStats,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Ledger.bg,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (ctx) => ListenableBuilder(
    listenable: listenable,
    builder: (ctx, _) {
      final v = view();
      if (v == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (ctx.mounted && (ModalRoute.of(ctx)?.isCurrent ?? false)) {
            Navigator.of(ctx).pop();
          }
        });
        return const SizedBox.shrink();
      }
      return ExercisesSheet(
        view: v,
        onReorder: onReorder,
        onMoveItem: onMoveItem,
        onSwap: onSwap,
        onRemove: onRemove,
        onAdd: onAdd,
        onStats: onStats,
        onDone: () => Navigator.of(ctx).maybePop(),
      );
    },
  ),
);

/// The single exercise-list editor used everywhere in Gym Supreme:
/// drag ≡ (or tap ≡ for Move up / Move down), ⇄ to open the rich Swap sheet,
/// × to remove any unstarted lift, and + ADD EXERCISE pinned at the bottom.
class ExercisesSheet extends StatefulWidget {
  const ExercisesSheet({
    super.key,
    required this.view,
    required this.onReorder,
    required this.onDone,
    this.onMoveItem,
    this.onSwap,
    this.onRemove,
    this.onAdd,
    this.onStats,
  });

  final ExercisesSheetView view;
  final void Function(int from, int to) onReorder;
  final void Function(String exerciseId, int delta)? onMoveItem;
  final Future<void> Function(String exerciseId)? onSwap;
  final Future<void> Function(String exerciseId)? onRemove;
  final Future<void> Function()? onAdd;
  final Future<void> Function(String exerciseId)? onStats;
  final VoidCallback onDone;

  @override
  State<ExercisesSheet> createState() => _ExercisesSheetState();
}

class _ExercisesSheetState extends State<ExercisesSheet> {
  bool _busy = false;

  Future<void> _once(Future<void> Function() run) async {
    if (_busy) return;
    _busy = true;
    try {
      await run();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final side = ledgerSide(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.88;
    final items = v.items;
    final seen = <String, int>{};
    final keys = [
      for (final it in items)
        '${it.exerciseId}~${seen.update(it.exerciseId, (n) => n + 1, ifAbsent: () => 0)}',
    ];
    final lockFirst = items.isNotEmpty && !items.first.canReorder;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: SafeArea(
        top: false,
        child: Column(
          key: const Key('exercises.sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Ledger.text3.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 4),
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('EDIT EXERCISES', style: LedgerType.title()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: 'Done editing exercises',
                    excludeSemantics: true,
                    onTap: widget.onDone,
                    child: InkWell(
                      key: const Key('exercises.done'),
                      onTap: widget.onDone,
                      customBorder: const StadiumBorder(),
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 64,
                          minHeight: 44,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        alignment: Alignment.center,
                        decoration: const ShapeDecoration(
                          color: Ledger.text,
                          shape: StadiumBorder(),
                        ),
                        child: Text(
                          'Done',
                          style: LedgerType.bodyText(Ledger.card)
                              .copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 10),
              child: Text(
                v.subtitle ?? 'Hold or tap \u2261 to reorder \u00b7 Swap opens form demos \u00b7 \u00d7 removes',
                style: LedgerType.caption(Ledger.text2),
              ),
            ),
            if (v.done.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 8),
                child: Container(
                  key: const Key('exercises.done_bar'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: Ledger.card2,
                    borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Ledger.divider,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'DONE',
                          style: LedgerType.kicker(Ledger.text2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          v.done.length == 1
                              ? '${v.done.first.name} \u00b7 ${v.done.first.summary}'
                              : '${v.done.length} lifts logged (${v.done.map((d) => d.name).join(', ')})',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: LedgerType.caption(Ledger.text2)
                              .copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Flexible(
              child: items.isEmpty
                  ? Padding(
                      padding: EdgeInsets.fromLTRB(side, 12, side, 16),
                      child: LedgerCard(
                        margin: EdgeInsets.zero,
                        child: Text(
                          'No exercises left. Add one below.',
                          key: const Key('exercises.empty'),
                          style: LedgerType.bodyText(Ledger.text2),
                        ),
                      ),
                    )
                  : Padding(
                      padding: EdgeInsets.symmetric(horizontal: side),
                      child: Material(
                        color: Ledger.card,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            SupremeShapes.rMd,
                          ),
                          side: const BorderSide(color: Ledger.divider),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ReorderableListView.builder(
                          key: const Key('exercises.list'),
                          shrinkWrap: true,
                          buildDefaultDragHandles: false,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          itemCount: items.length,
                          onReorderItem: (from, to) {
                            if (lockFirst && (from == 0 || to == 0)) return;
                            widget.onReorder(from, to);
                          },
                          proxyDecorator: (child, _, a) =>
                              liftProxy(context, child, a, color: Ledger.card2),
                          itemBuilder: (_, i) => _row(
                            context,
                            i: i,
                            keyId: keys[i],
                            item: items[i],
                            count: items.length,
                            accent: v.accent,
                            lockFirst: lockFirst,
                          ),
                        ),
                      ),
                    ),
            ),
            if (v.canAdd && widget.onAdd != null)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 6),
                child: FlexBigButton(
                  key: const Key('exercises.add'),
                  label: '+ ADD EXERCISE',
                  onTap: () => _once(widget.onAdd!),
                ),
              ),
            if (v.footerNote != null)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 2, side, 12),
                child: Text(
                  v.footerNote!,
                  textAlign: TextAlign.center,
                  style: LedgerType.caption(Ledger.text3),
                ),
              )
            else
              const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required int i,
    required String keyId,
    required ExercisesSheetItem item,
    required int count,
    required Color accent,
    required bool lockFirst,
  }) {
    final canUp = i > 0 && item.canReorder && !(lockFirst && i == 1);
    final canDown = i < count - 1 && item.canReorder;
    final canMove = count > 1 && item.canReorder && (canUp || canDown);

    // Tapping ≡ opens a compact Move up / Move down menu (1-tap fallback +
    // accessibility); holding 120ms drags directly.
    Widget handle = PopupMenuButton<int>(
      key: Key('exercises.move.$i'),
      enabled: canMove,
      tooltip: 'Reorder ${item.name}',
      padding: EdgeInsets.zero,
      onSelected: (delta) {
        if (widget.onMoveItem != null) {
          widget.onMoveItem!(item.exerciseId, delta);
        } else {
          widget.onReorder(i, i + delta);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          key: Key('exercises.up.$i'),
          value: -1,
          enabled: canUp,
          child: const Text('Move up'),
        ),
        PopupMenuItem(
          key: Key('exercises.down.$i'),
          value: 1,
          enabled: canDown,
          child: const Text('Move down'),
        ),
      ],
      child: Container(
        key: Key('exercises.handle.$i'),
        width: 44,
        height: 52,
        alignment: Alignment.center,
        child: LaneIcon(
          LaneIcons.drag,
          size: 22,
          color: item.canReorder
              ? Ledger.text3
              : Ledger.text3.withValues(alpha: 0.3),
        ),
      ),
    );
    if (item.canReorder && count > 1) {
      handle = _DelayedHandleDrag(index: i, child: handle);
    }

    final textBlock = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (item.isNow)
                Container(
                  key: Key('exercises.now.${item.exerciseId}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'NOW',
                    style: LedgerType.kicker(Ledger.labelOn(accent))
                        .copyWith(fontSize: 10),
                  ),
                ),
              Text(
                item.name,
                style: LedgerType.bodyText().copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(item.prescription, style: LedgerType.caption(Ledger.text2)),
              if (item.tag != null)
                Container(
                  key: Key('exercises.tag.${item.exerciseId}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: const ShapeDecoration(
                    color: Ledger.card2,
                    shape: StadiumBorder(),
                  ),
                  child: Text(
                    item.tag!,
                    style: LedgerType.caption(Ledger.text)
                        .copyWith(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    final openStats = item.canStats && widget.onStats != null
        ? () => _once(() => widget.onStats!(item.exerciseId))
        : null;

    Widget middle = openStats == null
        ? textBlock
        : Semantics(
            button: true,
            label: '${item.name}, ${item.prescription}. See stats',
            excludeSemantics: true,
            onTap: openStats,
            child: InkWell(
              key: Key('exercises.stats.${item.exerciseId}'),
              onTap: openStats,
              borderRadius: BorderRadius.circular(8),
              child: textBlock,
            ),
          );

    final swapTap = item.canSwap && widget.onSwap != null
        ? () => _once(() => widget.onSwap!(item.exerciseId))
        : null;
    final removeTap = item.canRemove && widget.onRemove != null
        ? () => _once(() => widget.onRemove!(item.exerciseId))
        : null;

    Widget rowContent = Container(
      key: Key('exercises.row.${item.exerciseId}'),
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        border: i == 0
            ? null
            : const Border(top: BorderSide(color: Ledger.divider)),
      ),
      child: Row(
        children: [
          handle,
          Expanded(child: middle),
          if (widget.onSwap != null)
            _ActionIcon(
              key: Key('exercises.swap.${item.exerciseId}'),
              icon: LaneIcons.swap,
              semantic: 'Swap ${item.name}',
              bg: Ledger.card2,
              fg: Ledger.text,
              onTap: swapTap,
            ),
          if (widget.onRemove != null) ...[
            const SizedBox(width: 4),
            _ActionIcon(
              key: Key('exercises.remove.${item.exerciseId}'),
              icon: LaneIcons.close,
              semantic: 'Remove ${item.name}',
              bg: Ledger.error.withValues(alpha: 0.1),
              fg: Ledger.error,
              onTap: removeTap,
            ),
          ],
          const SizedBox(width: 2),
        ],
      ),
    );

    if (item.canReorder && count > 1) {
      rowContent = ReorderableDelayedDragStartListener(
        index: i,
        child: rowContent,
      );
    }

    return KeyedSubtree(key: ValueKey(keyId), child: rowContent);
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    super.key,
    required this.icon,
    required this.semantic,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final LaneIconData icon;
  final String semantic;
  final Color bg;
  final Color fg;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: semantic,
    excludeSemantics: true,
    onTap: onTap,
    child: InkResponse(
      onTap: onTap,
      radius: 24,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: onTap == null ? bg.withValues(alpha: 0.35) : bg,
              borderRadius: BorderRadius.circular(11),
            ),
            child: LaneIcon(
              icon,
              size: 18,
              color: onTap == null ? fg.withValues(alpha: 0.3) : fg,
            ),
          ),
        ),
      ),
    ),
  );
}

class _DelayedHandleDrag extends ReorderableDragStartListener {
  const _DelayedHandleDrag({required super.index, required super.child});
  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(
        delay: const Duration(milliseconds: 120),
        debugOwner: this,
      );
}
