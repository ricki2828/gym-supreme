import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

/// Ledger: the shared light direction for Run, Health and Gym Supreme.
/// Source of truth: docs/design/ledger-spec.md (v2 light, sections 1-4). Change the spec first, then this file. Contrast ratios for
/// every pair are in the spec; nothing here may be used off those pairs.
abstract final class Ledger {
  // Surfaces
  static const Color bg = Color(0xFFF6F6F2);
  static const Color card = Color(0xFFFFFFFF);
  static const Color card2 = Color(0xFFECEAE2);
  static const Color divider = Color(0xFFE2DFD6);

  // Text (AA on bg, card and card2)
  static const Color text = Color(0xFF111317);
  static const Color text2 = Color(0xFF4A4F5C);
  static const Color text3 = Color(0xFF626878);

  // Status
  /// One step darker than Run's #1B7A44, which is 4.45:1 on the warm card2.
  static const Color success = Color(0xFF1A7842);
  static const Color warning = Color(0xFF8A6100);
  static const Color error = Color(0xFFC42B2B);
  static const Color onZoneLight = Color(0xFFFFFFFF);

  // Gym hero: one pastel tile per screen, ink on it, never text on bg.
  static const Color hero = Color(0xFFF6CBE0);
  static const Color heroInk = Color(0xFF160E14);
  static const Color heroInkMuted = Color(0xFF5C3D4D);

  /// Workout-type colours: DATA ONLY (chips, chart marks, body-map fills,
  /// legend dots). Never a screen or card background. Labels on them use
  /// [typeLabel]. Light set from spec v2 section 4: a 10 px dot on a card2 chip; bars and body-map use the hex.
  static const Color push = Color(0xFFC41E83);
  static const Color pull = Color(0xFF2F6BDB);
  static const Color legs = Color(0xFF2E8F1F);
  static const Color core = Color(0xFFD9702E);
  static const Color engine = Color(0xFF7A35CC);
  static const Color typeLabel = Color(0xFF111317);

  // Gym accent (the pink of the hero tile, DONE press, COACH rows). Merged from
  // the old SupremeColors in the Stage 4 palette consolidation; the same pink
  // as [push] since 29-Dec, dark enough for a white label (5.44:1). Kickers
  // stay [text2].
  static const Color accent = Color(0xFFC41E83);
  static const Color accentSoft = Color(0xFFFCE7F3);
  static const Color pullSoft = Color(0xFFE6EEFE);

  /// The lime of a new best.
  static const Color glintLime = Color(0xFFC6F442);

  /// The soft hero tint of an accent: the system's own washes where it has
  /// one, else the accent at 12% on white.
  static Color wash(Color a) => switch (a) {
    accent || push => accentSoft,
    pull => pullSoft,
    _ => Color.alphaBlend(a.withValues(alpha: 0.12), card),
  };

  /// The track under a bar in a data colour: [card2], or [bg] for one that
  /// misses 3:1 there (Core is 2.76; spec section 4).
  static Color trackUnder(Color mark) {
    final on = card2.computeLuminance() + 0.05;
    return on / (mark.computeLuminance() + 0.05) >= 3 ? card2 : bg;
  }

  /// Text colour on a data colour: white or black, whichever contrasts more
  /// (Legs only reaches 4.5:1 with one of the two; `text` misses).
  static Color labelOn(Color c) {
    final l = c.computeLuminance();
    final onWhite = 1.05 / (l + 0.05);
    final onBlack = (l + 0.05) / 0.05;
    return onWhite >= onBlack ? onZoneLight : const Color(0xFF000000);
  }

  /// Card and hero shadow (spec v2 section 1): white on bg is only 1.08:1.
  static const List<BoxShadow> shadowCard = [
    BoxShadow(color: Color(0x14111317), blurRadius: 3, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x0A111317), blurRadius: 16, offset: Offset(0, 6)),
  ];

  /// Zone ramp Z1-Z5, data only. [zoneLabel] gives the text colour on each.
  static const List<Color> zones = [
    Color(0xFF2F6DB5),
    Color(0xFF2E9E5B),
    Color(0xFFBE8500),
    Color(0xFFE86A1C),
    Color(0xFFD6283B),
  ];
  static const List<Color> zoneLabel = [
    onZoneLight,
    text,
    text,
    text,
    onZoneLight,
  ];
}

abstract final class LedgerRadius {
  static const double card = 20;
  static const double hero = 28;
  static const double button = 16;
  static const double chip = 8;
}

abstract final class LedgerSpace {
  static const double grid = 4;
  static const double cardGap = 12;
  static const double cardPad = 18;
  static const double heroPad = 22;
  static const double rowMin = 56;
  static const double listRowMin = 60;
  static const double primaryButtonMin = 56;
  static const double secondaryButtonMin = 48;

  /// Screen side padding: 20, or 16 below 380 logical px wide.
  static double screenSide(double width) => width < 380 ? 16 : 20;
}

abstract final class LedgerMotion {
  static const Duration standard = Duration(milliseconds: 270);
  static const Duration feedback = Duration(milliseconds: 150);
  static const Curve curve = Cubic(0.22, 1, 0.36, 1);
  static const Duration heroAdvance = Duration(milliseconds: 3000);
  static const Duration heroResumeAfterTouch = Duration(milliseconds: 5000);
  static const Duration barRise = Duration(milliseconds: 500);
  static const Duration barStagger = Duration(milliseconds: 60);
  static const Duration reduceMotionFade = Duration(milliseconds: 150);
}

/// Type scale (spec section 2). Sizes are logical px; line height is given
/// in px in the spec and converted to a ratio here. Uppercase styles
/// (title, kicker, button) need the caller to upper-case the string.
/// Tabular figures on display styles only (spec section 2): prose keeps
/// proportional figures.
abstract final class LedgerType {
  static const String display = 'Barlow Condensed';
  static const String body = 'Plus Jakarta Sans';
  static const List<FontFeature> _tnum = [FontFeature.tabularFigures()];

  static TextStyle _s(
    String family,
    double size,
    double height,
    FontWeight weight, {
    double tracking = 0,
    Color color = Ledger.text,
  }) => TextStyle(
    fontFamily: family,
    fontSize: size,
    height: height / size,
    fontWeight: weight,
    letterSpacing: tracking,
    color: color,
    fontFeatures: family == display ? _tnum : const [],
  );

  static TextStyle displayXL([Color c = Ledger.text]) =>
      _s(display, 96, 88, FontWeight.w800, color: c);
  static TextStyle displayL([Color c = Ledger.text]) =>
      _s(display, 64, 60, FontWeight.w800, color: c);
  static TextStyle displayM([Color c = Ledger.text]) =>
      _s(display, 44, 44, FontWeight.w700, color: c);
  static TextStyle displayS([Color c = Ledger.text]) =>
      _s(display, 30, 32, FontWeight.w700, color: c);
  static TextStyle title([Color c = Ledger.text]) =>
      _s(display, 28, 30, FontWeight.w800, tracking: 0.5, color: c);
  static TextStyle kicker([Color c = Ledger.text2]) =>
      _s(body, 12, 16, FontWeight.w700, tracking: 1.2, color: c);
  static TextStyle bodyL([Color c = Ledger.text]) =>
      _s(body, 17, 24, FontWeight.w600, color: c);
  static TextStyle bodyText([Color c = Ledger.text]) =>
      _s(body, 15, 21, FontWeight.w400, color: c);
  static TextStyle caption([Color c = Ledger.text2]) =>
      _s(body, 13, 18, FontWeight.w500, color: c);
  static TextStyle button([Color c = Ledger.heroInk]) =>
      _s(display, 22, 24, FontWeight.w800, tracking: 0.5, color: c);
}
