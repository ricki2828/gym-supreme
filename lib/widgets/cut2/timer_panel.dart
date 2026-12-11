import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:gym_engine/cut2.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../ledger/ledger_widgets.dart';
import '../lit_widgets.dart' show BigButton;
import '../../theme/supreme_theme.dart';

/// The running timer block on the live screen (R4). Display only: the cues
/// sound from WorkoutService. The countdown is derived on every frame from
/// [elapsedAt] (the session's anchor), never from an accumulating timer, so
/// it cannot drift from what the service fires.
class TimerPanel extends StatefulWidget {
  const TimerPanel({
    super.key,
    required this.block,
    required this.elapsedAt,
    required this.running,
    this.nowMs = _wallNow,
    this.onStart,
    this.onRound,
    this.onFinish,
    this.accent = Ledger.success,
  });

  final TimerBlock block;

  /// Block time (lead-in included) at a wall-clock instant, e.g.
  /// `(now) => TimerSession.elapsedMs(snapshot, setId, now)`.
  final int Function(int nowMs) elapsedAt;

  /// True while the block clock runs; the panel ticks only then.
  final bool running;

  /// Injectable for tests and goldens.
  final int Function() nowMs;

  final VoidCallback? onStart;

  /// "Round done" tap (marks).
  final VoidCallback? onRound;

  /// Stop early, or log the block at the end.
  final VoidCallback? onFinish;

  /// The running dot beside the phase name. Data, never a fill.
  final Color accent;

  @override
  State<TimerPanel> createState() => _TimerPanelState();
}

int _wallNow() => DateTime.now().millisecondsSinceEpoch;

class _TimerPanelState extends State<TimerPanel>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  int _shownSecond = -1;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(TimerPanel old) {
    super.didUpdateWidget(old);
    _sync();
  }

  bool get _done =>
      widget.block.stateAt(widget.elapsedAt(widget.nowMs())).phase ==
      TimerPhase.done;

  void _sync() {
    if (widget.running && !_done) {
      _ticker ??= createTicker(_onTick);
      if (!_ticker!.isActive) _ticker!.start();
    } else {
      _ticker?.stop();
    }
  }

  void _onTick(Duration _) {
    // Rebuild once per displayed second, not every frame.
    final e = widget.elapsedAt(widget.nowMs());
    // Stop at the end: the anchor stays set until LOG IT, but nothing moves.
    if (widget.block.stateAt(e).phase == TimerPhase.done) _ticker?.stop();
    final s = e ~/ 1000;
    if (s != _shownSecond) setState(() => _shownSecond = s);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.block;
    final elapsed = widget.elapsedAt(widget.nowMs());
    final st = b.stateAt(elapsed);
    final started = widget.running || elapsed > 0;
    final done = st.phase == TimerPhase.done;
    final big = formatClock(
      st.phase == TimerPhase.done ? 0 : st.phaseRemainingMs,
    );
    return LedgerCard(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: widget.running && !done
                      ? widget.accent
                      : SupremeColors.ink600,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  timerPhaseText(b, st),
                  style: LedgerType.kicker(SupremeColors.ink600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // The clock is a plain label (read on focus). Only phase and round
          // changes are announced, never every second.
          Semantics(
            label: '${timerPhaseText(b, st)}, $big left',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                big,
                style: LedgerType.displayXL(SupremeColors.ink900)
                    .copyWith(fontSize: 72),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Semantics(
            liveRegion: started,
            label: started
                ? '${timerPhaseText(b, st)}. ${_roundOnly(b, st)}'
                : b.title,
            excludeSemantics: true,
            child: Text(
              started ? timerRoundText(b, st) : b.title,
              style: LedgerType.bodyText(SupremeColors.ink600)
                  .copyWith(fontFeatures: RunSoloType.tabular)
                  .copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 14),
          if (!started)
            BigButton(
              label: 'START',
              colour: SupremeColors.ink900,
              ink: SupremeColors.bgPaper,
              radius: SupremeShapes.rPill,
              onTap: widget.onStart,
              semanticLabel: 'Start ${b.title}',
            )
          else
            Row(
              children: [
                // Hidden while paused: BigButton has no disabled look.
                if (!done && widget.running && widget.onRound != null) ...[
                  Expanded(
                    child: BigButton(
                      label: 'ROUND',
                      colour: SupremeColors.ink900,
                      ink: SupremeColors.bgPaper,
                      fontSize: 24,
                      radius: SupremeShapes.rPill,
                      onTap: widget.onRound,
                      semanticLabel: 'Round done',
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: BigButton(
                    label: done ? 'LOG IT' : 'STOP',
                    colour: done ? SupremeColors.ink900 : SupremeColors.bgStone,
                    ink: done ? SupremeColors.bgPaper : SupremeColors.ink900,
                    fontSize: 24,
                    radius: SupremeShapes.rPill,
                    onTap: widget.onFinish,
                    semanticLabel: done ? 'Log this block' : 'Stop the block',
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Round and phase only, without the seconds: a live region must change at
/// most once per round, or TalkBack reads the clock every second.
String _roundOnly(TimerBlock b, TimerState s) => switch (s.phase) {
  TimerPhase.done || TimerPhase.leadIn => b.title,
  _ when b.type == TimerType.amrap => b.title,
  _ => 'Round ${s.round} of ${s.rounds}',
};
