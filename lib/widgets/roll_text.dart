import 'package:flutter/material.dart';

/// A number that rolls when it changes: the old value slides out and fades,
/// the new one slides in from the side the number moved (up for more, down
/// for less), 200 ms, no overshoot, no blur. Nothing rolls on first show,
/// with reduce motion, or when a change lands while a roll is still playing
/// (a held +/- repeating faster than the roll just updates the number).
class RollText extends StatefulWidget {
  const RollText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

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
  );
  String? _old;
  int _dir = 1;

  @override
  void didUpdateWidget(RollText old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    if (_c.isAnimating || MediaQuery.disableAnimationsOf(context)) {
      _c.value = 0;
      _old = null;
      return;
    }
    _old = old.text;
    _dir = RollText.directionOf(old.text, widget.text);
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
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
          final rolling = _old != null && _c.isAnimating;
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
                      child: CustomPaint(
                        painter: _OldNumber(
                          _old!,
                          widget.style,
                          Directionality.of(context),
                        ),
                      ),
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

class _OldNumber extends CustomPainter {
  _OldNumber(this.text, this.style, this.dir);
  final String text;
  final TextStyle style;
  final TextDirection dir;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: dir,
      )
      ..layout()
      ..paint(canvas, Offset.zero);
  }

  @override
  bool shouldRepaint(_OldNumber old) => old.text != text || old.style != style;
}
