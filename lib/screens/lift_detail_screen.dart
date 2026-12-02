import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../widgets/lit_widgets.dart';
import 'progress_model.dart';

/// F5: one lift in full: KPI tiles, the e1RM trend, the rep-max ladder, every
/// session, and the sets that were left out (with the confirm action). A
/// pure widget over [LiftDetailView].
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
    return Scaffold(
      backgroundColor: Lit.ground,
      body: SafeArea(
        child: ListView(
          key: const Key('lift.page'),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('lift.back'),
                onPressed:
                    widget.onBack ?? () => Navigator.of(context).maybePop(),
                style: TextButton.styleFrom(
                  foregroundColor: Lit.ink,
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.chevron_left),
                label: Text('PROGRESS', style: LitType.cap(13, Lit.ink)),
              ),
            ),
            Text(
              card.name.toUpperCase(),
              style: LitType.display(40),
              semanticsLabel: card.name,
            ),
            if (card.gymName != null)
              Text(card.gymName!, style: LitType.body(13, Lit.inkSecondary)),
            const SizedBox(height: 10),
            _tiles([
              Expanded(
                child: _Kpi(
                  key: const Key('lift.kpi.e1rm'),
                  label: 'BEST E1RM',
                  value: v.bestKg == null
                      ? '—'
                      : '${kgText(v.bestKg!)}$_unitSuffix',
                  sub: v.bestKg == null
                      ? 'nothing counted yet'
                      : card.ratio != null
                      ? '${card.ratio!.toStringAsFixed(2)} × bodyweight'
                      : v.rough
                      ? 'rough estimate'
                      : '',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Kpi(
                  key: const Key('lift.kpi.bestset'),
                  label: 'BEST SET',
                  value: v.bestSet == null ? '—' : v.bestSet!.toUpperCase(),
                  sub: v.bestSetDate ?? '',
                ),
              ),
            ]),
            const SizedBox(height: 10),
            _tiles([
              Expanded(
                child: _Kpi(
                  key: const Key('lift.kpi.change'),
                  label: '90 DAYS',
                  value: change == null
                      ? '—'
                      : '${change >= 0 ? '+' : '−'}'
                            '${(change.abs() * 100).toStringAsFixed(1)}%',
                  sub: change == null ? 'needs 2 sessions' : 'e1RM change',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Kpi(
                  key: const Key('lift.kpi.volume'),
                  label: 'WEEKLY VOLUME',
                  value: v.weekVolumeKg == 0 && v.avg4WeekKg == 0
                      ? '—'
                      : '${_thousands(v.weekVolumeKg)} KG',
                  sub: v.avg4WeekKg == 0
                      ? 'this week'
                      : '4-wk avg ${_thousands(v.avg4WeekKg)}',
                ),
              ),
            ]),
            const SizedBox(height: 10),
            _chartCard(),
            const SizedBox(height: 10),
            _repMaxes(),
            const SizedBox(height: 10),
            _sessions(),
            if (card.ignored.isNotEmpty) ...[
              const SizedBox(height: 10),
              _leftOut(),
            ],
          ],
        ),
      ),
    );
  }

  /// Two tiles side by side at the same height.
  Widget _tiles(List<Widget> children) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _card({Key? key, required Widget child}) => Container(
    key: key,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Lit.ink, width: 1.5),
    ),
    child: child,
  );

  Widget _chartCard() {
    final pts = _visible;
    final sel = (_picked != null && _picked! < pts.length)
        ? _picked!
        : pts.length - 1;
    return _card(
      key: const Key('lift.chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('E1RM TREND', style: LitType.cap(12, Lit.ink)),
                  ),
                ),
              ),
              for (final (r, label, key) in const [
                (_Range.m1, '1M', 'lift.range.1m'),
                (_Range.m3, '3M', 'lift.range.3m'),
                (_Range.all, 'ALL', 'lift.range.all'),
              ]) ...[
                const SizedBox(width: 4),
                _RangeChip(
                  key: Key(key),
                  label: label,
                  on: _range == r,
                  onTap: () => setState(() {
                    _range = r;
                    _picked = null;
                  }),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (pts.length < 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                pts.isEmpty
                    ? 'No counted session in this range.'
                    : 'One session so far: ${kgText(pts.first.kg)} kg '
                          'e1RM on ${pts.first.date}. A trend needs two.',
                key: const Key('lift.chart.empty'),
                style: LitType.body(14, Lit.inkSecondary),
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
                    child: CustomPaint(
                      key: const Key('lift.chart.paint'),
                      painter: TrendPainter(pts, sel),
                    ),
                  ),
                ),
              ),
            ),
          if (pts.length >= 2)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${kgText(pts[sel].kg)} kg e1RM · ${pts[sel].date} · '
                '${pts[sel].set}',
                key: const Key('lift.chart.picked'),
                style: LitType.body(13, Lit.inkSecondary, FontWeight.w700),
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

  Widget _repMaxes() => _card(
    key: const Key('lift.repmaxes'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'REP MAXES (BEST WEIGHT AT N REPS)',
          style: LitType.cap(12, Lit.ink),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            // Cells never narrower than 60 dp, so a 7-rung ladder wraps to a
            // second row on a narrow screen or at large text.
            final perRow = (box.maxWidth / 60).floor().clamp(1, 7);
            final cell = box.maxWidth / perRow;
            return Wrap(
              runSpacing: 8,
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
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          children: [
                            Text(
                              '${n}RM',
                              style: LitType.cap(11, Lit.inkSecondary),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                kg == null ? '—' : kgText(kg),
                                style: LitType.display(28, Lit.ink),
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
    return _card(
      key: const Key('lift.sessions'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('EVERY SESSION', style: LitType.cap(12, Lit.ink)),
          const SizedBox(height: 4),
          if (rows.isEmpty) const Text('No sessions yet.'),
          for (final s in shown)
            Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Lit.hair)),
              ),
              child: Semantics(
                label:
                    '${s.semantic}'
                    '${s.leftOut == 0 ? '' : ', ${s.leftOut} left out of the stats'}',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${s.date} · ${s.gymName}',
                      style: LitType.body(
                        13,
                        Lit.inkSecondary,
                        FontWeight.w700,
                      ),
                    ),
                    Text(
                      s.line,
                      style: LitType.body(15, Lit.ink, FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ),
          if (rows.length > shown.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('lift.more'),
                onPressed: () => setState(() => _shown += _pageSize),
                style: TextButton.styleFrom(
                  foregroundColor: Lit.ink,
                  minimumSize: const Size(48, 48),
                ),
                child: Text(
                  'Show ${rows.length - shown.length > _pageSize ? _pageSize : rows.length - shown.length} more',
                  style: LitType.body(14, Lit.ink, FontWeight.w800),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _leftOut() {
    final sets = v.card.ignored;
    const cap = 30;
    return _card(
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
                        style: LitType.body(14, Lit.ink, FontWeight.w800),
                      ),
                    ),
                    Icon(_leftOpen ? Icons.expand_less : Icons.expand_more),
                  ],
                ),
              ),
            ),
          ),
          if (_leftOpen) ...[
            Text(
              'Sets in the last 90 days that do not count, and why.',
              style: LitType.body(12, Lit.inkSecondary),
            ),
            for (final s in sets.take(cap))
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Lit.hair)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${s.what} · ${s.when}',
                            style: LitType.body(14, Lit.ink, FontWeight.w700),
                          ),
                          Text(
                            s.reason,
                            style: LitType.body(12, Lit.inkSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (s.canConfirm)
                      TextButton(
                        key: Key('lift.confirm.${s.setId}'),
                        onPressed: () => widget.onConfirm(s),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(
                          'It is right',
                          style: LitType.body(13, Lit.ink, FontWeight.w800),
                        ),
                      ),
                  ],
                ),
              ),
            if (sets.length > cap)
              Text(
                'and ${sets.length - cap} older sets',
                style: LitType.body(14, Lit.inkSecondary),
              ),
          ],
        ],
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    super.key,
    required this.label,
    required this.value,
    required this.sub,
  });
  final String label;
  final String value;
  final String sub;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$label: $value${sub.isEmpty ? '' : ', $sub'}',
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Lit.ink, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: LitType.cap(11, Lit.ink)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: LitType.display(32, Lit.ink)),
          ),
          Text(
            sub.isEmpty ? ' ' : sub,
            style: LitType.body(12, Lit.inkSecondary),
          ),
        ],
      ),
    ),
  );
}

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
      customBorder: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        alignment: Alignment.center,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: ShapeDecoration(
            color: on ? Lit.ink : Colors.transparent,
            shape: StadiumBorder(side: BorderSide(color: Lit.ink, width: 1.5)),
          ),
          child: Text(
            label,
            style: LitType.body(
              13,
              on ? Colors.white : Lit.ink,
              FontWeight.w800,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The e1RM line: time on x, kg on y, a dot on the selected point (the
/// latest by default) with its label above.
/// The e1RM trend: one dot per plotted session, joined by a line.
@visibleForTesting
class TrendPainter extends CustomPainter {
  TrendPainter(this.pts, this.sel);
  final List<LiftPoint> pts;
  final int sel;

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
    double y(double kg) =>
        top + (size.height - top - bottom) * (1 - (kg - lo) / (hi - lo));
    final axis = Paint()
      ..color = Lit.hair
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 2),
      Offset(size.width, size.height - 2),
      axis,
    );
    final line = Paint()
      ..color = Lit.push
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final path = Path()..moveTo(x[0], y(pts[0].kg));
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(x[i], y(pts[i].kg));
    }
    canvas.drawPath(path, line);
    final dot = Paint()..color = Lit.push;
    for (var i = 0; i < pts.length; i++) {
      canvas.drawCircle(Offset(x[i], y(pts[i].kg)), 4, dot);
    }
    final latest = Offset(x.last, y(pts.last.kg));
    canvas.drawCircle(latest, 5, Paint()..color = Lit.ink);
    if (sel != pts.length - 1) {
      canvas.drawCircle(
        Offset(x[sel], y(pts[sel].kg)),
        7,
        Paint()..color = Lit.ink,
      );
      canvas.drawCircle(
        Offset(x[sel], y(pts[sel].kg)),
        3,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(TrendPainter o) => o.pts != pts || o.sel != sel;
}
