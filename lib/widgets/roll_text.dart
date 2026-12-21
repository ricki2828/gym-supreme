import 'package:flutter/material.dart';

/// A number that rolls when it changes: the old value slides out and fades,
/// the new one slides in from the side the number moved (up for more, down
/// for less), 200 ms, no overshoot, no blur. Nothing rolls on first show,
/// with reduce motion, or when a change lands while a roll is still playing
/// (a held +/- repeating faster than the roll just updates the number).
class RollText extends StatefulWidget {
  const RollText(this.text, {super.key, required this.style, this.direction});
  final String text;
  final TextStyle style;

  /// +1 or -1 to force the way it rolls; null works it out from the numbers.
  final int? direction;

  /// +1 when [to] reads as more than [from], else -1 (text that is not a
  /// number, like 1:30, counts as more).
  static int directionOf(String from, String to) {
    final a = double.tryParse(from);
    final b = double.tryParse(to);
    if (a == null || b == null) return 1;
    return b >= a ? 1 : -1;
  }

  /// How far through the roll the slide is at [t] (0..1), easing out.
  static double eased(double t) => Curves.easeOutCubic.transform(t.clamp(0, 1));

  @override
  State<RollText> createState() => _RollTextState();
}

class _RollTextState extends State<RollText>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addStatusListener(_end);
  _OldNumber? _gone;
  int _dir = 1;

  /// The outgoing number is laid out once per roll, not once per frame.
  void _drop() {
    _gone?.dispose();
    _gone = null;
  }

  void _end(AnimationStatus s) {
    if (s == AnimationStatus.completed && mounted) setState(_drop);
  }

  @override
  void didUpdateWidget(RollText old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    if (_c.isAnimating || MediaQuery.disableAnimationsOf(context)) {
      _c.value = 0;
      _drop();
      return;
    }
    _drop();
    _gone = _OldNumber(
      old.text,
      widget.style,
      Directionality.of(context),
      MediaQuery.textScalerOf(context),
    );
    _dir = widget.direction ?? RollText.directionOf(old.text, widget.text);
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shift = (widget.style.fontSize ?? 40) * 0.6;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final e = RollText.eased(_c.value);
          final gone = _gone;
          final rolling = gone != null && _c.isAnimating;
          return Stack(
            children: [
              Transform.translate(
                key: const Key('roll.new'),
                offset: Offset(0, rolling ? _dir * shift * (1 - e) : 0),
                child: Opacity(
                  opacity: rolling ? e : 1,
                  alwaysIncludeSemantics: true,
                  child: Text(widget.text, style: widget.style),
                ),
              ),
              if (rolling)
                Positioned.fill(
                  child: Opacity(
                    opacity: 1 - e,
                    child: Transform.translate(
                      offset: Offset(0, -_dir * shift * e),
                      // Painted, not a Text: it is on its way out and must
                      // not count as a second copy of the old number.
                      child: CustomPaint(painter: gone),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The outgoing number. Its [TextPainter] is built and laid out once, painted
/// every frame of the roll, and released with [dispose].
class _OldNumber extends CustomPainter {
  _OldNumber(String text, TextStyle style, TextDirection dir, TextScaler scaler)
    : _tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: dir,
        textScaler: scaler,
      )..layout();

  final TextPainter _tp;

  void dispose() => _tp.dispose();

  @override
  void paint(Canvas canvas, Size size) => _tp.paint(canvas, Offset.zero);

  @override
  bool shouldRepaint(_OldNumber old) => !identical(old, this);
}

/// A clock or number whose characters roll one at a time: only the digit that
/// changed moves (1:00 to 0:59 rolls three slots, 0:59 to 0:58 one). Slots are
/// keyed from the right, so a column keeps its place when the text gets
/// longer. Reads as the whole text to a screen reader. [seconds] is the
/// value the text shows: the digits roll down when it falls, up when it rises.
class RollDigits extends StatefulWidget {
  const RollDigits(this.text, {super.key, required this.style, this.seconds});
  final String text;
  final TextStyle style;
  final int? seconds;

  @override
  State<RollDigits> createState() => _RollDigitsState();
}

class _RollDigitsState extends State<RollDigits> {
  int _dir = -1;

  @override
  void didUpdateWidget(RollDigits old) {
    super.didUpdateWidget(old);
    final a = old.seconds, b = widget.seconds;
    if (a != null && b != null && a != b) _dir = b > a ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) {
    final chars = widget.text.characters.toList();
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textBaseline: TextBaseline.alphabetic,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          children: [
            for (var i = 0; i < chars.length; i++)
              RollText(
                chars[i],
                key: ValueKey(chars.length - i),
                style: widget.style,
                direction: _dir,
              ),
          ],
        ),
      ),
    );
  }
}
