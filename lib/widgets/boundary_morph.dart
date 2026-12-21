import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// U5 flag. Flip to false to ship without the exercise-boundary morph; no
/// other code changes. Profile on the Pixel 8 Pro first: if a DONE-to-next-
/// exercise frame exceeds 8.3 ms, turn it off.
const bool kExerciseBoundaryMorph = true;

/// Where the "what's next" title sat when it left the screen, so the live
/// hero title can fly from there. The rest and set screens are one swap in the
/// same route, so a [Hero] cannot bridge them; this hands over the rect.
abstract final class BoundaryMorph {
  static Rect? _rect;
  static String? _name;
  static Duration _stamp = Duration.zero;

  /// A recorded source older than this is not a handoff (a different visit).
  static const Duration fresh = Duration(milliseconds: 1500);
  static const Duration duration = Duration(milliseconds: 270);

  /// Sources still mounted: when the new screen builds before the old one is
  /// torn down, their rect right now is the handoff.
  static final Set<_RenderSource> _live = {};

  static void _record(String name, Rect rect, Duration stamp) {
    _name = name;
    _rect = rect;
    _stamp = stamp;
  }

  /// The handoff for [name], once; always clears the registry.
  static Rect? _take(String name, Duration now) {
    var r = _rect;
    final age = now - _stamp;
    var ok = r != null && _name == name && !age.isNegative && age <= fresh;
    if (!ok) {
      r = null;
      for (final s in _live) {
        if (s.name == name && !s._handedOver && s._rectNow != null) {
          r = s._rectNow;
          s._handedOver = true; // its own detach must not re-arm it
        }
      }
      ok = r != null;
    }
    _rect = null;
    _name = null;
    return ok ? r : null;
  }

  @visibleForTesting
  static void reset() {
    _rect = null;
    _name = null;
    _live.clear();
  }
}

Duration _now() => SchedulerBinding.instance.currentSystemFrameTimeStamp;

/// Wraps the "what's next" title: remembers where it was last painted or
/// scrolled to, and hands that rect over as it leaves the tree.
class BoundaryMorphSource extends StatefulWidget {
  const BoundaryMorphSource({
    super.key,
    required this.name,
    required this.child,
  });
  final String name;
  final Widget child;

  @override
  State<BoundaryMorphSource> createState() => _SourceState();
}

class _SourceState extends State<BoundaryMorphSource> {
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (p == _position) return;
    _position?.removeListener(_scrolled);
    _position = p?..addListener(_scrolled);
  }

  // A scroll moves the card's layer without repainting it, so look again once
  // the frame has laid out.
  void _scrolled() {
    // Until it is measured again the old rect is not to be trusted: a fling
    // can unmount the card before the frame finishes.
    final r = context.findRenderObject();
    if (r is _RenderSource) r._last = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final r = context.findRenderObject();
      if (r is _RenderSource) r.refresh();
    });
  }

  @override
  void dispose() {
    _position?.removeListener(_scrolled);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SourceRender(name: widget.name, child: widget.child);
}

class _SourceRender extends SingleChildRenderObjectWidget {
  const _SourceRender({required this.name, super.child});
  final String name;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSource(name);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    final r = renderObject as _RenderSource;
    if (r.name != name) {
      // Another exercise: the old rect, and any handoff, are not its.
      r._last = null;
      r._handedOver = false;
    }
    r.name = name;
  }
}

class _RenderSource extends RenderProxyBox {
  _RenderSource(this.name);
  String name;
  Rect? _last;
  bool _handedOver = false;

  Rect? get _rectNow => _last;

  /// Re-measure where it is now (after a scroll).
  void refresh() {
    if (kExerciseBoundaryMorph && attached && hasSize) {
      _last = localToGlobal(Offset.zero) & size;
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (kExerciseBoundaryMorph) BoundaryMorph._live.add(this);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (kExerciseBoundaryMorph && hasSize) {
      _last = localToGlobal(Offset.zero) & size;
    }
    super.paint(context, offset);
  }

  /// Runs as the element leaves the tree, before the next screen builds or
  /// right after: either way the registry has it.
  @override
  void detach() {
    BoundaryMorph._live.remove(this);
    final r = _last;
    if (kExerciseBoundaryMorph && r != null && !_handedOver) {
      BoundaryMorph._record(name, r, _now());
    }
    super.detach();
  }
}

/// Wraps the live hero exercise title. If the same exercise's "what's next"
/// title was just on screen, the title flies from there: translate + scale
/// applied at paint time only (no layout, no hidden first frame), 270 ms.
/// Snaps (no motion) with reduce motion, the flag off, or no fresh source.
class BoundaryMorphTarget extends StatefulWidget {
  const BoundaryMorphTarget({
    super.key,
    required this.name,
    required this.child,
  });
  final String name;
  final Widget child;

  @override
  State<BoundaryMorphTarget> createState() => _TargetState();
}

class _TargetState extends State<BoundaryMorphTarget>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Rect? _from;
  bool _checked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    if (!kExerciseBoundaryMorph) return;
    // Always consumed, so a snap never leaves a stale handoff behind.
    final from = BoundaryMorph._take(widget.name, _now());
    if (from == null || MediaQuery.disableAnimationsOf(context)) return;
    // A "what's next" card scrolled out of view is not a place to fly from.
    if (!(Offset.zero & MediaQuery.sizeOf(context)).overlaps(from)) return;
    _from = from;
    final c = _c = AnimationController(
      vsync: this,
      duration: BoundaryMorph.duration,
    );
    c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        setState(() => _from = null);
      }
    });
    // Frame one paints at the old title's place (t = 0); motion starts after.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _from != null) c.forward();
    });
  }

  @override
  void didUpdateWidget(BoundaryMorphTarget old) {
    super.didUpdateWidget(old);
    // Another exercise (swap, undo) mid-flight: the old flight no longer fits.
    if (old.name != widget.name && _from != null) {
      _c?.stop();
      _from = null;
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = _from, c = _c;
    if (from == null || c == null) return widget.child;
    return AnimatedBuilder(
      animation: c,
      child: widget.child,
      builder: (context, child) =>
          _MorphPaint(from: from, t: c.value, child: child),
    );
  }
}

class _MorphPaint extends SingleChildRenderObjectWidget {
  const _MorphPaint({required this.from, required this.t, super.child});
  final Rect from;
  final double t;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMorph(from, t);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderMorph)
        ..from = from
        ..t = t;
}

/// Paints its child shifted and scaled from [from] toward its own place.
/// Layout and hit testing are the child's, untouched.
class _RenderMorph extends RenderProxyBox {
  /// How far below its home the title may start (the gap above the hero).
  static const double maxDrop = 12;

  /// How far above its home it may start.
  static const double maxRise = 40;

  _RenderMorph(this._from, this._t);
  Rect _from;
  double _t;

  set from(Rect v) {
    if (v == _from) return;
    _from = v;
    markNeedsPaint();
  }

  set t(double v) {
    if (v == _t) return;
    _t = v;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) {
      layer = null;
      return;
    }
    if (_t >= 1 || !hasSize || size.isEmpty) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    // Where this box sits now (ancestors only: our own flight is applied
    // below, so there is no feedback).
    final to = localToGlobal(Offset.zero);
    final e = Curves.easeOutCubic.transform(_t);
    // Line heights follow font size, so the height ratio is the type ratio
    // even when the destination is stretched wider than its text.
    final s0 = (_from.height / size.height).clamp(0.4, 1.0).toDouble();
    final scale = s0 + (1 - s0) * e;
    final dx = (_from.left - to.dx) * (1 - e);
    // Later siblings (the hero card below the title) paint over this box, so
    // the flight may start at most a short step below home; above, a short
    // rise keeps it clear of bars and clips. A stale or scrolled source can
    // therefore only ever give a small slide, never a wild one. A full
    // cross-screen flight needs an overlay.
    final dy = (_from.top - to.dy).clamp(-maxRise, maxDrop) * (1 - e);
    final m = Matrix4.translationValues(dx, dy, 0)
      ..scaleByDouble(scale, scale, 1, 1);
    layer = context.pushTransform(
      needsCompositing,
      offset,
      m,
      (ctx, o) => ctx.paintChild(child, o),
      oldLayer: layer as TransformLayer?,
    );
  }
}
