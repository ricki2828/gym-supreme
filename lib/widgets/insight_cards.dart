import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';
import 'package:supreme_visuals/supreme_visuals.dart';

import '../screens/progress_insights.dart';
import '../screens/progress_model.dart';
import '../theme/supreme_theme.dart';
import '../theme/visual_look.dart';
import 'ledger/ledger_widgets.dart';

/// The colour of a lane (the workout type's own colour).
Color laneColour(String name) => switch (name) {
  'Push' => Ledger.push,
  'Pull' => Ledger.pull,
  'Legs' => Ledger.legs,
  _ => Ledger.core,
};

/// "4,880" for 4880.4 (whole kg, thousands separated).
String volumeText(double kg) {
  final s = kg.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// Lane rows: sets this week as a bar in the lane's colour, a tick at its
/// usual, "11 / 10" at the end. Without a usual the tick and the second
/// figure are left out. Calm: the bars rise together (220 ms).
class LaneBalance extends StatelessWidget {
  const LaneBalance({
    super.key,
    required this.rows,
    this.look,
    this.play = true,
    this.t,
  });

  final List<LaneSets> rows;
  final VisualLook? look;
  final bool play;

  /// Pins one frame (goldens).
  final double? t;

  @override
  Widget build(BuildContext context) {
    final l = look ?? GymVisualLook.card;
    // A floor, so two sets in week 1 do not fill the rail like a full week.
    var top = 6.0;
    for (final r in rows) {
      if (r.thisWeek > top) top = r.thisWeek.toDouble();
      if (r.usual != null && r.usual! > top) top = r.usual!;
    }
    final label = [
      for (final r in rows)
        r.usual == null
            ? '${r.name} ${r.thisWeek} sets'
            : '${r.name} ${r.thisWeek} sets, usual ${r.usual!.round()}',
    ].join('. ');
    return visualSemantics(
      label,
      VisualClock(
        beat: VisualBeat.calm,
        moment: const Duration(milliseconds: 600),
        play: play,
        t: t,
        builder: (context, p) => Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {
            0: IntrinsicColumnWidth(),
            1: FlexColumnWidth(),
            2: IntrinsicColumnWidth(),
          },
          children: [
            for (final r in rows)
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      r.name.toUpperCase(),
                      maxLines: 1,
                      style: l.label.copyWith(color: l.ink),
                    ),
                  ),
                  SizedBox(
                    height: 30,
                    child: CustomPaint(
                      painter: _LanePainter(
                        value: r.thisWeek / top,
                        usual: r.usual == null ? null : r.usual! / top,
                        color: laneColour(r.name),
                        look: l,
                        p: outCubic(p),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      r.usual == null
                          ? '${r.thisWeek}'
                          : '${r.thisWeek} / ${r.usual!.round()}',
                      maxLines: 1,
                      textAlign: TextAlign.right,
                      style: l.value,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _LanePainter extends CustomPainter {
  _LanePainter({
    required this.value,
    required this.usual,
    required this.color,
    required this.look,
    required this.p,
  });
  final double value;
  final double? usual;
  final Color color;
  final VisualLook look;
  final double p;

  @override
  void paint(Canvas canvas, Size size) {
    const h = 10.0;
    final y = (size.height - h) / 2;
    final track = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, y, size.width, h),
      const Radius.circular(h / 2),
    );
    final rail = look.rail == Ledger.card2
        ? Ledger.trackUnder(color)
        : look.rail;
    canvas.drawRRect(track, Paint()..color = rail);
    final w = (size.width * value * p).clamp(0.0, size.width);
    if (w > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, y, w < h ? h : w, h),
          const Radius.circular(h / 2),
        ),
        Paint()..color = color,
      );
    }
    final u = usual;
    if (u != null) {
      final x = (size.width * u).clamp(1.0, size.width - 1);
      canvas.drawLine(
        Offset(x, y - 5),
        Offset(x, y + h + 5),
        Paint()
          ..color = look.ink
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_LanePainter o) =>
      o.value != value ||
      o.usual != usual ||
      o.color != color ||
      o.look != look ||
      o.p != p;
}

/// The one hero on a screen: the app's blush, a kicker, a verdict.
class InsightHeroCard extends StatelessWidget {
  const InsightHeroCard({
    super.key,
    required this.kicker,
    required this.headline,
    required this.child,
    this.chip,
    this.note,
  });
  final String kicker;
  final String headline;
  final Widget child;
  final Widget? chip;

  /// One short line under the headline (words only where a picture cannot
  /// say it).
  final String? note;

  @override
  Widget build(BuildContext context) {
    final soft = SupremeTheme.maybeOf(context)?.accentSoft ?? Ledger.accentSoft;
    return Padding(
      padding: const EdgeInsets.only(bottom: LedgerSpace.cardGap),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(SupremeShapes.heroPad),
        decoration: BoxDecoration(
          color: soft,
          borderRadius: BorderRadius.circular(SupremeShapes.rLg),
          border: Border.all(color: Ledger.accent.withValues(alpha: 0.18)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(kicker, style: LedgerType.kicker(Ledger.heroInk)),
                ),
                if (chip != null) ...[const SizedBox(width: 8), chip!],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              headline.toUpperCase(),
              key: const Key('insight.headline'),
              style: LedgerType.displayM(Ledger.heroInk),
            ),
            if (note != null) ...[
              const SizedBox(height: 4),
              Text(note!, style: LedgerType.caption(Ledger.heroInkMuted)),
            ],
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

/// A white insight card: kicker (and chip), then one picture.
class InsightCard extends StatelessWidget {
  const InsightCard({
    super.key,
    required this.kicker,
    required this.child,
    this.chip,
    this.figure,
    this.caption,
  });
  final String kicker;
  final Widget child;
  final Widget? chip;

  /// The one display figure ("4,880 kg").
  final String? figure;
  final String? caption;

  @override
  Widget build(BuildContext context) => LedgerCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: LedgerKicker(kicker)),
            if (chip != null) ...[const SizedBox(width: 8), chip!],
          ],
        ),
        if (figure != null) ...[
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(figure!, style: LedgerType.displayM()),
          ),
        ],
        if (caption != null)
          Text(caption!, style: LedgerType.caption(Ledger.text2)),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

/// The insight cards Progress opens with: the lane verdict (the hero), the
/// lifts that rose, this week's volume, the streak. A card with nothing real
/// behind it is not drawn.
class ProgressInsightsSection extends StatelessWidget {
  const ProgressInsightsSection({
    super.key,
    required this.insights,
    this.afterHero,
  });
  final ProgressInsights insights;

  /// A row under the headline card (the coach's suggestion); drawn first
  /// when there is no headline card.
  final Widget? afterHero;

  @override
  Widget build(BuildContext context) {
    final lanes = insights.lanes;
    final vol = insights.volume;
    final streak = insights.streak;
    return Column(
      key: const Key('progress.insights'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lanes != null)
          InsightHeroCard(
            kicker: 'THIS WEEK · HARD SETS',
            headline: lanes.headline,
            note: lanes.known
                ? 'Tick = your usual week'
                : 'Your usual shows after a full week.',
            child: LaneBalance(rows: lanes.rows, look: GymVisualLook.hero),
          ),
        ?afterHero,
        if (insights.movers.isNotEmpty)
          InsightCard(
            kicker: 'TOP MOVERS · ESTIMATED 1RM',
            child: Column(
              children: [
                for (var i = 0; i < insights.movers.length; i++) ...[
                  if (i > 0) const SizedBox(height: 14),
                  _MoverRow(insights.movers[i]),
                ],
              ],
            ),
          ),
        if (vol != null) _VolumeCard(vol),
        if (streak != null && (streak.weeks > 0 || streak.thisWeek > 0))
          _StreakCard(streak),
      ],
    );
  }
}

class _MoverRow extends StatelessWidget {
  const _MoverRow(this.m);
  final MoverInsight m;

  @override
  Widget build(BuildContext context) {
    final pct = m.deltaPct.round();
    final where = m.gymName == null ? '' : ' at ${m.gymName}';
    return Column(
      key: Key('insight.mover.${m.key}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.name, style: LedgerType.bodyL()),
                  if (m.gymName != null)
                    Text(m.gymName!, style: LedgerType.caption(Ledger.text2)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            DeltaChip(
              text: '+${m.deltaKg.round()} kg · +$pct%',
              tone: DeltaTone.better,
              look: GymVisualLook.card,
            ),
          ],
        ),
        const SizedBox(height: 6),
        DuelBar(
          now: m.nowKg,
          nowLabel: m.nowAgo == 0 ? 'NOW' : '${m.nowAgo} WK AGO',
          nowText: '${kgText(m.nowKg)} kg',
          then: m.thenKg,
          thenLabel: '${m.thenAgo} WK AGO',
          thenText: '${kgText(m.thenKg)} kg',
          look: GymVisualLook.card,
          semanticLabel:
              '${m.name}$where: best ${kgText(m.nowKg)} kg'
              '${m.nowAgo == 0 ? '' : ', ${m.nowAgo} weeks ago'}, up from '
              '${kgText(m.thenKg)} kg ${m.thenAgo} weeks ago',
        ),
      ],
    );
  }
}

class _VolumeCard extends StatelessWidget {
  const _VolumeCard(this.v);
  final VolumeInsight v;

  @override
  Widget build(BuildContext context) {
    // 5 to 7 bars: the latest six weeks.
    final n = v.values.length;
    final from = n > 6 ? n - 6 : 0;
    final values = v.values.sublist(from);
    final labels = [
      for (var i = 0; i < values.length; i++)
        i == values.length - 1 ? 'NOW' : v.labels[from + i],
    ];
    return InsightCard(
      key: const Key('insight.volume'),
      kicker: 'WEEKLY VOLUME',
      chip: DeltaChip(
        key: const Key('insight.volume.chip'),
        text: v.chip,
        tone: v.tone,
        look: GymVisualLook.card,
      ),
      figure: v.workouts == 0 ? '0 kg' : '${volumeText(v.kg)} kg',
      caption:
          '${v.workouts} ${v.workouts == 1 ? 'session' : 'sessions'} '
          'this week',
      child: UsualLineColumns(
        values: values,
        usual: v.usual,
        usualLabel: v.usual == null ? null : 'USUAL ${volumeText(v.usual!)}',
        highlight: values.length - 1,
        labels: labels,
        height: 72,
        look: GymVisualLook.card,
        semanticLabel:
            'Weekly volume, last ${values.length} weeks. This week '
            '${volumeText(v.kg)} kg'
            '${v.usual == null ? '' : ', usual ${volumeText(v.usual!)} kg'}.',
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard(this.s);
  final StreakInsight s;

  @override
  Widget build(BuildContext context) => InsightCard(
    key: const Key('progress.streak'),
    kicker: 'STREAK',
    figure: s.weeks == 0
        ? 'NO STREAK YET'
        : '${s.weeks} ${s.weeks == 1 ? 'WEEK' : 'WEEKS'}',
    caption: '$streakSessions sessions a week keeps it',
    child: Row(
      children: [
        SizedBox(
          width: 44,
          child: EvidenceMeter(
            filled: s.thisWeek.clamp(0, streakSessions),
            of: streakSessions,
            look: GymVisualLook.card,
            semanticLabel: streakLine(s),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(streakLine(s), style: LedgerType.caption(Ledger.text2)),
        ),
      ],
    ),
  );
}

/// "1 of 2 sessions this week" while the week is short of a streak week,
/// "3 sessions this week" once it is not.
String streakLine(StreakInsight s) => s.thisWeek >= streakSessions
    ? '${s.thisWeek} sessions this week'
    : '${s.thisWeek} of $streakSessions sessions this week';
