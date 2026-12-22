import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../widgets/ledger/ledger_widgets.dart';
import 'progress_model.dart';
import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';

/// F5: one lift in full, in Ledger: the best e1RM as the hero, stat blocks,
/// the e1RM trend, the rep-max ladder, every session, and the sets that were
/// left out (with the confirm action). A pure widget over [LiftDetailView].
class LiftDetailScreen extends StatefulWidget {
  const LiftDetailScreen({
    super.key,
    required this.view,
    required this.onConfirm,
    this.onBack,
  });
  final LiftDetailView view;

  /// "It is right" on a typo-flagged set.
  final void Function(IgnoredSet set) onConfirm;
  final VoidCallback? onBack;

  @override
  State<LiftDetailScreen> createState() => _LiftDetailScreenState();
}

enum _Range { m1, m3, all }

class _LiftDetailScreenState extends State<LiftDetailScreen> {
  _Range _range = _Range.m3;
  int? _picked; // index into the visible points
  int _shown = 8;
  bool _leftOpen = false;

  static const int _pageSize = 10;

  LiftDetailView get v => widget.view;

  List<LiftPoint> get _visible {
    final days = switch (_range) {
      _Range.m1 => 30,
      _Range.m3 => 90,
      _Range.all => null,
    };
    if (days == null) return v.points;
    final from = v.nowMs - days * 86400000;
    return [
      for (final p in v.points)
        if (p.ms >= from) p,
    ];
  }

  static String _thousands(num n) {
    final s = n.round().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  String get _unitSuffix => v.unit.isEmpty ? '' : ' ${v.unit}';

  @override
  Widget build(BuildContext context) {
    final card = v.card;
    final change = v.changePct;
    final side = ledgerSide(context);
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        child: ListView(
          key: const Key('lift.page'),
          padding: EdgeInsets.fromLTRB(side, 8, side, 28),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('lift.back'),
                onPressed:
                    widget.onBack ?? () => Navigator.of(context).maybePop(),
                style: TextButton.styleFrom(
                  foregroundColor: Ledger.text2,
                  minimumSize: const Size(48, 48),
                ),
                icon: const LaneIcon(
                  LaneIcons.chevronLeft,
                  color: Ledger.text2,
                ),
                label: Text('PROGRESS', style: LedgerType.kicker(Ledger.text2)),
              ),
            ),
            Text(
              card.name.toUpperCase(),
              style: LedgerType.title(),
              semanticsLabel: card.name,
            ),
            if (card.gymName != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  card.gymName!,
                  style: LedgerType.caption(Ledger.text3),
                ),
              ),
            const SizedBox(height: 16),
            _hero(),
            _tiles([
              _Kpi(
                key: const Key('lift.kpi.bestset'),
                label: 'BEST SET',
                value: v.bestSet == null ? '—' : v.bestSet!.toUpperCase(),
                sub: v.bestSetDate ?? '',
              ),
              _Kpi(
                key: const Key('lift.kpi.change'),
                label: '90 DAYS',
                value: change == null
                    ? '—'
                    : '${change >= 0 ? '+' : '−'}'
                          '${(change.abs() * 100).toStringAsFixed(1)}%',
                valueColour: change == null
                    ? Ledger.text
                    : change >= 0
                    ? Ledger.success
                    : Ledger.error,
                sub: change == null ? 'needs 2 sessions' : 'e1RM change',
              ),
            ]),
            const SizedBox(height: LedgerSpace.cardGap),
            _Kpi(
              key: const Key('lift.kpi.volume'),
              label: 'WEEKLY VOLUME',
              value: v.weekVolumeKg == 0
                  ? '—'
                  : '${_thousands(v.weekVolumeKg)} KG',
              semanticValue: v.weekVolumeKg == 0 ? 'no volume' : null,
              sub: v.avg4WeekKg == 0
                  ? 'this week'
                  : '4-wk avg ${_thousands(v.avg4WeekKg)}\u00A0kg',
            ),
            const SizedBox(height: LedgerSpace.cardGap),
            _chartCard(),
            _repMaxes(),
            _sessions(),
            if (card.ignored.isNotEmpty) _leftOut(),
          ],
        ),
      ),
    );
  }

  /// The screen's one hero: the best e1RM.
  Widget _hero() {
    final card = v.card;
    final value = v.bestKg == null ? '—' : '${kgText(v.bestKg!)}$_unitSuffix';
    final sub = v.bestKg == null
        ? 'nothing counted yet'
        : [
            if (v.rough) 'rough',
            if (card.ratio != null)
              '${card.ratio!.toStringAsFixed(2)} × bodyweight',
          ].join(' · ');
    return Semantics(
      container: true,
      label: 'BEST E1RM: $value${sub.isEmpty ? '' : ', $sub'}',
      excludeSemantics: true,
      child: SupremeHeroCard(
        key: const Key('lift.kpi.e1rm'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LedgerKicker('BEST E1RM', color: Ledger.text3),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: LedgerType.displayL(Ledger.text)),
            ),
            if (sub.isNotEmpty)
              Text(sub, style: LedgerType.caption(Ledger.text3)),
          ],
        ),
      ),
    );
  }

  /// Two stat blocks side by side at the same height.
  Widget _tiles(List<Widget> children) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const SizedBox(width: LedgerSpace.cardGap),
        Expanded(child: children[i]),
      ],
    ],
  );

  Widget _chartCard() {
    final pts = _visible;
    final sel = (_picked != null && _picked! < pts.length)
        ? _picked!
        : pts.length - 1;
    return LedgerCard(
      key: const Key('lift.chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LedgerKicker('E1RM TREND'),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Ledger.card2,
              borderRadius: BorderRadius.circular(SupremeShapes.rPill),
            ),
            child: Row(
              children: [
                for (final (r, label, key) in const [
                  (_Range.m1, '1M', 'lift.range.1m'),
                  (_Range.m3, '3M', 'lift.range.3m'),
                  (_Range.all, 'ALL', 'lift.range.all'),
                ])
                  Expanded(
                    child: _RangeChip(
                      key: Key(key),
                      label: label,
                      on: _range == r,
                      onTap: () => setState(() {
                        _range = r;
                        _picked = null;
                      }),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (pts.length < 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                pts.isEmpty
                    ? 'No counted session in this range.'
                    : 'One session so far: ${kgText(pts.first.kg)} kg '
                          'e1RM on ${pts.first.date}. A trend needs two.',
                key: const Key('lift.chart.empty'),
                style: LedgerType.bodyText(Ledger.text2),
              ),
            )
          else
            Semantics(
              label:
                  'e1RM trend over ${pts.length} sessions, from '
                  '${kgText(pts.first.kg)} to ${kgText(pts.last.kg)} '
                  'kilograms. Selected ${pts[sel].date}, '
                  '${kgText(pts[sel].kg)} kilograms.',
              container: true,
              excludeSemantics: true,
              child: LayoutBuilder(
                builder: (context, box) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => setState(
                    () => _picked = _nearest(pts, d.localPosition.dx, box),
                  ),
                  child: SizedBox(
                    height: 150,
                    width: double.infinity,
                    child: LedgerRise(
                      count: 1,
                      builder: (context, p) => CustomPaint(
                        key: const Key('lift.chart.paint'),
                        painter: TrendPainter(pts, sel, rise: p(0)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (pts.length >= 2)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${kgText(pts[sel].kg)} kg e1RM · ${pts[sel].date} · '
                '${pts[sel].set}',
                key: const Key('lift.chart.picked'),
                style: LedgerType.caption(Ledger.text2)
                    .copyWith(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }

  static int _nearest(List<LiftPoint> pts, double x, BoxConstraints box) {
    final xs = TrendPainter.xs(pts, box.maxWidth);
    var best = 0;
    for (var i = 1; i < xs.length; i++) {
      if ((xs[i] - x).abs() < (xs[best] - x).abs()) best = i;
    }
    return best;
  }

  Widget _repMaxes() => LedgerCard(
    key: const Key('lift.repmaxes'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LedgerKicker('REP MAXES (BEST WEIGHT AT N REPS)'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            // Cells never narrower than 60 dp, so a 7-rung ladder wraps to a
            // second row on a narrow screen or at large text.
            final perRow = (box.maxWidth / 60).floor().clamp(1, 7);
            final cell = box.maxWidth / perRow;
            return Wrap(
              runSpacing: 12,
              children: [
                for (final (n, kg) in v.repMaxes)
                  SizedBox(
                    width: cell,
                    child: Semantics(
                      label: kg == null
                          ? '$n rep max: none yet'
                          : '$n rep max: ${kgText(kg)} kilograms',
                      excludeSemantics: true,
                      child: Padding(
                        // Wide figures need the gap: "77.577.5" reads as one.
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Column(
                          children: [
                            Text(
                              '${n}RM',
                              style: LedgerType.caption(Ledger.text3),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                kg == null ? '—' : kgText(kg),
                                style: LedgerType.displayS(
                                  kg == null ? Ledger.text3 : Ledger.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _sessions() {
    final rows = v.sessions;
    final shown = rows.take(_shown).toList();
    return LedgerCard(
      key: const Key('lift.sessions'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LedgerKicker('EVERY SESSION'),
          const SizedBox(height: 4),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No reps logged for this lift yet.',
                style: LedgerType.bodyText(Ledger.text2),
              ),
            ),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const LedgerDivider(),
            Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.centerLeft,
              child: Semantics(
                label:
                    shown[i].semantic +
                    (shown[i].leftOut == 0
                        ? ''
                        : ', ${shown[i].leftOut} left out of the stats'),
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${shown[i].date} · ${shown[i].gymName}',
                      style: LedgerType.bodyText().copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      shown[i].line,
                      style: LedgerType.caption(Ledger.text2),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (rows.length > shown.length) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: LedgerButton(
                key: const Key('lift.more'),
                label:
                    'Show ${rows.length - shown.length > _pageSize ? _pageSize : rows.length - shown.length} more',
                onTap: () => setState(() => _shown += _pageSize),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _leftOut() {
    final sets = v.card.ignored;
    const cap = 30;
    return LedgerCard(
      key: const Key('lift.leftout'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            expanded: _leftOpen,
            label:
                '${sets.length} ${sets.length == 1 ? 'set' : 'sets'} left out '
                'of the stats',
            excludeSemantics: true,
            onTap: () => setState(() => _leftOpen = !_leftOpen),
            child: InkWell(
              key: const Key('lift.leftout.toggle'),
              onTap: () => setState(() => _leftOpen = !_leftOpen),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${sets.length} ${sets.length == 1 ? 'set' : 'sets'} '
                        'left out of the stats · review',
                        style: LedgerType.bodyL(),
                      ),
                    ),
                    LaneIcon(
                      _leftOpen ? LaneIcons.chevronUp : LaneIcons.chevronDown,
                      color: Ledger.text2,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_leftOpen) ...[
            const SizedBox(height: 4),
            Text(
              'Sets in the last 90 days that do not count, and why.',
              style: LedgerType.caption(Ledger.text2),
            ),
            for (final s in sets.take(cap)) ...[
              const SizedBox(height: 8),
              const LedgerDivider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${s.what} · ${s.when}',
                            style: LedgerType.bodyText().copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            s.reason,
                            style: LedgerType.caption(Ledger.text2),
                          ),
                        ],
                      ),
                    ),
                    if (s.canConfirm) ...[
                      const SizedBox(width: 8),
                      LedgerButton(
                        key: Key('lift.confirm.${s.setId}'),
                        label: 'It is right',
                        onTap: () => widget.onConfirm(s),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (sets.length > cap)
              Text(
                'and ${sets.length - cap} older sets',
                style: LedgerType.bodyText(Ledger.text2),
              ),
          ],
        ],
      ),
    );
  }
}

/// A stat block: kicker, a display numeral that shrinks to fit, one caption.
class _Kpi extends StatelessWidget {
  const _Kpi({
    super.key,
    required this.label,
    required this.value,
    required this.sub,
    this.valueColour = Ledger.text,
    this.semanticValue,
  });
  final String label;
  final String value;
  final String? semanticValue;
  final String sub;
  final Color valueColour;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label: ${semanticValue ?? value}${sub.isEmpty ? '' : ', $sub'}',
    excludeSemantics: true,
    child: LedgerCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LedgerKicker(label),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: LedgerType.displayM(valueColour)),
          ),
          Text(
            sub.isEmpty ? ' ' : sub,
            style: LedgerType.caption(Ledger.text2),
          ),
        ],
      ),
    ),
  );
}

/// One segment of the range control: 48 px tall touch target.
class _RangeChip extends StatelessWidget {
  const _RangeChip({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: label == 'ALL' ? 'All time' : label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SupremeShapes.rPill),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? Ledger.text : Colors.transparent,
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
        child: Text(
          label,
          style: LedgerType.bodyL(on ? Ledger.bg : Ledger.text2),
        ),
      ),
    ),
  );
}

/// The e1RM line: time on x, kg on y, a dot on the selected point (the
/// latest by default). One dot per plotted session, joined by a line whose
/// is neutral (shape, not a verdict). [rise] lifts it from
/// the baseline on load.
@visibleForTesting
class TrendPainter extends CustomPainter {
  TrendPainter(this.pts, this.sel, {this.rise = 1});
  final List<LiftPoint> pts;
  final int sel;

  /// 0 = flat on the baseline, 1 = final.
  final double rise;

  /// Sessions drawn (one dot each).
  int get pointCount => pts.length;

  static const double _padX = 10;

  /// X of each point (by date) inside [width].
  static List<double> xs(List<LiftPoint> pts, double width) {
    final t0 = pts.first.ms, t1 = pts.last.ms;
    final span = (t1 - t0) == 0 ? 1 : (t1 - t0);
    return [
      for (final p in pts) _padX + (width - 2 * _padX) * ((p.ms - t0) / span),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final x = xs(pts, size.width);
    var lo = pts.first.kg, hi = pts.first.kg;
    for (final p in pts) {
      if (p.kg < lo) lo = p.kg;
      if (p.kg > hi) hi = p.kg;
    }
    final pad = (hi - lo) == 0 ? 1.0 : (hi - lo) * 0.15;
    lo -= pad;
    hi += pad;
    const top = 22.0, bottom = 8.0;
    final baseY = size.height - bottom;
    double y(double kg) {
      final target =
          top + (size.height - top - bottom) * (1 - (kg - lo) / (hi - lo));
      return baseY + (target - baseY) * rise;
    }

    const colour = Ledger.text2;
    canvas.drawLine(
      Offset(0, size.height - 2),
      Offset(size.width, size.height - 2),
      Paint()
        ..color = Ledger.divider
        ..strokeWidth = 1,
    );
    final line = Paint()
      ..color = colour
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final path = Path()..moveTo(x[0], y(pts[0].kg));
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(x[i], y(pts[i].kg));
    }
    canvas.drawPath(path, line);
    final dot = Paint()..color = colour;
    for (var i = 0; i < pts.length; i++) {
      canvas.drawCircle(Offset(x[i], y(pts[i].kg)), 3.5, dot);
    }
    final latest = Offset(x.last, y(pts.last.kg));
    canvas.drawCircle(latest, 6, Paint()..color = Ledger.text);
    if (sel != pts.length - 1) {
      canvas.drawCircle(
        Offset(x[sel], y(pts[sel].kg)),
        7,
        Paint()..color = Ledger.text,
      );
      canvas.drawCircle(
        Offset(x[sel], y(pts[sel].kg)),
        3,
        Paint()..color = Ledger.card,
      );
    }
  }

  @override
  bool shouldRepaint(TrendPainter o) =>
      o.pts != pts || o.sel != sel || o.rise != rise;
}
