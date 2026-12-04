import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/live_controller.dart' show PlanResult;
import '../screens/view_models.dart' show kg;
import 'ledger/ledger_widgets.dart';

TextStyle _body(
  double size, [
  Color colour = Ledger.text,
  FontWeight weight = FontWeight.w400,
]) =>
    LedgerText.bodyText(colour)
        .copyWith(fontSize: size, fontWeight: weight, height: 1.35);

/// Rest-screen "Plan next: what's free?" (F2): equipment and muscle filters
/// over the lifts the gym can do, each row with NEXT (do it right after the
/// current exercise) and + Queue (end of the queue). Pure view over
/// callbacks: [candidates] asks the engine, [onNext]/[onQueue] are the
/// controller's slotNext/queueEnd. The list is recomputed when [revision]
/// (the session snapshot's rev) or a filter changes, never on the clock tick.
class RestPlanner extends StatefulWidget {
  const RestPlanner({
    super.key,
    required this.revision,
    required this.equipment,
    required this.candidates,
    required this.onNext,
    required this.onQueue,
    this.ink = Ledger.text,
  });

  final int revision;

  /// Equipment at the gym that unlocks a lift (GymApi.planNextEquipment).
  final List<eng.Equipment> equipment;
  final List<eng.PlanCandidate> Function(eng.PlanNextFilter filter) candidates;
  final Future<PlanResult> Function(String exerciseId) onNext;
  final Future<PlanResult> Function(String exerciseId) onQueue;
  final Color ink;

  @override
  State<RestPlanner> createState() => _RestPlannerState();
}

/// A filter chip: the label and the taxonomy equipment ids it stands for.
class _Group {
  const _Group(this.label, this.ids);
  final String label;
  final Set<String> ids;
}

const _groups = [
  _Group('Dumbbells', {'dumbbells', 'kettlebells'}),
  _Group('Cables', {'cable-stack', 'overhead-cable-bench'}),
  _Group('Bench', {'flat-bench', 'adjustable-bench'}),
  _Group('Barbell', {'barbell', 'ez-bar', 'trap-bar', 'squat-rack'}),
  _Group('Machines', {
    'leg-press',
    'leg-extension',
    'leg-curl',
    'chest-press',
    'shoulder-press',
    'lat-pulldown',
    'seated-row',
    'smith',
  }),
  _Group('Bodyweight', {'bodyweight'}),
];

/// "front-delts" -> "Front delts" (the catalogue's own wording).
String planMuscle(String id) {
  final s = id.replaceAll('-', ' ');
  return s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

/// "Last 3 sets · 10 × 18 kg ea", "Last 10, 10, 8 · 18 kg ea", or "New":
/// the same wording as the live screen's last-time line, reps × load.
// TODO(#85): build the set part with the shared formatSet once #85 is on main.
String planLast(eng.PlanCandidate c) {
  final last = c.last;
  if (last == null || last.sets.isEmpty) return 'New';
  final reps = {for (final s in last.sets) s.reps};
  final loads = {for (final s in last.sets) s.loadG};
  final one = loads.length == 1 ? loads.first : null;
  final unit = switch (c.unit) {
    eng.LoadUnit.ea => ' kg ea',
    eng.LoadUnit.kg => ' kg',
    _ => '',
  };
  final load = one == null || unit.isEmpty ? '' : '${kg(one)}$unit';
  if (reps.length == 1) {
    final r = reps.first;
    return 'Last ${last.sets.length} sets · '
        '${load.isEmpty ? '$r reps' : '$r × $load'}';
  }
  final work = last.sets.map((s) => s.reps).join(', ');
  return load.isEmpty ? 'Last $work' : 'Last $work · $load';
}

class _RestPlannerState extends State<RestPlanner> {
  _Group? _group; // null = All
  eng.PlanScope _scope = eng.PlanScope.todays;
  bool _busy = false;
  late List<eng.PlanCandidate> _rows;

  @override
  void initState() {
    super.initState();
    _rows = _load();
  }

  @override
  void didUpdateWidget(RestPlanner old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision) _rows = _load();
  }

  List<eng.PlanCandidate> _load() => widget.candidates(
    eng.PlanNextFilter(
      equipment: _group?.ids ?? const {},
      scope: _scope,
      includePlanned: true,
    ),
  );

  void _set({_Group? group, bool all = false, eng.PlanScope? scope}) {
    setState(() {
      if (all) _group = null;
      if (group != null) _group = group;
      if (scope != null) _scope = scope;
      _rows = _load();
    });
  }

  Future<void> _tap(eng.PlanCandidate c, {required bool queue}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    PlanResult r;
    try {
      r = await (queue
          ? widget.onQueue(c.exerciseId)
          : widget.onNext(c.exerciseId));
    } on Object {
      r = PlanResult.failed;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _rows = _load();
    });
    final text = switch (r) {
      PlanResult.added =>
        queue ? '${c.name} added to the end.' : '${c.name} is next.',
      PlanResult.moved =>
        queue ? '${c.name} moved to the end.' : '${c.name} moved up next.',
      PlanResult.unchanged =>
        queue ? '${c.name} is already last.' : '${c.name} is already next.',
      PlanResult.failed => 'Could not save. Nothing changed.',
    };
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('planner.snack'),
          content: Text(text),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Widget _chip(String label, bool on, VoidCallback onTap, {Key? key}) {
    final ink = widget.ink;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: key,
        onTap: onTap,
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LedgerRadius.button),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: ShapeDecoration(
            color: on ? ink : Ledger.card2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LedgerRadius.button),
            ),
          ),
          child: Text(
            label,
            style: _body(15, on ? Ledger.bg : ink, FontWeight.w700),
          ),
        ),
      ),
    );
  }

  Widget _strip(List<Widget> chips) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (var i = 0; i < chips.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          chips[i],
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ink = widget.ink;
    final have = {for (final e in widget.equipment) e.id};
    final groups = [
      for (final g in _groups)
        if (g.ids.any(have.contains)) g,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("PLAN NEXT: WHAT'S FREE?", style: LedgerType.kicker(Ledger.text3)),
        const SizedBox(height: 8),
        // One strip (scope, then kit) so the list starts higher on a short
        // phone.
        _strip([
          _chip(
            "Today's muscles",
            _scope == eng.PlanScope.todays,
            () => _set(scope: eng.PlanScope.todays),
            key: const Key('planner.scope.todays'),
          ),
          _chip(
            'Any rested',
            _scope == eng.PlanScope.anyRested,
            () => _set(scope: eng.PlanScope.anyRested),
            key: const Key('planner.scope.rested'),
          ),
          Container(width: 1, height: 24, color: Ledger.divider),
          _chip(
            'All',
            _group == null,
            () => _set(all: true),
            key: const Key('planner.equip.all'),
          ),
          for (final g in groups)
            _chip(
              g.label,
              _group == g,
              () => _set(group: g),
              key: Key('planner.equip.${g.label}'),
            ),
        ]),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Ledger.card,
            borderRadius: BorderRadius.circular(LedgerRadius.card),
          ),
          child: _rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Nothing free matches. Try Any rested or All.',
                    key: const Key('planner.empty'),
                    style: _body(15, Ledger.text, FontWeight.w600),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < _rows.length; i++)
                      _row(_rows[i], first: i == 0),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _row(eng.PlanCandidate c, {required bool first}) {
    const ink = Ledger.text;
    final sub = [
      c.primary.map(planMuscle).join(', '),
      c.equipment,
      planLast(c),
    ].join(' · ');
    return Container(
      key: Key('planner.row.${c.exerciseId}'),
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
      decoration: BoxDecoration(
        border: first
            ? null
            : const Border(top: BorderSide(color: Ledger.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: c.name,
                    style: _body(15, ink, FontWeight.w800),
                    children: [
                      if (c.inPlan || c.done)
                        TextSpan(
                          text: c.inPlan ? '  in plan' : '  done',
                          style: _body(12, Ledger.text2, FontWeight.w600),
                        ),
                    ],
                  ),
                ),
                Text(sub, style: _body(12, Ledger.text2)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _rowButton(
            'NEXT',
            filled: true,
            semantic: 'Do ${c.name} next',
            onTap: _busy ? null : () => _tap(c, queue: false),
            key: Key('planner.next.${c.exerciseId}'),
          ),
          const SizedBox(width: 6),
          _rowButton(
            '+ Queue',
            filled: false,
            semantic: 'Add ${c.name} to the end of the queue',
            onTap: _busy ? null : () => _tap(c, queue: true),
            key: Key('planner.queue.${c.exerciseId}'),
          ),
        ],
      ),
    );
  }

  Widget _rowButton(
    String label, {
    required bool filled,
    required String semantic,
    required VoidCallback? onTap,
    required Key key,
  }) {
    const ink = Ledger.text;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semantic,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: key,
        onTap: onTap,
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LedgerRadius.button),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 56),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: filled ? ink : Ledger.card2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LedgerRadius.button),
            ),
          ),
          child: Text(
            label,
            style: _body(14, filled ? Ledger.bg : ink, FontWeight.w800),
          ),
        ),
      ),
    );
  }
}
