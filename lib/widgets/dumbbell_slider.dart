import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supreme_kit/supreme_kit.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart' show SupremeShapes;

/// The dumbbell weight slider beside the - / + stepper, and DONE's lanes.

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

  static const double _endSize = 12;
  static final _endStyle = LedgerType.caption(Ledger.text2)
      .copyWith(fontSize: _endSize, height: 1);

  /// How far the end labels reach below the 64 dp slider: they start at 54,
  /// just under the dumbbell.
  static double footOf(BuildContext context) =>
      max(0, 54 + MediaQuery.textScalerOf(context).scale(_endSize) - 64);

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
        return _ends(context, _body(slider, still));
      },
    );
  }

  /// The lightest and heaviest weight, small, under the ends of the track.
  /// They sit in the slider's own empty foot; [LoadSlider.footOf] is the
  /// little that sticks out.
  Widget _ends(BuildContext context, Widget body) {
    Widget end(int g) => Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(widget.label(g), style: LoadSlider._endStyle),
      ),
    );
    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: LoadSlider.footOf(context)),
          child: body,
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            // The slider reads its own weight out.
            child: ExcludeSemantics(
              child: Row(
                key: const Key('live.slider_ends'),
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  end(widget.loadsG.first),
                  const SizedBox(width: 8),
                  end(widget.loadsG.last),
                ],
              ),
            ),
          ),
        ),
      ],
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
                trackShape: const DumbbellTrackShape(),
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
                overlayColor: Ledger.text.withValues(alpha: 0.08),
                valueIndicatorColor: Ledger.text,
                valueIndicatorTextStyle: LedgerType.displayXL(Ledger.accentSoft)
                    .copyWith(fontSize: 22),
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

/// The track drawn out to the slider's edges, so the dumbbell stays inside it
/// at the lightest and the heaviest weight. Only the paint is wider: the stops
/// and the drag keep the inset of half a thumb each side.
class DumbbellTrackShape extends RoundedRectSliderTrackShape {
  const DumbbellTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    Rect rect(RoundedRectSliderTrackShape s) => s.getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    // The fill ends behind the middle of the dumbbell. At the lightest weight
    // there is none, and at the heaviest it is the whole track: no stub of the
    // other colour past the dumbbell.
    final cap = sliderTheme.trackHeight! / 2;
    final stops = rect(this).deflate(cap);
    const wide = _EdgeToEdgeTrack();
    final drawn = rect(wide).deflate(cap);
    final seam = thumbCenter.dx <= stops.left + 0.01
        ? drawn.left
        : thumbCenter.dx >= stops.right - 0.01
        ? drawn.right
        : thumbCenter.dx;
    wide.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: Offset(seam, thumbCenter.dy),
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
  }
}

class _EdgeToEdgeTrack extends RoundedRectSliderTrackShape {
  const _EdgeToEdgeTrack();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final r = super.getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    return Rect.fromLTRB(
      offset.dx,
      r.top,
      offset.dx + parentBox.size.width,
      r.bottom,
    );
  }
}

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
      canvas.drawCircle(center, 14, Paint()..color = Ledger.text);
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

/// DONE answered in lanes: the ink button stays a beat over whatever comes
/// next, two lanes run one lap inside its edge, and the kit's check draws on
/// with its inner lane lit. Measured now, shown when the returned callback is
/// called; it sits in the overlay, so it plays on when DONE swaps the screen
/// for the rest timer, and it takes no touches. Null with reduce motion.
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
  late final _c = AnimationController(vsync: this, duration: DoneLanes.total);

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
  Widget build(BuildContext context) => Positioned.fromRect(
    rect: widget.rect,
    child: IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          key: const Key('live.done_burst'),
          animation: _c,
          builder: (context, _) => Opacity(
            opacity: DoneLanes.opacity(_c.value),
            child: CustomPaint(
              painter: _DoneLanesPainter(_c.value),
              child: Center(
                child: LaneIcon(
                  LaneIcons.check,
                  size: min(widget.rect.height * 0.7, 64.0),
                  color: Ledger.accentSoft,
                  accent: Ledger.hero,
                  on: true,
                  progress: DoneLanes.drawn(_c.value),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The beats of DONE's lanes, each at [t] 0..1 of [total].
abstract final class DoneLanes {
  static const Duration total = Duration(milliseconds: 720);
  static const double _lap = 560;
  static const double _gap = 60;

  static double _at(double t, double delay, double length, Curve curve) => curve
      .transform(((t * total.inMilliseconds - delay) / length).clamp(0.0, 1.0));

  /// The check: whole well before the button goes.
  static double drawn(double t) => _at(t, 0, 320, Curves.linear);

  /// How far lane [i] has run.
  static double lap(double t, int i) =>
      _at(t, _gap * i, _lap, SupremeMotion.standard);

  /// The button holds until both laps are home, then goes.
  static double opacity(double t) => 1 - _at(t, 620, 100, SupremeMotion.exit);
}

/// The ink button with two lanes running one lap inside its edge.
class _DoneLanesPainter extends CustomPainter {
  const _DoneLanesPainter(this.t);
  final double t;

  static const double _segment = 0.3;

  @override
  void paint(Canvas canvas, Size size) {
    final pill = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(SupremeShapes.rLg),
    );
    canvas.drawRRect(pill, Paint()..color = Ledger.text);
    for (final (i, colour) in const [Ledger.hero, Ledger.accent].indexed) {
      final head = DoneLanes.lap(t, i);
      if (head <= 0 || head >= 1) continue;
      final line = (Path()..addRRect(pill.deflate(4.5 + 5.5 * i)))
          .computeMetrics()
          .first;
      final start = head * (1 + _segment) - _segment;
      canvas.drawPath(
        line.extractPath(
          line.length * max(0.0, start),
          line.length * min(1.0, start + _segment),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = colour,
      );
    }
  }

  @override
  bool shouldRepaint(_DoneLanesPainter old) => old.t != t;
}
