import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/view_models.dart';
import 'lit_widgets.dart';

/// F3: the "THIS SESSION" sheet. Opens from the live screen's LOG pill or a
/// tap on the set rail; stays in step with [listenable] (the controller), so
/// an edit shows at once.
Future<void> showSessionLogSheet(
  BuildContext context, {
  required Listenable listenable,
  required SessionLogView Function() view,
  required Color accent,
  required Future<bool> Function(String setId, int reps, int? loadG) onSave,
  required Future<bool> Function(String setId) onDelete,
  required Future<String?> Function(String exerciseId, String name) onAddSet,
  required int? Function(String exerciseId, int? currentG, int delta) stepLoad,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Lit.ground,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (ctx) => _LogHost(
    listenable: listenable,
    builder: (ctx, note) => SessionLogSheet(
      view: view(),
      accent: accent,
      note: note.value,
      onEdit: (group, set) => showEditSetSheet(
        ctx,
        group: group,
        set: set,
        accent: accent,
        canDelete: group.sets.length > 1,
        stepLoad: (g, d) => stepLoad(group.exerciseId, g, d),
        onSave: onSave,
        onDelete: onDelete,
      ),
      onAddSet: (g) async => note.value = await onAddSet(g.exerciseId, g.name),
    ),
  ),
);

/// Holds the sheet's one-line note ("Bench: 1 more set after Cable fly")
/// next to the controller it listens to.
class _LogHost extends StatefulWidget {
  const _LogHost({required this.listenable, required this.builder});
  final Listenable listenable;
  final Widget Function(BuildContext, ValueNotifier<String?>) builder;
  @override
  State<_LogHost> createState() => _LogHostState();
}

class _LogHostState extends State<_LogHost> {
  final ValueNotifier<String?> _note = ValueNotifier(null);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.listenable, _note]),
    builder: (ctx, _) => widget.builder(ctx, _note),
  );
}

class SessionLogSheet extends StatelessWidget {
  const SessionLogSheet({
    super.key,
    required this.view,
    required this.accent,
    required this.onEdit,
    required this.onAddSet,
    this.note,
  });
  final SessionLogView view;

  /// One line under the subtitle: what the last "+ Add a set" did.
  final String? note;
  final Color accent;
  final void Function(LogGroup group, LogSet set) onEdit;
  final void Function(LogGroup group) onAddSet;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Center(
        child: Container(
          margin: const EdgeInsets.only(top: 10, bottom: 6),
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: Lit.inkQuiet,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('THIS SESSION', style: LitType.display(36)),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${view.doneSets} OF ${view.totalSets} SETS · '
                '${view.minutes} MIN',
                key: const Key('log.summary'),
                textAlign: TextAlign.right,
                style: LitType.cap(12, Lit.inkSecondary),
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: Text(
          'Tap Edit to fix reps or weight. Fixes save to the journal.',
          style: LitType.body(13, Lit.inkSecondary),
        ),
      ),
      if (note != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Text(
            note!,
            key: const Key('log.note'),
            style: LitType.body(13, Lit.ink, FontWeight.w800),
          ),
        ),
      Flexible(
        child: ListView(
          key: const Key('log.list'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          shrinkWrap: true,
          children: [
            for (final g in view.groups)
              _GroupCard(
                group: g,
                accent: accent,
                onEdit: (s) => onEdit(g, s),
                onAddSet: () => onAddSet(g),
              ),
          ],
        ),
      ),
    ],
  );
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.accent,
    required this.onEdit,
    required this.onAddSet,
  });
  final LogGroup group;
  final Color accent;
  final void Function(LogSet) onEdit;
  final VoidCallback onAddSet;

  @override
  Widget build(BuildContext context) {
    final now = group.state == LogGroupState.now;
    final dim = group.state == LogGroupState.next;
    final tag = switch (group.state) {
      LogGroupState.done => 'DONE',
      LogGroupState.now => 'NOW',
      LogGroupState.next => 'UP NEXT',
    };
    return Container(
      key: Key('log.group.${group.exerciseId}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: now ? accent : (dim ? Lit.hair : Lit.ink),
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  group.name,
                  style: LitType.body(
                    16,
                    dim ? Lit.inkSecondary : Lit.ink,
                    FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(tag, style: LitType.cap(12, Lit.inkSecondary)),
            ],
          ),
          for (final s in group.sets) _SetRow(set: s, onEdit: () => onEdit(s)),
          Semantics(
            button: true,
            label: 'Add a set to ${group.name}',
            excludeSemantics: true,
            onTap: onAddSet,
            child: InkWell(
              key: Key('log.add.${group.exerciseId}'),
              onTap: onAddSet,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.centerLeft,
                child: Text(
                  '+ Add a set',
                  style: LitType.body(14, Lit.inkSecondary, FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow({required this.set, required this.onEdit});
  final LogSet set;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final quiet =
        set.state == LogSetState.pending || set.state == LogSetState.skipped;
    final fg = quiet ? Lit.inkSecondary : Lit.ink;
    final tail = set.state == LogSetState.current ? ' · NEXT' : '';
    final line = '${logSetLine(set)}$tail';
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Lit.hair)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text('Set ${set.ordinal}', style: LitType.body(13, fg)),
          ),
          Expanded(
            child: Semantics(
              label: 'Set ${set.ordinal}, $line',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(line.toUpperCase(), style: LitType.display(20, fg)),
              ),
            ),
          ),
          if (set.canEdit) ...[
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: 'Edit set ${set.ordinal}',
              excludeSemantics: true,
              onTap: onEdit,
              child: InkWell(
                key: Key('log.edit.${set.setId}'),
                onTap: onEdit,
                customBorder: const StadiumBorder(),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                    minWidth: 64,
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: ShapeDecoration(
                      shape: StadiumBorder(
                        side: BorderSide(color: Lit.ink, width: 1.5),
                      ),
                    ),
                    child: Text(
                      'Edit',
                      style: LitType.body(14, Lit.ink, FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One sheet to fix a logged set: reps AND weight, Save, Delete.
Future<void> showEditSetSheet(
  BuildContext context, {
  required LogGroup group,
  required LogSet set,
  required Color accent,
  required bool canDelete,
  required int? Function(int? currentG, int delta) stepLoad,
  required Future<bool> Function(String setId, int reps, int? loadG) onSave,
  required Future<bool> Function(String setId) onDelete,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Lit.ink,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (ctx) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
    child: EditSetSheet(
      group: group,
      set: set,
      accent: accent,
      canDelete: canDelete,
      stepLoad: stepLoad,
      onSave: onSave,
      onDelete: onDelete,
    ),
  ),
);

class EditSetSheet extends StatefulWidget {
  const EditSetSheet({
    super.key,
    required this.group,
    required this.set,
    required this.accent,
    required this.canDelete,
    required this.stepLoad,
    required this.onSave,
    required this.onDelete,
  });
  final LogGroup group;
  final LogSet set;
  final Color accent;
  final bool canDelete;
  final int? Function(int? currentG, int delta) stepLoad;
  final Future<bool> Function(String setId, int reps, int? loadG) onSave;
  final Future<bool> Function(String setId) onDelete;

  @override
  State<EditSetSheet> createState() => _EditSetSheetState();
}

class _EditSetSheetState extends State<EditSetSheet> {
  late int _reps = widget.set.reps ?? 1;
  late int? _loadG = widget.set.loadG;
  bool _busy = false;
  String? _error;

  bool get _hasLoad =>
      widget.set.unit == LoadUnit.kg || widget.set.unit == LoadUnit.kgEach;

  Future<void> _save() async {
    if (_busy) return;
    if (_reps == widget.set.reps && _loadG == widget.set.loadG) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.onSave(widget.set.setId, _reps, _loadG);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _busy = false;
        _error = 'Could not save that. Try again.';
      });
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this set?'),
        content: Text(
          '${widget.group.name}, set ${widget.set.ordinal} is removed from '
          'this workout.',
        ),
        actions: [
          TextButton(
            key: const Key('log.delete.keep'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            key: const Key('log.delete.confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    final ok = await widget.onDelete(widget.set.setId);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _busy = false;
        _error = 'Could not delete that. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.set.unit == LoadUnit.kgEach ? 'KG EA' : 'KG';
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'EDIT SET ${widget.set.ordinal} · '
              '${widget.group.name.toUpperCase()}',
              style: LitType.cap(12, Colors.white),
            ),
            const SizedBox(height: 8),
            _EditStepper(
              keyBase: 'log.edit.reps',
              value: '$_reps',
              unit: 'REPS',
              label: 'reps',
              onMinus: _reps > 1 ? () => setState(() => _reps--) : null,
              onPlus: () => setState(() => _reps++),
            ),
            if (_hasLoad) ...[
              const SizedBox(height: 4),
              _EditStepper(
                keyBase: 'log.edit.load',
                value: _loadG == null ? '–' : kg(_loadG!),
                unit: unit,
                label: 'kilograms',
                onMinus: () {
                  final g = widget.stepLoad(_loadG, -1);
                  if (g != null) setState(() => _loadG = g);
                },
                onPlus: () {
                  final g = widget.stepLoad(_loadG, 1);
                  if (g != null) setState(() => _loadG = g);
                },
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  key: const Key('log.edit.error'),
                  style: LitType.body(14, Colors.white, FontWeight.w700),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [
                if (widget.canDelete)
                  Semantics(
                    button: true,
                    label: 'Delete set ${widget.set.ordinal}',
                    excludeSemantics: true,
                    onTap: _delete,
                    child: TextButton(
                      key: const Key('log.edit.delete'),
                      onPressed: _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                      ),
                      child: Text(
                        'Delete set',
                        style: LitType.body(15, Colors.white, FontWeight.w700),
                      ),
                    ),
                  ),
                BigButton(
                  key: const Key('log.edit.save'),
                  label: 'SAVE',
                  colour: widget.accent,
                  ink: Lit.ink,
                  height: 64,
                  width: 160,
                  fontSize: 32,
                  radius: 20,
                  onTap: _busy ? null : _save,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EditStepper extends StatelessWidget {
  const _EditStepper({
    required this.keyBase,
    required this.value,
    required this.unit,
    required this.label,
    required this.onMinus,
    required this.onPlus,
  });
  final String keyBase;
  final String value;
  final String unit;
  final String label;
  final VoidCallback? onMinus;
  final VoidCallback onPlus;

  Widget _btn(String key, IconData icon, String tip, VoidCallback? tap) =>
      Semantics(
        button: true,
        enabled: tap != null,
        label: tip,
        excludeSemantics: true,
        onTap: tap,
        child: IconButton(
          key: Key(key),
          onPressed: tap,
          tooltip: tip,
          color: Colors.white,
          disabledColor: Colors.white24,
          iconSize: 28,
          constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
          icon: Icon(icon),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _btn('$keyBase.minus', Icons.remove, 'Less $label', onMinus),
      const SizedBox(width: 8),
      Expanded(
        child: Semantics(
          label: '$value $label',
          excludeSemantics: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  key: Key('$keyBase.value'),
                  style: LitType.display(44, Colors.white),
                ),
                const SizedBox(width: 8),
                Text(unit, style: LitType.display(20, Colors.white)),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      _btn('$keyBase.plus', Icons.add, 'More $label', onPlus),
    ],
  );
}
