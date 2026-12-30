import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';
import '../widgets/insight_cards.dart';
import '../widgets/ledger/ledger_widgets.dart';
import '../widgets/progress_dashboard.dart';
import '../widgets/recency.dart';
import 'progress_insights.dart';
import 'progress_model.dart';

/// The Progress tab (G1b), in Ledger. Stats tidy (Ricki 17-Dec): this week's
/// volume, the recency body map and what to train, then one section per
/// muscle group holding its muscles and lifts, then consistency. Nothing is
/// said twice. A pure widget over [ProgressView]; the adapter in flows.dart
/// builds the view from the engine.
class ProgressScreen extends StatelessWidget {
  const ProgressScreen({
    super.key,
    required this.view,
    required this.onOpenProfile,
    this.onReviewLeftOut,
    required this.onOpenLift,
    required this.onConfirm,
    this.onEditFlag,
    this.onIgnoreFlag,
    this.showDashboard = false,
    this.bodySection,
    this.coachRow,
    this.muscleDays = const {},
    this.noKit = const {},
    this.focus,
  });

  /// Muscle id to whole days since trained (engine `MuscleStatus.daysSince`,
  /// null = never); empty = no gym to read, rows show no recency.
  final Map<String, int?> muscleDays;

  /// Muscles with no kit at this gym (`MuscleStatus.uncoveredAtGym`).
  final Set<String> noKit;

  /// Shared with the body map's taps: opens and scrolls to a muscle.
  final MuscleFocus? focus;

  final ProgressView view;
  final VoidCallback onOpenProfile;

  /// Opens the list of sets left out of the figures; null = no row for it
  /// (each lift's own sheet has them).
  final VoidCallback? onReviewLeftOut;
  final void Function(LiftCard card) onOpenLift;

  /// Typo-flagged set: he says the number is right.
  final void Function(IgnoredSet set) onConfirm;

  /// Open that set's workout to fix a typo; null hides the button.
  final void Function(IgnoredSet set)? onEditFlag;

  /// Keep the set out and drop its banner row; null hides the button.
  final void Function(IgnoredSet set)? onIgnoreFlag;

  /// F5 slice 2 (flag `liftpage`): consistency, the 4-week volume average and
  /// weekly sets by muscle group in place of the plain hard-sets list.
  final bool showDashboard;

  /// Optional body map section (e.g. `BodySection`): the tab's hero, first.
  final Widget? bodySection;

  /// The coach's row under the insight headline (a suggestion, what it added,
  /// or why it has nothing yet); null with the coach off.
  final Widget? coachRow;

  void _showHow(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Ledger.bg,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(ledgerSide(ctx), 0, ledgerSide(ctx), 24),
        child: Text(
          'Strength is an estimated one-rep max (Epley) from sets of 1 to 10 '
          'reps in the last 90 days; 11-12 reps are marked rough. A lift sits '
          'under the group of its first main muscle. The rise beside it '
          'compares its best now with the earliest week in the window.\n\n'
          'Volume is kg × reps. The usual covers up to 4 weeks before this '
          'one.\n\n'
          'A group header counts each hard set once, under its first main '
          'muscle. A muscle row counts a hard set in full for every muscle it '
          'works, secondary ones too. The weekly target of $weeklySetTarget '
          'is for the big muscles only.\n\n'
          'Map colours: how long since a workout trained the muscle. A '
          'workout trains it when its sets add up to 2 or more for it: main '
          'muscle 1 a set, secondary 0.5. So one hard set can show in the '
          'count without the muscle counting as trained.\n\n'
          'A streak week has 2 or more sessions.\n\n'
          'A muscle is resting for 48 hours after it is trained hard.',
          style: LedgerType.bodyText(Ledger.text2),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bw = view.bodyweight;
    const side = SupremeShapes.gutter;
    return SupremeSurface(
      child: Scaffold(
        backgroundColor: Ledger.bg,
        body: SafeArea(
          child: ListView(
            // Arriving with a muscle to show (Home's recency card): build
            // the whole page so the groups exist to open and scroll to,
            // however tall the cards above them are. A lazy list would leave
            // them unbuilt and the focus unused.
            scrollCacheExtent: focus?.muscle != null
                ? const ScrollCacheExtent.pixels(100000)
                : null,
            padding: EdgeInsets.fromLTRB(side, 20, side, 24),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: Text('PROGRESS', style: LedgerType.title())),
                  const SizedBox(width: 12),
                  LedgerButton(
                    key: const Key('progress.profile'),
                    label: 'Profile',
                    onTap: onOpenProfile,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (bw != null && bw.stale)
                _StaleBodyweight(
                  text:
                      'Bodyweight from ${dateLabel(bw.date!, today: view.today)}. '
                      'Tap to update.',
                  onTap: onOpenProfile,
                ),
              // A number waiting for his OK is a to-do: it stays above the map.
              for (final f in view.flagged.take(3))
                _FlagRow(
                  lift: f.$1,
                  set: f.$2,
                  onConfirm: onConfirm,
                  onEdit: onEditFlag,
                  onIgnore: onIgnoreFlag,
                ),
              if (view.flagged.length > 3)
                LedgerQuiet('+${view.flagged.length - 3} more to check'),
              if (!view.isEmpty)
                // One copy of each figure (card b_dd409e3762a9 D4): the
                // volume card stays; hard sets live on the group headers,
                // lifts in their groups, the streak in Consistency.
                ProgressInsightsSection(
                  // Without the dashboard there is no Consistency section,
                  // so the streak keeps its insight card there.
                  insights: ProgressInsights(
                    volume: insightsOf(view).volume,
                    streak: showDashboard ? null : insightsOf(view).streak,
                  ),
                  afterHero: coachRow,
                ),
              ?bodySection,
              if (view.isEmpty)
                const _Empty()
              else ...[
                const LedgerSection(
                  'BY MUSCLE',
                  sub: 'Each group\'s muscles and lifts',
                ),
                _MuscleGroups(
                  view: view,
                  days: muscleDays,
                  noKit: noKit,
                  onOpenLift: onOpenLift,
                  focus: focus,
                ),
                if (view.profile.isEmpty || bw == null || bw.date == null)
                  _ProfileNudge(
                    onTap: onOpenProfile,
                    undated: bw != null && bw.date == null,
                  ),
                if (showDashboard && view.consistency != null)
                  ConsistencySection(data: view.consistency!),
                if (onReviewLeftOut != null &&
                    leftOutForReview(view.cards).isNotEmpty) ...[
                  const SizedBox(height: LedgerSpace.cardGap),
                  _LeftOutRow(cards: view.cards, onTap: onReviewLeftOut!),
                ],
                const SizedBox(height: LedgerSpace.cardGap),
                LedgerButton(
                  key: const Key('progress.how'),
                  label: 'How this is worked out',
                  onTap: () => _showHow(context),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileNudge extends StatelessWidget {
  const _ProfileNudge({required this.onTap, this.undated = false});
  final VoidCallback onTap;

  /// Only the old undated bodyweight exists.
  final bool undated;
  @override
  Widget build(BuildContext context) => LedgerCard(
    key: const Key('progress.noProfile'),
    onTap: onTap,
    child: Text(
      undated
          ? 'Your bodyweight has no date. Log a weigh-in ›'
          : 'Add bodyweight to compare lifts with it ›',
      style: LedgerType.bodyText(Ledger.text2),
    ),
  );
}

class _StaleBodyweight extends StatelessWidget {
  const _StaleBodyweight({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => LedgerCard(
    key: const Key('progress.staleBodyweight'),
    onTap: onTap,
    child: Text(
      text,
      style: LedgerType.bodyText(Ledger.warning)
          .copyWith(fontWeight: FontWeight.w600),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      key: const Key('progress.empty'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SupremeSpotArt(SupremeArt.gymMascot),
        const SizedBox(height: 8),
        Text('NOTHING TO SHOW YET', style: LedgerType.title()),
        const SizedBox(height: 8),
        Text(
          'Finish a workout and your strength shows up here.',
          style: LedgerType.bodyText(Ledger.text2),
        ),
      ],
    ),
  );
}

class _FlagRow extends StatelessWidget {
  const _FlagRow({
    required this.lift,
    required this.set,
    required this.onConfirm,
    this.onEdit,
    this.onIgnore,
  });
  final String lift;
  final IgnoredSet set;
  final void Function(IgnoredSet) onConfirm;
  final void Function(IgnoredSet)? onEdit;
  final void Function(IgnoredSet)? onIgnore;

  @override
  Widget build(BuildContext context) => LedgerCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          set.light ? 'Confirm light number?' : 'Confirm big number?',
          style: LedgerType.bodyL(Ledger.warning),
        ),
        const SizedBox(height: 4),
        Text(
          '$lift, ${set.what}, ${set.when}. Left out until you confirm.',
          style: LedgerType.caption(Ledger.text2),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (onEdit != null && set.workoutUuid != null)
              LedgerButton(
                key: Key('progress.edit.${set.setId}'),
                label: 'Edit',
                onTap: () => onEdit!(set),
              ),
            if (onIgnore != null)
              LedgerButton(
                key: Key('progress.ignore.${set.setId}'),
                label: 'Ignore',
                onTap: () => onIgnore!(set),
              ),
            LedgerButton(
              key: Key('progress.confirm.${set.setId}'),
              label: 'Yes',
              onTap: () => onConfirm(set),
            ),
          ],
        ),
      ],
    ),
  );
}

/// One card, one line per lift: name, value and trend line.
class _StrengthCard extends StatelessWidget {
  const _StrengthCard({required this.cards, required this.onOpenLift});
  final List<LiftCard> cards;
  final void Function(LiftCard) onOpenLift;

  @override
  Widget build(BuildContext context) => LedgerCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const LedgerDivider(),
          _LiftRow(card: cards[i], onTap: () => onOpenLift(cards[i])),
        ],
      ],
    ),
  );
}

class _LiftRow extends StatelessWidget {
  const _LiftRow({
    required this.card,
    required this.onTap,
    this.pb,
    this.mover,
  });
  final LiftCard card;
  final VoidCallback onTap;

  /// The lift's all-time best set (was the Personal bests list).
  final PbRow? pb;

  /// Its rise in the window (was the Top movers card).
  final MoverInsight? mover;

  @override
  Widget build(BuildContext context) {
    final c = card;
    final kg = c.bestKg;
    final notes = <String>[
      if (c.firstAtGym)
        'First session at ${c.gymName ?? 'this gym'}: set weights not counted',
      if (c.hasTypoFlag)
        c.hasLightFlag
            ? 'A light number is waiting for your OK'
            : 'A big number is waiting for your OK',
    ];
    return Semantics(
      container: true,
      label: [
        c.name,
        if (kg != null) 'best estimated one rep max ${kgText(kg)} kilograms',
        if (kg == null && c.reps != null)
          'best set ${repsText(c.reps!.top.best)}, ${c.reps!.top.date}',
        if (c.rough) 'rough estimate',
        if (c.ratio != null) '${c.ratio!.toStringAsFixed(2)} times bodyweight',
        if (mover case final m?) 'up ${kgText(m.deltaKg)} kilograms',
        if (pb case final p?) 'best set ${p.setText}, ${p.ago}',
      ].join(', '),
      excludeSemantics: true,
      button: true,
      onTap: onTap,
      child: InkWell(
        key: Key('progress.lift.${c.key}'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: LedgerSpace.listRowMin),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LedgerSpace.cardPad,
              vertical: 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The name has the full row width (two lines, then an
                // ellipsis); value and trend sit on their own line.
                Text(
                  c.name,
                  key: Key('progress.liftName.${c.key}'),
                  style: LedgerType.bodyL(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (c.gymName != null)
                  Text(c.gymName!, style: LedgerType.caption(Ledger.text3)),
                if (kg != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          text: kgText(kg),
                          style: LedgerType.displayS(),
                          children: [
                            TextSpan(
                              text: ' kg',
                              style: LedgerType.bodyL(Ledger.text2),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: c.trendPoints >= 2
                            ? Align(
                                alignment: Alignment.centerRight,
                                child: SizedBox(
                                  width: 64,
                                  height: 28,
                                  child: LedgerSparkline(values: c.trend),
                                ),
                              )
                            : const SizedBox(),
                      ),
                    ],
                  ),
                ],
                if (kg == null && c.reps != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text.rich(
                        key: Key('progress.liftReps.${c.key}'),
                        TextSpan(
                          text: '${c.reps!.top.best}',
                          style: LedgerType.displayS(),
                          children: [
                            TextSpan(
                              text: c.reps!.top.best == 1 ? ' rep' : ' reps',
                              style: LedgerType.bodyL(Ledger.text2),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: c.reps!.sessions.length >= 2
                            ? Align(
                                alignment: Alignment.centerRight,
                                child: SizedBox(
                                  width: 64,
                                  height: 28,
                                  child: LedgerSparkline(
                                    values: [
                                      for (final s in c.reps!.sessions.skip(
                                        c.reps!.sessions.length > trendWeeks
                                            ? c.reps!.sessions.length -
                                                  trendWeeks
                                            : 0,
                                      ))
                                        s.best.toDouble(),
                                    ],
                                  ),
                                ),
                              )
                            : const SizedBox(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Best set · ${c.reps!.top.date}',
                    style: LedgerType.caption(Ledger.text2),
                  ),
                ] else if (kg == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'No counted set yet',
                      style: LedgerType.bodyText(Ledger.text2),
                    ),
                  )
                else ...[
                  const SizedBox(height: 6),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (c.rough) const _RoughTag(),
                      Text(
                        [
                          'e1RM${c.bestDate == null ? '' : ' ${c.bestDate}'}',
                          if (c.ratio != null)
                            '${c.ratio!.toStringAsFixed(2)} × bodyweight',
                        ].join(' · '),
                        style: LedgerType.caption(Ledger.text2),
                      ),
                    ],
                  ),
                  if (c.rough)
                    Text(
                      c.solidKg == null
                          ? 'needs a heavier set (10 reps or fewer)'
                          : 'best at 10 reps or fewer: ${kgText(c.solidKg!)} kg',
                      style: LedgerType.caption(Ledger.text3),
                    ),
                ],
                if (mover != null || pb != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      [
                        if (mover case final m?)
                          '+${kgText(m.deltaKg)} kg since '
                              '${m.thenAgo} wk ago',
                        if (pb case final p?)
                          'Best set ${p.setText} · ${p.ago}',
                      ].join(' · '),
                      style: LedgerType.caption(Ledger.text2),
                    ),
                  ),
                for (final n in notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      n,
                      style: LedgerType.caption(Ledger.warning)
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoughTag extends StatelessWidget {
  const _RoughTag();
  @override
  Widget build(BuildContext context) =>
      const LedgerTag('ROUGH', key: Key('progress.rough'));
}

/// "7,220".
String thousandsKg(double kg) {
  final s = kg.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class _PbRowView extends StatelessWidget {
  const _PbRowView({required this.p});
  final PbRow p;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: LedgerSpace.listRowMin),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LedgerSpace.cardPad,
        vertical: 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.lift,
            key: Key('progress.pbName.${p.lift}'),
            style: LedgerType.bodyText().copyWith(fontWeight: FontWeight.w600),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  // Only lifts outside the 90-day window use this row.
                  'Best set · e1RM ${kgText(p.kg)} kg · ${p.ago}',
                  style: LedgerType.caption(Ledger.text2),
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(p.setText, style: LedgerType.displayS()),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// The detail sheet for one lift: what counted, and every set that did not.
Future<void> showLiftSheet(
  BuildContext context, {
  required LiftCard card,
  required void Function(IgnoredSet set) onConfirm,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Ledger.bg,
  showDragHandle: true,
  builder: (_) => LiftSheet(card: card, onConfirm: onConfirm),
);

class LiftSheet extends StatelessWidget {
  const LiftSheet({super.key, required this.card, required this.onConfirm});
  final LiftCard card;
  final void Function(IgnoredSet set) onConfirm;

  @override
  Widget build(BuildContext context) {
    const cap = 30;
    final shown = card.ignored.take(cap).toList();
    final side = ledgerSide(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          key: const Key('progress.sheet'),
          padding: EdgeInsets.fromLTRB(side, 0, side, 20),
          shrinkWrap: true,
          children: [
            Text(card.name.toUpperCase(), style: LedgerType.title()),
            if (card.gymName != null)
              Text(card.gymName!, style: LedgerType.caption(Ledger.text3)),
            const SizedBox(height: 8),
            Text(
              card.bestKg == null
                  ? 'No set has counted yet.'
                  : 'Best e1RM ${kgText(card.bestKg!)} kg'
                        '${card.bestDate == null ? '' : ' on ${card.bestDate}'}. '
                        'Epley estimate, 1 to 10 reps; 11-12 reps are rough.',
              style: LedgerType.bodyText(Ledger.text2),
            ),
            if (card.ratio != null && card.bwKg != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${card.ratio!.toStringAsFixed(2)} × bodyweight, vs '
                  '${kgText(card.bwKg!)} kg'
                  '${card.bwDate == null ? ' (no date)' : ' (${dateLabel(card.bwDate!)})'}',
                  key: const Key('progress.sheet.bw'),
                  style: LedgerType.bodyText().copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            const LedgerSection(
              'LEFT OUT',
              sub: 'Sets in the last 90 days that do not count, and why.',
            ),
            if (card.ignored.isEmpty)
              const LedgerQuiet('Every set counted.')
            else
              _LeftOutList(sets: shown, onConfirm: onConfirm),
            if (card.ignored.length > cap)
              LedgerQuiet('and ${card.ignored.length - cap} older sets'),
          ],
        ),
      ),
    );
  }
}

/// The sets of one list that did not count: what, when, why, and "It is
/// right" on a likely typo.
class _LeftOutList extends StatelessWidget {
  const _LeftOutList({required this.sets, required this.onConfirm});
  final List<IgnoredSet> sets;
  final void Function(IgnoredSet set) onConfirm;

  @override
  Widget build(BuildContext context) => LedgerCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (var i = 0; i < sets.length; i++) ...[
          if (i > 0) const LedgerDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LedgerSpace.cardPad,
              vertical: 10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${sets[i].what} · ${sets[i].when}',
                        style: LedgerType.bodyText().copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        sets[i].reason,
                        style: LedgerType.caption(Ledger.text2),
                      ),
                    ],
                  ),
                ),
                if (sets[i].canConfirm) ...[
                  const SizedBox(width: 8),
                  LedgerButton(
                    key: Key('progress.sheet.confirm.${sets[i].setId}'),
                    label: 'It is right',
                    onTap: () => onConfirm(sets[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

/// Every left-out set that is not a warm-up, by lift; the lifts with a set to
/// check come first. Warm-ups have their own list on the lift's page.
List<(LiftCard, List<IgnoredSet>)> leftOutForReview(List<LiftCard> cards) {
  final all = [
    for (final c in cards)
      if (c.ignored.any((s) => !s.warmUp))
        (
          c,
          [
            for (final s in c.ignored)
              if (!s.warmUp) s,
          ],
        ),
  ];
  bool check((LiftCard, List<IgnoredSet>) x) => x.$2.any((s) => s.toCheck);
  return [...all.where(check), ...all.where((x) => !check(x))];
}

/// The way to [showLeftOutSheet] on Progress. Most left-out sets are normal
/// (over 12 reps, bodyweight), so the ones to check are named first.
class _LeftOutRow extends StatelessWidget {
  const _LeftOutRow({required this.cards, required this.onTap});
  final List<LiftCard> cards;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final sets = [for (final (_, s) in leftOutForReview(cards)) ...s];
    final check = sets.where((s) => s.toCheck).length;
    String n(int x) => '$x ${x == 1 ? 'set' : 'sets'}';
    return Semantics(
      button: true,
      child: LedgerCard(
        key: const Key('progress.leftout'),
        margin: EdgeInsets.zero,
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sets left out', style: LedgerType.bodyL()),
                  Text(
                    check == 0
                        ? '${n(sets.length)} not used for strength, and why'
                        : '${n(check)} to check, ${sets.length} in all',
                    style: LedgerType.caption(Ledger.text2),
                  ),
                ],
              ),
            ),
            const LaneIcon(LaneIcons.chevronRight, color: Ledger.text2),
          ],
        ),
      ),
    );
  }
}

/// All sets left out of the figures, lift by lift.
Future<void> showLeftOutSheet(
  BuildContext context, {
  required List<LiftCard> cards,
  required void Function(IgnoredSet set) onConfirm,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Ledger.bg,
  showDragHandle: true,
  builder: (_) => LeftOutSheet(cards: cards, onConfirm: onConfirm),
);

/// One closed line per lift; a lift with a set to check is open.
class LeftOutSheet extends StatefulWidget {
  const LeftOutSheet({super.key, required this.cards, required this.onConfirm});
  final List<LiftCard> cards;
  final void Function(IgnoredSet set) onConfirm;

  /// Sets shown per lift, newest first.
  static const int cap = 30;

  @override
  State<LeftOutSheet> createState() => _LeftOutSheetState();
}

class _LeftOutSheetState extends State<LeftOutSheet> {
  late final Set<String> _open = {
    for (final (c, sets) in leftOutForReview(widget.cards))
      if (sets.any((s) => s.toCheck)) c.key,
  };

  void _toggle(String key) => setState(() {
    if (!_open.remove(key)) _open.add(key);
  });

  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          key: const Key('progress.leftout.sheet'),
          padding: EdgeInsets.fromLTRB(side, 0, side, 20),
          shrinkWrap: true,
          children: [
            Text('SETS LEFT OUT', style: LedgerType.title()),
            Text(
              'Sets in the last 90 days that are not used for strength, and '
              'why. Warm-ups are on each lift\'s page.',
              style: LedgerType.bodyText(Ledger.text2),
            ),
            const SizedBox(height: 8),
            for (final (card, sets) in leftOutForReview(widget.cards)) ...[
              _header(card, sets.length),
              if (_open.contains(card.key)) ..._list(sets),
              const LedgerDivider(),
            ],
          ],
        ),
      ),
    );
  }

  /// Newest first and capped, but a set to check is never the one cut off.
  List<Widget> _list(List<IgnoredSet> sets) {
    final shown = [
      ...sets.where((s) => s.toCheck),
      ...sets.where((s) => !s.toCheck),
    ].take(LeftOutSheet.cap).toList();
    final more = sets.length - shown.length;
    return [
      _LeftOutList(sets: shown, onConfirm: widget.onConfirm),
      if (more > 0)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'and $more older ${more == 1 ? 'set' : 'sets'}',
            style: LedgerType.caption(Ledger.text2),
          ),
        ),
    ];
  }

  Widget _header(LiftCard card, int count) {
    final open = _open.contains(card.key);
    final sub = [
      ?card.gymName,
      '$count ${count == 1 ? 'set' : 'sets'}',
    ].join(' · ');
    return Semantics(
      button: true,
      expanded: open,
      label: '${card.name}, $sub',
      excludeSemantics: true,
      onTap: () => _toggle(card.key),
      child: InkWell(
        key: Key('progress.leftout.lift.${card.key}'),
        onTap: () => _toggle(card.key),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(card.name, style: LedgerType.bodyL()),
                    Text(sub, style: LedgerType.caption(Ledger.text2)),
                  ],
                ),
              ),
              LaneIcon(
                open ? LaneIcons.chevronUp : LaneIcons.chevronDown,
                color: Ledger.text2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Which muscle the Progress groups should show: set by a tap on the map
/// (or by Home, slice C). The groups open that muscle's group and scroll its
/// row into view.
class MuscleFocus extends ChangeNotifier {
  String? _muscle;
  String? get muscle => _muscle;

  void focus(String muscleId) {
    _muscle = muscleId;
    notifyListeners();
  }

  /// Done with it: the next visit to Progress opens as usual.
  void clear() => _muscle = null;
}

/// Progress by muscle group (stats tidy B, Ricki 17-Dec): Push, Pull, Legs,
/// Core, each closed to one header line (hard sets this week against the
/// usual, when the group was last trained); open, its muscles (how recently,
/// sets this week) and its lifts (e1RM, trend, best set, rise). One row per
/// lift: Strength, Top movers and Personal bests folded together.
class _MuscleGroups extends StatefulWidget {
  const _MuscleGroups({
    required this.view,
    required this.days,
    required this.noKit,
    required this.onOpenLift,
    this.focus,
  });
  final ProgressView view;

  /// Muscle id to whole days since trained (engine rule); null = never.
  final Map<String, int?> days;

  /// No kit for it at this gym: left out of "open first".
  final Set<String> noKit;
  final void Function(LiftCard card) onOpenLift;
  final MuscleFocus? focus;

  @override
  State<_MuscleGroups> createState() => _MuscleGroupsState();
}

class _MuscleGroupsState extends State<_MuscleGroups>
    with AutomaticKeepAliveClientMixin {
  // The tab's list builds lazily: without this, scrolling the groups off
  // screen and back would forget which ones he opened.
  @override
  bool get wantKeepAlive => true;

  final _open = <String>{};
  final _rowKeys = <String, GlobalKey>{};

  GlobalKey _keyFor(String id) => _rowKeys.putIfAbsent(id, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    // Open on arrival: the group of the big muscle that has waited longest.
    final waiting = longestWithout({
      for (final m in majorMuscles)
        if (!widget.noKit.contains(m) && widget.days.containsKey(m))
          m: widget.days[m],
    });
    // Nothing known about recency (no gym read): the first group with a lift.
    final g =
        groupOfMuscle(waiting?.$1) ??
        progressGroups.cast<String?>().firstWhere(
          (g) =>
              widget.view.cards.any((c) => groupOfMuscle(c.muscle) == g) ||
              widget.view.pbs.any((p) => groupOfMuscle(p.muscle) == g),
          orElse: () => null,
        );
    if (g != null) _open.add(g);
    widget.focus?.addListener(_onFocus);
    if (widget.focus?.muscle != null) _onFocus();
  }

  @override
  void didUpdateWidget(covariant _MuscleGroups old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus) {
      old.focus?.removeListener(_onFocus);
      widget.focus?.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    widget.focus?.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    final m = widget.focus?.muscle;
    final g = groupOfMuscle(m);
    if (m == null || g == null) return;
    setState(() => _open.add(g));
    // Used once: the next visit to Progress opens as usual.
    widget.focus?.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _rowKeys[m]?.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.2,
        duration: MediaQuery.of(ctx).disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 300),
      );
    });
  }

  void _toggle(String g) => setState(() {
    if (!_open.remove(g)) _open.add(g);
  });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final v = widget.view;
    final rowsByGroup = {for (final g in v.muscleGroups) g.label: g.rows};
    final setsByGroup = {for (final l in v.groupSets) l.name: l};
    final movers = {for (final m in moversOf(v, limit: 1 << 20)) m.key: m};
    final pbs = {for (final p in v.pbs) p.key: p};
    final cardKeys = {for (final c in v.cards) c.key};
    return Column(
      key: const Key('progress.groups'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in progressGroups) ...[
          _GroupHeader(
            group: g,
            open: _open.contains(g),
            summary: _summary(g, setsByGroup[g], rowsByGroup[g] ?? const []),
            onTap: () => _toggle(g),
          ),
          if (_open.contains(g))
            _GroupBody(
              key: Key('progress.group.$g'),
              muscles: rowsByGroup[g] ?? const [],
              days: widget.days,
              rowKey: _keyFor,
              lifts: [
                for (final c in v.cards)
                  if (groupOfMuscle(c.muscle) == g) c,
              ],
              // Bests of lifts not trained in the window: a row of their own.
              pbOnly: [
                for (final p in v.pbs)
                  if (groupOfMuscle(p.muscle) == g && !cardKeys.contains(p.key))
                    p,
              ],
              pbs: pbs,
              movers: movers,
              onOpenLift: widget.onOpenLift,
            ),
          const SizedBox(height: LedgerSpace.cardGap),
        ],
        // A guard: lifts the catalog cannot place (none expected).
        if (v.cards.any((c) => groupOfMuscle(c.muscle) == null))
          _StrengthCard(
            cards: [
              for (final c in v.cards)
                if (groupOfMuscle(c.muscle) == null) c,
            ],
            onOpenLift: widget.onOpenLift,
          ),
      ],
    );
  }

  /// "18 hard sets this week · usual 22 · last trained 2 days ago".
  String _summary(String g, LaneSets? sets, List<MuscleWeekRow> rows) {
    int? last;
    var any = false;
    for (final r in rows) {
      if (!widget.days.containsKey(r.id)) continue;
      any = true;
      final d = widget.days[r.id];
      if (d != null && (last == null || d < last)) last = d;
    }
    final n = sets?.thisWeek ?? 0;
    return [
      '$n hard ${n == 1 ? 'set' : 'sets'} this week',
      if (sets?.usual case final u?) 'usual ${u.round()}',
      if (any)
        last == null ? 'never trained' : 'last trained ${_daysAgo(last)}',
    ].join(' · ');
  }
}

String _daysAgo(int d) => switch (d) {
  0 => 'today',
  1 => 'yesterday',
  _ => '$d days ago',
};

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.group,
    required this.open,
    required this.summary,
    required this.onTap,
  });
  final String group;
  final bool open;
  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    label: '$group, $summary',
    excludeSemantics: true,
    onTap: onTap,
    child: LedgerCard(
      key: Key('progress.groupHeader.$group'),
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(group.toUpperCase(), style: LedgerType.title()),
                const SizedBox(height: 2),
                Text(summary, style: LedgerType.caption(Ledger.text2)),
              ],
            ),
          ),
          LaneIcon(
            open ? LaneIcons.chevronUp : LaneIcons.chevronDown,
            color: Ledger.text3,
          ),
        ],
      ),
    ),
  );
}

class _GroupBody extends StatelessWidget {
  const _GroupBody({
    super.key,
    required this.muscles,
    required this.days,
    required this.rowKey,
    required this.lifts,
    required this.pbOnly,
    required this.pbs,
    required this.movers,
    required this.onOpenLift,
  });
  final List<MuscleWeekRow> muscles;
  final Map<String, int?> days;
  final GlobalKey Function(String muscleId) rowKey;
  final List<LiftCard> lifts;
  final List<PbRow> pbOnly;
  final Map<String, PbRow> pbs;
  final Map<String, MoverInsight> movers;
  final void Function(LiftCard card) onOpenLift;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: LedgerCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < muscles.length; i++) ...[
            if (i > 0) const LedgerDivider(),
            _RecencyMuscleRow(
              key: rowKey(muscles[i].id),
              row: muscles[i],
              days: days[muscles[i].id],
              known: days.containsKey(muscles[i].id),
            ),
          ],
          for (final c in lifts) ...[
            const LedgerDivider(),
            _LiftRow(
              card: c,
              onTap: () => onOpenLift(c),
              pb: pbs[c.key],
              mover: movers[c.key],
            ),
          ],
          for (final p in pbOnly) ...[const LedgerDivider(), _PbRowView(p: p)],
        ],
      ),
    ),
  );
}

/// One muscle in a group: its recency swatch, how long ago, and hard sets
/// this week against its usual. "Trained" is the engine's rule (a workout's
/// sets weigh 2 or more for it); a single hard set can show here without
/// counting as trained, and the row says both in words.
class _RecencyMuscleRow extends StatelessWidget {
  const _RecencyMuscleRow({
    super.key,
    required this.row,
    required this.days,
    required this.known,
  });
  final MuscleWeekRow row;
  final int? days;

  /// False when no muscle status was given (tests, no gym): no recency.
  final bool known;

  @override
  Widget build(BuildContext context) {
    final band = recencyBand(days);
    final when = !known
        ? null
        : days == null
        ? 'Not trained yet'
        : 'Trained ${_daysAgo(days!)}';
    final sets = [
      '${row.thisWeek} hard ${row.thisWeek == 1 ? 'set' : 'sets'} this week',
      if (row.known) 'usual ${row.avg4.round()}',
      if (row.under) 'under ${row.target} a week',
    ].join(' · ');
    return Semantics(
      container: true,
      label: [row.name, ?when, sets].join(', '),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: LedgerSpace.listRowMin),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LedgerSpace.cardPad,
            vertical: 12,
          ),
          child: Row(
            children: [
              if (known) ...[
                _RecencyDot(RecencyColours.of(band)),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      style: LedgerType.bodyText().copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      [?when, sets].join(' · '),
                      style: LedgerType.caption(Ledger.text2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecencyDot extends StatelessWidget {
  const _RecencyDot(this.colour);
  final Color? colour;
  @override
  Widget build(BuildContext context) => Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(
      color: colour ?? Ledger.card2,
      shape: BoxShape.circle,
      border: switch (RecencyColours.edgeOf(colour)) {
        _ when colour == null => Border.all(color: Ledger.text3, width: 1.3),
        final edge? => Border.all(color: edge, width: 1.3),
        null => null,
      },
    ),
  );
}
