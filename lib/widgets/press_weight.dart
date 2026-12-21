import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// The spring a tap rides ([MotionSprings.tap]: mass 1, stiffness 500,
/// damping 30), as a [SpringDescription].
SpringDescription get tapSpring => SpringDescription(
  mass: MotionSprings.tap.mass,
  stiffness: MotionSprings.tap.stiffness,
  damping: MotionSprings.tap.damping,
);

/// Gives a big button weight: it sinks to [pressedScale] the moment a finger
/// lands and springs back, with one small overshoot, when it lifts. It listens
/// to raw pointers, so it never takes a tap from the button inside, and it
/// moves by transform only. Reduce motion: no movement.
class PressWeight extends StatefulWidget {
  const PressWeight({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = 0.97,
  });
  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<PressWeight> createState() => _PressWeightState();
}

class _PressWeightState extends State<PressWeight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _s = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  @override
  void didUpdateWidget(PressWeight old) {
    super.didUpdateWidget(old);
    // Disabled mid-press: let go of the finger's weight.
    if (!widget.enabled && (_s.isAnimating || _s.value != 1)) _s.value = 1;
  }

  void _to(double scale) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      // A lift or cancel must still land at 1, never leave it sunk.
      if (_s.value != 1) _s.value = 1;
      return;
    }
    _s.animateWith(SpringSimulation(tapSpring, _s.value, scale, _s.velocity));
  }

  @override
  void dispose() {
    _s.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _to(widget.pressedScale),
    onPointerUp: (_) => _to(1),
    onPointerCancel: (_) => _to(1),
    child: AnimatedBuilder(
      animation: _s,
      child: widget.child,
      // Always a Transform, even at 1: swapping it in and out would rebuild
      // the button's element mid-press and drop the tap.
      builder: (context, child) => Transform.scale(
        key: const Key('press.weight'),
        scale: _s.value,
        child: child,
      ),
    ),
  );
}
