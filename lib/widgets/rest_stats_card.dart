import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/progress_model.dart' show dateLabel, todayIso;
import '../screens/view_models.dart' show LoadUnit;
import '../theme/supreme_theme.dart';
import 'ledger/ledger_widgets.dart';

/// Grams as "29.3" (one decimal, est. 1RM).
String oneDecimalKg(double g) => (g / 1000).toStringAsFixed(1);

/// Grams as "22" or "22.5".
String plainKg(int g) {
  final kg = g / 1000;
  return kg == kg.roundToDouble() ? '${kg.round()}' : '$kg';
}

/// "10×22 kg", or "12 reps" with no load.
String restSetText(eng.RestSet s) => s.loadG == null
    ? '${s.reps} ${s.reps == 1 ? 'rep' : 'reps'}'
    : '${s.reps}×${plainKg(s.loadG!)} kg';

/// "+2 kg", "+1 rep, −2 kg", "same". [up]: something rose and nothing fell.
({String text, bool up}) restDelta(eng.RestSet now, eng.RestSet was) {
  final load = (now.loadG ?? 0) - (was.loadG ?? 0);
  final reps = (now.reps ?? 0) - (was.reps ?? 0);
  String sign(int v) => v > 0 ? '+' : '−';
  final parts = [
    if (load != 0) '${sign(load)}${plainKg(load.abs())} kg',
    if (reps != 0)
      '${sign(reps)}${reps.abs()} ${reps.abs() == 1 ? 'rep' : 'reps'}',
  ];
  return (
    text: parts.isEmpty ? 'same' : parts.join(', '),
    up: load >= 0 && reps >= 0 && (load > 0 || reps > 0),
  );
}

/// "26 Nov", local to where the session was.
String restDate(int atMs, int atOffsetMin, int nowMs, int tzOffsetMin) =>
    dateLabel(todayIso(atMs, atOffsetMin), today: todayIso(nowMs, tzOffsetMin));

/// The trend card on the rest screen (Features.restStats).
class RestStatsCard extends StatelessWidget {
  const RestStatsCard({
    super.key,
    required this.stats,
    required this.name,
    required this.unit,
    required this.nowMs,
    required this.tzOffsetMin,
    this.onTap,
    this.named = false,
  });

  /// Opens the full view; null hides the hint.
  final VoidCallback? onTap;

  /// Say which lift: the screen has moved on to another one.
  final bool named;

  final eng.RestStats stats;

  /// The lift the numbers are about (the finished one at an exercise change).
  final String name;
  final LoadUnit unit;
  final int nowMs;
  final int tzOffsetMin;

  String get _each => unit == LoadUnit.kgEach ? ' each hand' : '';

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final body = LedgerType.caption(SupremeColors.ink700);
    final muted = LedgerType.caption(SupremeColors.ink600);
    final kicker = LedgerType.kicker(SupremeColors.ink600);
    if (s.firstTrend && !s.seenBefore && s.lastSets.isEmpty) {
      return LedgerCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${name.toUpperCase()} · FIRST TIME', style: kicker),
            const SizedBox(height: 6),
            Text(
              'Today: ${s.todaySets.map(restSetText).join(', ')}$_each.',
              style: body,
            ),
            const SizedBox(height: 4),
            Text(
              'A trend starts after your 2nd session of this lift.',
              style: muted,
            ),
          ],
        ),
      );
    }
    return LedgerCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!s.firstTrend) ...[
            if (named) Text(name.toUpperCase(), style: kicker),
            ..._trend(kicker, muted),
          ] else ...[
            Text(name.toUpperCase(), style: kicker),
            if (s.points.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('A trend starts next time.', style: muted),
            ],
          ],
          if (s.todaySets.isNotEmpty) ...[
            const SizedBox(height: 8),
            _setLine(body),
          ],
          if (onTap != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: Text('Tap for all stats', style: muted)),
                const Icon(Icons.chevron_right, color: SupremeColors.ink600),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _setLine(TextStyle style) {
    final now = stats.todaySets.last;
    // By the set's own number, so a skipped set does not shift the pairing.
    final n = now.no ?? stats.todaySets.length;
    final was = stats.lastSets.indexed
        .where((e) => (e.$2.no ?? e.$1 + 1) == n)
        .firstOrNull
        ?.$2;
    final head = 'Set $n: ${restSetText(now)}';
    if (was == null) {
      // Nothing from here to compare with: say nothing about last time.
      final none = stats.lastSets.isEmpty;
      return Text(none ? head : '$head · no set $n last time', style: style);
    }
    final d = restDelta(now, was);
    return Text.rich(
      TextSpan(
        text: '$head · last time ${restSetText(was)} ',
        children: [
          TextSpan(
            text: '(${d.text})',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: d.up ? SupremeColors.okText : null,
            ),
          ),
        ],
      ),
      style: style,
    );
  }

  List<Widget> _trend(TextStyle kicker, TextStyle muted) {
    final s = stats;
    final headline = s.newBest ? s.bestG! : s.points.last.e1rmG;
    final first = s.points.first;
    final since = restDate(first.atMs, first.tzOffsetMin, nowMs, tzOffsetMin);
    final pct = ((s.changePct ?? 0) * 100).round();
    final change = s.newBest
        ? 'was ${oneDecimalKg(s.previousBestG!)} kg$_each'
        : s.changePct == null
        ? '1 session, $since'
        : pct == 0
        ? 'no change since $since'
        : '${pct > 0 ? '▲' : '▼'} ${pct.abs()}% since $since';
    return [
      if (s.newBest)
        const _BestBadge()
      else
        Text(
          'EST. 1RM PER SESSION'
          '${unit == LoadUnit.kgEach ? ' · EACH HAND' : ''}',
          style: kicker,
        ),
      const SizedBox(height: 6),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Semantics(
              label:
                  'Est. 1RM over ${s.points.length} sessions, '
                  '${oneDecimalKg(first.e1rmG)} to '
                  '${oneDecimalKg(s.points.last.e1rmG)} kilos',
              child: RepaintBoundary(
                child: SizedBox(
                  height: 60,
                  child: CustomPaint(
                    key: const Key('reststats.chart'),
                    painter: RestTrendPainter(s.points, best: s.newBest),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            oneDecimalKg(headline),
            style: LedgerType.displayXL(SupremeColors.ink900)
                .copyWith(fontSize: 36),
          ),
          Text(' kg', style: muted),
        ],
      ),
      Align(
        alignment: Alignment.centerRight,
        child: Text(
          change,
          style: muted.copyWith(
            color: !s.newBest && pct > 0 ? SupremeColors.okText : null,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ];
  }
}

/// A star and words, so it does not rest on colour.
class _BestBadge extends StatelessWidget {
  const _BestBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
    decoration: BoxDecoration(
      color: const Color(0xFFC6F442),
      borderRadius: BorderRadius.circular(SupremeShapes.rPill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 16, color: SupremeColors.ink900),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            'NEW BEST EST. 1RM',
            style: LedgerType.kicker(SupremeColors.ink900),
          ),
        ),
      ],
    ),
  );
}

/// The est. 1RM per session, oldest left. Static: it repaints only when the
/// points change, not on the rest clock's ticks.
class RestTrendPainter extends CustomPainter {
  const RestTrendPainter(this.points, {this.best = false});
  final List<eng.RestPoint> points;
  final bool best;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    var lo = points.first.e1rmG, hi = lo;
    for (final p in points) {
      if (p.e1rmG < lo) lo = p.e1rmG;
      if (p.e1rmG > hi) hi = p.e1rmG;
    }
    // At least 2 kg of range, so a flat run is not blown up into a cliff.
    if (hi - lo < 2000) {
      final mid = (hi + lo) / 2;
      lo = mid - 1000;
      hi = mid + 1000;
    }
    const pad = 9.0;
    Offset at(int i) => Offset(
      points.length == 1
          ? size.width - pad
          : pad + i * (size.width - 2 * pad) / (points.length - 1),
      pad + (hi - points[i].e1rmG) / (hi - lo) * (size.height - 2 * pad),
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = SupremeColors.gym,
    );
    final dot = Paint()..color = SupremeColors.gym;
    for (var i = 0; i < points.length; i++) {
      final o = at(i);
      if (!points[i].today) {
        canvas.drawCircle(o, 4, dot);
        continue;
      }
      canvas
        ..drawCircle(
          o,
          8,
          Paint()
            ..color = best ? const Color(0xFFC6F442) : SupremeColors.bgCard,
        )
        ..drawCircle(
          o,
          8,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = SupremeColors.ink900,
        )
        ..drawCircle(o, 3, Paint()..color = SupremeColors.ink900);
    }
  }

  @override
  bool shouldRepaint(RestTrendPainter old) =>
      old.best != best || old.points != points;
}
