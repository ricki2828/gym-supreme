import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../widgets/ledger/ledger_widgets.dart';
import 'add_exercise_screen.dart';

/// A workout with no plan, between lifts: what he did, "Add exercise", "Save
/// to repeat", and what stays next in the rotation (flag `flex`).
class OwnWorkoutPanel extends StatelessWidget {
  const OwnWorkoutPanel({
    super.key,
    required this.done,
    required this.onAdd,
    required this.savedName,
    required this.onSaveToRepeat,
    this.nextLine,
  });

  /// (name, "6, 5, 4 reps") of each lift with a set done, in order.
  final List<(String, String)> done;
  final VoidCallback? onAdd;

  /// The name it is saved under; null = not saved.
  final String? savedName;
  final ValueChanged<bool>? onSaveToRepeat;

  /// "Push stays next in your rotation."
  final String? nextLine;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('own.workout'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LedgerKicker('YOUR OWN WORKOUT', color: Ledger.text2),
      Text(
        done.isEmpty ? 'ADD AS YOU GO' : 'WHAT NEXT?',
        style: LedgerType.title(),
      ),
      const SizedBox(height: 12),
      for (final (name, sets) in done)
        LedgerCard(
          child: Semantics(
            label: '$name, done, $sets',
            excludeSemantics: true,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: LedgerType.bodyText().copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        sets.toUpperCase(),
                        style: LedgerType.kicker(Ledger.text),
                      ),
                    ],
                  ),
                ),
                Text('Done', style: LedgerType.caption(Ledger.text2)),
              ],
            ),
          ),
        ),
      FlexOutlineRow(
        key: const Key('live.add'),
        title: 'Add exercise',
        icon: LaneIcons.plus,
        onTap: onAdd,
      ),
      const SizedBox(height: 12),
      LedgerCard(
        child: MergeSemantics(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Save to repeat',
                      style: LedgerType.bodyText().copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      savedName == null
                          ? 'Keep this list as your own workout'
                          : 'Saved as $savedName when you finish',
                      style: LedgerType.caption(Ledger.text2),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const Key('own.workout.save'),
                value: savedName != null,
                onChanged: onSaveToRepeat,
              ),
            ],
          ),
        ),
      ),
      if (nextLine != null)
        Text(nextLine!, style: LedgerType.caption(Ledger.text2)),
    ],
  );
}

/// Asks for the name to save a workout under; null = cancelled.
Future<String?> askWorkoutName(BuildContext context, String first) =>
    showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(first: first),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.first});
  final String first;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: widget.first)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.first.length,
    );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    final t = _c.text.trim();
    if (t.isNotEmpty) Navigator.of(context).pop(t);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Name this workout'),
    content: TextField(
      key: const Key('own.workout.name'),
      controller: _c,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => _save(),
      decoration: const InputDecoration(counterText: ''),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        key: const Key('own.workout.name.ok'),
        onPressed: _save,
        child: const Text('Save'),
      ),
    ],
  );
}
