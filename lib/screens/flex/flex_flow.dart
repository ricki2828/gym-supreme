import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../widgets/ledger/ledger_widgets.dart';
import 'add_exercise_screen.dart';
import 'own_exercise_screen.dart';

/// Opens the exercise list (flag `flex`) with his own exercises in it.
/// [onSaved]: something was stored (the app backs up its database).
Future<AddChoice?> openAddExercise(
  BuildContext context, {
  required eng.GymApi engine,
  required eng.HistoryStore? store,
  required eng.Catalog catalog,
  required String gymId,
  required List<String> muscles,
  required AddPlace place,
  String? typeName,
  bool? allowKeep,
  bool disableInPlan = false,
  Set<String> inPlan = const {},
  VoidCallback? onSaved,
  Widget Function(Widget child)? wrap,
}) {
  Widget themed(Widget w) => wrap == null ? w : wrap(w);

  bool save(BuildContext at, eng.CustomExercise x) {
    try {
      eng.saveCustomExercise(store!, catalog, x);
    } on Object {
      ScaffoldMessenger.maybeOf(at)?.showSnackBar(
        const SnackBar(content: Text('Could not save that. Try again.')),
      );
      return false;
    }
    onSaved?.call();
    return true;
  }

  Future<eng.CustomExercise?> edit(
    BuildContext at, {
    String name = '',
    eng.CustomExercise? old,
  }) => Navigator.of(at).push<eng.CustomExercise>(
    MaterialPageRoute(
      builder: (_) => themed(
        OwnExerciseScreen(
          newId: '${eng.customExercisePrefix}${eng.uuidV4()}',
          name: name,
          editing: old,
          takenNames: {
            for (final e in catalog.exercises)
              if (!catalog.isHidden(e.id)) flexSearchKey(e.name),
          },
        ),
      ),
    ),
  );

  return Navigator.of(context).push<AddChoice>(
    MaterialPageRoute(
      builder: (_) => themed(
        Builder(
          builder: (at) => AddExerciseScreen(
            options: () => engine.flexOptions(gymId: gymId, muscles: muscles),
            muscleNames: {for (final m in catalog.muscles) m.id: m.name},
            place: place,
            typeName: typeName,
            allowKeep: allowKeep,
            disableInPlan: disableInPlan,
            inPlan: inPlan,
            onMakeOwn: store == null
                ? null
                : (name) async {
                    final x = await edit(at, name: name);
                    if (x == null || !at.mounted || !save(at, x)) return null;
                    return x.id;
                  },
            onOwnMenu: store == null
                ? null
                : (id) async {
                    final old = eng
                        .loadCustomExercises(store, catalog)
                        .where((x) => x.id == id)
                        .firstOrNull;
                    if (old == null) return;
                    final x = await edit(at, old: old);
                    if (x != null && at.mounted) save(at, x);
                  },
          ),
        ),
      ),
    ),
  );
}

/// Taking off a lift he keeps: only for now, or for good.
enum KeptRemoval { today, stop }

Future<KeptRemoval?> askKeptRemoval(
  BuildContext context, {
  required String name,
  required String tag,
}) => showModalBottomSheet<KeptRemoval>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Ledger.bg,
  builder: (ctx) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(ledgerSide(ctx), 18, ledgerSide(ctx), 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('TAKE OFF ${name.toUpperCase()}?', style: LedgerType.title()),
          Text('It is in $tag now.', style: LedgerType.caption(Ledger.text2)),
          const SizedBox(height: 14),
          LedgerButton(
            key: const Key('kept.today'),
            label: 'Only for now',
            onTap: () => Navigator.of(ctx).pop(KeptRemoval.today),
          ),
          const SizedBox(height: 10),
          LedgerButton(
            key: const Key('kept.stop'),
            label: 'Stop adding it',
            onTap: () => Navigator.of(ctx).pop(KeptRemoval.stop),
          ),
        ],
      ),
    ),
  ),
);

/// "every Push day": the tag on a kept lift.
String keptTag(eng.KeptLift k) => switch (k.scope) {
  eng.KeptScope.today => 'just today',
  eng.KeptScope.type => 'every ${eng.workoutType(k.typeId!)?.name ?? ''} day',
  eng.KeptScope.all => 'every workout',
};

/// Start empty, or repeat a saved workout. Pops the workout to start:
/// `(saved: null)` for an empty one.
Future<({eng.SavedWorkout? saved})?> pickOwnWorkout(
  BuildContext context, {
  required List<eng.SavedWorkout> Function() saved,
  required String Function(String exerciseId) nameOf,
  required void Function(String id) onRemove,
  Future<void> Function(BuildContext ctx, eng.SavedWorkout workout)? onEdit,
}) {
  var asking = false;
  return showModalBottomSheet<({eng.SavedWorkout? saved})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Ledger.bg,
    builder: (_) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final side = ledgerSide(ctx);
        return SafeArea(
          child: ListView(
            key: const Key('own.pick'),
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(side, 18, side, 14),
            children: [
              Text('YOUR WORKOUTS', style: LedgerType.title()),
              const SizedBox(height: 12),
              FlexOutlineRow(
                key: const Key('own.pick.empty'),
                title: 'Empty workout',
                sub: 'Add each exercise as you go',
                icon: LaneIcons.plus,
                onTap: () => Navigator.of(ctx).pop((saved: null)),
              ),
              const SizedBox(height: 12),
              for (final w in saved())
                LedgerCard(
                  padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          key: Key('own.pick.${w.id}'),
                          onTap: () => Navigator.of(ctx).pop((saved: w)),
                          child: Semantics(
                            button: true,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 56),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    w.name,
                                    style: LedgerType.bodyL().copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    [
                                      for (final i in w.items)
                                        nameOf(i.exerciseId),
                                    ].join(' · '),
                                    style: LedgerType.caption(Ledger.text2),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (onEdit != null)
                        IconButton(
                          key: Key('own.pick.edit.${w.id}'),
                          tooltip: 'Edit ${w.name}',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const LaneIcon(
                            LaneIcons.edit,
                            color: Ledger.text,
                          ),
                          onPressed: () async {
                            if (asking) return;
                            asking = true;
                            try {
                              await onEdit(ctx, w);
                            } finally {
                              asking = false;
                            }
                            if (ctx.mounted) setLocal(() {});
                          },
                        ),
                      IconButton(
                        key: Key('own.pick.remove.${w.id}'),
                        tooltip: 'Remove ${w.name}',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        icon: const LaneIcon(
                          LaneIcons.close,
                          color: Ledger.text2,
                        ),
                        onPressed: () async {
                          if (asking) return;
                          asking = true;
                          final ok = await showDialog<bool>(
                            context: ctx,
                            builder: (d) => AlertDialog(
                              title: Text('Remove ${w.name}?'),
                              content: const Text(
                                'Workouts you did with it stay in your history.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(d).pop(false),
                                  child: const Text('Keep it'),
                                ),
                                TextButton(
                                  key: const Key('own.pick.remove.ok'),
                                  onPressed: () => Navigator.of(d).pop(true),
                                  child: const Text('Remove'),
                                ),
                              ],
                            ),
                          );
                          asking = false;
                          if (ok != true || !ctx.mounted) return;
                          onRemove(w.id);
                          if (saved().isEmpty) {
                            Navigator.of(ctx).pop();
                          } else {
                            setLocal(() {});
                          }
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
