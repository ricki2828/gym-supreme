import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart' show Ledger, LedgerRadius;

/// 4 dp grid, radii and touch targets.
abstract final class SupremeShapes {
  static const double rSm = 12;
  static const double rMd = LedgerRadius.card;
  static const double rLg = LedgerRadius.hero;
  static const double rPill = 999;
  static const double gutter = 16;
  static const double cardGap = 12;
  static const double cardPad = 16;
  static const double heroPad = 20;
  static const double target = 48;
  static const double cta = 56;
}

/// Marks a subtree as drawn in the system; shared widgets read it.
class SupremeTheme extends ThemeExtension<SupremeTheme> {
  const SupremeTheme({required this.accent, required this.accentSoft});
  final Color accent;
  final Color accentSoft;

  static const gym = SupremeTheme(
    accent: Ledger.accent,
    accentSoft: Ledger.accentSoft,
  );

  static SupremeTheme? maybeOf(BuildContext context) =>
      Theme.of(context).extension<SupremeTheme>();

  @override
  SupremeTheme copyWith({Color? accent, Color? accentSoft}) => SupremeTheme(
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
  );

  @override
  SupremeTheme lerp(SupremeTheme? other, double t) => other == null
      ? this
      : SupremeTheme(
          accent: Color.lerp(accent, other.accent, t)!,
          accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
        );
}

/// Everything under [child] uses the system's card, button and divider looks.
class SupremeSurface extends StatelessWidget {
  const SupremeSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        extensions: [...theme.extensions.values, SupremeTheme.gym],
      ),
      child: child,
    );
  }
}
