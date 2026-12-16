import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' show Consistency, ConsistencyDay;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/progress_model.dart';
import '../screens/view_models.dart';
import 'ledger/ledger_widgets.dart';

/// F5 slice 2: the Progress tab's richer sections, in Ledger. Pure widgets
/// over the view models; the tab decides when to show them.

/// Colour of a workout type's day on the heatmap (null type = Mixed). Type
/// colours are data here: chart marks, never a background.
Color dayColour(String? typeId) {
  for (final t in WorkoutType.values) {
    if (t.name == typeId) return ledgerTypeColour(t);
  }
  return Ledger.text2;
}

/// "CONSISTENCY": streak, sessions this month, and 12 weeks of days.
class ConsistencySection extends StatelessWidget {
  const ConsistencySection({
    super.key,
    required this.data,
    this.hideStreak = false,
  });
  final Consistency data;

  /// The streak is said by the insight card above it (Progress): not twice.
  final bool hideStreak;

  static const _gap = 3.0;

  String _summary() {
    final s = data.streakWeeks;
    return '${data.sessionsInRange} sessions in 12 weeks, '
        '${data.sessionsThisMonth} this month, '
        '${s == 0 ? 'no weekly streak' : '$s week streak'}';
  }

  @override
  Widget build(BuildContext context) {
    final s = data.streakWeeks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LedgerSection(
          'CONSISTENCY',
          sub: 'Last 12 weeks, a square a day',
        ),
        LedgerCard(
          key: const Key('progress.consistency'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!hideStreak) ...[
                    Expanded(
                      child: _stat(
                        key: const Key('progress.streak'),
                        kicker: 'STREAK',
                        value: '$s',
                        sub: s == 0
                            ? 'weeks, 2+ sessions each'
                            : (s == 1
                                  ? 'week, 2+ sessions'
                                  : 'weeks, 2+ sessions each'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: _stat(
                      key: const Key('progress.month'),
                      kicker: 'THIS MONTH',
                      value: '${data.sessionsThisMonth}',
                      sub: '${data.sessionsInRange} in 12 weeks',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Semantics(
                label: _summary(),
                container: true,
                excludeSemantics: true,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final n = data.weeks.length;
                    final cell = (box.maxWidth - _gap * (n - 1)) / n;
                    return SizedBox(
                      key: const Key('progress.heatmap'),
                      height: cell * 7 + _gap * 6,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var w = 0; w < n; w++) ...[
                            if (w > 0) const SizedBox(width: _gap),
                            Column(
                              children: [
                                for (var d = 0; d < 7; d++) ...[
                                  if (d > 0) const SizedBox(height: _gap),
                                  _cell(data.weeks[w][d], cell),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  for (final t in WorkoutType.values)
                    _LegendDot(colour: ledgerTypeColour(t), label: t.label),
                  const _LegendDot(colour: Ledger.text2, label: 'Mixed'),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Stat block: kicker, a display numeral, at most one caption line.
  Widget _stat({
    required Key key,
    required String kicker,
    required String value,
    required String sub,
  }) => Column(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      LedgerKicker(kicker),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(value, style: LedgerType.displayM()),
      ),
      Text(sub, style: LedgerType.caption(Ledger.text2)),
    ],
  );

  Widget _cell(ConsistencyDay d, double size) {
    final trained = d.sessions > 0 && !d.future;
    return Container(
      key: trained ? Key('progress.day.${d.date.toIso8601String()}') : null,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: trained
            ? dayColour(d.typeId)
            : d.future
            ? Colors.transparent
            : Ledger.card2,
        border: d.future ? Border.all(color: Ledger.card2) : null,
        borderRadius: BorderRadius.circular(size > 14 ? 4 : 2),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.colour, required this.label});
  final Color colour;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: LedgerType.caption(Ledger.text2)),
    ],
  );
}

/// "WEEKLY SETS BY MUSCLE": every muscle by group, this week against the
/// four before; major muscles under their weekly target carry a warning dot
/// (the target is stated once, in the section line).
class MuscleSetsSection extends StatelessWidget {
  const MuscleSetsSection({super.key, required this.groups});
  final List<MuscleGroupSets> groups;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const LedgerSection(
        'WEEKLY SETS BY MUSCLE',
        sub: 'Dot: averaging under $weeklySetTarget a week',
      ),
      for (final g in groups)
        LedgerCard(
          key: Key('progress.group.${g.label}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(flex: 3, child: LedgerKicker(g.label.toUpperCase())),
                  for (final h in const ['THIS WK', 'AVG'])
                    Expanded(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(h, style: LedgerType.kicker(Ledger.text3)),
                      ),
                    ),
                ],
              ),
              for (final r in g.rows) ...[const LedgerDivider(), _row(r)],
            ],
          ),
        ),
    ],
  );

  Widget _row(MuscleWeekRow r) {
    final avg = !r.known
        ? '–'
        : r.avg4 == r.avg4.roundToDouble()
        ? r.avg4.round().toString()
        : r.avg4.toStringAsFixed(1);
    final under = r.under;
    return Semantics(
      label:
          '${r.name}: ${r.thisWeek} hard sets this week, '
          '${r.known ? 'average $avg over the weeks before' : 'no average yet'}'
          '${under ? ', under the target of $weeklySetTarget' : ''}',
      excludeSemantics: true,
      child: ConstrainedBox(
        key: Key('progress.muscle.${r.name}'),
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  if (under)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: const BoxDecoration(
                        color: Ledger.warning,
                        shape: BoxShape.circle,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      r.name,
                      style: LedgerType.bodyText().copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text('${r.thisWeek}', style: LedgerType.displayS()),
              ),
            ),
            Expanded(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(avg, style: LedgerType.displayS(Ledger.text3)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
