import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:supreme_kit/supreme_kit.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'press_weight.dart' show tapSpring;

/// The four tabs. The selected one's inner lane runs one lap and stays in the
/// accent. One icon serves both states, so it is kept across the select.
List<NavigationDestination> laneTabs(int selected) => [
  for (final (i, (icon, label)) in const [
    (LaneIcons.home, 'Today'),
    (LaneIcons.history, 'History'),
    (LaneIcons.progress, 'Progress'),
    (LaneIcons.settings, 'Settings'),
  ].indexed)
    NavigationDestination(
      icon: LaneIconLap(
        icon,
        on: i == selected,
        size: 28,
        color: i == selected ? Ledger.text : Ledger.text3,
        accent: Ledger.accent,
      ),
      label: label,
    ),
];

/// The bottom tab bar with a selection pill that glides between tabs on the
/// tap spring ([MotionSprings.tap]). The pill sits behind a transparent
/// [NavigationBar] and moves by translation only, measured once from the bar's
/// width, so a tap lays nothing out. Reduce motion: it jumps.
class GlideNavBar extends StatefulWidget {
  const GlideNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<NavigationDestination> destinations;

  /// The pill's size inside one destination's slot.
  static const double barHeight = 80;
  static const double pillHeight = 56;
  static const double pillInset = 10;

  @override
  State<GlideNavBar> createState() => _GlideNavBarState();
}

class _GlideNavBarState extends State<GlideNavBar>
    with SingleTickerProviderStateMixin {
  // The pill's position in tabs: 0 is the first slot, 1 the next.
  late final AnimationController _at = AnimationController.unbounded(
    vsync: this,
    value: widget.selectedIndex.toDouble(),
  );

  @override
  void didUpdateWidget(GlideNavBar old) {
    super.didUpdateWidget(old);
    if (old.selectedIndex == widget.selectedIndex) return;
    final to = widget.selectedIndex.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _at.value = to;
      return;
    }
    _at.animateWith(SpringSimulation(tapSpring, _at.value, to, _at.velocity));
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.destinations.length;
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: Ledger.card)),
        // The pill, behind the bar. Its own layer: it moves, the bar does not.
        Positioned.fill(
          // The same horizontal insets as the bar's own SafeArea (cutouts).
          child: SafeArea(
            top: false,
            bottom: false,
            child: IgnorePointer(
              child: LayoutBuilder(
                builder: (context, box) {
                  final slot = box.maxWidth / n;
                  return RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _at,
                      builder: (context, _) => Align(
                        alignment: Alignment.topLeft,
                        child: Transform.translate(
                          offset: Offset(
                            _at.value * slot + GlideNavBar.pillInset,
                            (GlideNavBar.barHeight - GlideNavBar.pillHeight) /
                                2,
                          ),
                          child: Container(
                            key: const Key('tabs.pill'),
                            width: slot - 2 * GlideNavBar.pillInset,
                            height: GlideNavBar.pillHeight,
                            decoration: BoxDecoration(
                              color: Ledger.card2,
                              borderRadius: BorderRadius.circular(
                                LedgerRadius.button,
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
        ),
        NavigationBar(
          height: GlideNavBar.barHeight,
          backgroundColor: Colors.transparent,
          indicatorColor: Colors.transparent,
          selectedIndex: widget.selectedIndex,
          onDestinationSelected: widget.onSelected,
          destinations: widget.destinations,
        ),
      ],
    );
  }
}

/// A tab's body fading in over 120 ms when it is swapped in; the old tab is
/// gone at once, so nothing is on screen twice. Not on first show, and not
/// with reduce motion.
class TabFadeIn extends StatefulWidget {
  const TabFadeIn({super.key, required this.child, this.first = false});
  final Widget child;

  /// The tab the app opened on: no fade.
  final bool first;

  @override
  State<TabFadeIn> createState() => _TabFadeInState();
}

class _TabFadeInState extends State<TabFadeIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    value: widget.first ? 1 : 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.value == 0 && !_c.isAnimating) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  late final Animation<double> _opacity = _c.drive(
    CurveTween(curve: LedgerMotion.curve),
  );

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}
