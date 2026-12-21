import 'package:flutter/material.dart';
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

  static void _record(String name, Rect rect, Duration stamp) {
    _name = name;
    _rect = rect;
    _stamp = stamp;
  }

  /// Sources still mounted: when the new screen builds before the old one is
  /// torn down, their last measured rect is the handoff.
  static final Set<_SourceState> _live = {};

  static Rect? _take(String name, Duration now) {
    var r = _rect;
    var ok = r != null && _name == name && now - _stamp <= fresh;
    if (!ok) {
      r = null;
      for (final s in _live) {
        if (s.widget.name == name && s._last != null) r = s._last;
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

/// Wraps the "what's next" title: remembers where it was drawn, and stamps the
/// moment it leaves the tree.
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
  Rect? _last;

  @override
  void initState() {
    super.initState();
    BoundaryMorph._live.add(this);
  }

  @override
  void dispose() {
    BoundaryMorph._live.remove(this);
    super.dispose();
  }

  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      _last = box.localToGlobal(Offset.zero) & box.size;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kExerciseBoundaryMorph) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
    return widget.child;
  }

  @override
  void deactivate() {
    final r = _last;
    if (kExerciseBoundaryMorph && r != null) {
      BoundaryMorph._record(widget.name, r, _now());
    }
    super.deactivate();
  }
}

/// Wraps the live hero exercise title. If the same exercise's "what's next"
/// title was just on screen, the title flies from there: translate + scale
/// only, 270 ms, no layout. Snaps (no motion) with reduce motion, the flag
/// off, or no fresh source.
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
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: BoundaryMorph.duration,
  );
  Rect? _from;
  Rect? _to;
  bool _checked = false;
  bool _armed = false; // hidden for the one frame before it is measured

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) return;
    _checked = true;
    if (!kExerciseBoundaryMorph || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final from = BoundaryMorph._take(widget.name, _now());
    if (from == null) return;
    _from = from;
    _armed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  void _start() {
    if (!mounted) return;
    // Measured while still untransformed, so the flight never feeds back.
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      _to = box.localToGlobal(Offset.zero) & box.size;
    }
    setState(() => _armed = false);
    if (_to != null) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = _from;
    if (from == null) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        if (_armed) return Opacity(opacity: 0, child: child);
        final to = _to;
        if (to == null || !_c.isAnimating) return child!;
        final e = Curves.easeOutCubic.transform(_c.value);
        final scale0 = to.width == 0
            ? 1.0
            : (from.width / to.width).clamp(0.4, 1.0);
        final scale = scale0 + (1 - scale0) * e;
        final dx = (from.left - to.left) * (1 - e);
        final dy = (from.top - to.top) * (1 - e);
        return Transform.translate(
          offset: Offset(dx, dy),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.topLeft,
            child: child,
          ),
        );
      },
    );
  }
}
