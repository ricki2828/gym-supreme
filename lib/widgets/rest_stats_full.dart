import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/view_models.dart' show LoadUnit;
import '../theme/supreme_theme.dart';
import 'ledger/ledger_widgets.dart';
import 'rest_stats_card.dart';

/// The STATS side of the rest screen (Features.restStats): the trend with its
/// dates, every set against last time, and the rep maxes.
class RestStatsFull extends StatelessWidget {
  const RestStatsFull({
    super.key,
    required this.stats,
    required this.name,
    required this.unit,
    required this.nowMs,
    required this.tzOffsetMin,
  });

  final eng.RestStats stats;
  final String name;
  final LoadUnit unit;
  final int nowMs;
  final int tzOffsetMin;

  String get _each => unit == LoadUnit.kgEach ? ' · EACH HAND' : '';

  String _date(int atMs, int offset) =>
      restDate(atMs, offset, nowMs, tzOffsetMin);

  @override
  Widget build(BuildContext context) {
    final kicker = LedgerType.kicker(SupremeColors.ink600);
    final muted = LedgerType.caption(SupremeColors.ink600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name.toUpperCase(), style: kicker),
              const SizedBox(height: 4),
              if (!stats.firstTrend)
                ..._trend(kicker, muted)
              else if (!stats.seenBefore && stats.lastSets.isEmpty) ...[
                Text(
                  'FIRST TIME',
                  style: LedgerType.displayXL(SupremeColors.ink900)
                      .copyWith(fontSize: 30),
                ),
                Text(
                  'A trend starts after your 2nd session of this lift.',
                  style: muted,
                ),
              ] else
                Text(
                  stats.points.isEmpty
                      ? 'No est. 1RM for this lift.'
                      : 'A trend starts next time.',
                  style: muted,
                ),
            ],
          ),
        ),
        if (stats.todaySets.isNotEmpty || stats.lastSets.isNotEmpty)
          _table(kicker),
        if (stats.repMaxesG.isNotEmpty) ...[
          Text('HEAVIEST FOR AT LEAST$_each', style: kicker),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final n in eng.restRepMaxLadder) ...[
                if (n != eng.restRepMaxLadder.first) const SizedBox(width: 6),
                Expanded(child: _max(n)),
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  List<Widget> _trend(TextStyle kicker, TextStyle muted) {
    final s = stats;
    final headline = s.newBest ? s.bestG! : s.points.last.e1rmG;
    final first = s.points.first;
    final last = s.points.last;
    final pct = ((s.changePct ?? 0) * 100).round();
    final since = _date(first.atMs, first.tzOffsetMin);
    var lo = first.e1rmG, hi = lo;
    for (final p in s.points) {
      if (p.e1rmG < lo) lo = p.e1rmG;
      if (p.e1rmG > hi) hi = p.e1rmG;
    }
    return [
      Text(
        s.newBest ? 'NEW BEST EST. 1RM ★$_each' : 'EST. 1RM$_each',
        style: kicker,
      ),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: 8,
        children: [
          Text(
            oneDecimalKg(headline),
            style: LedgerType.displayXL(SupremeColors.ink900)
                .copyWith(fontSize: 48),
          ),
          Text(
            s.newBest
                ? 'kg · was ${oneDecimalKg(s.previousBestG!)} kg'
                : s.changePct == null
                ? 'kg · 1 session, $since'
                : pct == 0
                ? 'kg · no change since $since'
                : 'kg · ${pct > 0 ? '▲' : '▼'} ${pct.abs()}% '
                      'since $since',
            style: muted,
          ),
        ],
      ),
      const SizedBox(height: 6),
      Semantics(
        label:
            'Est. 1RM over ${s.points.length} sessions, lowest '
            '${oneDecimalKg(lo)}, highest ${oneDecimalKg(hi)} kilos',
        excludeSemantics: true,
        child: Column(
          children: [
            RepaintBoundary(
              child: SizedBox(
                height: 110,
                width: double.infinity,
                child: CustomPaint(
                  key: const Key('reststats.full.chart'),
                  painter: RestTrendPainter(s.points, best: s.newBest),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(since, style: muted),
                Text(
                  last.today ? 'today' : _date(last.atMs, last.tzOffsetMin),
                  style: muted,
                ),
              ],
            ),
            Text(
              'Low ${oneDecimalKg(lo)} · high ${oneDecimalKg(hi)} kg',
              style: muted,
            ),
          ],
        ),
      ),
    ];
  }

  Widget _table(TextStyle kicker) {
    final s = stats;
    Map<int, eng.RestSet> byNumber(List<eng.RestSet> sets) => {
      for (final (i, x) in sets.indexed) x.no ?? i + 1: x,
    };
    final last = byNumber(s.lastSets), today = byNumber(s.todaySets);
    final rows = {...last.keys, ...today.keys}.toList()..sort();
    final cell = LedgerType.displayXL(SupremeColors.ink900)
        .copyWith(fontSize: 20);
    Widget set(eng.RestSet? x, Color colour) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        i < from.length ? restSetText(from[i]) : '—',
        style: cell.copyWith(color: colour),
      ),
    );
    return LedgerCard(
      child: Table(
        columnWidths: const {0: IntrinsicColumnWidth()},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Text('SET', style: kicker),
              ),
              Text(
                s.lastAtMs == null
                    ? 'LAST TIME'
                    : 'LAST TIME · ${_date(s.lastAtMs!, s.lastTzOffsetMin)}',
                style: kicker,
              ),
              Text('TODAY', style: kicker),
            ],
          ),
          for (var i = 0; i < rows; i++)
            TableRow(
              children: [
                Text('${i + 1}', style: kicker),
                set(s.lastSets, i, SupremeColors.ink600),
                set(s.todaySets, i, SupremeColors.ink900),
              ],
            ),
        ],
      ),
    );
  }

  Widget _max(int reps) {
    final g = stats.repMaxesG[reps];
    return Semantics(
      label: g == null
          ? '$reps reps: none yet'
          : '$reps reps: ${plainKg(g)} kilos',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: SupremeColors.bgStone,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              '$reps reps',
              style: LedgerType.caption(SupremeColors.ink700),
              textAlign: TextAlign.center,
            ),
            Text(
              g == null ? '—' : plainKg(g),
              style: LedgerType.displayXL(SupremeColors.ink900)
                  .copyWith(fontSize: 22),
            ),
          ],
        ),
      ),
    );
  }
}
