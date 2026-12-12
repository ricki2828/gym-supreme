import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart' show Ledger, LedgerType;
import 'package:supreme_visuals/supreme_visuals.dart';

import 'supreme_theme.dart';

/// Gym's colours and type for the shared visuals (packages/supreme_visuals).
/// The kit holds no colour; Run and Health give theirs the same way. Data
/// colours (the lanes) are [Ledger.push], [Ledger.pull] and [Ledger.legs].
abstract final class GymVisualLook {
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  /// On a white card.
  static final VisualLook card = VisualLook(
    ink: Ledger.text,
    inkMuted: Ledger.text2,
    rail: Ledger.card2,
    surface: Ledger.card,
    accent: SupremeColors.gym,
    ghost: Ledger.text3.withValues(alpha: 0.45),
    up: Ledger.success,
    upSoft: Ledger.success.withValues(alpha: 0.12),
    down: Ledger.error,
    downSoft: Ledger.error.withValues(alpha: 0.10),
    neutralSoft: Ledger.card2,
    label: LedgerType.kicker(Ledger.text2).copyWith(fontSize: 11, height: 1.2),
    value: LedgerType.caption(Ledger.text)
        .copyWith(fontWeight: FontWeight.w700, fontFeatures: _tabular),
  );

  /// On the hero's blush: the hero's own inks, rails tinted from them.
  static final VisualLook hero = card.copyWith(
    ink: Ledger.heroInk,
    inkMuted: Ledger.heroInkMuted,
    rail: Ledger.heroInkMuted.withValues(alpha: 0.16),
    surface: SupremeColors.gymSoft,
    ghost: Ledger.heroInkMuted.withValues(alpha: 0.40),
    neutralSoft: Ledger.card,
    label: LedgerType.kicker(Ledger.heroInkMuted)
        .copyWith(fontSize: 11, height: 1.2),
    value: LedgerType.caption(Ledger.heroInk)
        .copyWith(fontWeight: FontWeight.w700, fontFeatures: _tabular),
  );
}
