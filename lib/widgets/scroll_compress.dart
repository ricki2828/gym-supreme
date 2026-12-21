import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// A scrolling screen whose big title hands over to a slim pinned one as it
/// scrolls away. The strip is a fixed-height layer over the top of the list:
/// scrolling only changes its opacity, its scale and a vertical translation
/// (all compositor work, no layout per frame), and the scroll position is read
/// from scroll notifications into a [ValueNotifier], never through `setState`,
/// and the list keeps its own (primary) scroll controller. With reduce motion
/// the strip simply appears once the title is gone.
class ScrollCompress extends StatefulWidget {
  const ScrollCompress({
    super.key,
    required this.title,
    required this.style,
    required this.side,
    required this.child,
    this.start = from,
    this.end = to,
  });

  /// The title shown in the strip once the big one has scrolled away.
  final String title;
  final TextStyle style;

  /// Left and right padding of the strip (the screen's side padding).
  final double side;

  /// The scrolling list.
  final Widget child;

  /// The strip's height.
  static const double height = 40;

  /// Scroll offsets between which the strip comes in, by default: for a list
  /// whose big title sits near the top. A list with more above its title
  /// passes its own [start] and [end].
  static const double from = 70;
  static const double to = 130;

  /// The offsets this strip comes in between.
  final double start;
  final double end;

  /// How far in the strip is at scroll [offset]: 0 before [from], 1 from [to].
  static double progress(
    double offset, {
    double from = ScrollCompress.from,
    double to = ScrollCompress.to,
  }) => ((offset - from) / (to - from)).clamp(0.0, 1.0);

  @override
  State<ScrollCompress> createState() => _ScrollCompressState();
}

class _ScrollCompressState extends State<ScrollCompress> {
  /// The list's scroll offset, as the last notification said.
  final _offset = ValueNotifier<double>(0);

  bool _onMetrics(int depth, ScrollMetrics m) {
    if (depth == 0 && m.axis == Axis.vertical) {
      _offset.value = m.pixels;
    }
    return false;
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        // A list that gets shorter clamps its offset without a scroll
        // notification: the metrics one is how the strip learns it is home.
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _onMetrics(n.depth, n.metrics),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) => _onMetrics(n.depth, n.metrics),
            child: widget.child,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: ScrollCompress.height,
          child: AnimatedBuilder(
            animation: _offset,
            builder: (context, _) {
              var t = ScrollCompress.progress(
                _offset.value,
                from: widget.start,
                to: widget.end,
              );
              if (still) t = t >= 1 ? 1 : 0;
              if (t == 0) return const SizedBox.shrink();
              // The real title stays in the list for a screen reader.
              return ExcludeSemantics(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: Opacity(
                      opacity: t,
                      child: Transform.translate(
                        key: const Key('live.compress'),
                        offset: Offset(0, -10 * (1 - t)),
                        child: Container(
                          decoration: const BoxDecoration(
                            color: Ledger.bg,
                            border: Border(
                              bottom: BorderSide(color: Ledger.divider),
                            ),
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: widget.side,
                          ),
                          alignment: Alignment.centerLeft,
                          child: Transform.scale(
                            scale: 0.85 + 0.15 * t,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: widget.style,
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
      ],
    );
  }
}
