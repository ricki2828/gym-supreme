import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/view_models.dart' show LoadUnit;
import 'ledger/ledger_widgets.dart';
import 'rest_stats_full.dart';

/// What the sheet draws: a lift's name, unit and numbers. [stats] null: the
/// history could not be read.
typedef LiftStatsView = ({String name, LoadUnit unit, eng.RestStats? stats});

/// The rest screen's STATS for any lift, before its first set (or during it).
/// Looking only: it logs nothing and starts nothing. [view] is read again on
/// every change of [listenable].
Future<void> showLiftStatsSheet(
  BuildContext context, {
  required LiftStatsView Function() view,
  required int Function() nowMs,
  required int tzOffsetMin,
  Listenable? listenable,
  bool repsBest = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Ledger.bg,
  builder: (_) {
    Widget sheet() {
      final v = view();
      return LiftStatsSheet(
        name: v.name,
        unit: v.unit,
        stats: v.stats,
        nowMs: nowMs(),
        tzOffsetMin: tzOffsetMin,
        repsBest: repsBest,
      );
    }

    return listenable == null
        ? sheet()
        : ListenableBuilder(listenable: listenable, builder: (_, _) => sheet());
  },
);

class LiftStatsSheet extends StatelessWidget {
  const LiftStatsSheet({
    super.key,
    required this.name,
    required this.unit,
    required this.stats,
    required this.nowMs,
    required this.tzOffsetMin,
    this.repsBest = false,
  });
  final bool repsBest;
  final String name;
  final LoadUnit unit;
  final eng.RestStats? stats;
  final int nowMs;
  final int tzOffsetMin;

  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    final s = stats;
    return SafeArea(
      top: false,
      child: Column(
        key: const Key('liftstats.sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, 14, side - 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'LIFT STATS',
                    style: LedgerType.displayXL(Ledger.text)
                        .copyWith(fontSize: 30),
                  ),
                ),
                TextButton(
                  key: const Key('liftstats.close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: TextButton.styleFrom(
                    foregroundColor: Ledger.text,
                    minimumSize: const Size(64, 48),
                  ),
                  child: Text(
                    'Done',
                    style: LedgerType.bodyText(Ledger.text)
                        .copyWith(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(side, 0, side, 12),
              child: s == null
                  ? LedgerCard(
                      child: Text(
                        'The stats for $name could not be read.',
                        style: LedgerType.caption(Ledger.text2),
                      ),
                    )
                  : RestStatsFull(
                      repsBest: repsBest,
                      stats: s,
                      name: name,
                      unit: unit,
                      nowMs: nowMs,
                      tzOffsetMin: tzOffsetMin,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
