import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart';
import 'package:supreme_ui/supreme_ui.dart' show Ledger, LedgerType;

/// Gym's colours and type for the Lanes kit (packages/supreme_kit), which
/// holds none of its own.
final KitLook gymKitLook = KitLook(
  ink: Ledger.heroInk,
  inkMuted: Ledger.heroInkMuted,
  inkQuiet: Ledger.text3,
  ground: Ledger.bg,
  surface: Ledger.card,
  hero: Ledger.hero,
  onInk: Ledger.card,
  accent: Ledger.accent,
  onAccent: Ledger.card,
  lapOuter: Ledger.hero,
  lapInner: Ledger.accent,
  quietFill: Ledger.card2,
  rail: Ledger.heroInk.withValues(alpha: 0.16),
  toggleOff: Ledger.text3,
  zones: Ledger.zones,
  glint: Ledger.glintLime,
  display: LedgerType.displayM().copyWith(
    fontWeight: FontWeight.w800,
    height: 0.92,
    leadingDistribution: TextLeadingDistribution.even,
  ),
  body: LedgerType.bodyText(),
);
