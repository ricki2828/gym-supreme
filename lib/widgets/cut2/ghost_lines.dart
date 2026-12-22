import 'package:flutter/material.dart';
import 'package:gym_engine/cut2.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

/// Ghost line under the current set, inside the gym hero tile
/// (LiveScreen.setExtra, R6): `ink` on the hero, never on the canvas.
/// Renders nothing when there is no ghost (first session at this gym).
class GhostSetLine extends StatelessWidget {
  const GhostSetLine({super.key, required this.line, this.perHand = false});

  final SetGhostLine? line;
  final bool perHand;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final text = l == null ? null : ghostSetText(l, perHand: perHand);
    if (l == null || text == null) return const SizedBox.shrink();
    // Icons, not ▲/▼: the bundled fonts lack those glyphs (tofu).
    final icon = switch (l.verdict) {
      GhostVerdict.ahead => LaneIcons.trendUp,
      GhostVerdict.behind => LaneIcons.trendDown,
      _ => null,
    };
    const ink = Ledger.text;
    // Alpha 0.92 (a11y #109): the hero ink, barely dimmed.
    final colour = ink.withValues(alpha: 0.92);
    return Semantics(
      label: ghostSetSemantics(l),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            // Space kept when there is no arrow, so the lines align.
            SizedBox(
              width: 22,
              child: icon == null ? null : LaneIcon(icon, size: 18, color: ink),
            ),
            Flexible(
              child: Text(
                text,
                style: LedgerType.bodyText(colour)
                    .copyWith(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Session-total line (N3) for the post-workout screen
/// (PostWorkoutScreen.totalExtra) and the live screen. Hidden when null.
class GhostTotalLine extends StatelessWidget {
  const GhostTotalLine({
    super.key,
    required this.total,
    this.ink = Ledger.text,
  });

  final SessionGhostTotal? total;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final text = sessionTotalText(total);
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: LedgerType.bodyText(ink).copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}
