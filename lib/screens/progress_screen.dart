import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';
import '../widgets/disclosure.dart';
import '../widgets/insight_cards.dart';
import '../widgets/ledger/ledger_widgets.dart';
import '../widgets/progress_dashboard.dart';
import 'progress_insights.dart';
import 'progress_model.dart';

/// The Progress tab (G1b), in Ledger: the body map and what to train, then
/// strength per lift, weekly volume, PBs; sets by muscle behind a tap. A pure widget over [ProgressView]; the adapter in
/// flows.dart builds the view from the engine.
class ProgressScreen extends StatelessWidget {
  const ProgressScreen({
    super.key,
    required this.view,
    required this.onOpenProfile,
    required this.onOpenLift,
    required this.onConfirm,
    this.onEditFlag,
    this.onIgnoreFlag,
    this.showDashboard = false,
    this.bodySection,
  });

  final ProgressView view;
  final VoidCallback onOpenProfile;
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

  /// The one line on the closed "Sets by muscle" row.
  String _setsSummary() {
    if (!showDashboard) {
      final n = view.muscles.length;
      return n == 0
          ? 'No hard sets this week or last'
          : '$n ${n == 1 ? 'muscle' : 'muscles'} trained this week or last';
    }
    final rows = [for (final g in view.muscleGroups) ...g.rows];
    if (!rows.any((r) => r.known)) return 'This week, muscle by muscle';
    final under = rows.where((r) => r.under).length;
    return under == 0
        ? 'Big muscles are averaging $weeklySetTarget or more a week'
        : '$under big ${under == 1 ? 'muscle' : 'muscles'} averaging under '
              '$weeklySetTarget a week';
  }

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
          'reps in the last 90 days; 11-12 reps are marked rough.\n\n'
          'Volume is kg × reps. Recent average and AVG cover up to 4 weeks '
          'before this one.\n\n'
          'A hard set counts in full for every muscle it works, secondary '
          'ones too. The weekly target of $weeklySetTarget is for the big muscles '
          'only.\n\n'
          'The lane bars count each hard set once, under its first main muscle; the '
          'tick is your usual, the average of the full weeks before this one. '
          'This week is not over, so it reads "of usual so far" until it '
          'passes the usual. Top movers compare your best estimate now with '
          'the earliest week in the window.\n\n'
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
        backgroundColor: SupremeColors.bgPaper,
        body: SafeArea(
          child: ListView(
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
              if (!view.isEmpty) ...[
                ProgressInsightsSection(insights: insightsOf(view)),
                const LedgerSection('THE DETAIL', sub: 'Every lift and set'),
              ],
              ?bodySection,
              if (view.isEmpty)
                const _Empty()
              else ...[
                const LedgerSection('STRENGTH', sub: 'Best e1RM, last 90 days'),
                if (view.cards.isEmpty)
                  const LedgerQuiet('Nothing to estimate yet.')
                else
                  _StrengthCard(cards: view.cards, onOpenLift: onOpenLift),
                if (view.profile.isEmpty || bw == null || bw.date == null)
                  _ProfileNudge(
                    onTap: onOpenProfile,
                    undated: bw != null && bw.date == null,
                  ),
                const LedgerSection('WEEKLY VOLUME'),
                _VolumeChart(
                  weeks: view.weeks,
                  avg4: showDashboard ? view.avg4WeekVolume : null,
                ),
                if (showDashboard && view.consistency != null)
                  ConsistencySection(data: view.consistency!),
                const SizedBox(height: LedgerSpace.cardGap),
                Disclosure(
                  rowKey: const Key('progress.sets'),
                  title: 'Sets by muscle',
                  summary: _setsSummary(),
                  child: showDashboard
                      ? MuscleSetsSection(groups: view.muscleGroups)
                      : view.muscles.isEmpty
                      ? const LedgerQuiet('No hard sets this week or last.')
                      : _HardSetsCard(muscles: view.muscles),
                ),
                const LedgerSection(
                  'PERSONAL BESTS',
                  sub: 'Current best per lift',
                ),
                if (view.pbs.isEmpty)
                  const LedgerQuiet(
                    'Your first best shows up after a counted set.',
                  )
                else
                  _PbCard(rows: view.pbs),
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
  const _LiftRow({required this.card, required this.onTap});
  final LiftCard card;
  final VoidCallback onTap;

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
        if (c.rough) 'rough estimate',
        if (c.ratio != null) '${c.ratio!.toStringAsFixed(2)} times bodyweight',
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
                if (kg == null)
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

class _VolumeChart extends StatelessWidget {
  const _VolumeChart({required this.weeks, this.avg4});
  final List<WeekVolume> weeks;

  /// The four weeks before this one, average kg x reps (dashboard on).
  final double? avg4;
  @override
  Widget build(BuildContext context) {
    final top = weeks.fold<double>(0, (m, w) => w.kgReps > m ? w.kgReps : m);
    final now = weeks.isEmpty ? null : weeks.last;
    return LedgerCard(
      key: const Key('progress.volume'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (now != null && now.workouts == 0)
            Text(
              'Nothing logged this week yet.',
              style: LedgerType.bodyText(Ledger.text2),
            )
          else if (now != null) ...[
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                thousandsKg(now.kgReps),
                style: LedgerType.displayM(),
              ),
            ),
            Text(
              'kg this week, ${now.workouts} '
              '${now.workouts == 1 ? 'workout' : 'workouts'}',
              style: LedgerType.caption(Ledger.text2),
            ),
          ],
          if (avg4 != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Recent average ${thousandsKg(avg4!)} kg a week',
                key: const Key('progress.volume.avg'),
                style: LedgerType.caption(Ledger.text2),
              ),
            ),
          const SizedBox(height: 14),
          SizedBox(
            height: 64,
            child: LedgerRise(
              count: weeks.length,
              builder: (context, p) => Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < weeks.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Container(
                          height: top <= 0
                              ? 2
                              : 2 + 62 * (weeks[i].kgReps / top) * p(i),
                          decoration: BoxDecoration(
                            color: i == weeks.length - 1
                                ? Ledger.text
                                : Ledger.text3,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  weeks.isEmpty ? '' : weeks.first.label,
                  style: LedgerType.caption(Ledger.text3),
                ),
              ),
              const SizedBox(width: 8),
              Text('this week', style: LedgerType.caption(Ledger.text3)),
            ],
          ),
        ],
      ),
    );
  }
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

class _HardSetsCard extends StatelessWidget {
  const _HardSetsCard({required this.muscles});
  final List<MuscleSets> muscles;

  @override
  Widget build(BuildContext context) => LedgerCard(
    child: Column(
      children: [
        const _SetsHeader(),
        for (final m in muscles) ...[const LedgerDivider(), _MuscleRow(m: m)],
      ],
    ),
  );
}

class _SetsHeader extends StatelessWidget {
  const _SetsHeader();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        const Expanded(flex: 3, child: SizedBox()),
        for (final h in const ['THIS WK', 'LAST WK'])
          Expanded(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                h,
                textAlign: TextAlign.right,
                style: LedgerType.kicker(Ledger.text3),
              ),
            ),
          ),
      ],
    ),
  );
}

class _MuscleRow extends StatelessWidget {
  const _MuscleRow({required this.m});
  final MuscleSets m;
  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '${m.name}, ${m.thisWeek} hard sets this week, '
        '${m.lastWeek} last week',
    excludeSemantics: true,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              m.name,
              style: LedgerType.bodyText().copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text('${m.thisWeek}', style: LedgerType.displayS()),
            ),
          ),
          Expanded(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '${m.lastWeek}',
                style: LedgerType.displayS(Ledger.text3),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _PbCard extends StatelessWidget {
  const _PbCard({required this.rows});
  final List<PbRow> rows;

  @override
  Widget build(BuildContext context) => LedgerCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const LedgerDivider(),
          _PbRowView(p: rows[i]),
        ],
      ],
    ),
  );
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
                  'e1RM ${kgText(p.kg)} kg · ${p.ago}',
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
              LedgerCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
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
                                    '${shown[i].what} · ${shown[i].when}',
                                    style: LedgerType.bodyText().copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    shown[i].reason,
                                    style: LedgerType.caption(Ledger.text2),
                                  ),
                                ],
                              ),
                            ),
                            if (shown[i].canConfirm) ...[
                              const SizedBox(width: 8),
                              LedgerButton(
                                key: Key(
                                  'progress.sheet.confirm.${shown[i].setId}',
                                ),
                                label: 'It is right',
                                onTap: () => onConfirm(shown[i]),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (card.ignored.length > cap)
              LedgerQuiet('and ${card.ignored.length - cap} older sets'),
          ],
        ),
      ),
    );
  }
}
