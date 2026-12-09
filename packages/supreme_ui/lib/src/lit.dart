import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ledger.dart';
import 'theme.dart';

/// LIT: Gym Supreme's colour names. The neutrals map to the Ledger light
/// tokens (ground = canvas, ink = primary text, and so on) so every existing
/// call site follows the theme. Five session type colours; cyan is earned:
/// personal bests only, never a session type.
///
/// Text or icons ON a pastel or type-colour surface use [onColour], never
/// [ink] (which is now near-black on light, so use the label helper for dark type colours).
abstract final class Lit {
  // Ground and ink
  static const Color ground = Ledger.bg;
  static const Color ink = Ledger.text;
  static const Color inkSecondary = Ledger.text2;
  static const Color inkQuiet = Ledger.text3;
  static const Color hair = Ledger.divider;

  /// Cards and nested wells (were white / ground).
  static const Color card = Ledger.card;
  static const Color card2 = Ledger.card2;

  /// Dark ink for text and icons on pastel / hero surfaces.
  static const Color onColour = Color(0xFF121417);

  /// Label on a [ink] fill (selected pills, mixed-session fallbacks).
  static const Color onInk = Ledger.bg;

  // Session types. Selection takes the type's colour; a mixed pick uses ink.
  static const Color push = Ledger.push;

  /// Mid blue, moved off ice blue: ice sat too close to PB cyan (plan 18).
  static const Color pull = Ledger.pull;
  static const Color legs = Ledger.legs;
  static const Color engine = Ledger.engine;
  static const Color core = Ledger.core;

  /// Rest screen: sand, deliberately none of the type colours or PB cyan, so
  /// a Pull day's rest no longer reads as the Pull set screen it follows.
  static const Color rest = Color(0xFFE4DDCB);

  /// Personal bests only.
  static const Color pb = Color(0xFF19E6FF);
  static const Color pbInk = Color(0xFF06252B);

  /// PB cyan as TEXT or an icon on a white card: the fill cyan is 1.4:1
  /// there, this is the light-ground accent (#007E93, 4.6:1).
  static const Color pbText = Color(0xFF007E93);

  static const List<Color> sessionTypes = [push, pull, legs, engine, core];
}

/// Gym Supreme's app theme: the Run Supreme light theme re-pointed at the
/// Ledger surfaces. Scaffold, bars, sheets, dialogs, snackbars, fields,
/// switches and chips all come from Ledger tokens.
ThemeData gymTheme() {
  final base = runSoloTheme(brightness: Brightness.light);
  final scheme = base.colorScheme.copyWith(
    primary: Ledger.text,
    onPrimary: Ledger.bg,
    secondary: Ledger.text2,
    onSecondary: Ledger.bg,
    secondaryContainer: Ledger.text,
    onSecondaryContainer: Ledger.bg,
    surface: Ledger.bg,
    onSurface: Ledger.text,
    onSurfaceVariant: Ledger.text2,
    surfaceContainer: Ledger.card,
    surfaceContainerLow: Ledger.card,
    surfaceContainerHigh: Ledger.card2,
    surfaceContainerHighest: Ledger.card2,
    surfaceContainerLowest: Ledger.bg,
    outline: Ledger.text3,
    outlineVariant: Ledger.divider,
    error: Ledger.error,
    onError: Ledger.bg,
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: Ledger.bg,
    canvasColor: Ledger.bg,
    dividerColor: Ledger.divider,
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Ledger.bg,
      foregroundColor: Ledger.text,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Ledger.bg,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Ledger.bg,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarDividerColor: Ledger.bg,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Ledger.card,
      indicatorColor: Ledger.card2,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(color: Ledger.text2, fontSize: 12),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? Ledger.text : Ledger.text3,
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Ledger.card,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(color: Ledger.text, fontSize: 20),
      contentTextStyle: TextStyle(color: Ledger.text2, fontSize: 15),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Ledger.card,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: Ledger.card,
    ),
    cardTheme: base.cardTheme.copyWith(color: Ledger.card),
    popupMenuTheme: PopupMenuThemeData(
      color: Ledger.card2,
      surfaceTintColor: Colors.transparent,
      textStyle: TextStyle(color: Ledger.text, fontSize: 15),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Ledger.card2,
      contentTextStyle: TextStyle(color: Ledger.text, fontSize: 15),
      actionTextColor: Ledger.text,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Ledger.card,
      hintStyle: TextStyle(color: Ledger.text3),
      labelStyle: TextStyle(color: Ledger.text2),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(LedgerRadius.button),
        borderSide: const BorderSide(color: Ledger.divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(LedgerRadius.button),
        borderSide: const BorderSide(color: Ledger.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(LedgerRadius.button),
        borderSide: const BorderSide(color: Ledger.text, width: 1.5),
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: Ledger.text,
      selectionColor: Color(0x554A4F5C),
      selectionHandleColor: Ledger.text,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Ledger.bg : Ledger.text2,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Ledger.text : Ledger.card2,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Ledger.text : Ledger.text3,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Ledger.card2,
      selectedColor: Ledger.text,
      labelStyle: TextStyle(color: Ledger.text),
      secondaryLabelStyle: TextStyle(color: Ledger.bg),
      checkmarkColor: Ledger.bg,
      side: const BorderSide(color: Ledger.divider),
    ),
    dividerTheme: const DividerThemeData(color: Ledger.divider),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Ledger.text,
      linearTrackColor: Ledger.card2,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Ledger.text),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Ledger.text,
        side: const BorderSide(color: Ledger.text3),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Ledger.text,
        foregroundColor: Ledger.bg,
        minimumSize: const Size.fromHeight(64),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LedgerRadius.button),
        ),
        textStyle: RunSoloType.title28,
      ),
    ),
  );
}
