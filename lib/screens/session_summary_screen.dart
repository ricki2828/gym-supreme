import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, LaneIconData, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';
import '../widgets/after_reveal.dart';
import '../widgets/body_map.dart';
import '../widgets/lit_widgets.dart';
import '../widgets/pb_moment.dart';
import 'post_workout_screen.dart' show PbView;
import 'session_summary_view.dart';
import '../app/session_strain.dart' show SessionStrain;
import '../widgets/strain_chip.dart' show strainSpoken;
import 'view_models.dart';

/// Palette for the summary. One accent per metric; the status text colours
/// stay Ledger's, which pass 4.5:1 on white.
abstract final class _Tone {
  static const ground = Ledger.bg;
  static const text = Ledger.text;
  static const muted = Ledger.text3;
  static const line = Ledger.text3;
  static const unlit = Ledger.card2;
  static const rest = Ledger.pull;
  static const topSet = Ledger.success;
  static const other = Ledger.text3;
}

/// Tint for a muscle: the top muscle is 1.0, the floor 0.35 (also used for
/// the muscles folded into Other).
double _shareAlpha(int pct, int top) =>
    top <= 0 ? 0.35 : 0.35 + 0.65 * (pct / top).clamp(0.0, 1.0);

/// "+6", "−4", "0": zero never carries a sign.
String _signed(int n) => n > 0 ? '+$n' : (n < 0 ? '−${n.abs()}' : '0');

const _days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
const _months = [
  'JAN',
  'FEB',
  'MAR',
  'APR',
  'MAY',
  'JUN',
  'JUL',
  'AUG',
  'SEP',
  'OCT',
  'NOV',
  'DEC',
];

/// Session summary: a tinted hero (title and verdict), then stats, muscle
/// emphasis and insights. Honest empty states: never a made-up number.
class SessionSummaryScreen extends StatelessWidget {
  const SessionSummaryScreen({
    super.key,
    required this.view,
    this.onDone,
    this.onShare,
    this.ghostTotal,
    this.onOpenStrain,
  });
  final SessionSummaryView view;
  final VoidCallback? onDone;

  /// Hidden when null (same as PostWorkoutScreen.onShare).
  final VoidCallback? onShare;

  /// Ghost session-total line slot (same as PostWorkoutScreen.totalExtra).
  final Widget? ghostTotal;

  /// A tap on the strain under TIME.
  final VoidCallback? onOpenStrain;

  @override
  Widget build(BuildContext context) {
    final type = view.type;
    final moment = PbMoment.of(view.pbs);
    // The moment has said its own; the card below lists the rest.
    final bests = [
      for (final pb in view.pbs)
        if (!identical(pb, moment)) pb,
    ];
    final colour = supremeAccent(type);
    final typeLabel = (type?.label ?? 'Session').toUpperCase();
    final history = view.mode == SummaryMode.history;
    final d = view.startedAt;
    final date = '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
    final header = history
        ? 'SESSION · ${view.gymName.toUpperCase()}'
        : '$typeLabel · $date · ${view.gymName.toUpperCase()}';
    final title = history ? typeLabel : '$typeLabel, DONE';
    final delta = view.volumeDeltaPct;

    return Scaffold(
      backgroundColor: _Tone.ground,
      body: AfterReveal(
        enabled: !history,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  children: [
                    SupremeHeroCard(
                      accent: colour,
                      margin: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The chip drops to its own line before the header is
                          // squeezed (large text).
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // The split's colour: the tint alone is faint.
                                    Container(
                                      width: 10,
                                      height: 10,
                                      margin: const EdgeInsets.only(right: 8),
                                      decoration: BoxDecoration(
                                        color: colour,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    Flexible(
                                      child: Text(
                                        header,
                                        style: LitType.cap(12, _Tone.muted),
                                      ),
                                    ),
                                  ],
                                ),
                                if (view.weeklyStreak > 0)
                                  Semantics(
                                    label: '${view.weeklyStreak} week streak',
                                    excludeSemantics: true,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: supremeCard(
                                        radius: SupremeShapes.rPill,
                                      ),
                                      child: Text(
                                        '${view.weeklyStreak} WK STREAK',
                                        style: LitType.body(
                                          12,
                                          _Tone.text,
                                          FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(title, style: LitType.display(46, _Tone.text)),
                          if (history) ...[
                            const SizedBox(height: 6),
                            Text(
                              '$date ${d.year}',
                              style: LitType.cap(13, _Tone.muted),
                            ),
                          ],
                          const SizedBox(height: 12),
                          _Verdict(
                            text: view.verdict,
                            emphasis: view.verdictEmphasis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    StackIn(
                      id: 'stats',
                      child: _StrainTap(
                        strain: view.strain,
                        onTap: onOpenStrain,
                        child: _StatsCard(view: view, delta: delta),
                      ),
                    ),
                    ?ghostTotal,
                    const SizedBox(height: 12),
                    StackIn(
                      id: 'emphasis',
                      delay: const Duration(milliseconds: 60),
                      child: _EmphasisCard(view: view, colour: colour),
                    ),
                    if (moment != null) ...[
                      const SizedBox(height: 12),
                      PbMoment(
                        pb: moment,
                        delay: const Duration(milliseconds: 220),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Text('KEY INSIGHTS', style: LitType.cap(11, _Tone.muted)),
                    const SizedBox(height: 10),
                    StackIn(
                      id: 'rest',
                      child: _RestCard(rest: view.rest),
                    ),
                    if (moment == null || bests.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      StackIn(
                        id: 'pbs',
                        child: bests.isEmpty || moment != null
                            ? _PbCard(pbs: bests, more: moment != null)
                            : BestRing(child: _PbCard(pbs: bests)),
                      ),
                    ],
                    const SizedBox(height: 10),
                    StackIn(
                      id: 'topSet',
                      child: _TopSetCard(
                        topSet: view.topSet,
                        liftName: view.topSetLiftName,
                        missing: view.topSetMissing,
                      ),
                    ),
                    const SizedBox(height: 10),
                    StackIn(
                      id: 'trends',
                      child: _TrendsCard(view: view),
                    ),
                    const SizedBox(height: 16),
                    StackIn(
                      id: 'week',
                      child: _WeekChips(weekTypes: view.weekTypes),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  children: [
                    if (onShare != null) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onShare,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _Tone.text,
                            minimumSize: const Size.fromHeight(
                              SupremeShapes.cta,
                            ),
                            side: const BorderSide(
                              color: Ledger.divider,
                              width: 1.5,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            'Share',
                            style: LitType.body(
                              17,
                              _Tone.text,
                              FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: BigButton(
                        key: const Key('summary.done'),
                        label: history ? 'BACK' : 'DONE',
                        colour: Ledger.text,
                        ink: Ledger.card,
                        height: SupremeShapes.cta,
                        fontSize: 36,
                        radius: SupremeShapes.rPill,
                        onTap: onDone,
                      ),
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

class _Verdict extends StatelessWidget {
  const _Verdict({required this.text, this.emphasis});
  final String text;
  final String? emphasis;

  @override
  Widget build(BuildContext context) {
    final base = LitType.body(17, _Tone.text);
    final e = emphasis;
    final at = e == null || e.isEmpty ? -1 : text.indexOf(e);
    if (at < 0) return Text(text, style: base);
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: text.substring(0, at)),
          TextSpan(
            text: e,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          TextSpan(text: text.substring(at + e!.length)),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.child,
    required this.semantics,
    this.dashed = false,
    this.color = Ledger.card,
  });
  final Color color;
  final Widget child;
  final String semantics;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: semantics,
    excludeSemantics: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: dashed ? null : supremeCard(color: color),
      foregroundDecoration: dashed
          ? const _DashedBox(radius: SupremeShapes.rMd, colour: _Tone.line)
          : null,
      child: child,
    ),
  );
}

/// Lays a target over the lower TIME column, where the strain is written, so
/// the three columns stay exactly as they are.
class _StrainTap extends StatelessWidget {
  const _StrainTap({
    required this.strain,
    required this.onTap,
    required this.child,
  });
  final SessionStrain? strain;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = strain;
    final open = onTap;
    if (s == null || open == null) return child;
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: Align(
            alignment: Alignment.bottomLeft,
            child: FractionallySizedBox(
              widthFactor: 1 / 3,
              child: Semantics(
                button: true,
                container: true,
                label: 'Strain ${strainSpoken(s)}. Opens Health Supreme',
                onTap: open,
                excludeSemantics: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const Key('summary.strain.open'),
                    onTap: open,
                    child: const SizedBox(height: 56, width: double.infinity),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.view, required this.delta});
  final SessionSummaryView view;
  final double? delta;

  @override
  Widget build(BuildContext context) {
    // Volume 0 (timed-only or nothing logged) is "—", never a big "0 kg".
    final hasVolume = view.volumeKg > 0;
    final deltaNote = delta == null
        ? null
        : delta!.round() == 0
        ? 'same as last time'
        : '${delta! > 0 ? 'up' : 'down'} ${delta!.abs().round()}%';
    final note = !hasVolume ? null : ['kg', ?deltaNote].join(' · ');
    return _Card(
      semantics:
          'Time ${clock(view.durationS)}. '
          '${hasVolume ? 'Volume ${thousands(view.volumeKg.round())} kilograms${deltaNote == null ? '' : ', $deltaNote'}' : 'No volume'}. '
          '${view.setCount} sets.'
          '${view.strain == null ? '' : ' Strain ${strainSpoken(view.strain!)}.'}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: _Stat(
              label: 'TIME',
              value: clock(view.durationS),
              // Health Supreme's band-scored strain, under the time (a fourth
              // column would break the three-column layout).
              note: view.strain == null ? null : 'strain ${view.strain!.label}',
            ),
          ),
          // A gutter, so big numerals never crowd at large text. SETS is
          // short and gives its width to the other two.
          const SizedBox(width: 20),
          Expanded(
            flex: 5,
            child: _Stat(
              label: 'VOLUME',
              value: hasVolume ? thousands(view.volumeKg.round()) : '—',
              count: hasVolume ? view.volumeKg.round() : null,
              note: note,
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            flex: 4,
            child: _Stat(label: 'SETS', value: '${view.setCount}', end: true),
          ),
        ],
      ),
    );
  }
}

/// One of the three columns: one-line label, big numeral, optional note.
class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    this.note,
    this.count,
    this.end = false,
  });
  final String label;
  final String value;

  /// Set on the total weight: [value] counts up to it.
  final int? count;
  final String? note;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final align = end ? Alignment.centerRight : Alignment.centerLeft;
    return Column(
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: align,
          child: Text(label, style: LitType.cap(11, _Tone.muted), maxLines: 1),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: align,
          child: count == null
              ? Text(value, style: LitType.display(38, _Tone.text), maxLines: 1)
              : CountUp(
                  value: count!,
                  style: LitType.display(38, _Tone.text),
                  maxLines: 1,
                ),
        ),
        if (note != null)
          Text(
            note!,
            style: LitType.body(12, _Tone.muted),
            textAlign: end ? TextAlign.right : TextAlign.left,
          ),
      ],
    );
  }
}

class _EmphasisCard extends StatelessWidget {
  const _EmphasisCard({required this.view, required this.colour});
  final SessionSummaryView view;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final real = [
      for (final s in view.shares)
        if (!s.isOther) s,
    ];
    final top = real.isEmpty ? 0 : real.first.pct;
    final fills = <String, Color>{};
    for (final s in real) {
      fills[s.muscleId] = colour.withValues(alpha: _shareAlpha(s.pct, top));
    }
    for (final id in view.otherMuscleIds) {
      fills.putIfAbsent(id, () => colour.withValues(alpha: 0.35));
    }
    final heading = real.isEmpty
        ? 'NOTHING LOGGED'
        : real.take(2).map((s) => s.name).join(' & ').toUpperCase();
    final rows = view.shares;
    return _Card(
      semantics:
          'Emphasis, $heading. ${rows.isEmpty ? 'No sets logged.' : rows.map((s) => '${s.name} ${s.pct} percent').join(', ')}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('EMPHASIS', style: LitType.cap(11, _Tone.muted)),
          const SizedBox(height: 6),
          Text(heading, style: LitType.display(30, _Tone.text)),
          const SizedBox(height: 12),
          Center(
            child: LightUp(
              fills: fills,
              unlit: _Tone.unlit,
              builder: (lit) => BodyMap(
                fills: lit,
                unlit: _Tone.unlit,
                outline: _Tone.line,
                width: 250,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Center(
                  child: Text('FRONT', style: LitType.cap(10, _Tone.muted)),
                ),
              ),
              Expanded(
                child: Center(
                  child: Text('BACK', style: LitType.cap(10, _Tone.muted)),
                ),
              ),
            ],
          ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'MUSCLE BREAKDOWN · SHARE OF HARD SETS',
              style: LitType.cap(11, _Tone.muted),
            ),
            const SizedBox(height: 8),
            for (final (i, s) in rows.indexed) ...[
              StackIn(
                id: 'share$i',
                delay: Duration(milliseconds: 60 * i),
                child: _ShareRow(
                  share: s,
                  track: Ledger.trackUnder(colour),
                  colour: s.isOther
                      ? _Tone.other
                      : colour.withValues(alpha: _shareAlpha(s.pct, top)),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({
    required this.share,
    required this.colour,
    required this.track,
  });
  final SummaryShare share;
  final Color colour;
  final Color track;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              share.name,
              style: LitType.body(16, _Tone.text, FontWeight.w500),
            ),
          ),
          Text(
            '${share.pct}%',
            style: LitType.body(16, _Tone.muted, FontWeight.w500),
          ),
        ],
      ),
      const SizedBox(height: 4),
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: (share.pct / 100).clamp(0.0, 1.0),
          minHeight: 5,
          backgroundColor: track,
          valueColor: AlwaysStoppedAnimation(colour),
        ),
      ),
    ],
  );
}

/// Label + sub-line left, accent numeral right.
class _InsightRow extends StatelessWidget {
  const _InsightRow({
    required this.label,
    required this.accent,
    required this.lines,
    this.numeral,
    this.icon,
    this.lineColour = _Tone.muted,
  });
  final Color lineColour;
  final LaneIconData? icon;
  final String label;
  final Color accent;
  final List<String> lines;
  final String? numeral;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon case final icon?) ...[
                  LaneIcon(icon, size: 14, color: accent),
                  const SizedBox(width: 5),
                ],
                Flexible(child: Text(label, style: LitType.cap(12, accent))),
              ],
            ),
            const SizedBox(height: 4),
            for (final l in lines) Text(l, style: LitType.body(13, lineColour)),
          ],
        ),
      ),
      if (numeral != null) ...[
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 110),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(numeral!, style: LitType.display(44, accent)),
          ),
        ),
      ],
    ],
  );
}

class _RestCard extends StatelessWidget {
  const _RestCard({required this.rest});
  final SummaryRest? rest;

  @override
  Widget build(BuildContext context) {
    final r = rest;
    if (r == null) {
      return const _Card(
        semantics: 'Average rest. Still building, needs 3 timed rests.',
        child: _InsightRow(
          label: 'AVERAGE REST',
          icon: LaneIcons.clock,
          accent: _Tone.rest,
          lines: ['Still building — needs 3 timed rests'],
        ),
      );
    }
    return _Card(
      semantics:
          'Average rest ${clock(r.avgS)}, ${r.count} rests, rest timer as run.',
      child: _InsightRow(
        label: 'AVERAGE REST',
        icon: LaneIcons.clock,
        accent: _Tone.rest,
        lines: ['${r.count} rests · rest timer as run'],
        numeral: clock(r.avgS),
      ),
    );
  }
}

class _PbCard extends StatelessWidget {
  const _PbCard({required this.pbs, this.more = false});
  final List<PbView> pbs;

  /// These come after the one the moment card shows.
  final bool more;

  @override
  Widget build(BuildContext context) {
    if (pbs.isEmpty) {
      return const _Card(
        semantics: 'Personal bests. No new bests.',
        child: _InsightRow(
          label: 'PERSONAL BESTS',
          accent: _Tone.muted,
          lines: ['No new bests'],
        ),
      );
    }
    final lines = [
      for (final pb in pbs) ...[
        '${pb.exercise} · ${setText(pb.reps, pb.loadG, pb.unit)}',
        pb.wasReps == null
            ? 'first time'
            : 'was ${setText(pb.wasReps, pb.wasLoadG, pb.unit)}',
      ],
    ];
    return _Card(
      semantics:
          '${more ? 'More' : 'Personal'} bests, ${pbs.length}. '
          '${lines.join('. ')}',
      color: Ledger.glintLime,
      child: _InsightRow(
        label: more ? 'MORE BESTS' : 'PERSONAL BESTS',
        icon: LaneIcons.star,
        accent: _Tone.text,
        lineColour: _Tone.text,
        lines: lines,
        numeral: '${pbs.length}',
      ),
    );
  }
}

class _TopSetCard extends StatelessWidget {
  const _TopSetCard({
    required this.topSet,
    required this.liftName,
    required this.missing,
  });
  final SummaryTopSet? topSet;
  final String? liftName;
  final SummaryTopSetMissing? missing;

  @override
  Widget build(BuildContext context) {
    final t = topSet;
    if (t == null) {
      final lift = liftName ?? 'this lift';
      // A null reason breaks the view-model contract; say nothing untrue.
      final line = switch (missing) {
        null => 'Not enough data to compare yet',
        SummaryTopSetMissing.noLoadedSets => 'No loaded sets this session',
        SummaryTopSetMissing.noE1rm =>
          '$lift: sets too high-rep to estimate a max',
        SummaryTopSetMissing.noHistory => 'No earlier sets of $lift in 90 days',
        SummaryTopSetMissing.noEarlierE1rm =>
          '$lift: no earlier sets with a max to compare',
      };
      return _Card(
        semantics: 'Top set versus usual. $line',
        child: _InsightRow(
          label: 'TOP SET VS USUAL',
          accent: _Tone.muted,
          lines: [line],
        ),
      );
    }
    final pct = t.deltaPct.round();
    final signed = '${_signed(pct)}%';
    final ea = t.unit == LoadUnit.kgEach ? ' each hand' : '';
    final line =
        '${t.exerciseName} e1RM ${t.e1rmKg.toStringAsFixed(1)} kg$ea vs '
        '${t.usualKg.toStringAsFixed(1)} kg$ea (90-day best)';
    return _Card(
      semantics: 'Top set versus usual, $signed. $line',
      child: _InsightRow(
        label: 'TOP SET VS USUAL',
        icon: pct > 0
            ? LaneIcons.trendUp
            : pct < 0
            ? LaneIcons.trendDown
            : LaneIcons.minus,
        accent: pct > 0 ? _Tone.topSet : _Tone.muted,
        lines: [line],
        numeral: signed,
      ),
    );
  }
}

class _TrendsCard extends StatelessWidget {
  const _TrendsCard({required this.view});
  final SessionSummaryView view;

  @override
  Widget build(BuildContext context) {
    final t = view.trend;
    final label = view.type?.label ?? 'session';
    if (t == null) {
      final msg = switch (view.trendMissing) {
        null => 'Not enough data for trends yet',
        SummaryTrendMissing.untyped => 'Trends need a workout type',
        SummaryTrendMissing.noVolume =>
          'No load volume to compare yet (timed work)',
        SummaryTrendMissing.fewSessions =>
          'Rest and volume trends show after 3 earlier $label sessions '
              '(you have ${view.earlierSameType}).',
      };
      return _Card(
        dashed: true,
        semantics: 'Trends, still building. $msg',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TRENDS · STILL BUILDING',
              style: LitType.cap(12, _Tone.muted),
            ),
            const SizedBox(height: 6),
            Text(msg, style: LitType.body(15, _Tone.text)),
          ],
        ),
      );
    }
    final vol = 'Volume ${_signed(t.volumeDeltaPct.round())}%';
    final rd = t.restDeltaS;
    final rest = rd == null ? null : 'Rest ${_signed(rd)}s';
    final line = [vol, ?rest].join(' · ');
    return _Card(
      semantics: 'Trends. $line versus the last 3 $label sessions.',
      child: _InsightRow(
        label: 'TRENDS',
        accent: _Tone.text,
        lines: [line, 'vs last 3 $label sessions'],
      ),
    );
  }
}

class _WeekChips extends StatelessWidget {
  const _WeekChips({required this.weekTypes});
  final Set<WorkoutType> weekTypes;

  @override
  Widget build(BuildContext context) {
    final n = weekTypes.length;
    return Semantics(
      container: true,
      label: 'This week: $n of 5 types trained',
      excludeSemantics: true,
      child: Row(
        children: [
          for (final t in WorkoutType.values) ...[
            if (t != WorkoutType.values.first) const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: weekTypes.contains(t)
                    ? BoxDecoration(
                        color: t.colour,
                        borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                      )
                    : null,
                foregroundDecoration: weekTypes.contains(t)
                    ? null
                    : const _DashedBox(
                        radius: SupremeShapes.rSm,
                        colour: _Tone.line,
                      ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    t.label,
                    style: LitType.body(
                      13,
                      weekTypes.contains(t) ? t.onColour : _Tone.muted,
                      FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DashedBox extends Decoration {
  const _DashedBox({required this.radius, required this.colour});
  final double radius;
  final Color colour;
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _DashedPainter(radius, colour);
}

class _DashedPainter extends BoxPainter {
  _DashedPainter(this.radius, this.colour);
  final double radius;
  final Color colour;
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration cfg) {
    final rect = (offset & cfg.size!).deflate(1);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final paint = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }
}
