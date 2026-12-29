import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, LaneIconData, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/view_models.dart';
import 'lit_widgets.dart' show BigButton;
import '../theme/supreme_theme.dart';

TextStyle _num(double size, [Color colour = Ledger.text]) =>
    LedgerType.displayXL(colour).copyWith(fontSize: size);

TextStyle _body(
  double size, [
  Color colour = Ledger.text,
  FontWeight weight = FontWeight.w400,
]) =>
    LedgerType.bodyText(colour)
        .copyWith(fontSize: size, fontWeight: weight, height: 1.35);

TextStyle _cap(double size, [Color colour = Ledger.text3]) =>
    LedgerType.kicker(colour).copyWith(fontSize: size);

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
  backgroundColor: Ledger.card,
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
            color: Ledger.text3,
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
                child: Text('THIS SESSION', style: _num(36)),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${view.doneSets} OF ${view.totalSets} SETS · '
                '${view.minutes} MIN',
                key: const Key('log.summary'),
                textAlign: TextAlign.right,
                style: _cap(12, Ledger.text3),
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
        child: Text(
          'Tap Edit to fix reps or weight',
          style: LedgerType.caption(Ledger.text3),
        ),
      ),
      if (note != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Text(
            note!,
            key: const Key('log.note'),
            style: _body(13, Ledger.text, FontWeight.w800),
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
        color: Ledger.card2,
        borderRadius: BorderRadius.circular(SupremeShapes.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (now) ...[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                    // Core is too faint on card2: it gets a white ring.
                    border: Ledger.trackUnder(accent) == Ledger.card2
                        ? null
                        : Border.all(
                            color: Ledger.card,
                            width: 3,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  group.name,
                  style: _body(
                    16,
                    dim ? Ledger.text3 : Ledger.text,
                    FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(tag, style: _cap(12, Ledger.text3)),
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
                  style: _body(14, Ledger.text3, FontWeight.w700),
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
    final fg = quiet ? Ledger.text3 : Ledger.text;
    final tail = set.state == LogSetState.current ? ' · NEXT' : '';
    final line = '${logSetLine(set)}$tail';
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Ledger.divider)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text('Set ${set.ordinal}', style: _body(13, fg)),
          ),
          Expanded(
            child: Semantics(
              label: 'Set ${set.ordinal}, $line',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(line.toUpperCase(), style: _num(20, fg)),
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
                      color: Ledger.card,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                      ),
                    ),
                    child: Text(
                      'Edit',
                      style: _body(14, Ledger.text, FontWeight.w800),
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
  backgroundColor: Ledger.card,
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
    final unit = widget.set.unit == LoadUnit.kgEach ? 'KG EACH HAND' : 'KG';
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
              style: _cap(12, Ledger.text),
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
                  style: _body(14, Ledger.error, FontWeight.w700),
                ),
              ),
            const SizedBox(height: 12),
            // Full-width buttons, one under the other: nothing sits beside
            // SAVE to collide with it, and a label never clips (G2).
            BigButton(
              key: const Key('log.edit.save'),
              label: 'SAVE',
              colour: Ledger.text,
              ink: Ledger.bg,
              height: LedgerSpace.primaryButtonMin + 8,
              fontSize: 32,
              radius: SupremeShapes.rPill,
              onTap: _busy ? null : _save,
            ),
            if (widget.canDelete) ...[
              const SizedBox(height: 8),
              Semantics(
                button: true,
                label: 'Delete set ${widget.set.ordinal}',
                excludeSemantics: true,
                onTap: _delete,
                child: TextButton(
                  key: const Key('log.edit.delete'),
                  onPressed: _delete,
                  style: TextButton.styleFrom(
                    foregroundColor: Ledger.error,
                    backgroundColor: Ledger.card2,
                    minimumSize: const Size.fromHeight(
                      LedgerSpace.secondaryButtonMin,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SupremeShapes.rPill),
                    ),
                  ),
                  child: Text(
                    'Delete set',
                    style: _body(15, Ledger.error, FontWeight.w700),
                  ),
                ),
              ),
            ],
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

  Widget _btn(String key, LaneIconData icon, String tip, VoidCallback? tap) =>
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
          color: Ledger.text,
          disabledColor: Ledger.text3,
          iconSize: 28,
          constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
          icon: LaneIcon(icon, stroke: LaneIcon.bold),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _btn('$keyBase.minus', LaneIcons.minus, 'Less $label', onMinus),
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
                  style: _num(44, Ledger.text),
                ),
                const SizedBox(width: 8),
                Text(unit, style: _num(20, Ledger.text)),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      _btn('$keyBase.plus', LaneIcons.plus, 'More $label', onPlus),
    ],
  );
}
