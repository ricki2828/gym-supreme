import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart';

/// The dumbbell weight slider beside the - / + stepper, and the chalk burst
/// after DONE.

/// The chalk-burst lime of the approved design.
const _lime = Color(0xFFC6F442);

const dumbbellThumbAsset = 'assets/delight/thumb_dumbbell.webp';

/// Four 160 px frames side by side.
const dumbbellWobbleAsset = 'assets/delight/sprite_dumbbell_wobble.webp';

/// A slider over the gym's own weights, one stop each: the list - and + walk.
/// On release it asks for the weight under the thumb. Only a drag that starts
/// on the thumb moves it, so a tap or a scroll across the track does nothing.
class LoadSlider extends StatefulWidget {
  const LoadSlider({
    super.key,
    required this.loadsG,
    required this.loadG,
    required this.label,
    required this.spoken,
    this.onPick,
  });

  /// Ascending, two or more.
  final List<int> loadsG;

  /// Null on a first-time lift: the slider waits for - / +, which pick the
  /// starting weight.
  final int? loadG;

  /// "22 kg" over the thumb, and what a screen reader says.
  final String Function(int grams) label;
  final String Function(int grams) spoken;

  /// Completes once the weight has landed or been refused.
  final Future<void> Function(int grams)? onPick;

  @override
  State<LoadSlider> createState() => _LoadSliderState();
}

class _LoadSliderState extends State<LoadSlider> with TickerProviderStateMixin {
  /// Radians, signed with the drag; always settles back to 0.
  late final _tilt = AnimationController.unbounded(vsync: this);

  /// The stop under the thumb while it is held.
  double? _drag;

  /// The magnet: each time the thumb crosses to a new stop the art is left
  /// [_pullFrom] px behind and pulled onto the stop (0 -> 1, 220 ms).
  late final _pull = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  double _pullFrom = 0;
  double _stepPx = 0;

  /// Px the dumbbell art trails its stop right now. Public for tests.
  double get pullPx => _pullFrom * (1 - magnetCurve.transform(_pull.value));

  /// Asked for and still on its way; the view may be behind it.
  int? _sent;
  int _asks = 0;

  ImageStream? _stream;
  ImageInfo? _image;
  late final _listener = ImageStreamListener((info, _) {
    setState(() {
      _image?.dispose();
      _image = info;
    });
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = const AssetImage(dumbbellThumbAsset)
        .resolve(createLocalImageConfiguration(context));
    if (next.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = next..addListener(_listener);
    // The burst's frames, ready before the first DONE.
    precacheImage(const AssetImage(dumbbellWobbleAsset), context);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    _tilt.dispose();
    _pull.dispose();
    super.dispose();
  }

  /// The heaviest stop not over [g]; the first for none.
  int _stopOf(int? g) =>
      g == null ? 0 : max(0, widget.loadsG.lastIndexWhere((l) => l <= g));

  /// What the thumb on [stop] stands for: the logged weight itself when it
  /// rests there, which a typed value may put between two stops.
  int _gramsAt(int stop) {
    final now = _sent ?? widget.loadG;
    return _drag == null && now != null && stop == _stopOf(now)
        ? now
        : widget.loadsG[stop];
  }

  Future<void> _commit(int stop) async {
    final from = _sent ?? widget.loadG;
    final pick = widget.onPick;
    if (from == null || pick == null || stop == _stopOf(from)) return;
    _sent = widget.loadsG[stop];
    final ask = ++_asks;
    await pick(widget.loadsG[stop]);
    // The view is the truth again, whether it took the weight or not.
    if (mounted && ask == _asks) setState(() => _sent = null);
  }

  /// The thumb jumped [steps] stops (positive = right): trail it behind.
  void _magnet(int steps) {
    if (_stepPx == 0 || MediaQuery.disableAnimationsOf(context)) return;
    _pullFrom = (pullPx - steps * _stepPx).clamp(-_stepPx * 2, _stepPx * 2);
    _pull.forward(from: 0);
  }

  void _settle() {
    if (_tilt.value == 0) return;
    _tilt.animateTo(
      0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutBack,
    );
  }

  @override
  Widget build(BuildContext context) {
    final last = widget.loadsG.length - 1;
    final stop = (_drag ?? _stopOf(_sent ?? widget.loadG).toDouble()).clamp(
      0.0,
      last.toDouble(),
    );
    final live = widget.onPick != null && widget.loadG != null;
    final still = MediaQuery.disableAnimationsOf(context);
    final slider = Slider(
      key: const Key('live.load_slider'),
      value: stop,
      max: last.toDouble(),
      divisions: last,
      label: widget.label(_gramsAt(stop.round())),
      semanticFormatterCallback: (v) => widget.spoken(_gramsAt(v.round())),
      allowedInteraction: SliderInteraction.slideThumb,
      onChanged: live
          ? (v) {
              if (v.round() != stop.round()) {
                HapticFeedback.selectionClick();
                _magnet(v.round() - stop.round());
              }
              setState(() => _drag = v);
            }
          : null,
      onChangeStart: (v) => _drag = v,
      onChangeEnd: (v) {
        _commit(v.round());
        setState(() => _drag = null);
        _settle();
      },
    );
    return LayoutBuilder(
      builder: (context, box) {
        // The track is the width less the thumb's half-width each side.
        _stepPx = last == 0 ? 0 : (box.maxWidth - 74) / last;
        return _body(slider, still);
      },
    );
  }

  Widget _body(Slider slider, bool still) {
    return Listener(
      onPointerMove: (e) {
        if (still || _drag == null || e.delta.dx == 0) return;
        _tilt.value = (e.delta.dx * 0.03).clamp(-0.21, 0.21);
        // A finger that stops moving lets the dumbbell level out.
        _tilt.animateTo(
          0,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInCubic,
        );
      },
      onPointerUp: (_) => _settle(),
      onPointerCancel: (_) => _settle(),
      child: MergeSemantics(
        child: Semantics(
          label: 'Weight slider',
          child: AnimatedBuilder(
            animation: Listenable.merge([_tilt, _pull]),
            builder: (context, _) => SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 12,
                activeTrackColor: Ledger.push,
                inactiveTrackColor: Ledger.push.withValues(alpha: 0.22),
                disabledActiveTrackColor: Ledger.push.withValues(alpha: 0.22),
                disabledInactiveTrackColor: Ledger.push.withValues(alpha: 0.22),
                // Chalk notches, one a stop (left off when they would crowd).
                tickMarkShape: const RoundSliderTickMarkShape(
                  tickMarkRadius: 1.5,
                ),
                activeTickMarkColor: Colors.white,
                inactiveTickMarkColor: Colors.white,
                disabledActiveTickMarkColor: Colors.white,
                disabledInactiveTickMarkColor: Colors.white,
                thumbShape: DumbbellThumbShape(
                  image: _image?.image,
                  tilt: _tilt.value,
                  pull: pullPx,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 32),
                overlayColor: SupremeColors.ink900.withValues(alpha: 0.08),
                valueIndicatorColor: SupremeColors.ink900,
                valueIndicatorTextStyle: LedgerType.displayXL(
                  SupremeColors.gymSoft,
                ).copyWith(fontSize: 22),
              ),
              child: slider,
            ),
          ),
        ),
      ),
    );
  }
}

/// 220 ms pull onto a stop: one small overshoot, no wobble.
const magnetCurve = Cubic(0.25, 1.12, 0.4, 1);

/// The dumbbell art as the thumb; a plain disc until it has decoded.
class DumbbellThumbShape extends SliderComponentShape {
  const DumbbellThumbShape({this.image, this.tilt = 0, this.pull = 0});
  final ui.Image? image;
  final double tilt;

  /// Px the art trails the stop it is pulled to (see [magnetCurve]).
  final double pull;

  /// The dumbbell inside its 160 px square, which is mostly margin.
  static const _art = Rect.fromLTRB(10, 40, 150, 119);
  static const _size = Size(74, 42);

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => _size;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final art = image;
    center = center.translate(pull, 0);
    if (art == null) {
      canvas.drawCircle(center, 14, Paint()..color = SupremeColors.ink900);
      return;
    }
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(tilt);
    canvas.drawImageRect(
      art,
      _art,
      Rect.fromCenter(
        center: Offset.zero,
        width: _size.width,
        height: _size.height,
      ),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Colors.black.withValues(
          alpha: 0.4 + 0.6 * enableAnimation.value,
        ),
    );
    canvas.restore();
  }
}

/// A short chalk burst and dumbbell stamp over the button under [context],
/// measured now and shown when the returned callback is called. It sits in the
/// overlay, so it plays on when DONE swaps the screen for the rest timer, and
/// it takes no touches. Null with reduce motion.
VoidCallback? doneBurst(BuildContext context) {
  if (MediaQuery.disableAnimationsOf(context)) return null;
  final overlay = Overlay.maybeOf(context);
  final box = context.findRenderObject();
  if (overlay == null || box is! RenderBox || !box.hasSize) return null;
  final rect =
      box.localToGlobal(
        Offset.zero,
        ancestor: overlay.context.findRenderObject(),
      ) &
      box.size;
  return () {
    if (!overlay.mounted) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _DoneBurst(
        rect: rect,
        onEnd: () => entry
          ..remove()
          ..dispose(),
      ),
    );
    overlay.insert(entry);
  };
}

class _DoneBurst extends StatefulWidget {
  const _DoneBurst({required this.rect, required this.onEnd});
  final Rect rect;
  final VoidCallback onEnd;

  @override
  State<_DoneBurst> createState() => _DoneBurstState();
}

class _DoneBurstState extends State<_DoneBurst>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onEnd);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const stamp = 76.0;
    const room = 48.0;
    return Positioned.fromRect(
      rect: widget.rect.inflate(room),
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            key: const Key('live.done_burst'),
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              final frame = min(3, (t * 4).floor());
              final fade = t < 0.7 ? 1.0 : (1 - t) / 0.3;
              return CustomPaint(
                painter: _TickPainter(t, widget.rect.size),
                foregroundPainter: _ChalkPainter(t, widget.rect.size),
                child: Align(
                  alignment: const Alignment(0.7, -0.6),
                  child: Opacity(
                    opacity: fade.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: Curves.easeOutBack.transform(min(1, t * 2.5)),
                      child: SizedBox(
                        width: stamp,
                        height: stamp,
                        child: ClipRect(
                          child: OverflowBox(
                            maxWidth: stamp * 4,
                            alignment: Alignment(-1 + frame * 2 / 3, 0),
                            child: Image.asset(
                              dumbbellWobbleAsset,
                              width: stamp * 4,
                              height: stamp,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Chalk dust thrown off the edges of the button.
class _ChalkPainter extends CustomPainter {
  const _ChalkPainter(this.t, this.button);
  final double t;
  final Size button;

  @override
  void paint(Canvas canvas, Size size) {
    final out = Curves.easeOutCubic.transform(t);
    final c = size.center(Offset.zero);
    for (var i = 0; i < 8; i++) {
      final a = i * 2 * pi / 8 + pi / 8;
      final from = Offset(
        cos(a) * button.width * 0.42,
        sin(a) * button.height * 0.45,
      );
      final to = from + Offset(cos(a), sin(a)) * (i.isEven ? 40 : 26) * out;
      canvas.drawCircle(
        c + to,
        (i.isEven ? 6.5 : 4.5) * (1 - t * 0.7),
        Paint()
          ..color = (i.isEven ? _lime : Colors.white).withValues(
            alpha: (1 - t).clamp(0.0, 1.0),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_ChalkPainter old) => old.t != t;
}

/// Progress of the DONE tick, for tests.
abstract final class DoneTick {
  static double drawn(double t) => _TickPainter.drawn(t);
}

/// DONE turns into a tick: the button's ink pill stays a beat with a lime tick
/// drawn into it (first 45 % of the burst), then both fade. The set is
/// already logged when this plays.
class _TickPainter extends CustomPainter {
  const _TickPainter(this.t, this.button);
  final double t;
  final Size button;

  /// How much of the tick is drawn at burst time [t]; 1 from 45 % on.
  static double drawn(double t) =>
      Curves.easeOutCubic.transform((t / 0.45).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final fade = t < 0.65 ? 1.0 : ((1 - t) / 0.35).clamp(0.0, 1.0);
    final c = size.center(Offset.zero);
    final pill = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: button.width, height: button.height),
      const Radius.circular(20),
    );
    canvas.drawRRect(
      pill,
      Paint()..color = SupremeColors.ink900.withValues(alpha: fade),
    );
    final u = min(button.height * 0.34, 36.0);
    final tick = Path()
      ..moveTo(c.dx - u, c.dy + u * 0.05)
      ..lineTo(c.dx - u * 0.35, c.dy + u * 0.65)
      ..lineTo(c.dx + u, c.dy - u * 0.6);
    final out = Path();
    for (final m in tick.computeMetrics()) {
      out.addPath(m.extractPath(0, m.length * drawn(t)), Offset.zero);
    }
    canvas.drawPath(
      out,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _lime.withValues(alpha: fade),
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t;
}
