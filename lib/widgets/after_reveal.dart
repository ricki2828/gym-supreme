import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/view_models.dart' show LoadUnit, setText, thousands;
import 'body_map.dart' show BodyMap;
import 'lit_widgets.dart' show LitType;

/// The after-workout animation. One [AfterReveal] per screen holds what has
/// already played, so nothing replays on rebuild, scroll or rotation; each
/// [Reveal] under it starts the first time it is actually on screen. A tap
/// anywhere jumps to the final state, and so does reduce motion.
class AfterReveal extends StatefulWidget {
  const AfterReveal({super.key, this.enabled = true, required this.child});

  /// False for screens opened later (History): everything is final.
  final bool enabled;
  final Widget child;

  @override
  State<AfterReveal> createState() => _AfterRevealState();
}

class _AfterRevealState extends State<AfterReveal> {
  final _skipped = ValueNotifier(false);
  final _played = <Object>{};

  @override
  void dispose() {
    _skipped.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _RevealScope(
    active: widget.enabled && !MediaQuery.disableAnimationsOf(context),
    skipped: _skipped,
    played: _played,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onTap: () => _skipped.value = true,
      child: widget.child,
    ),
  );
}

class _RevealScope extends InheritedWidget {
  const _RevealScope({
    required this.active,
    required this.skipped,
    required this.played,
    required super.child,
  });
  final bool active;
  final ValueNotifier<bool> skipped;
  final Set<Object> played;

  @override
  bool updateShouldNotify(_RevealScope old) => old.active != active;
}

/// Runs once, [delay] after it is first seen, for [duration]. [builder] gets
/// the linear progress 0..1. Outside an [AfterReveal] it is always 1.
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.id,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 220),
    this.seen = 8,
    this.onStart,
    required this.builder,
  });

  /// Unique on its screen.
  final Object id;
  final Duration delay;
  final Duration duration;

  /// Pixels that must be on screen before it starts.
  final double seen;

  /// Called as the motion begins; never when skipped or reduced.
  final VoidCallback? onStart;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.delay + widget.duration,
  )..addListener(_tick);

  _RevealScope? _scope;
  ValueNotifier<bool>? _skip;
  ScrollPosition? _position;
  Animation<double>? _route;
  bool _routeCurrent = true;
  bool _started = false;
  bool _announced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = context.dependOnInheritedWidgetOfExactType<_RevealScope>();
    _scope = scope;
    if (_skip != scope?.skipped) {
      _skip?.removeListener(_finish);
      _skip = scope?.skipped?..addListener(_finish);
    }
    if (scope == null ||
        !scope.active ||
        scope.skipped.value ||
        (!_started && scope.played.contains(widget.id))) {
      _finish();
      return;
    }
    final position = Scrollable.maybeOf(context)?.position;
    if (_position != position) {
      _position?.removeListener(_checkAfterLayout);
      // The listener runs before layout, so look once the frame has moved.
      _position = position?..addListener(_checkAfterLayout);
    }
    // Nothing starts under the push transition or under a sheet or dialog.
    final route = ModalRoute.of(context);
    _routeCurrent = route?.isCurrent ?? true;
    if (_route != route?.animation) {
      _route?.removeStatusListener(_routeStatus);
      _route = route?.animation?..addStatusListener(_routeStatus);
    }
    // A new screen size (rotation) can bring it into view.
    MediaQuery.maybeSizeOf(context);
    _checkAfterLayout();
  }

  void _routeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _checkAfterLayout();
  }

  void _checkAfterLayout() {
    if (_started) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (_started || !mounted || !_routeCurrent) return;
    final route = _route;
    if (route != null && route.status != AnimationStatus.completed) return;
    if (!_onScreen()) return;
    _started = true;
    _scope?.played.add(widget.id);
    _c.forward();
  }

  bool _onScreen() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox) return true;
    final view = viewport as RenderBox;
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    final need = math.min(widget.seen, box.size.height);
    return top + need <= view.size.height && top + box.size.height >= need;
  }

  void _tick() {
    if (_announced || !_c.isAnimating) return;
    final total = _c.duration!.inMicroseconds;
    if (_c.value * total >= widget.delay.inMicroseconds) {
      _announced = true;
      widget.onStart?.call();
    }
  }

  void _finish() {
    _started = true;
    _announced = true;
    _scope?.played.add(widget.id);
    _c.value = 1;
  }

  @override
  void dispose() {
    _skip?.removeListener(_finish);
    _position?.removeListener(_checkAfterLayout);
    _route?.removeStatusListener(_routeStatus);
    _c.dispose();
    super.dispose();
  }

  double get _progress {
    if (_c.value >= 1) return 1;
    final elapsed = _c.value * _c.duration!.inMicroseconds;
    return ((elapsed - widget.delay.inMicroseconds) /
            widget.duration.inMicroseconds)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => widget.builder(context, _progress),
  );
}

/// A row or tile stacking in: rises 10 px and fades, no overshoot.
class StackIn extends StatelessWidget {
  const StackIn({
    super.key,
    required this.id,
    this.delay = Duration.zero,
    required this.child,
  });
  final Object id;
  final Duration delay;
  final Widget child;

  @override
  Widget build(BuildContext context) => Reveal(
    id: id,
    delay: delay,
    builder: (context, t) {
      final e = LedgerMotion.curve.transform(t);
      return Opacity(
        opacity: e,
        // Not yet seen is still there for a screen reader.
        alwaysIncludeSemantics: true,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - e)),
          child: child,
        ),
      );
    },
  );
}

/// The session's total weight counting up. Takes the final text's space from
/// the first frame, and reads as the final value to a screen reader.
class CountUp extends StatelessWidget {
  const CountUp({
    super.key,
    required this.value,
    this.suffix = '',
    required this.style,
    this.alignment = Alignment.centerLeft,
    this.maxLines,
  });
  final int value;
  final String suffix;
  final TextStyle style;
  final Alignment alignment;

  /// Null wraps, as plain text would.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final end = '${thousands(value)}$suffix';
    return Reveal(
      id: 'count',
      duration: const Duration(milliseconds: 900),
      seen: 32,
      builder: (context, t) {
        if (t >= 1) return Text(end, style: style, maxLines: maxLines);
        final now = (value * Curves.easeOutCubic.transform(t)).round();
        return Semantics(
          label: end,
          excludeSemantics: true,
          child: Stack(
            children: [
              Opacity(
                opacity: 0,
                child: Text(end, style: style, maxLines: maxLines),
              ),
              Positioned.fill(
                child: Align(
                  alignment: alignment,
                  child: Text(
                    '${thousands(now)}$suffix',
                    key: const Key('after.count'),
                    style: style,
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Muscle fills lighting one after another, in [fills] order.
class LightUp extends StatelessWidget {
  const LightUp({
    super.key,
    required this.fills,
    required this.unlit,
    required this.builder,
  });
  final Map<String, Color> fills;
  final Color unlit;
  final Widget Function(Map<String, Color> fills) builder;

  static const int _step = 80;
  static const int _fade = 250;

  @override
  Widget build(BuildContext context) {
    final total = _fade + (fills.isEmpty ? 0 : _step * (fills.length - 1));
    return Reveal(
      id: 'muscles',
      delay: const Duration(milliseconds: 250),
      duration: Duration(milliseconds: total),
      seen: 80,
      builder: (context, t) {
        if (t >= 1) return builder(fills);
        var i = 0;
        return builder({
          for (final e in fills.entries)
            e.key: Color.lerp(
              unlit,
              e.value,
              Curves.easeOut.transform(
                ((t * total - _step * i++) / _fade).clamp(0.0, 1.0).toDouble(),
              ),
            )!,
        });
      },
    );
  }
}

/// The body map igniting once, sequentially, in [order] (largest muscle group
/// first). One [Reveal] drives it, so it starts when seen, a tap or reduce
/// motion shows the final picture at once, and leaving the screen disposes the
/// clock. The map is paint-only inside one [RepaintBoundary]; [builder] gets
/// the progress to hand to `BodyMap.igniteT`.
///
/// It starts with the session total counting up ([CountUp], 900 ms) and ends
/// as the first PB ring ([BestRing], 620 ms delay) fires, so the muscles, the
/// weight and the ring read as one beat.
class BodyIgnition extends StatelessWidget {
  const BodyIgnition({super.key, required this.order, required this.builder});
  final List<String> order;
  final Widget Function(List<String> order, double t) builder;

  @override
  Widget build(BuildContext context) => order.isEmpty
      // A light session lights nothing: no clock for an unchanged picture.
      ? builder(order, 1)
      : _ignite();

  Widget _ignite() => Reveal(
    id: 'muscles',
    delay: const Duration(milliseconds: 250),
    duration: BodyMap.igniteDuration(order.length),
    seen: 80,
    builder: (context, t) => builder(order, t),
  );
}

/// A new best's set text with its load climbing from the old best to the new
/// one ("10 × 22.5 kg" up to "10 × 25 kg"), in half-kilo steps, starting with
/// the NEW PB badge. It shows the old best through the delay, takes the final
/// text's space from the first frame, reads as the final value to a screen
/// reader, and is just the final text in History, after a tap or with reduce
/// motion.
class PbCountUp extends StatelessWidget {
  const PbCountUp({
    super.key,
    required this.index,
    required this.reps,
    required this.fromG,
    required this.toG,
    required this.unit,
    required this.style,
  });
  final int index;
  final int reps;
  final int fromG;
  final int toG;
  final LoadUnit unit;
  final TextStyle style;

  /// The load [t] (0..1) into the climb: the old best at 0, exactly the new
  /// one at 1, half-kilo steps between, never past either end.
  static int loadAt(int fromG, int toG, double t) {
    if (t >= 1) return toG;
    if (t <= 0) return fromG;
    final raw = fromG + (toG - fromG) * Curves.easeOutCubic.transform(t);
    final step = (raw / 500).round() * 500;
    final lo = fromG < toG ? fromG : toG;
    final hi = fromG < toG ? toG : fromG;
    return step.clamp(lo, hi);
  }

  @override
  Widget build(BuildContext context) {
    final end = setText(reps, toG, unit);
    // The widest it gets on the way: a whole-kilo best climbs through x.5.
    final widest = [
      end,
      setText(reps, toG - 500, unit),
      setText(reps, fromG, unit),
    ].reduce((a, b) => b.length > a.length ? b : a);
    return Reveal(
      id: 'pbwt$index',
      delay: Duration(milliseconds: 700 + 60 * index),
      duration: const Duration(milliseconds: 600),
      seen: 24,
      builder: (context, t) {
        if (t >= 1) return Text(end, style: style);
        return Semantics(
          label: end,
          excludeSemantics: true,
          child: Stack(
            children: [
              Opacity(opacity: 0, child: Text(end, style: style)),
              if (widest != end)
                Opacity(opacity: 0, child: Text(widest, style: style)),
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    setText(reps, loadAt(fromG, toG, t), unit),
                    key: const Key('after.pb_weight'),
                    style: style,
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A new best: one ring bursting from the card's right edge, with one tap of
/// haptic as it starts.
class BestRing extends StatelessWidget {
  const BestRing({
    super.key,
    this.delay = const Duration(milliseconds: 220),
    required this.child,
  });
  final Duration delay;
  final Widget child;

  @override
  Widget build(BuildContext context) => Reveal(
    id: 'best',
    delay: delay,
    duration: const Duration(milliseconds: 600),
    seen: 48,
    onStart: HapticFeedback.mediumImpact,
    builder: (context, t) =>
        CustomPaint(foregroundPainter: _Ring(t), child: child),
  );
}

class _Ring extends CustomPainter {
  _Ring(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final e = Curves.easeOut.transform(t);
    canvas.drawCircle(
      Offset(size.width - 36, size.height / 2),
      4 + 28 * e,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Ledger.text.withValues(alpha: 1 - e),
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.t != t;
}

/// How big the NEW PB badge is [t] (0..1) into its pop: from 60 % up to 1 with
/// one small overshoot, never below 0.6 and exactly 1 at the end.
double pbPopScale(double t) =>
    0.6 + 0.4 * const Cubic(0.25, 1.15, 0.4, 1).transform(t.clamp(0.0, 1.0));

/// Opacity of the burst dots [t] into the pop: gone at both ends, so a
/// skipped or reduced-motion pop (t = 1) draws none.
double pbBurstAlpha(double t) => t <= 0 || t >= 1 ? 0 : 1 - t;

/// The lime NEW PB badge: pops once with a small burst of dots. In History,
/// reduce motion or after a tap it is just the badge.
class NewPbBadge extends StatelessWidget {
  const NewPbBadge({super.key, required this.index});
  final int index;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Reveal(
      id: 'pbpop$index',
      delay: Duration(milliseconds: 700 + 60 * index),
      duration: const Duration(milliseconds: 380),
      seen: 24,
      builder: (context, t) => CustomPaint(
        key: const Key('after.pb_badge'),
        foregroundPainter: _PbBurst(t),
        // Hidden until the pop starts (t is 0 through the delay).
        child: Opacity(
          opacity: t > 0 ? 1 : 0,
          child: Transform.scale(
            scale: pbPopScale(t),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Ledger.text,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('NEW PB', style: LitType.cap(11, Ledger.glintLime)),
            ),
          ),
        ),
      ),
    ),
  );
}

class _PbBurst extends CustomPainter {
  _PbBurst(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final a = pbBurstAlpha(t);
    if (a == 0) return;
    final out = Curves.easeOutCubic.transform(t);
    final c = size.center(Offset.zero);
    for (var i = 0; i < 6; i++) {
      final ang = i * math.pi / 3;
      canvas.drawCircle(
        c +
            Offset(math.cos(ang), math.sin(ang)) *
                (size.height * 0.6 + 16 * out),
        3 * (1 - t * 0.5),
        Paint()..color = Ledger.text.withValues(alpha: a),
      );
    }
  }

  @override
  bool shouldRepaint(_PbBurst old) => old.t != t;
}
