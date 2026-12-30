import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../platform/hs_brief.dart';
import 'ledger/ledger_widgets.dart';

/// Today's one Health Supreme row: today's score (a number only when it is
/// for today by the phone's date, else a dash), the change against last week
/// and one plain readiness line. Nothing without a brief. It only informs:
/// the suggested workout never reads it.
class HealthRow extends StatelessWidget {
  const HealthRow({
    super.key,
    required this.brief,
    required this.now,
    required this.onTap,
  });

  final HsBrief? brief;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final read = brief;
    if (read == null) return const SizedBox.shrink();
    // Judged when shown: the day may have turned since it was read.
    final b = hsBriefForToday(read, now);
    final line = hsReadinessLine(b);
    // An older Health Supreme sends no day: no score area at all.
    final hasScore = b.scoreDay != null;
    if (!hasScore && line == null) return const SizedBox.shrink();
    final today = b.scoreDay == hsDayKey(now.toLocal());
    final score = today ? b.score : null;
    final delta = score == null ? null : b.scoreDelta;
    final easy = hsBriefTakeItEasy(b);
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      onTap: onTap,
      label: [
        if (hasScore)
          score == null ? 'No health score today' : 'Health score $score',
        if (delta != null) hsScoreDeltaText(delta),
        ?line,
        'Opens Health Supreme',
      ].join('. '),
      child: LedgerCard(
        key: const Key('today.health'),
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        hasScore ? 'HEALTH SCORE' : 'HEALTH',
                        style: LedgerType.kicker(),
                      ),
                      if (delta != null)
                        Text(
                          hsScoreDeltaText(delta),
                          style: LedgerType.caption(),
                        ),
                    ],
                  ),
                  if (line != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      line,
                      key: const Key('today.health.line'),
                      style: LedgerType.caption(
                        easy ? Ledger.warning : Ledger.text,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (hasScore)
              Text(
                score == null ? '\u2013' : '$score',
                key: const Key('today.health.score'),
                style: LedgerType.displayS(
                  score == null ? Ledger.text3 : Ledger.text,
                ),
              ),
            const LaneIcon(LaneIcons.chevronRight, color: Ledger.text3),
          ],
        ),
      ),
    );
  }
}
