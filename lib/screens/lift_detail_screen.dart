import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../widgets/exercise_demo/exercise_demo_lazy.dart';
import '../widgets/exercise_demo/exercise_demo_painter.dart';
import '../widgets/exercise_demo/exercise_demo_repository.dart';
import '../widgets/exercise_demo/exercise_form_sheet.dart';
import '../widgets/ledger/ledger_widgets.dart';
import 'progress_model.dart';
import 'view_models.dart';
import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';

/// F5: one lift in full, in Ledger: the best e1RM and the next target in the
/// hero, the 90 days and this week, the e1RM trend with its scale, the working
/// bests, and (folded) every session and the warm-ups. Sets left out of the
/// figures are reviewed on Progress. A pure widget over [LiftDetailView].
class LiftDetailScreen extends StatefulWidget {
  const LiftDetailScreen({
    super.key,
    required this.view,
    this.target,
    this.onBack,
    this.demo,
    this.demoRepository,
    this.demoAssetBundle,
  });
  final LiftDetailView view;

  /// Null = nothing to say (no last session, a timed lift).
  final LiftTarget? target;
  final VoidCallback? onBack;

  /// Optional exercise demo & coaching cue for the collapsible Form Guide card.
  final ExerciseDemoInfo? demo;
  final ExerciseDemoRepository? demoRepository;
  final AssetBundle? demoAssetBundle;

  @override
  State<LiftDetailScreen> createState() => _LiftDetailScreenState();
}

enum _Range { m1, m3, all }

class _LiftDetailScreenState extends State<LiftDetailScreen> {
  _Range _range = _Range.m3;
  int? _picked; // index into the visible points
  int _shown = 8;
  bool _demoOpen = false;
  bool _demoPlaying = true;
  bool _hasDemo = true;
  bool _sessionsOpen = false;
  bool _warmUpsOpen = false;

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

  WorkoutType? get _type => switch (groupOfMuscle(v.card.muscle)) {
    'Push' => WorkoutType.push,
    'Pull' => WorkoutType.pull,
    'Legs' => WorkoutType.legs,
    'Core' => WorkoutType.core,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final card = v.card;
    final type = _type;
    final side = ledgerSide(context);
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        child: ListView(
          key: const Key('lift.page'),
          padding: EdgeInsets.fromLTRB(side, 8, side, 28),
          children: [
            Row(
              children: [
                TextButton.icon(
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
                  label: Text(
                    'PROGRESS',
                    style: LedgerType.kicker(Ledger.text2),
                  ),
                ),
                const Spacer(),
                if (type != null) ...[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: type.colour,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    type.label,
                    key: const Key('lift.type'),
                    style: LedgerType.caption(Ledger.text2),
                  ),
                ],
              ],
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
            if (_reps case final reps?) _repsHero(reps) else _hero(),
            if (widget.demo case final demo?) _demoCard(demo),
            if (_reps case final reps?) ...[
              _repsChart(reps, total: false),
              _repsChart(reps, total: true),
            ] else ...[
              _statsCard(),
              _chartCard(),
              _bests(),
            ],
            _folded(),
          ],
        ),
      ),
    );
  }

  /// A lift logged in reps only, unless a set with added weight has counted.
  LiftReps? get _reps => v.bestKg == null ? v.card.reps : null;

  /// Reps only: the best set, and the most reps in one session.
  Widget _repsHero(LiftReps r) {
    String up(int now, int was) =>
        now > was && r.sessions.length > 1 ? ', up ${now - was}' : '';
    final lines = [
      '${r.top.date}${up(r.top.best, r.first.best)}'
          '${r.top.best > r.first.best ? ' since ${r.first.date}' : ''}',
      'Most in a session: ${repsText(r.most.total)} · ${r.most.date}'
          '${up(r.most.total, r.first.total)}',
    ];
    final value = repsText(r.top.best).toUpperCase();
    return SupremeHeroCard(
      key: const Key('lift.hero'),
      accent: supremeAccent(_type),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            key: const Key('lift.kpi.reps'),
            container: true,
            label: 'BEST SET: ${[value, ...lines].join(', ')}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LedgerKicker('BEST SET', color: Ledger.text2),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: LedgerType.displayL(Ledger.text)),
                ),
                for (final l in lines)
                  Text(l, style: LedgerType.caption(Ledger.text2)),
              ],
            ),
          ),
          if (widget.target != null) ...[
            const SizedBox(height: 12),
            Container(height: 1, color: Ledger.text.withValues(alpha: 0.12)),
            const SizedBox(height: 12),
            _next(widget.target!),
          ],
        ],
      ),
    );
  }

  /// Best set, or every rep of a session, over time.
  Widget _repsChart(LiftReps r, {required bool total}) {
    final from = switch (_range) {
      _Range.m1 => v.nowMs - 30 * 86400000,
      _Range.m3 => v.nowMs - 90 * 86400000,
      _Range.all => 0,
    };
    final pts = [
      for (final s in r.sessions)
        if (s.ms >= from)
          LiftPoint(
            ms: s.ms,
            date: s.date,
            kg: (total ? s.total : s.best).toDouble(),
            reps: s.best,
            loadKg: 0,
            set: s.line,
          ),
    ];
    final name = total ? 'total' : 'best';
    final scaler = MediaQuery.textScalerOf(context);
    return LedgerCard(
      key: Key('lift.reps.$name'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LedgerKicker(total ? 'ALL REPS IN A SESSION' : 'BEST SET, REPS'),
          if (!total) ...[const SizedBox(height: 10), _ranges()],
          const SizedBox(height: 12),
          if (pts.length < 2)
            Text(
              pts.isEmpty
                  ? 'No session in this range.'
                  : 'One session so far: ${repsText(pts.first.kg.round())} on '
                        '${pts.first.date}. A line needs two.',
              key: Key('lift.reps.$name.empty'),
              style: LedgerType.bodyText(Ledger.text2),
            )
          else ...[
            Semantics(
              label:
                  '${total ? 'All reps in a session' : 'Best set'} over '
                  '${pts.length} sessions, from ${pts.first.kg.round()} to '
                  '${repsText(pts.last.kg.round())}',
              container: true,
              excludeSemantics: true,
              child: SizedBox(
                height: 150,
                width: double.infinity,
                child: CustomPaint(
                  key: Key('lift.reps.$name.paint'),
                  painter: TrendPainter(
                    pts,
                    pts.length - 1,
                    colour: supremeAccent(_type),
                    scaler: scaler,
                    unit: '',
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(left: TrendPainter.gutterOf(scaler)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final p in [pts.first, pts.last])
                    Flexible(
                      child: Text(
                        p.date,
                        style: LedgerType.caption(Ledger.text2),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The screen's one hero: the best e1RM and what to lift next.
  Widget _hero() {
    final card = v.card;
    final value = v.bestKg == null ? '—' : '${kgText(v.bestKg!)}$_unitSuffix';
    final from = v.bestSet == null
        ? null
        : 'from ${v.bestSet} · ${v.bestSetDate}';
    final ratio = card.ratio == null
        ? null
        : '${card.ratio!.toStringAsFixed(2)} × bodyweight'
              '${card.bwKg == null ? '' : ' at ${kgText(card.bwKg!)} kg'}';
    final lines = [
      ?from,
      if (v.bestKg == null) 'No set has counted yet.',
      if (v.rough || ratio != null) [if (v.rough) 'rough', ?ratio].join(' · '),
      if (v.solidSet != null)
        '10 reps or fewer: ${v.solidSet} · ${v.solidSetDate}',
    ];
    return SupremeHeroCard(
      key: const Key('lift.hero'),
      accent: supremeAccent(_type),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            key: const Key('lift.kpi.e1rm'),
            container: true,
            label: 'BEST E1RM: ${[value, ...lines].join(', ')}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LedgerKicker('BEST E1RM', color: Ledger.text2),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: LedgerType.displayL(Ledger.text)),
                ),
                for (final l in lines)
                  Text(l, style: LedgerType.caption(Ledger.text2)),
              ],
            ),
          ),
          if (widget.target != null) ...[
            const SizedBox(height: 12),
            Container(height: 1, color: Ledger.text.withValues(alpha: 0.12)),
            const SizedBox(height: 12),
            _next(widget.target!),
          ],
        ],
      ),
    );
  }

  Widget _next(LiftTarget t) {
    final what = [?t.reps, ?t.load].join(' at ');
    return Semantics(
      key: const Key('lift.next'),
      container: true,
      label: [
        'Next target${t.gymName == null ? '' : ', ${t.gymName}'}',
        if (what.isNotEmpty) what,
        ?t.step?.substring(t.step!.startsWith(RegExp('[=+]')) ? 2 : 0),
        t.reason,
      ].join('. '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 2,
            alignment: WrapAlignment.spaceBetween,
            children: [
              LedgerKicker(
                'NEXT TARGET${t.gymName == null ? '' : ' · ${t.gymName!.toUpperCase()}'}',
                color: Ledger.text2,
              ),
              if (t.step != null)
                Text(
                  t.step!,
                  key: const Key('lift.next.step'),
                  style: LedgerType.bodyText().copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          if (what.isNotEmpty) ...[
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  if (t.reps != null)
                    Text(t.reps!, style: LedgerType.displayS()),
                  if (t.load != null) ...[
                    Text(' at ', style: LedgerType.bodyL(Ledger.text2)),
                    Text(t.load!, style: LedgerType.displayS()),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            t.reason,
            key: const Key('lift.next.reason'),
            style: LedgerType.bodyText(),
          ),
        ],
      ),
    );
  }

  /// Collapsible Form Guide card: quiet static thumbnail when collapsed (zero
  /// running animation tickers), expanding inline to the full 60 fps Ledger
  /// vector demo, live primary/secondary muscle chips, and coaching cue.
  Widget _demoCard(ExerciseDemoInfo demo) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return LedgerCard(
      key: const Key('lift.demo'),
      padding: const EdgeInsets.symmetric(
        horizontal: LedgerSpace.cardPad,
        vertical: 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            expanded: _demoOpen,
            label: _demoOpen
                ? 'Hide form guide for ${demo.name}'
                : 'Show form guide for ${demo.name}',
            excludeSemantics: true,
            onTap: () => setState(() => _demoOpen = !_demoOpen),
            child: InkWell(
              key: const Key('lift.demo.toggle'),
              onTap: () => setState(() => _demoOpen = !_demoOpen),
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(
                  children: [
                    if (!_demoOpen) ...[
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Ledger.divider),
                        ),
                        child: LazyExerciseDemoPlayer(
                          info: demo,
                          size: 52,
                          staticAtPeak: true,
                          showProgressBar: false,
                          backgroundColor: ExerciseDemoPalette.canvas,
                          borderRadius: 9,
                          repository: widget.demoRepository,
                          assetBundle: widget.demoAssetBundle,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const LedgerKicker('FORM GUIDE'),
                          const SizedBox(height: 2),
                          Text(
                            _demoOpen
                                ? 'Animated demo & target muscles'
                                : (demo.cue.isNotEmpty
                                      ? demo.cue
                                      : 'Watch form demo & target muscles'),
                            maxLines: _demoOpen ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: LedgerType.caption(Ledger.text2),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    LaneIcon(
                      _demoOpen ? LaneIcons.chevronUp : LaneIcons.chevronDown,
                      color: Ledger.text2,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_demoOpen) ...[
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final size = math.min(box.maxWidth, 240.0).clamp(140.0, 240.0);
                return Center(
                  child: LazyExerciseDemoPlayer(
                    info: demo,
                    size: size,
                    playing: _demoPlaying,
                    onAvailable: (ok) {
                      if (_hasDemo != ok) setState(() => _hasDemo = ok);
                    },
                    backgroundColor: ExerciseDemoPalette.canvas,
                    borderRadius: 14,
                    repository: widget.demoRepository,
                    assetBundle: widget.demoAssetBundle,
                  ),
                );
              },
            ),
            if (!reducedMotion && _hasDemo) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const Key('lift.demo.play'),
                    onPressed: () =>
                        setState(() => _demoPlaying = !_demoPlaying),
                    icon: LaneIcon(
                      _demoPlaying ? LaneIcons.pause : LaneIcons.play,
                      size: 16,
                      color: Ledger.text,
                    ),
                    label: Text(
                      _demoPlaying ? 'Pause' : 'Play',
                      style: LedgerType.caption(Ledger.text)
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Ledger.text,
                      backgroundColor: Ledger.card2,
                      minimumSize: const Size(0, 48),
                      side: BorderSide.none,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SupremeShapes.rPill,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (demo.primary.isNotEmpty || demo.secondary.isNotEmpty) ...[
              const SizedBox(height: 12),
              ExerciseMuscleChips(info: demo),
            ],
            if (demo.cue.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              const LedgerDivider(),
              const SizedBox(height: 10),
              Text(demo.cue, style: LedgerType.bodyText()),
            ],
          ],
        ],
      ),
    );
  }

  /// 90 days and this week, side by side; under each other when narrow.
  Widget _statsCard() {
    final change = v.changePct;
    final from = v.changeFromKg, to = v.changeToKg;
    String signed(double n, String text) => '${n >= 0 ? '+' : '−'}$text';
    final delta = from == null || to == null ? null : to - from;
    final ninety = _Kpi(
      key: const Key('lift.kpi.change'),
      label: '90-DAY E1RM',
      value: delta == null ? '—' : signed(delta, '${kgText(delta.abs())} kg'),
      valueColour: delta == null || delta == 0
          ? Ledger.text
          : delta > 0
          ? Ledger.success
          : Ledger.error,
      sub: change == null || delta == null
          ? 'needs 2 sessions'
          : '${signed(change, (change.abs() * 100).toStringAsFixed(1))}%, '
                '${kgText(from!)} to ${kgText(to!)} kg',
    );
    final week = _Kpi(
      key: const Key('lift.kpi.volume'),
      label: 'THIS WEEK',
      value: v.weekVolumeKg == 0 ? '—' : '${_thousands(v.weekVolumeKg)} kg',
      semanticValue: v.weekVolumeKg == 0 ? 'no volume' : null,
      sub: [
        'kg × reps, all sets',
        if (v.avg4WeekKg > 0) '4-wk avg ${_thousands(v.avg4WeekKg)}\u00A0kg',
      ].join('\n'),
    );
    return LedgerCard(
      key: const Key('lift.stats'),
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
          if (box.maxWidth / scale < 250) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ninety,
                const SizedBox(height: 12),
                const LedgerDivider(),
                const SizedBox(height: 12),
                week,
              ],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: ninety),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 14),
                  color: Ledger.divider,
                ),
                Expanded(child: week),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _chartCard() {
    final pts = _visible;
    final sel = (_picked != null && _picked! < pts.length)
        ? _picked!
        : pts.length - 1;
    final scaler = MediaQuery.textScalerOf(context);
    final last = v.lastWorking;
    return LedgerCard(
      key: const Key('lift.chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LedgerKicker('E1RM TREND'),
          Text(
            '${pts.length} ${pts.length == 1 ? 'session' : 'sessions'} · '
            'working sets',
            style: LedgerType.caption(Ledger.text2),
          ),
          const SizedBox(height: 10),
          _ranges(),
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
          else ...[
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
                    () => _picked = _nearest(
                      pts,
                      d.localPosition.dx,
                      box,
                      TrendPainter.gutterOf(scaler),
                    ),
                  ),
                  child: SizedBox(
                    height: 170,
                    width: double.infinity,
                    child: LedgerRise(
                      count: 1,
                      builder: (context, p) => CustomPaint(
                        key: const Key('lift.chart.paint'),
                        painter: TrendPainter(
                          pts,
                          sel,
                          rise: p(0),
                          colour: supremeAccent(_type),
                          scaler: scaler,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(left: TrendPainter.gutterOf(scaler)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final p in [pts.first, pts.last])
                    Text(p.date, style: LedgerType.caption(Ledger.text2)),
                ],
              ),
            ),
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
          if (last != null) ...[
            const SizedBox(height: 12),
            const LedgerDivider(),
            const SizedBox(height: 12),
            Semantics(
              key: const Key('lift.last'),
              label: 'Last session, ${last.semantic}',
              container: true,
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Last session · ${last.date}',
                    style: LedgerType.bodyText().copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(last.line, style: LedgerType.caption(Ledger.text2)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 1M / 3M / ALL.
  Widget _ranges() => Container(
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
  );

  static int _nearest(
    List<LiftPoint> pts,
    double x,
    BoxConstraints box,
    double gutter,
  ) {
    final xs = TrendPainter.xs(pts, box.maxWidth, gutter: gutter);
    var best = 0;
    for (var i = 1; i < xs.length; i++) {
      if ((xs[i] - x).abs() < (xs[best] - x).abs()) best = i;
    }
    return best;
  }

  /// The best weight at each rep count he has really lifted at.
  Widget _bests() {
    final each = v.unit == 'KG EACH HAND';
    final missing = v.heavierMissing;
    final notes = [
      if (missing.isNotEmpty)
        'No heavier set at ${missing.length == 1 ? '${missing.first}' : '${missing.sublist(0, missing.length - 1).join(', ')} or ${missing.last}'} '
            '${missing.length == 1 && missing.first == 1 ? 'rep' : 'reps'} yet.',
      if (v.warmUpSets > 0)
        '${v.warmUpSets} warm-up ${v.warmUpSets == 1 ? 'set is' : 'sets are'} '
            'not counted here.',
    ];
    return LedgerCard(
      key: const Key('lift.bests'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LedgerKicker('WORKING BESTS${each ? ' · EACH HAND' : ''}'),
          const SizedBox(height: 12),
          if (v.bests.isEmpty)
            Text(
              v.unit.isEmpty
                  ? 'Bodyweight sets have no weight to compare.'
                  : 'No working set with a weight yet.',
              key: const Key('lift.bests.empty'),
              style: LedgerType.bodyText(Ledger.text2),
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
                final perRow = (box.maxWidth / (84 * scale)).floor().clamp(
                  1,
                  3,
                );
                return Wrap(
                  runSpacing: 14,
                  children: [
                    for (final b in v.bests)
                      SizedBox(width: box.maxWidth / perRow, child: _best(b)),
                  ],
                );
              },
            ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            const LedgerDivider(),
            const SizedBox(height: 10),
            Text(
              notes.join(' '),
              key: const Key('lift.bests.note'),
              style: LedgerType.caption(Ledger.text2),
            ),
          ],
        ],
      ),
    );
  }

  Widget _best(WorkingBest b) {
    final reps = '${b.reps} ${b.reps == 1 ? 'rep' : 'reps'}';
    final load = eng.formatSet(loadG: b.loadG, unit: eng.SetUnit.kg);
    return Semantics(
      label: 'Best for $reps: $load, ${b.date}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reps, style: LedgerType.caption(Ledger.text2)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(load, style: LedgerType.displayS()),
            ),
            Text(b.date, style: LedgerType.caption(Ledger.text3)),
          ],
        ),
      ),
    );
  }

  /// Every session and the warm-ups, closed until he opens them.
  Widget _folded() {
    final n = v.sessions.length, w = v.warmUpSets;
    final shown = v.sessions.take(_shown).toList();
    final rest = v.sessions.length - shown.length;
    return LedgerCard(
      key: const Key('lift.sessions'),
      padding: const EdgeInsets.symmetric(
        horizontal: LedgerSpace.cardPad,
        vertical: 6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fold(
            key: const Key('lift.sessions.toggle'),
            label: 'Every session',
            count: '$n ${n == 1 ? 'session' : 'sessions'}',
            open: _sessionsOpen,
            onTap: () => setState(() => _sessionsOpen = !_sessionsOpen),
          ),
          if (_sessionsOpen) ...[
            if (n == 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'No reps logged for this lift yet.',
                  style: LedgerType.bodyText(Ledger.text2),
                ),
              ),
            for (final s in shown) ...[
              const LedgerDivider(),
              _row(s, leftOut: s.leftOut),
            ],
            if (rest > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LedgerButton(
                  key: const Key('lift.more'),
                  label: 'Show ${rest > _pageSize ? _pageSize : rest} more',
                  onTap: () => setState(() => _shown += _pageSize),
                ),
              ),
          ],
          if (w > 0) ...[
            const LedgerDivider(),
            _fold(
              key: const Key('lift.warmups.toggle'),
              label:
                  '${_warmUpsOpen ? 'Hide' : 'Show'} $w '
                  '${w == 1 ? 'warm-up' : 'warm-ups'}',
              open: _warmUpsOpen,
              onTap: () => setState(() => _warmUpsOpen = !_warmUpsOpen),
            ),
            if (_warmUpsOpen)
              for (final s in v.warmUps) ...[const LedgerDivider(), _row(s)],
          ],
        ],
      ),
    );
  }

  Widget _fold({
    required Key key,
    required String label,
    required bool open,
    required VoidCallback onTap,
    String? count,
  }) => Semantics(
    button: true,
    expanded: open,
    label: [label, ?count].join(', '),
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      key: key,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            Expanded(child: Text(label, style: LedgerType.bodyL())),
            if (count != null) ...[
              const SizedBox(width: 8),
              Text(count, style: LedgerType.caption(Ledger.text2)),
            ],
            const SizedBox(width: 8),
            LaneIcon(
              open ? LaneIcons.chevronUp : LaneIcons.chevronDown,
              color: Ledger.text2,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _row(LiftSessionRow s, {int leftOut = 0}) => Container(
    constraints: const BoxConstraints(minHeight: 52),
    padding: const EdgeInsets.symmetric(vertical: 10),
    alignment: Alignment.centerLeft,
    child: Semantics(
      label:
          s.semantic + (leftOut == 0 ? '' : ', $leftOut left out of the stats'),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${s.date} · ${s.gymName}',
            style: LedgerType.bodyText().copyWith(fontWeight: FontWeight.w600),
          ),
          Text(s.line, style: LedgerType.caption(Ledger.text2)),
        ],
      ),
    ),
  );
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
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LedgerKicker(label),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: LedgerType.displayS(valueColour)),
        ),
        Text(sub, style: LedgerType.caption(Ledger.text2)),
      ],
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

/// The e1RM line: time on x, kg on y against round grid lines
/// ([trendScale]), one dot per session, a larger one on the selected point
/// (the latest by default). [rise] lifts the line from the baseline on load.
@visibleForTesting
class TrendPainter extends CustomPainter {
  TrendPainter(
    this.pts,
    this.sel, {
    this.rise = 1,
    this.colour = Ledger.text2,
    this.scaler = TextScaler.noScaling,
    this.unit = ' kg',
  });

  /// Said on the top grid line.
  final String unit;
  final List<LiftPoint> pts;
  final int sel;
  final Color colour;
  final TextScaler scaler;

  /// 0 = flat on the baseline, 1 = final.
  final double rise;

  /// Sessions drawn (one dot each).
  int get pointCount => pts.length;

  /// The kg of the grid lines, lowest first.
  List<double> get scale {
    var lo = pts.first.kg, hi = pts.first.kg;
    for (final p in pts) {
      if (p.kg < lo) lo = p.kg;
      if (p.kg > hi) hi = p.kg;
    }
    return trendScale(lo, hi);
  }

  static const double _padX = 10;

  /// Room for the kg labels on the left.
  static double gutterOf(TextScaler scaler) => scaler.scale(13) * 3.6;

  /// X of each point (by date) inside [width].
  static List<double> xs(
    List<LiftPoint> pts,
    double width, {
    double gutter = 0,
  }) {
    final t0 = pts.first.ms, t1 = pts.last.ms;
    final span = (t1 - t0) == 0 ? 1 : (t1 - t0);
    final from = gutter + _padX;
    return [
      for (final p in pts) from + (width - from - _padX) * ((p.ms - t0) / span),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gutter = gutterOf(scaler);
    final x = xs(pts, size.width, gutter: gutter);
    final grid = scale;
    final lo = grid.first, hi = grid.last;
    const top = 12.0, bottom = 12.0;
    final baseY = size.height - bottom;
    double at(double kg) =>
        top + (size.height - top - bottom) * (1 - (kg - lo) / (hi - lo));
    double y(double kg) => baseY + (at(kg) - baseY) * rise;

    final rule = Paint()
      ..color = Ledger.divider
      ..strokeWidth = 1;
    for (final kg in grid) {
      final gy = at(kg);
      canvas.drawLine(Offset(gutter, gy), Offset(size.width, gy), rule);
      final label = TextPainter(
        text: TextSpan(
          text: '${kgText(kg)}${kg == grid.last ? unit : ''}',
          style: LedgerType.caption(Ledger.text2),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      label.paint(canvas, Offset(0, gy - label.height / 2));
      label.dispose();
    }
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
      o.pts != pts ||
      o.sel != sel ||
      o.rise != rise ||
      o.colour != colour ||
      o.scaler != scaler;
}
