import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'supreme_theme.dart';

/// The app's theme: the Supreme design system at app level, so pushed screens,
/// sheets and dialogs inherit it. Built on [gymTheme] for fonts and anything
/// the system does not set. The live workout has its own ([gymLiveTheme]).
ThemeData gymAppTheme() {
  const paper = SupremeColors.bgPaper;
  const card = SupremeColors.bgCard;
  const stone = SupremeColors.bgStone;
  const ink = SupremeColors.ink900;
  const quiet = SupremeColors.ink600;
  const line = SupremeColors.line200;
  const accent = SupremeColors.gym;
  final base = gymTheme();

  BorderRadius round(double r) => BorderRadius.circular(r);
  RoundedRectangleBorder lined(double r) => RoundedRectangleBorder(
    borderRadius: round(r),
    side: const BorderSide(color: line),
  );
  OutlineInputBorder field(Color c, [double width = 1]) => OutlineInputBorder(
    borderRadius: round(SupremeShapes.rSm),
    borderSide: BorderSide(color: c, width: width),
  );
  WidgetStateProperty<Color?> selected(Color on, Color off) =>
      WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? on : off,
      );

  return base.copyWith(
    extensions: [...base.extensions.values, SupremeTheme.gym],
    colorScheme: base.colorScheme.copyWith(
      primary: ink,
      onPrimary: card,
      secondary: quiet,
      secondaryContainer: ink,
      onSecondaryContainer: card,
      tertiary: accent,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: quiet,
      surfaceContainerLowest: paper,
      surfaceContainerLow: card,
      surfaceContainer: card,
      surfaceContainerHigh: stone,
      surfaceContainerHighest: stone,
      outlineVariant: line,
    ),
    scaffoldBackgroundColor: paper,
    canvasColor: paper,
    dividerColor: line,
    dividerTheme: const DividerThemeData(color: line, thickness: 1),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: paper,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: LedgerType.bodyL(ink)
          .copyWith(fontSize: 20, fontWeight: FontWeight.w700),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      // Same size; the selected one is heavier as well as brighter.
      labelTextStyle: WidgetStateProperty.resolveWith((s) {
        final on = s.contains(WidgetState.selected);
        return LedgerType.caption(on ? Ledger.text : Ledger.text3)
            .copyWith(fontWeight: on ? FontWeight.w700 : FontWeight.w600);
      }),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? accent : quiet,
        ),
      ),
    ),
    cardTheme: base.cardTheme.copyWith(
      color: card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: lined(SupremeShapes.rMd),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: quiet,
      textColor: ink,
      minTileHeight: SupremeShapes.target,
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: card,
      modalBackgroundColor: card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SupremeShapes.rLg),
        ),
      ),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: card,
      shape: RoundedRectangleBorder(borderRadius: round(SupremeShapes.rLg)),
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(
      color: card,
      shape: lined(SupremeShapes.rSm),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      backgroundColor: ink,
      contentTextStyle: const TextStyle(color: card, fontSize: 15),
      actionTextColor: card,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: card,
        minimumSize: const Size.fromHeight(SupremeShapes.cta),
        shape: const StadiumBorder(),
        textStyle: RunSoloType.title28,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(64, SupremeShapes.target),
        side: const BorderSide(color: line, width: 1.5),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        shape: const StadiumBorder(),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: stone,
      selectedColor: ink,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: round(SupremeShapes.rSm)),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      fillColor: card,
      border: field(line),
      enabledBorder: field(line),
      focusedBorder: field(ink, 1.5),
    ),
    // Selection and progress take the gym accent; actions stay ink.
    switchTheme: SwitchThemeData(
      thumbColor: selected(card, quiet),
      trackColor: selected(accent, stone),
      trackOutlineColor: selected(accent, quiet),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: selected(accent, Colors.transparent),
      checkColor: const WidgetStatePropertyAll(card),
    ),
    radioTheme: RadioThemeData(fillColor: selected(accent, quiet)),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: accent,
      linearTrackColor: stone,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: ink,
      selectionColor: accent.withValues(alpha: 0.25),
      selectionHandleColor: accent,
    ),
  );
}

/// The live workout in the Supreme system. Colour and shape only: it is built
/// on [gymTheme], so every size (the 64 dp filled button, list rows, type)
/// stays as it was for a glance mid-set.
ThemeData gymLiveTheme() {
  const paper = SupremeColors.bgPaper;
  const card = SupremeColors.bgCard;
  const stone = SupremeColors.bgStone;
  const ink = SupremeColors.ink900;
  const quiet = SupremeColors.ink600;
  const line = SupremeColors.line200;
  final base = gymTheme();
  final app = gymAppTheme();
  InputBorder edge(InputBorder? of, Color colour, [double width = 1]) =>
      of!.copyWith(
        borderSide: BorderSide(color: colour, width: width),
      );

  return base.copyWith(
    extensions: [...base.extensions.values, SupremeTheme.gym],
    colorScheme: base.colorScheme.copyWith(
      primary: ink,
      onPrimary: card,
      secondary: quiet,
      secondaryContainer: ink,
      onSecondaryContainer: card,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: quiet,
      surfaceContainerLowest: paper,
      surfaceContainerLow: card,
      surfaceContainer: card,
      surfaceContainerHigh: stone,
      surfaceContainerHighest: stone,
      outline: quiet,
      outlineVariant: line,
    ),
    scaffoldBackgroundColor: paper,
    canvasColor: paper,
    dividerColor: line,
    dividerTheme: const DividerThemeData(color: line),
    dialogTheme: app.dialogTheme.copyWith(
      titleTextStyle: base.dialogTheme.titleTextStyle?.copyWith(color: ink),
      contentTextStyle: base.dialogTheme.contentTextStyle?.copyWith(
        color: quiet,
      ),
    ),
    bottomSheetTheme: app.bottomSheetTheme,
    popupMenuTheme: base.popupMenuTheme.copyWith(
      color: card,
      textStyle: base.popupMenuTheme.textStyle?.copyWith(color: ink),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SupremeShapes.rSm),
        side: const BorderSide(color: line),
      ),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      backgroundColor: ink,
      contentTextStyle: base.snackBarTheme.contentTextStyle?.copyWith(
        color: card,
      ),
      actionTextColor: card,
    ),
    // The entry boxes keep their size and corners; colours only.
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      fillColor: card,
      hintStyle: base.inputDecorationTheme.hintStyle?.copyWith(color: quiet),
      labelStyle: base.inputDecorationTheme.labelStyle?.copyWith(color: quiet),
      border: edge(base.inputDecorationTheme.border, line),
      enabledBorder: edge(base.inputDecorationTheme.enabledBorder, line),
      focusedBorder: edge(base.inputDecorationTheme.focusedBorder, ink, 1.5),
    ),
    textButtonTheme: app.textButtonTheme,
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: const BorderSide(color: line, width: 1.5),
        shape: const StadiumBorder(),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style!.copyWith(
        backgroundColor: const WidgetStatePropertyAll(ink),
        foregroundColor: const WidgetStatePropertyAll(card),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
      ),
    ),
  );
}

/// The live workout's theme. Wrap the route, not the screen: its sheets and
/// dialogs are opened with a context above the screen and capture the theme
/// from there.
class LiveTheme extends StatelessWidget {
  const LiveTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Theme(data: gymLiveTheme(), child: child);
}
