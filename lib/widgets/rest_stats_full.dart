import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/view_models.dart' show LoadUnit;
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
    this.repsBest = false,
  });

  /// Flag `flex`: a reps-only lift shows its best set.
  final bool repsBest;

  final eng.RestStats stats;
  final String name;
  final LoadUnit unit;
  final int nowMs;
  final int tzOffsetMin;

  /// Opened ahead of the first set: nothing of this lift is done today.
  bool get _ahead => stats.todaySets.isEmpty;

  String get _each => unit == LoadUnit.kgEach ? ' · EACH HAND' : '';

  String _date(int atMs, int offset) =>
      restDate(atMs, offset, nowMs, tzOffsetMin);

  @override
  Widget build(BuildContext context) {
    final kicker = LedgerType.kicker(Ledger.text3);
    final muted = LedgerType.caption(Ledger.text3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name.toUpperCase(), style: kicker),
              const SizedBox(height: 4),
              if (repsBest &&
                  stats.bestReps != null &&
                  stats.points.isEmpty) ...[
                Text(
                  '${stats.bestReps} ${stats.bestReps == 1 ? 'REP' : 'REPS'}',
                  key: const Key('reststats.full.bestReps'),
                  style: LedgerType.displayXL(Ledger.text)
                      .copyWith(fontSize: 48),
                ),
                Text('Your best set', style: muted),
              ] else if (!stats.firstTrend) ...[
                ..._trend(kicker, muted),
                if (_ahead && stats.lastSets.isEmpty)
                  Text('Nothing to compare at this gym yet.', style: muted),
              ] else if (!stats.seenBefore && stats.lastSets.isEmpty) ...[
                Text(
                  'FIRST TIME',
                  style: LedgerType.displayXL(Ledger.text)
                      .copyWith(fontSize: 30),
                ),
                Text(
                  'A trend starts after your 2nd session of this lift.',
                  style: muted,
                ),
              ] else
                Text(
                  _ahead && stats.lastSets.isEmpty
                      ? 'Nothing to compare at this gym yet.'
                      : stats.points.isEmpty
                      ? 'No est. 1RM for this lift.'
                      : 'A trend starts next time.',
                  style: muted,
                ),
            ],
          ),
        ),
        if (stats.todaySets.isNotEmpty || stats.lastSets.isNotEmpty)
          _table(context, kicker),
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
            style: LedgerType.displayXL(Ledger.text).copyWith(fontSize: 48),
          ),
          Text(
            s.newBest
                ? 'kg · was ${oneDecimalKg(s.previousBestG!)} kg'
                : s.changePct == null
                ? _ahead
                      ? 'kg · $since'
                      : 'kg · 1 session, $since'
                : pct == 0
                ? 'kg · no change since $since'
                : 'kg · ${pct > 0 ? '▲' : '▼'} ${pct.abs()}% '
                      'since $since',
            style: muted,
          ),
        ],
      ),
      if (_ahead && s.points.length == 1)
        // One dot is not a trend.
        Text('A trend needs 2 sessions with an est. 1RM.', style: muted)
      else ...[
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
      ],
    ];
  }

  Widget _table(BuildContext context, TextStyle kicker) {
    final s = stats;
    final big = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    // "LAST · 10 Dec" at big text, so the date stays on the line.
    final lastHead = s.lastAtMs == null
        ? 'LAST TIME'
        : '${big && !_ahead ? 'LAST' : 'LAST TIME'} · '
              '${_date(s.lastAtMs!, s.lastTzOffsetMin)}';
    Map<int, eng.RestSet> byNumber(List<eng.RestSet> sets) => {
      for (final (i, x) in sets.indexed) x.no ?? i + 1: x,
    };
    final last = byNumber(s.lastSets), today = byNumber(s.todaySets);
    final rows = {...last.keys, ...today.keys}.toList()..sort();
    final cell = LedgerType.displayXL(Ledger.text).copyWith(fontSize: 20);
    // LAST TIME keeps clear of TODAY: the two columns touched at big text.
    final gap = _ahead ? 0.0 : 12.0;
    Widget set(eng.RestSet? x, Color colour, {double right = 0}) => Padding(
      padding: EdgeInsets.only(top: 6, bottom: 6, right: right),
      child: Text(
        x == null ? '\u2014' : restSetText(x),
        style: cell.copyWith(color: colour),
      ),
    );
    return LedgerCard(
      child: Table(
        columnWidths: {
          0: const IntrinsicColumnWidth(),
          // As wide as its line at big text, so the date does not wrap.
          if (big && !_ahead) 1: const IntrinsicColumnWidth(),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Text('SET', style: kicker),
              ),
              Padding(
                padding: EdgeInsets.only(right: gap),
                child: Text(lastHead, style: kicker),
              ),
              if (!_ahead) Text('TODAY', style: kicker),
            ],
          ),
          for (final n in rows)
            TableRow(
              children: [
                Text('$n', style: kicker),
                set(last[n], _ahead ? Ledger.text : Ledger.text3, right: gap),
                if (!_ahead) set(today[n], Ledger.text),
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
          color: Ledger.card2,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              '$reps reps',
              style: LedgerType.caption(Ledger.text2),
              textAlign: TextAlign.center,
            ),
            Text(
              g == null ? '—' : plainKg(g),
              style: LedgerType.displayXL(Ledger.text).copyWith(fontSize: 22),
            ),
          ],
        ),
      ),
    );
  }
}
