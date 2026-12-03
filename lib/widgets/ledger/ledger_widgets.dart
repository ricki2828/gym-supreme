import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../../screens/view_models.dart' show WorkoutType;

/// Small Ledger building blocks shared by the Progress family of screens
/// (spec: docs/design/ledger-spec.md, sections 1-4). Styling comes from the
/// Ledger tokens only; workout-type colours are data (chips, chart marks,
/// legend dots, body-map fills), never a background.

/// A workout type's Ledger data colour.
Color ledgerTypeColour(WorkoutType t) => switch (t) {
  WorkoutType.push => Ledger.push,
  WorkoutType.pull => Ledger.pull,
  WorkoutType.legs => Ledger.legs,
  WorkoutType.core => Ledger.core,
  WorkoutType.engine => Ledger.engine,
};

/// Screen side padding: 20, or 16 below 380 logical px wide.
double ledgerSide(BuildContext context) =>
    LedgerSpace.screenSide(MediaQuery.sizeOf(context).width);

/// Card: `card` fill, 20 px radius, no outline, no shadow. With [onTap] the
/// whole card is one target.
class LedgerCard extends StatelessWidget {
  const LedgerCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(LedgerSpace.cardPad),
    this.margin = const EdgeInsets.only(bottom: LedgerSpace.cardGap),
    this.color = Ledger.card,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: Material(
      color: color,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LedgerRadius.card),
      ),
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : InkWell(
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            ),
    ),
  );
}

/// Hero tile: the app pastel, 24 px radius, 22 px padding. One per screen.
class LedgerHero extends StatelessWidget {
  const LedgerHero({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LedgerSpace.cardGap),
    child: Material(
      color: Ledger.hero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LedgerRadius.hero),
      ),
      child: onTap == null
          ? Padding(
              padding: const EdgeInsets.all(LedgerSpace.heroPad),
              child: child,
            )
          : InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(LedgerSpace.heroPad),
                child: child,
              ),
            ),
    ),
  );
}

/// Kicker: one short upper-case line of context in `text3`. Wraps, never clips.
class LedgerKicker extends StatelessWidget {
  const LedgerKicker(this.text, {super.key, this.color = Ledger.text3});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: LedgerType.kicker(color));
}

/// A screen section heading outside a card: kicker, then an optional caption.
class LedgerSection extends StatelessWidget {
  const LedgerSection(this.title, {super.key, this.sub});
  final String title;
  final String? sub;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LedgerKicker(title),
        if (sub != null) ...[
          const SizedBox(height: 4),
          Text(sub!, style: LedgerText.caption(Ledger.text2)),
        ],
      ],
    ),
  );
}

/// Plain quiet line on the canvas.
class LedgerQuiet extends StatelessWidget {
  const LedgerQuiet(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(text, style: LedgerText.bodyText(Ledger.text2)),
  );
}

/// 1 px row divider inside a card.
class LedgerDivider extends StatelessWidget {
  const LedgerDivider({super.key});
  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, thickness: 1, color: Ledger.divider);
}

/// Secondary button: `card2`, `text` label, 48 px minimum, 16 px radius. The
/// label wraps instead of clipping.
class LedgerButton extends StatelessWidget {
  const LedgerButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color = Ledger.text,
  });
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
    color: Ledger.card2,
    borderRadius: BorderRadius.circular(LedgerRadius.button),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: LedgerSpace.secondaryButtonMin,
          minWidth: LedgerSpace.secondaryButtonMin,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: LedgerText.bodyL(color),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Delta of a trend: (last - first) / first over the points that exist.
double? trendDelta(List<double?> values) {
  final p = [for (final v in values) ?v];
  if (p.length < 2 || p.first <= 0) return null;
  return (p.last - p.first) / p.first;
}

/// "+4.2%" or "−1.0%".
String deltaText(double d) =>
    '${d >= 0 ? '+' : '−'}${(d.abs() * 100).toStringAsFixed(1)}%';

/// Delta chip: success or error text on `card2`, 8 px radius.
class LedgerDelta extends StatelessWidget {
  const LedgerDelta(this.delta, {super.key});
  final double delta;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Ledger.card2,
      borderRadius: BorderRadius.circular(LedgerRadius.chip),
    ),
    child: Text(
      deltaText(delta),
      style: LedgerText.caption(
        delta.abs() < 0.0005
            ? Ledger.text2
            : delta >= 0
            ? Ledger.success
            : Ledger.error,
      ).copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// A chip on `card2` with a coloured label (status words, "rough").
class LedgerTag extends StatelessWidget {
  const LedgerTag(this.text, {super.key, this.color = Ledger.warning});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Ledger.card2,
      borderRadius: BorderRadius.circular(LedgerRadius.chip),
    ),
    child: Text(text, style: LedgerType.kicker(color)),
  );
}

/// Drives a rise-on-load animation (spec section 4): each of [count] items
/// rises over 500 ms, staggered 60 ms. Reduce motion shows the final state
/// at once. [builder] gets a function giving item i's eased progress 0..1.
class LedgerRise extends StatefulWidget {
  const LedgerRise({super.key, required this.count, required this.builder});
  final int count;
  final Widget Function(BuildContext context, double Function(int i) progress)
  builder;

  @override
  State<LedgerRise> createState() => _LedgerRiseState();
}

class _LedgerRiseState extends State<LedgerRise>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  bool _started = false;

  static Duration _total(int count) =>
      LedgerMotion.barRise +
      LedgerMotion.barStagger * (count > 1 ? count - 1 : 0);

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: _total(widget.count));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (!_started) {
      _started = true;
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(LedgerRise old) {
    super.didUpdateWidget(old);
    if (old.count != widget.count) _c.duration = _total(widget.count);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _progress(int i) {
    final totalMs = _total(widget.count).inMilliseconds;
    final t = _c.value * totalMs;
    final start = i * LedgerMotion.barStagger.inMilliseconds;
    final x = ((t - start) / LedgerMotion.barRise.inMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();
    return LedgerMotion.curve.transform(x);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => widget.builder(context, _progress),
  );
}

/// A small trend line: weekly values, gaps skipped, rising from the baseline
/// on load. Line colour carries the delta (success up, error down).
class LedgerSparkline extends StatelessWidget {
  const LedgerSparkline({super.key, required this.values});
  final List<double?> values;

  @override
  Widget build(BuildContext context) => LedgerRise(
    count: 1,
    builder: (context, p) => CustomPaint(
      size: const Size(double.infinity, double.infinity),
      painter: LedgerSparklinePainter(values, rise: p(0)),
    ),
  );
}

class LedgerSparklinePainter extends CustomPainter {
  LedgerSparklinePainter(this.values, {this.rise = 1});
  final List<double?> values;

  /// 0 = flat on the baseline, 1 = final.
  final double rise;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <(int, double)>[
      for (var i = 0; i < values.length; i++)
        if (values[i] != null) (i, values[i]!),
    ];
    if (pts.length < 2) return;
    var lo = pts.first.$2, hi = pts.first.$2;
    for (final p in pts) {
      if (p.$2 < lo) lo = p.$2;
      if (p.$2 > hi) hi = p.$2;
    }
    final flat = hi - lo < 0.001;
    final span = flat ? 1.0 : hi - lo;
    const pad = 3.0;
    final base = size.height - pad;
    Offset at((int, double) p) {
      final target = flat
          ? size.height / 2
          : size.height - pad - (size.height - 2 * pad) * (p.$2 - lo) / span;
      return Offset(
        pad + (size.width - 2 * pad) * p.$1 / (values.length - 1),
        base + (target - base) * rise,
      );
    }

    final up = pts.last.$2 >= pts.first.$2;
    final colour = flat
        ? Ledger.text2
        : up
        ? Ledger.success
        : Ledger.error;
    final path = Path()..moveTo(at(pts.first).dx, at(pts.first).dy);
    for (final p in pts.skip(1)) {
      path.lineTo(at(p).dx, at(p).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = colour
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(at(pts.last), 3, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(LedgerSparklinePainter old) =>
      old.values != values || old.rise != rise;
}

/// Prose styles: the Ledger body styles without tabular figures. Schibsted's
/// tnum widens "," "." and ":" and opens gaps in sentences and decimals
/// ("90 . 4 kg"); display numerals keep tnum.
abstract final class LedgerText {
  static TextStyle caption([Color c = Ledger.text2]) =>
      LedgerType.caption(c).copyWith(fontFeatures: const []);
  static TextStyle bodyText([Color c = Ledger.text]) =>
      LedgerType.bodyText(c).copyWith(fontFeatures: const []);
  static TextStyle bodyL([Color c = Ledger.text]) =>
      LedgerType.bodyL(c).copyWith(fontFeatures: const []);
}
