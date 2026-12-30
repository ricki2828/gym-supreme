import 'package:flutter/material.dart';
import 'package:gym_engine/cut2.dart';
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, LaneIconData, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../widgets/ledger/ledger_widgets.dart';
import '../../widgets/lit_widgets.dart' show BigButton;

/// Pick a timer block: presets first, then adjust (plan 16 Q9). Pops the
/// chosen [TimerBlock]; null on close. Steppers stop at the block limits.
class TimerPickerScreen extends StatefulWidget {
  const TimerPickerScreen({super.key, this.initial});

  /// Preselected block (e.g. last one used); defaults to the first preset.
  final TimerBlock? initial;

  @override
  State<TimerPickerScreen> createState() => _TimerPickerScreenState();
}

class _TimerPickerScreenState extends State<TimerPickerScreen> {
  late TimerBlock _block = widget.initial ?? timerPresets.first.block;

  /// The AMRAP warning he chose; clamped per cap, never lost when the cap
  /// steps down and back up.
  late int _warnMs = _block.type == TimerType.amrap ? _block.warnMs : 60000;

  /// While true, [_set] only records whether [make] is in range (B61).
  bool _probing = false;
  bool _probeOk = true;

  /// Whether stepping [onDelta] by [d] stays inside the block's limits.
  bool _valid(ValueChanged<int> onDelta, int d) {
    _probing = true;
    _probeOk = true;
    try {
      onDelta(d);
    } finally {
      _probing = false;
    }
    return _probeOk;
  }

  Widget stepper({
    required String label,
    required String value,
    required ValueChanged<int> onDelta,
  }) => _Stepper(
    label: label,
    value: value,
    onDelta: onDelta,
    canDelta: (d) => _valid(onDelta, d),
  );

  void _set(TimerBlock Function() make) {
    if (_probing) {
      try {
        make();
      } on ArgumentError {
        _probeOk = false;
      }
      return;
    }
    try {
      setState(() => _block = make());
    } on ArgumentError {
      // Out of range: keep the last valid block (steppers stop at limits).
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _block;
    return Scaffold(
      backgroundColor: Ledger.bg,
      appBar: AppBar(
        backgroundColor: Ledger.bg,
        elevation: 0,
        leading: IconButton(
          icon: const LaneIcon(LaneIcons.close),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('TIMER', style: LedgerType.title()),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in timerPresets)
                ChoiceChip(
                  label: Text(
                    p.block.title,
                    style: LedgerType.bodyText(
                      p.block == b ? Ledger.bg : Ledger.text,
                    ).copyWith(fontSize: 14),
                  ),
                  backgroundColor: Ledger.card2,
                  side: BorderSide.none,
                  selectedColor: Ledger.text,
                  checkmarkColor: Ledger.bg,
                  selected: p.block == b,
                  onSelected: (_) => _set(() {
                    if (p.block.type == TimerType.amrap) {
                      _warnMs = p.block.warnMs;
                    }
                    return p.block;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 20),
          _TypeRow(
            type: b.type,
            onType: (t) => _set(
              () => switch (t) {
                TimerType.emom => TimerBlock.emom(
                  rounds: 10,
                  leadInMs: b.leadInMs,
                ),
                TimerType.amrap => TimerBlock.amrap(
                  capMs: 12 * 60000,
                  leadInMs: b.leadInMs,
                  warnMs: _warnMs < 12 * 60000 ? _warnMs : 0,
                ),
                TimerType.interval => TimerBlock.interval(
                  workMs: 20000,
                  restMs: 10000,
                  rounds: 8,
                  leadInMs: b.leadInMs,
                ),
              },
            ),
          ),
          const SizedBox(height: 12),
          LedgerCard(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                ...switch (b.type) {
                  TimerType.emom => [
                    stepper(
                      label: 'Rounds',
                      value: '${b.rounds}',
                      onDelta: (d) => _set(
                        () => TimerBlock.emom(
                          rounds: b.rounds + d,
                          periodMs: b.workMs,
                          leadInMs: b.leadInMs,
                        ),
                      ),
                    ),
                    stepper(
                      label: 'Every',
                      value: formatClock(b.workMs),
                      onDelta: (d) => _set(
                        () => TimerBlock.emom(
                          rounds: b.rounds,
                          periodMs: b.workMs + d * 15000,
                          leadInMs: b.leadInMs,
                        ),
                      ),
                    ),
                  ],
                  TimerType.amrap => [
                    stepper(
                      label: 'Cap',
                      value: formatClock(b.capMs),
                      onDelta: (d) => _set(
                        () => TimerBlock.amrap(
                          capMs: b.capMs + d * 60000,
                          leadInMs: b.leadInMs,
                          warnMs: _warnMs < b.capMs + d * 60000 ? _warnMs : 0,
                        ),
                      ),
                    ),
                  ],
                  TimerType.interval => [
                    stepper(
                      label: 'Rounds',
                      value: '${b.rounds}',
                      onDelta: (d) => _set(
                        () => TimerBlock.interval(
                          workMs: b.workMs,
                          restMs: b.restMs,
                          rounds: b.rounds + d,
                          leadInMs: b.leadInMs,
                        ),
                      ),
                    ),
                    stepper(
                      label: 'Work',
                      value: formatClock(b.workMs),
                      onDelta: (d) => _set(
                        () => TimerBlock.interval(
                          workMs: b.workMs + d * 5000,
                          restMs: b.restMs,
                          rounds: b.rounds,
                          leadInMs: b.leadInMs,
                        ),
                      ),
                    ),
                    stepper(
                      label: 'Rest',
                      value: formatClock(b.restMs),
                      onDelta: (d) => _set(
                        () => TimerBlock.interval(
                          workMs: b.workMs,
                          restMs: b.restMs + d * 5000,
                          rounds: b.rounds,
                          leadInMs: b.leadInMs,
                        ),
                      ),
                    ),
                  ],
                },
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Total ${formatClock(b.totalMs)}. Buzzes with the screen off.',
            style: LedgerType.caption(Ledger.text2),
          ),
          const SizedBox(height: 20),
          BigButton(
            label: 'ADD ${b.type.wire.toUpperCase()}',
            colour: Ledger.text,
            ink: Ledger.bg,
            radius: LedgerRadius.button,
            onTap: () => Navigator.of(context).pop(b),
            semanticLabel: 'Add ${b.title}',
          ),
        ],
      ),
    );
  }
}

class _TypeRow extends StatelessWidget {
  const _TypeRow({required this.type, required this.onType});
  final TimerType type;
  final ValueChanged<TimerType> onType;

  @override
  Widget build(BuildContext context) => SegmentedButton<TimerType>(
    segments: const [
      ButtonSegment(value: TimerType.emom, label: Text('EMOM')),
      ButtonSegment(value: TimerType.amrap, label: Text('AMRAP')),
      ButtonSegment(value: TimerType.interval, label: Text('Interval')),
    ],
    selected: {type},
    showSelectedIcon: false,
    onSelectionChanged: (s) => onType(s.first),
  );
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onDelta,
    required this.canDelta,
  });
  final String label;
  final String value;
  final ValueChanged<int> onDelta;

  /// False at a limit: the button is disabled instead of silently ignoring.
  final bool Function(int d) canDelta;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label, style: LedgerType.bodyL())),
        _Round(
          LaneIcons.minus,
          'Less $label',
          canDelta(-1) ? () => onDelta(-1) : null,
        ),
        SizedBox(
          width: 88,
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: LedgerType.displayS(),
          ),
        ),
        _Round(
          LaneIcons.plus,
          'More $label',
          canDelta(1) ? () => onDelta(1) : null,
        ),
      ],
    ),
  );
}

class _Round extends StatelessWidget {
  const _Round(this.icon, this.label, this.onTap);
  final LaneIconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: LaneIcon(icon),
    tooltip: label,
    iconSize: 24,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    style: IconButton.styleFrom(
      backgroundColor: Ledger.card2,
      foregroundColor: Ledger.text,
      disabledBackgroundColor: Ledger.card2,
      disabledForegroundColor: Ledger.text3,
    ),
    onPressed: onTap,
  );
}
