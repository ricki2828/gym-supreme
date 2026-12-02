import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' show Consistency, ConsistencyDay;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/progress_model.dart';
import '../screens/view_models.dart';
import 'lit_widgets.dart';

/// F5 slice 2: the Progress tab's richer sections. Pure widgets over the
/// view models; the tab decides when to show them.

Widget _heading(String title, String sub) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 8),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: LitType.display(26)),
      const SizedBox(height: 2),
      Text(sub, style: LitType.body(12, Lit.inkSecondary)),
    ],
  ),
);

Widget _box({Key? key, required Widget child}) => Container(
  key: key,
  width: double.infinity,
  margin: const EdgeInsets.only(bottom: 10),
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: Lit.ink, width: 1.5),
  ),
  child: child,
);

/// Colour of a workout type's day on the heatmap (null type = Mixed).
Color dayColour(String? typeId) {
  for (final t in WorkoutType.values) {
    if (t.name == typeId) return t.colour;
  }
  return Lit.ink;
}

/// "CONSISTENCY": streak, sessions this month, and 12 weeks of days.
class ConsistencySection extends StatelessWidget {
  const ConsistencySection({super.key, required this.data});
  final Consistency data;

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
        _heading('CONSISTENCY', 'Last 12 weeks, a square a day'),
        _box(
          key: const Key('progress.consistency'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 20,
                runSpacing: 6,
                children: [
                  _stat(
                    key: const Key('progress.streak'),
                    value: '$s',
                    label: s == 1 ? 'week streak' : 'weeks streak',
                    sub: s == 0 ? '2+ sessions a week' : '2+ sessions each',
                  ),
                  _stat(
                    key: const Key('progress.month'),
                    value: '${data.sessionsThisMonth}',
                    label: data.sessionsThisMonth == 1
                        ? 'session this month'
                        : 'sessions this month',
                    sub: '${data.sessionsInRange} in 12 weeks',
                  ),
                ],
              ),
              const SizedBox(height: 12),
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
              const SizedBox(height: 6),
              Text(
                'Push, pull, legs, core and engine days keep their colours.',
                style: LitType.body(11, Lit.inkSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stat({
    required Key key,
    required String value,
    required String label,
    required String sub,
  }) => Column(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 6,
        children: [
          Text(value, style: LitType.display(40)),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              label,
              style: LitType.body(13, Lit.ink, FontWeight.w700),
            ),
          ),
        ],
      ),
      Text(sub, style: LitType.body(11, Lit.inkSecondary)),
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
            : Lit.hair,
        border: d.future ? Border.all(color: Lit.hair) : null,
        borderRadius: BorderRadius.circular(size > 14 ? 4 : 2),
      ),
    );
  }
}

/// "WEEKLY SETS BY MUSCLE": every muscle by group, this week against the
/// four before; major muscles under their weekly target are flagged.
class MuscleSetsSection extends StatelessWidget {
  const MuscleSetsSection({super.key, required this.groups});
  final List<MuscleGroupSets> groups;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(
        'WEEKLY SETS BY MUSCLE',
        'Hard sets: this week, and the average of up to 4 weeks before. '
            'Target $weeklySetTarget a week for the big muscles. A set counts '
            'in full for every muscle it works, secondary ones too.',
      ),
      for (final g in groups)
        _box(
          key: Key('progress.group.${g.label}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      g.label.toUpperCase(),
                      style: LitType.cap(12, Lit.ink),
                    ),
                  ),
                  for (final h in const ['THIS WK', '4-WK AVG'])
                    Expanded(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          h,
                          style: LitType.cap(11, Lit.inkSecondary),
                        ),
                      ),
                    ),
                ],
              ),
              for (final r in g.rows) _row(r),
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
      child: Container(
        key: Key('progress.muscle.${r.name}'),
        constraints: const BoxConstraints(minHeight: 36),
        margin: const EdgeInsets.only(top: 2),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: under ? Lit.core.withValues(alpha: 0.35) : null,
          border: const Border(top: BorderSide(color: Lit.hair)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Text(
                under ? '${r.name} · under ${r.target}' : r.name,
                style: LitType.body(13, Lit.ink, FontWeight.w700),
              ),
            ),
            Expanded(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text('${r.thisWeek}', style: LitType.display(22)),
              ),
            ),
            Expanded(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(avg, style: LitType.display(22, Lit.inkQuiet)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
