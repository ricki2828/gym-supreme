import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, LaneIconData, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../screens/view_models.dart';
import '../../theme/supreme_theme.dart';
import '../../theme/supreme_widgets.dart';
import '../lit_widgets.dart';

/// Today's rotation hero (F1): the next workout type in its flood colour,
/// the lifts the engine would pick, and one big START. Pure widget over
/// plain data; the flow in flows.dart owns the state.
class RotationHeroCard extends StatelessWidget {
  const RotationHeroCard({
    super.key,
    this.addAlways = false,
    this.keptTags = const {},
    this.keptNote,
    this.onEmptyWorkout,
    required this.type,
    required this.title,
    required this.dayLine,
    required this.muscleLine,
    required this.plan,
    required this.alternatives,
    required this.onStart,
    required this.onAlternative,
    required this.onPickMuscles,
    this.onRotation,
    this.onStartingWeights,
    this.minutes,
    this.onMinutes,
    this.editing = false,
    this.onToggleEdit,
    this.onEditExercises,
    this.onSwapItem,
    this.onRemoveItem,
    this.onAddItem,
    this.warning,
    this.onWarningAccept,
    this.readyLine,
    this.coach,
    this.onStats,
  });

  /// A tap on a lift opens its stats (not while [editing]).
  final ValueChanged<String>? onStats;

  /// The on-device coach's chip (or what it added), under the plan card; at
  /// most one, and null with the coach off.
  final Widget? coach;

  /// "Rested: last trained 5 days ago." under the muscle line.
  final String? readyLine;

  /// F9, shaping before Start. [onMinutes] set: the 30 / 45 / 60 min chips
  /// ([minutes] is the selected one). [onToggleEdit] set: the "Swap a lift"
  /// pill; while [editing], each lift row gets Swap and Remove and a
  /// "+ Add exercise" row ends the list. All null = the plain hero.
  final int? minutes;
  final ValueChanged<int>? onMinutes;
  final bool editing;
  final VoidCallback? onToggleEdit;

  /// Unified Edit exercises entry point (flag `flex`): opens the single
  /// `ExercisesSheet` (reorder, rich Swap, remove, + Add exercise) instead of
  /// toggling inline row icons.
  final VoidCallback? onEditExercises;
  final void Function(String exerciseId)? onSwapItem;
  final void Function(String exerciseId)? onRemoveItem;
  final VoidCallback? onAddItem;

  /// Flag `flex`: "+ Add exercise" also shows while not shaping.
  final bool addAlways;

  /// Exercise id -> "every workout": the lifts he keeps in this plan.
  final Map<String, String> keptTags;

  /// Said under the lifts when one he keeps cannot be done at this gym.
  final String? keptNote;

  /// Starts a workout with no plan (or picks a saved one); null hides it.
  final VoidCallback? onEmptyWorkout;

  final WorkoutType type;

  /// "Push".
  final String title;

  /// "ROTATION · DAY 1 OF 3".
  final String dayLine;

  /// "Chest · Front delts · Triceps".
  final String muscleLine;
  final SessionPlanView plan;

  /// Other rotation types: (id, label).
  final List<(String, String)> alternatives;
  final VoidCallback onStart;
  final void Function(String typeId) onAlternative;
  final VoidCallback onPickMuscles;
  final VoidCallback? onRotation;

  /// First run (no history, no starting weights): a pill under START, so a
  /// new user sets weights before the cold-start sets.
  final VoidCallback? onStartingWeights;

  /// F10: "Legs trained yesterday — do Push instead?"; tapping the line runs
  /// [onWarningAccept] (null: the line is only a notice).
  final String? warning;
  final VoidCallback? onWarningAccept;

  @override
  Widget build(BuildContext context) {
    final accent = supremeAccent(type);
    const ink = Ledger.text;
    const sub = Ledger.text2;
    final n = plan.items.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Design A: one flooded field in the lane colour. Only large display
        // type (the title, the START label) sits straight on it; every small
        // string sits on a white plate or pill (white on the Push field is
        // 4.39:1, short of 4.5 for small text).
        Container(
          key: const Key('today.hero'),
          padding: const EdgeInsets.all(SupremeShapes.cardPad),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(SupremeShapes.rLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: const ShapeDecoration(
                    color: Ledger.card,
                    shape: StadiumBorder(),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      Flexible(
                        child: Text(dayLine, style: LitType.cap(12, sub)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // One line: a wrapped headline pushes START off the screen.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${title.toUpperCase()} DAY',
                  style: LitType.display(64, Ledger.card),
                ),
              ),
              if (warning != null) ...[
                const SizedBox(height: 4),
                Semantics(
                  button: onWarningAccept != null,
                  label: warning,
                  excludeSemantics: true,
                  onTap: onWarningAccept,
                  child: InkWell(
                    key: const Key('today.hero.warning'),
                    onTap: onWarningAccept,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Ledger.card,
                        border: Border.all(color: Ledger.warning, width: 1.5),
                        borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                      ),
                      child: Row(
                        children: [
                          LaneIcon(LaneIcons.warning, color: ink),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              warning!,
                              style: LitType.body(15, ink, FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // START sits right under the title, so it is on screen at any
              // text size; the lift list below can be as long as it likes.
              BigButton(
                key: const Key('today.hero.start'),
                label: 'START ${title.toUpperCase()}',
                colour: Ledger.card,
                ink: Ledger.text,
                height: 80,
                fontSize: 44,
                radius: 40,
                onTap: onStart,
              ),
              const SizedBox(height: 10),
              Container(
                key: const Key('today.hero.plate'),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                decoration: BoxDecoration(
                  color: Ledger.card,
                  borderRadius: BorderRadius.circular(SupremeShapes.rMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$muscleLine\n$n ${n == 1 ? 'lift' : 'lifts'} · '
                      '${plan.minutes} min',
                      style: LitType.body(15, sub, FontWeight.w700),
                    ),
                    if (readyLine != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          readyLine!,
                          key: const Key('today.hero.ready'),
                          style: LitType.body(15, ink, FontWeight.w800),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Column(
                      key: const Key('today.hero.lifts'),
                      children: [
                        for (var i = 0; i < plan.items.length; i++)
                          _LiftRow(
                            item: plan.items[i],
                            first: i == 0,
                            ink: ink,
                            tag: keptTags[plan.items[i].exerciseId],
                            onStats:
                                editing ||
                                    onStats == null ||
                                    plan.items[i].unit == LoadUnit.timed
                                ? null
                                : () => onStats!(plan.items[i].exerciseId),
                            trailing: [
                              if (editing && onSwapItem != null)
                                _RowIcon(
                                  key: Key(
                                    'today.hero.swap.${plan.items[i].exerciseId}',
                                  ),
                                  ink: ink,
                                  icon: LaneIcons.swap,
                                  semantic: 'Swap ${plan.items[i].name}',
                                  onTap: () =>
                                      onSwapItem!(plan.items[i].exerciseId),
                                ),
                              if (editing && onRemoveItem != null)
                                _RowIcon(
                                  key: Key(
                                    'today.hero.remove.${plan.items[i].exerciseId}',
                                  ),
                                  ink: ink,
                                  icon: LaneIcons.close,
                                  semantic: 'Remove ${plan.items[i].name}',
                                  // A plan keeps at least one lift.
                                  onTap: plan.items.length <= 1
                                      ? null
                                      : () => onRemoveItem!(
                                          plan.items[i].exerciseId,
                                        ),
                                ),
                            ],
                          ),
                        if ((editing || addAlways) && onAddItem != null)
                          Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: Ledger.divider),
                              ),
                            ),
                            child: InkWell(
                              key: const Key('today.hero.add'),
                              onTap: onAddItem,
                              child: Semantics(
                                button: true,
                                label: 'Add an exercise',
                                excludeSemantics: true,
                                onTap: onAddItem,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    '+ Add exercise',
                                    style: LitType.body(
                                      15,
                                      ink,
                                      FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (keptNote != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: Text(
                          keptNote!,
                          key: const Key('today.hero.keptNote'),
                          style: LitType.body(13, ink, FontWeight.w700),
                        ),
                      ),
                    if (plan.uncovered.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: Text(
                          'No kit here for ${plan.uncovered.join(', ')}.',
                          key: const Key('today.hero.uncovered'),
                          style: LitType.body(13, ink, FontWeight.w700),
                        ),
                      ),
                    if (onEditExercises != null ||
                        onToggleEdit != null ||
                        onMinutes != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (onEditExercises != null)
                            HeroPill(
                              key: const Key('today.hero.edit'),
                              label: 'Edit exercises',
                              icon: LaneIcons.edit,
                              onTap: onEditExercises!,
                              fill: Ledger.text,
                              ink: Ledger.card,
                              edge: Ledger.text,
                            )
                          else if (onToggleEdit != null)
                            HeroPill(
                              key: const Key('today.hero.shape'),
                              label: editing
                                  ? 'Done shaping'
                                  : addAlways
                                  ? 'Swap or remove'
                                  : 'Swap a lift',
                              onTap: onToggleEdit!,
                              onPastel: true,
                              ink: ink,
                            ),
                          if (onMinutes != null)
                            _MinutesChips(
                              selected: minutes,
                              onPick: onMinutes!,
                              ink: ink,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (coach != null) ...[const SizedBox(height: 12), coach!],
        const SizedBox(height: 16),
        // No wrapper card: the kicker and the chips sit on the page.
        Text(
          'NOT FEELING ${title.toUpperCase()}?',
          style: LitType.cap(12, sub),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (onEmptyWorkout != null)
              HeroPill(
                key: const Key('today.hero.empty'),
                label: '+ Empty workout',
                onTap: onEmptyWorkout!,
                fill: Ledger.text,
                ink: Ledger.card,
                edge: Ledger.text,
              ),
            for (final (id, label) in alternatives)
              HeroPill(
                key: Key('today.hero.alt.$id'),
                label: 'Do $label instead',
                onTap: () => onAlternative(id),
                fill: Ledger.card,
                ink: ink,
                edge: Ledger.divider,
              ),
            HeroPill(
              key: const Key('today.hero.pick'),
              label: 'Pick muscles',
              onTap: onPickMuscles,
              fill: Ledger.card,
              ink: ink,
              edge: Ledger.divider,
            ),
            if (onStartingWeights != null)
              HeroPill(
                key: const Key('today.hero.starting_weights'),
                label: 'Set starting weights',
                onTap: onStartingWeights!,
                fill: Ledger.card,
                ink: ink,
                edge: Ledger.divider,
              ),
            if (onRotation != null)
              HeroPill(
                key: const Key('today.hero.rotation'),
                label: 'Rotation ›',
                onTap: onRotation!,
                fill: Ledger.card,
                ink: ink,
                edge: Ledger.divider,
              ),
          ],
        ),
      ],
    );
  }
}

/// One lift in the plate: the name, and what to do under it. Every row has
/// the same two lines, so the list keeps one rhythm whatever the lift. "EA"
/// is short for "each hand" here only; the set screen and a screen reader
/// say it in full.
class _LiftRow extends StatelessWidget {
  const _LiftRow({
    required this.item,
    required this.first,
    required this.ink,
    this.trailing = const [],
    this.onStats,
    this.tag,
  });

  /// "every workout": he keeps this lift here.
  final String? tag;
  final VoidCallback? onStats;
  final PlanItem item;
  final bool first;
  final Color ink;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final pr = prescription(item).replaceFirst('each hand', 'ea').toUpperCase();
    final row = Container(
      constraints: BoxConstraints(minHeight: onStats == null ? 44 : 48),
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: Ledger.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (tag == null)
                    Text(
                      item.name,
                      style: LitType.body(15, ink, FontWeight.w800),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          item.name,
                          style: LitType.body(15, ink, FontWeight.w800),
                        ),
                        Container(
                          key: Key('today.hero.tag.${item.exerciseId}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: const ShapeDecoration(
                            color: Ledger.card2,
                            shape: StadiumBorder(),
                          ),
                          child: Text(
                            tag!,
                            style: LitType.body(12, ink, FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      pr,
                      semanticsLabel: prescription(item),
                      style: LitType.display(18, ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...trailing,
          if (onStats != null) ...[
            const SizedBox(width: 4),
            LaneIcon(LaneIcons.chevronRight, size: 18, color: ink),
          ],
        ],
      ),
    );
    if (onStats == null) return row;
    return Semantics(
      button: true,
      label: [item.name, ?tag, '${prescription(item)}. See stats'].join(', '),
      excludeSemantics: true,
      onTap: onStats,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('today.hero.stats.${item.exerciseId}'),
          onTap: onStats,
          child: row,
        ),
      ),
    );
  }
}

/// An outlined 48 dp pill button.
class HeroPill extends StatelessWidget {
  const HeroPill({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.onPastel = false,
    this.ink,
    this.fill,
    this.edge,
  });
  final String label;
  final VoidCallback onTap;
  final LaneIconData? icon;

  /// On a pastel tile (dark ink) rather than on the dark canvas.
  final bool onPastel;

  /// Overrides the pastel ink (the hero's own label colour).
  final Color? ink;

  /// A solid fill (white chips on the page); null = transparent.
  final Color? fill;

  /// Overrides the border colour only (the hairline of a white chip).
  final Color? edge;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      customBorder: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: ShapeDecoration(
          color: fill,
          shape: StadiumBorder(
            side: BorderSide(
              color: edge ?? ink ?? (onPastel ? Lit.onColour : Ledger.divider),
              width: 1.5,
            ),
          ),
        ),
        // widthFactor: the pill is as wide as its label, not the whole row.
        child: Center(
          widthFactor: 1,
          child: icon == null
              ? Text(
                  label,
                  style: LitType.body(
                    14,
                    ink ?? (onPastel ? Lit.onColour : Lit.ink),
                    FontWeight.w800,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LaneIcon(
                      icon!,
                      size: 16,
                      color: ink ?? (onPastel ? Lit.onColour : Lit.ink),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        style: LitType.body(
                          14,
                          ink ?? (onPastel ? Lit.onColour : Lit.ink),
                          FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
}

/// A 44 dp round-ish icon button inside a lift row.
class _RowIcon extends StatelessWidget {
  const _RowIcon({
    super.key,
    required this.icon,
    required this.semantic,
    required this.onTap,
    required this.ink,
  });
  final Color ink;
  final LaneIconData icon;
  final String semantic;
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
        child: LaneIcon(
          icon,
          size: 22,
          color: onTap == null ? ink.withValues(alpha: 0.3) : ink,
        ),
      ),
    ),
  );
}

/// "30 · 45 · 60 min": three tappable segments, the chosen one filled.
class _MinutesChips extends StatelessWidget {
  const _MinutesChips({
    required this.selected,
    required this.onPick,
    required this.ink,
  });
  final Color ink;
  final int? selected;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    decoration: ShapeDecoration(
      shape: StadiumBorder(side: BorderSide(color: ink, width: 1.5)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final m in const [30, 45, 60])
          Semantics(
            button: true,
            selected: selected == m,
            label: '$m minutes',
            excludeSemantics: true,
            onTap: () => onPick(m),
            child: InkWell(
              key: Key('today.hero.minutes.$m'),
              onTap: () => onPick(m),
              customBorder: const StadiumBorder(),
              child: Container(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: selected == m ? ink : Colors.transparent,
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  '$m',
                  style: LitType.body(
                    14,
                    selected == m
                        ? (ink == Ledger.onZoneLight ? Lit.onColour : Ledger.bg)
                        : ink,
                    FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 4, right: 10),
          child: Text('min', style: LitType.body(14, ink, FontWeight.w800)),
        ),
      ],
    ),
  );
}
