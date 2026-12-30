import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/view_models.dart';
import '../theme/supreme_theme.dart';
import 'press_weight.dart';

/// LIT type helpers: Barlow Condensed caps for display, Plus Jakarta Sans for
/// text. Sizes are the mockups' CSS px (412-wide frame), used as dp.
abstract final class LitType {
  static TextStyle display(double size, [Color colour = Lit.ink]) => TextStyle(
    fontFamily: RunSoloType.display,
    fontSize: size,
    fontWeight: FontWeight.w800,
    height: 0.92,
    letterSpacing: size * 0.01,
    fontFeatures: RunSoloType.tabular,
    color: colour,
  );

  static TextStyle body(
    double size, [
    Color colour = Lit.ink,
    FontWeight weight = FontWeight.w400,
  ]) => TextStyle(
    fontFamily: RunSoloType.ui,
    fontSize: size,
    fontWeight: weight,
    height: 1.35,
    color: colour,
  );

  /// Small caps label ("LIFT 1 OF 5 · SET 3 OF 4").
  /// The mono label face shared with Run (spec v2.1 section 10), never under
  /// 12 sp: smaller, its thin strokes fail the pixel contrast check.
  static TextStyle cap(double size, [Color colour = Lit.ink]) {
    final used = size < 12 ? 12.0 : size;
    return TextStyle(
      fontFamily: 'JetBrains Mono',
      fontSize: used,
      fontWeight: FontWeight.w500,
      letterSpacing: used * 0.06,
      height: 1.2,
      color: colour,
    );
  }
}

/// The sheet at the foot of the picker (rounded top).
class DarkSheet extends StatelessWidget {
  const DarkSheet({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: EdgeInsets.fromLTRB(
      20,
      14,
      20,
      20 + MediaQuery.paddingOf(context).bottom,
    ),
    decoration: const BoxDecoration(
      color: Ledger.card,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(SupremeShapes.rLg),
      ),
    ),
    child: child,
  );
}

/// The full-width display-type action ("START PUSH", "DONE").
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.colour,
    required this.ink,
    required this.onTap,
    this.height = 56,
    this.width,
    this.fontSize = 30,
    this.sub,
    this.subColour,
    this.radius = 16,
    this.sidePad = 12,
    this.semanticLabel,
    this.weighted = false,
  });
  final String label;
  final Color colour;
  final Color ink;
  final VoidCallback? onTap;
  final double height;
  final double? width;
  final double fontSize;
  final String? sub;
  final Color? subColour;
  final double radius;

  /// Least space left and right of the label; it scales down to keep it.
  final double sidePad;
  final String? semanticLabel;

  /// Sinks under the finger and springs back (the DONE button).
  final bool weighted;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: semanticLabel ?? [label, ?sub].join('. '),
    excludeSemantics: true,
    onTap: onTap,
    // Dimmed when it cannot be tapped (B38); Semantics already says disabled.
    child: _weight(
      Opacity(
        opacity: onTap == null ? 0.38 : 1,
        child: Material(
          color: colour,
          borderRadius: BorderRadius.circular(radius),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(radius),
            child: SizedBox(
              height: height,
              width: width ?? double.infinity,
              // Scales down rather than clipping at large text (1.3x): the sub
              // line ("as planned / changed") is what one-tap Done relies on.
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: sidePad, vertical: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: LitType.display(fontSize, ink)),
                      if (sub != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          sub!,
                          style: LitType.body(
                            15,
                            subColour ?? ink,
                            FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _weight(Widget child) =>
      weighted ? PressWeight(enabled: onTap != null, child: child) : child;
}

/// "Condo gym ▾" when it opens the switcher; plain text with one gym.
class GymChip extends StatelessWidget {
  const GymChip({
    super.key,
    required this.name,
    this.onTap,
    this.dark = false,
    this.ink,
  });
  final String name;
  final VoidCallback? onTap;
  final bool dark;

  /// Overrides the label and border colour (a hero whose ink is not onColour).
  final Color? ink;
  @override
  Widget build(BuildContext context) {
    // dark: on a dark surface (light text); otherwise on a pastel tile.
    final fg = ink ?? (dark ? Lit.ink : Lit.onColour);
    if (onTap == null) {
      return Semantics(
        // Its own stop, not a tail of the title beside it.
        container: true,
        label: 'Gym: $name',
        excludeSemantics: true,
        // As tall as the chip, so the row around it does not move.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LitType.body(
                13,
                ink ?? (dark ? Ledger.text2 : Lit.onColour),
                FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      label: 'Gym: $name. Change gym',
      excludeSemantics: true,
      onTap: onTap,
      // 48 dp tap target around a 32 dp chip.
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: ink ?? (dark ? Ledger.text3 : Lit.onColour),
                  width: 1.5,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LitType.body(12, fg, FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 4),
                  LaneIcon(LaneIcons.chevronDown, size: 14, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The drag handle.
class Grip extends StatelessWidget {
  const Grip({super.key, this.colour = Ledger.text3});
  final Color colour;
  @override
  Widget build(BuildContext context) =>
      LaneIcon(LaneIcons.drag, size: 24, color: colour);
}

/// Planned exercises with drag handles; reorder through [onReorder]
/// (`to` is the final index, already adjusted for the removed item).
class PlanList extends StatelessWidget {
  const PlanList({
    super.key,
    required this.items,
    this.onReorder,
    this.dark = false,
    this.ruleColour,
    this.maxHeight,
    this.markFirst = false,
    this.lockFirst = false,
    this.moveMenu = false,
    this.onMoveItem,
    this.onStats,
    this.showHandles = true,
  });

  /// Whether to draw the leading drag grip when [moveMenu] is false.
  final bool showHandles;

  /// A tap on a row (not its handle or menu) opens that lift's stats. Null,
  /// and always for a timed lift (it has none): the row does nothing.
  final ValueChanged<String>? onStats;

  /// Move up / down from the row menu, by exercise id (live lists): resolved
  /// by the owner at the moment it runs, not by the index the row had when it
  /// was drawn. Without it the menu falls back to [onReorder] with indexes.
  final void Function(String exerciseId, int delta)? onMoveItem;

  /// Live lists: a 48 dp handle that starts a drag after a short hold, a
  /// long-press anywhere on the row, and a Move up / Move down menu on every
  /// row (the sure way when a drag will not take). Off for the picker.
  final bool moveMenu;

  /// The first row cannot be dragged (a timer block runs on it): its handle
  /// is dimmed and does nothing.
  final bool lockFirst;

  /// Tags the first row "NOW" (the live screen's list starts with the
  /// current exercise).
  final bool markFirst;

  /// When set, the list scrolls inside this height instead of growing.
  final double? maxHeight;
  final List<PlanItem> items;
  final void Function(int from, int to)? onReorder;
  final bool dark;
  final Color? ruleColour;

  @override
  Widget build(BuildContext context) {
    // dark: on a dark surface (light text); otherwise on a pastel tile.
    final fg = dark ? Lit.ink : Lit.onColour;
    final rule =
        ruleColour ?? (dark ? Ledger.divider : const Color(0x33121417));
    // Stable keys across reorders: the id, plus its occurrence if repeated.
    final seen = <String, int>{};
    final keys = [
      for (final p in items)
        '${p.exerciseId}~${seen.update(p.exerciseId, (n) => n + 1, ifAbsent: () => 0)}',
    ];
    Widget row(int i) {
      final p = items[i];
      final locked = lockFirst && i == 0;
      final grip = Grip(
        colour: locked
            ? (dark ? const Color(0x558C93A4) : const Color(0x55121417))
            : (dark ? Ledger.text3 : Lit.onColour),
      );
      // The handle: an opaque 48 x 56 target around the icon.
      final handle = moveMenu
          ? Container(
              key: Key('plan.handle.$i'),
              width: 48,
              height: 56,
              color: Colors.transparent,
              alignment: Alignment.center,
              child: grip,
            )
          : SizedBox(
              width: 44,
              height: 48,
              child: Align(alignment: Alignment.centerLeft, child: grip),
            );
      final label =
          '${markFirst && i == 0 ? 'Current exercise: ' : ''}'
          '${p.name}, ${prescription(p)}'
          '${locked ? ', timer running, cannot be moved' : ''}';
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The tag sits above the name, not beside it: a 320 dp phone at
          // 1.3x text has no room for another word in the row.
          if (markFirst && i == 0) Text('NOW', style: LitType.cap(11, fg)),
          Text(p.name, style: LitType.body(14, fg, FontWeight.w700)),
          if (moveMenu)
            Text(prescription(p), style: LitType.body(13, fg, FontWeight.w600)),
        ],
      );
      final live = onReorder != null && !locked;
      final stats = onStats == null || p.unit == LoadUnit.timed
          ? null
          : () => onStats!(p.exerciseId);
      // The label and the tap of a row, in one place for both layouts.
      Widget tappable(Widget child) => stats == null
          ? Semantics(label: label, excludeSemantics: true, child: child)
          : Semantics(
              button: true,
              label: label,
              onTapHint: 'see its stats',
              excludeSemantics: true,
              onTap: stats,
              child: InkWell(
                key: Key('plan.stats.$i'),
                onTap: stats,
                child: child,
              ),
            );
      Widget body;
      if (moveMenu) {
        final canUp = i > 0 && !locked && !(lockFirst && i == 1);
        final canDown = i < items.length - 1 && !locked;
        // The label covers the text only: the handle and the menu are
        // siblings, so the menu keeps its own tap action.
        body = Row(
          children: [
            live ? PlanHandleDrag(index: i, child: handle) : handle,
            Expanded(
              child: tappable(
                stats == null
                    ? text
                    : ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          heightFactor: 1,
                          child: text,
                        ),
                      ),
              ),
            ),
            SizedBox(
              width: 48,
              height: 48,
              child: PopupMenuButton<int>(
                key: Key('plan.menu.$i'),
                padding: EdgeInsets.zero,
                tooltip: 'Move ${p.name}',
                enabled:
                    (onReorder != null || onMoveItem != null) &&
                    (canUp || canDown),
                icon: LaneIcon(LaneIcons.more, color: fg),
                onSelected: (d) => onMoveItem != null
                    ? onMoveItem!(p.exerciseId, d)
                    : onReorder!(i, i + d),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: Key('plan.up.$i'),
                    value: -1,
                    enabled: canUp,
                    child: const Text('Move up'),
                  ),
                  PopupMenuItem(
                    key: Key('plan.down.$i'),
                    value: 1,
                    enabled: canDown,
                    child: const Text('Move down'),
                  ),
                ],
              ),
            ),
          ],
        );
        if (live) {
          body = ReorderableDelayedDragStartListener(index: i, child: body);
        }
      } else {
        body = tappable(
          Row(
            children: [
              if (showHandles)
                if (live)
                  ReorderableDragStartListener(index: i, child: handle)
                else
                  handle,
              Expanded(child: text),
              const SizedBox(width: 8),
              // Capped so a long load wraps instead of squeezing the name.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                ),
                child: Text(
                  // "EACH HAND" wraps as one phrase, never a lone "HAND".
                  prescription(p)
                      .toUpperCase()
                      .replaceAll('EACH HAND', 'EACH\u00a0HAND'),
                  textAlign: TextAlign.end,
                  style: LitType.display(20, fg),
                ),
              ),
            ],
          ),
        );
      }
      return Container(
        key: ValueKey(keys[i]),
        constraints: BoxConstraints(minHeight: moveMenu ? 56 : 48),
        padding: EdgeInsets.symmetric(vertical: moveMenu ? 4 : 0),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: rule)),
        ),
        child: body,
      );
    }

    Widget capped(Widget w) => maxHeight == null
        ? w
        : ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight!),
            child: w,
          );
    if (onReorder == null) {
      final rows = Column(
        children: [for (var i = 0; i < items.length; i++) row(i)],
      );
      return capped(
        maxHeight == null ? rows : SingleChildScrollView(child: rows),
      );
    }
    final list = ReorderableListView(
      shrinkWrap: true,
      physics: maxHeight == null ? const NeverScrollableScrollPhysics() : null,
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) => onReorder!(from, to),
      proxyDecorator: (child, _, a) =>
          liftProxy(context, child, a, color: dark ? Lit.card2 : Lit.ink),
      children: [for (var i = 0; i < items.length; i++) row(i)],
    );
    return capped(list);
  }
}

/// The row's drag handle: a drag starts after a 120 ms hold, which beats the
/// page's own scroll (an immediate drag lost to it, so it took several tries).
class PlanHandleDrag extends ReorderableDragStartListener {
  const PlanHandleDrag({super.key, required super.index, required super.child});
  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(
        delay: const Duration(milliseconds: 120),
        debugOwner: this,
      );
}

/// How lifted a row being dragged is [t] (0..1) into the pick-up: size 1 ->
/// 1.02 and shadow 0 -> 8, easing out so there is no overshoot.
double liftAmount(double t) => Curves.easeOutCubic.transform(t.clamp(0.0, 1.0));

/// The row under the finger while reordering: it lifts (a slightly bigger
/// size, a deeper shadow) as the others slide apart. With reduce motion it is
/// simply lifted. [color] null leaves the row's own background showing.
Widget liftProxy(
  BuildContext context,
  Widget child,
  Animation<double> animation, {
  Color? color,
}) {
  final still = MediaQuery.disableAnimationsOf(context);
  return AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final t = still ? 1.0 : liftAmount(animation.value);
      return Transform.scale(
        scale: 1 + 0.02 * t,
        child: Material(
          key: const Key('lift.proxy'),
          color: color ?? Colors.transparent,
          elevation: 8 * t,
          child: child,
        ),
      );
    },
    child: child,
  );
}
