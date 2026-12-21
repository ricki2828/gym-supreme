import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

/// The two numbers on the live screen that change every second: the session
/// clock and the rest countdown. Everything else on the screen moves only on
/// a real change, so the 1 Hz tick publishes these and rebuilds nothing but
/// the widgets that show them.
@immutable
class LiveClock {
  const LiveClock(this.elapsedS, this.restLeftS);
  final int elapsedS;

  /// Null when no rest is running.
  final int? restLeftS;

  @override
  bool operator ==(Object other) =>
      other is LiveClock &&
      other.elapsedS == elapsedS &&
      other.restLeftS == restLeftS;

  @override
  int get hashCode => Object.hash(elapsedS, restLeftS);
}

/// Hands the controller's [LiveClock] to the live screen's clock widgets. It
/// is a plain InheritedWidget: a new value does not rebuild its dependents,
/// only the [LiveClockBuilder]s listening to it.
class LiveClockScope extends InheritedWidget {
  const LiveClockScope({super.key, required this.clock, required super.child});
  final ValueListenable<LiveClock> clock;

  static ValueListenable<LiveClock>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiveClockScope>()?.clock;

  @override
  bool updateShouldNotify(LiveClockScope old) => !identical(old.clock, clock);
}

/// Builds from the scope's clock, rebuilding only itself each second. With no
/// scope (a screen built from a view alone, as in tests) it shows [fallback].
class LiveClockBuilder extends StatelessWidget {
  const LiveClockBuilder({
    super.key,
    required this.fallback,
    required this.builder,
  });
  final LiveClock fallback;
  final Widget Function(BuildContext context, LiveClock clock) builder;

  @override
  Widget build(BuildContext context) {
    final clock = LiveClockScope.maybeOf(context);
    if (clock == null) return builder(context, fallback);
    return ValueListenableBuilder<LiveClock>(
      valueListenable: clock,
      builder: (context, c, _) => builder(context, c),
    );
  }
}
