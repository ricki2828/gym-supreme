import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart' show Ledger;

/// The shared Supreme design system (light, warm paper), Gym's variant.
/// Screens opt in with [SupremeSurface]; fonts are not part of it yet.
abstract final class SupremeColors {
  static const Color bgPaper = Color(0xFFF6F6F2);
  static const Color bgCard = Color(0xFFFFFFFF);
  static const Color bgStone = Color(0xFFECEAE2);
  static const Color ink900 = Color(0xFF111317);
  static const Color ink600 = Color(0xFF5C626E);

  /// Between the two inks: a live row's second line, so a muted row still
  /// reads greyer than a live one.
  static const Color ink700 = Color(0xFF4A4F5C);
  static const Color line200 = Color(0xFFE2DFD6);
  static const Color glintLime = Color(0xFFC6F442);
  static const Color ok = Color(0xFF179A5A);

  /// [ok] dark enough for small text on [bgStone] (4.5:1).
  static const Color okText = Color(0xFF176C3C);
  static const Color warn = Color(0xFFE59A1E);
  static const Color err = Color(0xFFDC3545);

  static const Color gym = Color(0xFFDC3693);
  static const Color gymSoft = Color(0xFFFCE7F3);

  static const Color pullSoft = Color(0xFFE6EEFE);

  /// The soft hero tint of an accent: the system's own washes where it has
  /// one, else the accent at 12% on white.
  static Color wash(Color accent) => switch (accent) {
    gym || Ledger.push => gymSoft,
    Ledger.pull => pullSoft,
    _ => Color.alphaBlend(accent.withValues(alpha: 0.12), bgCard),
  };
}

/// 4 dp grid, radii and touch targets.
abstract final class SupremeShapes {
  static const double rSm = 12;
  static const double rMd = 20;
  static const double rLg = 28;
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
    accent: SupremeColors.gym,
    accentSoft: SupremeColors.gymSoft,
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
