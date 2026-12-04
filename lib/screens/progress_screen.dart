import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../widgets/ledger/ledger_widgets.dart';
import '../widgets/progress_dashboard.dart';
import 'progress_model.dart';

/// The Progress tab (G1b), in Ledger: strength per lift, weekly volume, hard
/// sets by muscle, PBs. A pure widget over [ProgressView]; the adapter in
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

  /// Optional body map section (e.g. `BodySection`), shown last under a BODY
  /// heading. Null leaves the screen as it was.
  final Widget? bodySection;

  /// The headline lift: the heaviest solid e1RM, else the heaviest rough one.
  static LiftCard? topLift(List<LiftCard> cards) {
    LiftCard? pick(Iterable<LiftCard> from) {
      LiftCard? best;
      for (final c in from) {
        if (c.bestKg == null) continue;
        if (best == null || c.bestKg! > best.bestKg!) best = c;
      }
      return best;
    }

    return pick(cards.where((c) => !c.rough)) ?? pick(cards);
  }

  @override
  Widget build(BuildContext context) {
    final bw = view.bodyweight;
    final side = ledgerSide(context);
    final top = view.isEmpty ? null : topLift(view.cards);
    return Scaffold(
      backgroundColor: Ledger.bg,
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
            if (view.profile.isEmpty || bw == null || bw.date == null)
              _ProfileNudge(
                onTap: onOpenProfile,
                hasProfile: !view.profile.isEmpty,
                undated: bw != null && bw.date == null,
              ),
            if (bw != null && bw.stale)
              _StaleBodyweight(
                text:
                    'Bodyweight from ${dateLabel(bw.date!, today: view.today)}. '
                    'Tap to update.',
                onTap: onOpenProfile,
              ),
            if (view.isEmpty)
              const _Empty()
            else ...[
              if (view.firstData) const _FirstData(),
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
              if (top != null)
                _TopLift(card: top, onTap: () => onOpenLift(top)),
              const LedgerSection('STRENGTH', sub: 'Best e1RM, last 90 days'),
              if (view.cards.isEmpty)
                const LedgerQuiet('Nothing to estimate yet.')
              else
                _StrengthCard(cards: view.cards, onOpenLift: onOpenLift),
              const LedgerSection(
                'WEEKLY VOLUME',
                sub: 'kg × reps, last 12 weeks',
              ),
              _VolumeChart(
                weeks: view.weeks,
                avg4: showDashboard ? view.avg4WeekVolume : null,
              ),
              if (showDashboard && view.consistency != null)
                ConsistencySection(data: view.consistency!),
              if (showDashboard)
                MuscleSetsSection(groups: view.muscleGroups)
              else ...[
                const LedgerSection(
                  'HARD SETS',
                  sub: 'Sets that count, by muscle',
                ),
                if (view.muscles.isEmpty)
                  const LedgerQuiet('No hard sets this week or last.')
                else
                  _HardSetsCard(muscles: view.muscles),
              ],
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
            ],
            if (bodySection != null) ...[
              const LedgerSection('BODY'),
              bodySection!,
            ],
          ],
        ),
      ),
    );
  }
}

class _ProfileNudge extends StatelessWidget {
  const _ProfileNudge({
    required this.onTap,
    required this.hasProfile,
    this.undated = false,
  });
  final VoidCallback onTap;
  final bool hasProfile;

  /// Only the old undated bodyweight exists.
  final bool undated;
  @override
  Widget build(BuildContext context) => LedgerCard(
    key: const Key('progress.noProfile'),
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LedgerKicker(
          undated
              ? 'ADD A DATED WEIGH-IN'
              : hasProfile
              ? 'ADD YOUR BODYWEIGHT'
              : 'NO PROFILE YET',
        ),
        const SizedBox(height: 6),
        Text(
          undated
              ? 'Your saved bodyweight has no date, so it cannot be checked '
                    'for age. Log a weigh-in. It stays on this phone.'
              : 'Add your bodyweight to see each lift as a multiple of it. '
                    'It stays on this phone.',
          style: LedgerText.bodyText(Ledger.text2),
        ),
      ],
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
      style: LedgerText.bodyText(Ledger.warning)
          .copyWith(fontWeight: FontWeight.w600),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Column(
      key: const Key('progress.empty'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('NOTHING TO SHOW YET', style: LedgerType.title()),
        const SizedBox(height: 8),
        Text(
          'Finish a workout and your strength shows up here. '
          'Nothing is estimated from sets you have not logged.',
          style: LedgerText.bodyText(Ledger.text2),
        ),
      ],
    ),
  );
}

class _FirstData extends StatelessWidget {
  const _FirstData();
  @override
  Widget build(BuildContext context) => LedgerCard(
    key: const Key('progress.firstData'),
    child: Text(
      'Early days. Trends and bests firm up after a few sessions.',
      style: LedgerText.bodyText(Ledger.text2)
          .copyWith(fontWeight: FontWeight.w600),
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
          style: LedgerText.bodyL(Ledger.warning),
        ),
        const SizedBox(height: 4),
        Text(
          '$lift, ${set.what}, ${set.when}. Left out until you confirm.',
          style: LedgerText.caption(Ledger.text2),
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

/// The screen's one hero tile: the top lift's best e1RM.
class _TopLift extends StatelessWidget {
  const _TopLift({required this.card, required this.onTap});
  final LiftCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = card;
    final kg = c.bestKg!;
    return Semantics(
      container: true,
      button: true,
      onTap: onTap,
      label: [
        'Top lift',
        c.name,
        'best estimated one rep max ${kgText(kg)} kilograms',
        if (c.rough) 'rough estimate',
        if (c.ratio != null) '${c.ratio!.toStringAsFixed(2)} times bodyweight',
      ].join(', '),
      excludeSemantics: true,
      child: LedgerHero(
        key: const Key('progress.hero'),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LedgerKicker('TOP LIFT', color: Ledger.heroInkMuted),
            const SizedBox(height: 6),
            Text(
              c.name.toUpperCase(),
              style: LedgerType.title(Ledger.heroInk),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  text: kgText(kg),
                  style: LedgerType.displayL(Ledger.heroInk),
                  children: [
                    TextSpan(
                      text: ' kg',
                      style: LedgerType.displayS(Ledger.heroInkMuted),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              [
                'e1RM',
                if (c.rough) 'rough',
                if (c.ratio != null)
                  '${c.ratio!.toStringAsFixed(2)} × bodyweight',
              ].join(' · '),
              style: LedgerText.caption(Ledger.heroInkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// One card, one line per lift: name, trend line, value and trend delta.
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
    final delta = trendDelta(c.trend);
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            style: LedgerText.bodyL(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (c.gymName != null)
                            Text(
                              c.gymName!,
                              style: LedgerText.caption(Ledger.text3),
                            ),
                        ],
                      ),
                    ),
                    if (c.trendPoints >= 2) ...[
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 56,
                        height: 28,
                        child: LedgerSparkline(values: c.trend),
                      ),
                    ],
                    if (kg != null) ...[
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 92),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text.rich(
                                TextSpan(
                                  text: kgText(kg),
                                  style: LedgerType.displayS(),
                                  children: [
                                    TextSpan(
                                      text: ' kg',
                                      style: LedgerText.bodyL(Ledger.text2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (delta != null) ...[
                              const SizedBox(height: 2),
                              LedgerDelta(delta),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                if (kg == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'No counted set yet',
                      style: LedgerText.bodyText(Ledger.text2),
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
                        style: LedgerText.caption(Ledger.text2),
                      ),
                    ],
                  ),
                  if (c.rough)
                    Text(
                      c.solidKg == null
                          ? 'needs a heavier set (10 reps or fewer)'
                          : 'best at 10 reps or fewer: ${kgText(c.solidKg!)} kg',
                      style: LedgerText.caption(Ledger.text3),
                    ),
                ],
                if (c.trendPoints < 2 && c.sessions != 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Trend shows after a second session.',
                      style: LedgerText.caption(Ledger.text3),
                    ),
                  ),
                for (final n in notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      n,
                      style: LedgerText.caption(Ledger.warning)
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
      const LedgerTag('ROUGH · 11-12 REPS', key: Key('progress.rough'));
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
          if (now != null) ...[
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
              style: LedgerText.caption(Ledger.text2),
            ),
          ],
          if (avg4 != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Average of the weeks before this one: ${thousandsKg(avg4!)} kg a week',
                key: const Key('progress.volume.avg'),
                style: LedgerText.caption(Ledger.text2),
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
                  style: LedgerText.caption(Ledger.text3),
                ),
              ),
              const SizedBox(width: 8),
              Text('this week', style: LedgerText.caption(Ledger.text3)),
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
              style: LedgerText.bodyText().copyWith(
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
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.lift,
                  style: LedgerText.bodyText().copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'e1RM ${kgText(p.kg)} kg · ${p.ago}',
                  style: LedgerText.caption(Ledger.text2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(p.setText, style: LedgerType.displayS()),
            ),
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
              Text(card.gymName!, style: LedgerText.caption(Ledger.text3)),
            const SizedBox(height: 8),
            Text(
              card.bestKg == null
                  ? 'No set has counted yet.'
                  : 'Best e1RM ${kgText(card.bestKg!)} kg'
                        '${card.bestDate == null ? '' : ' on ${card.bestDate}'}. '
                        'Epley estimate, 1 to 10 reps; 11-12 reps are rough.',
              style: LedgerText.bodyText(Ledger.text2),
            ),
            if (card.ratio != null && card.bwKg != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${card.ratio!.toStringAsFixed(2)} × bodyweight, vs '
                  '${kgText(card.bwKg!)} kg'
                  '${card.bwDate == null ? ' (no date)' : ' (${dateLabel(card.bwDate!)})'}',
                  key: const Key('progress.sheet.bw'),
                  style: LedgerText.bodyText().copyWith(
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
                                    style: LedgerText.bodyText().copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    shown[i].reason,
                                    style: LedgerText.caption(Ledger.text2),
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
