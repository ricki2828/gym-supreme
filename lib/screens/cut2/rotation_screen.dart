import 'package:flutter/material.dart';
import 'package:gym_engine/cut2.dart';
import 'package:gym_engine/gym_engine.dart' show workoutType;

import '../../widgets/lit_widgets.dart';
import '../../theme/supreme_theme.dart';

import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart' show Ledger;

/// Edit the rotation (R5 option a, N1): drag to reorder, tap a row to make
/// it next, skip the next one. Every change goes out through [onChanged];
/// the caller persists it (`saveRotation`) and passes the new [rotation]
/// back in, so the list never indexes a stale copy.
class RotationScreen extends StatelessWidget {
  const RotationScreen({
    super.key,
    required this.rotation,
    required this.names,
    required this.onChanged,
    this.colours = const {},
  });

  final Rotation rotation;
  final Map<String, String> names;
  final ValueChanged<Rotation> onChanged;

  /// Workout type id → its colour (push pink, pull blue, ...).
  final Map<String, Color> colours;

  @override
  Widget build(BuildContext context) {
    final r = rotation;
    // Each type appears once: the pointer, completed() and the stored order
    // all go by type id, so duplicates would make "next" ambiguous.
    final available = [
      for (final id in names.keys)
        // Types with no muscles (Engine) cannot be planned, so the hero
        // could never show them.
        if (!r.order.contains(id) &&
            (workoutType(id)?.muscles.isNotEmpty ?? false))
          id,
    ];
    return Scaffold(
      backgroundColor: Ledger.bg,
      appBar: AppBar(title: Text('ROTATION', style: LitType.display(28))),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(
              'Drag to change the order. Tap one to do it next. Add or remove types below.',
              style: LitType.body(15, Ledger.text3, FontWeight.w600),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: r.order.length,
              buildDefaultDragHandles: false,
              proxyDecorator: (child, _, a) => liftProxy(context, child, a),
              // onReorderItem gives the final index (already adjusted).
              onReorderItem: (from, to) => onChanged(r.move(from, to)),
              itemBuilder: (context, i) {
                final id = r.order[i];
                final isNext = i == r.next;
                final name = names[id] ?? id;
                return Semantics(
                  key: ValueKey(id),
                  button: !isNext,
                  selected: isNext,
                  label: isNext ? '$name, next' : '$name. Make it next',
                  child: Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      minTileHeight: 56,
                      leading: CircleAvatar(
                        radius: 10,
                        backgroundColor: colours[id] ?? Ledger.text,
                      ),
                      title: Text(
                        name,
                        style: LitType.body(
                          18,
                          Ledger.text,
                          isNext ? FontWeight.w800 : FontWeight.w500,
                        ),
                      ),
                      subtitle: isNext
                          ? Text('NEXT', style: LitType.cap(12, Ledger.text))
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (r.order.length > 1)
                            IconButton(
                              key: Key('rotation.remove.$id'),
                              tooltip: 'Remove $name',
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              icon: const LaneIcon(LaneIcons.close),
                              onPressed: () => onChanged(r.remove(id)),
                            ),
                          ReorderableDragStartListener(
                            index: i,
                            child: const SizedBox(
                              width: 48,
                              height: 48,
                              child: LaneIcon(LaneIcons.drag),
                            ),
                          ),
                        ],
                      ),
                      onTap: isNext ? null : () => onChanged(r.pointAt(id)),
                    ),
                  ),
                );
              },
            ),
          ),
          if (available.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in available)
                    ActionChip(
                      key: Key('rotation.add.$id'),
                      label: Text('+ ${names[id] ?? id}'),
                      onPressed: () => onChanged(r.add(id)),
                    ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              20 + MediaQuery.paddingOf(context).bottom,
            ),
            child: BigButton(
              label:
                  'SKIP ${(names[r.nextId] ?? r.nextId ?? '').toUpperCase()}',
              colour: Ledger.card2,
              ink: Ledger.text,
              radius: SupremeShapes.rPill,
              fontSize: 24,
              onTap: r.order.length < 2 ? null : () => onChanged(r.skip()),
              semanticLabel: r.nextId == null
                  ? 'Skip'
                  : 'Skip ${names[r.nextId] ?? r.nextId}',
            ),
          ),
        ],
      ),
    );
  }
}
