import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/live_controller.dart' show PlanResult;
import '../screens/view_models.dart' show kg;
import 'ledger/ledger_widgets.dart' show LedgerCard;
import '../theme/supreme_theme.dart';

TextStyle _body(
  double size, [
  Color colour = SupremeColors.ink900,
  FontWeight weight = FontWeight.w400,
]) =>
    LedgerType.bodyText(colour)
        .copyWith(fontSize: size, fontWeight: weight, height: 1.35);

/// Rest-screen "Everything else" (F2, U1/U2): the equipment chips, then the
/// lifts the gym can do in groups the engine decided (PlanCandidate.group):
/// In your plan, Good swaps, Not today (with its reason), and a collapsed
/// "N more lifts". Each group has an icon and a word, never colour alone.
/// Pure view over callbacks: [candidates] asks the engine, [onNext] /
/// [onQueue] / [onSwap] are the controller's slotNext / queueEnd / swapIn.
/// The list is recomputed when [revision] (the session snapshot's rev) or
/// the equipment filter changes, never on the clock tick.
class RestPlanner extends StatefulWidget {
  const RestPlanner({
    super.key,
    required this.revision,
    required this.equipment,
    required this.candidates,
    required this.onNext,
    required this.onQueue,
    required this.onSwap,
    this.nextExerciseId,
  });

  final int revision;

  /// Equipment at the gym that unlocks a lift (GymApi.planNextEquipment).
  final List<eng.Equipment> equipment;
  final List<eng.PlanCandidate> Function(eng.PlanNextFilter filter) candidates;
  final Future<PlanResult> Function(String exerciseId) onNext;
  final Future<PlanResult> Function(String exerciseId) onQueue;

  /// Swap in: (the in-plan lift to replace, the lift that takes its place).
  final Future<PlanResult> Function(String replaceId, String newId) onSwap;

  /// The lift on the Next card above: placed first in IN YOUR PLAN and
  /// highlighted as UP NEXT (still omitted from other groups).
  final String? nextExerciseId;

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

/// "Last 3 sets · 10 × 18 kg each hand", "Last 10, 10, 8 · 18 kg each hand", or "New":
/// the same wording as the live screen's last-time line, reps × load.
// TODO(#85): build the set part with the shared formatSet once #85 is on main.
String planLast(eng.PlanCandidate c) {
  final last = c.last;
  if (last == null || last.sets.isEmpty) return 'New';
  final reps = {for (final s in last.sets) s.reps};
  final loads = {for (final s in last.sets) s.loadG};
  final one = loads.length == 1 ? loads.first : null;
  final unit = switch (c.unit) {
    eng.LoadUnit.ea => ' kg each hand',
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
  _Group? _group; // null = All kit
  bool _busy = false;
  bool _moreOpen = false;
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

  // Scope all: a lift whose muscle is resting is still listed, under Not
  // today with its reason. The engine groups; this screen only draws.
  List<eng.PlanCandidate> _load() => widget.candidates(
    eng.PlanNextFilter(
      equipment: _group?.ids ?? const {},
      scope: eng.PlanScope.all,
      includePlanned: true,
      limit: 1000,
    ),
  );

  void _setGroup(_Group? g) {
    setState(() {
      _group = g;
      _rows = _load();
    });
  }

  Future<void> _run(
    eng.PlanCandidate c,
    Future<PlanResult> Function() go,
    String Function(PlanResult) say,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    PlanResult r;
    try {
      r = await go();
    } on Object {
      r = PlanResult.failed;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _rows = _load();
    });
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('planner.snack'),
          content: Text(say(r)),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _tap(eng.PlanCandidate c, {required bool queue}) => _run(
    c,
    () => queue ? widget.onQueue(c.exerciseId) : widget.onNext(c.exerciseId),
    (r) => switch (r) {
      PlanResult.added =>
        queue ? '${c.name} added to the end.' : '${c.name} is next.',
      PlanResult.moved =>
        queue ? '${c.name} moved to the end.' : '${c.name} moved up next.',
      PlanResult.unchanged =>
        queue ? '${c.name} is already last.' : '${c.name} is already next.',
      PlanResult.failed => 'Could not save. Nothing changed.',
    },
  );

  Future<void> _swap(eng.PlanCandidate c) => _run(
    c,
    () => widget.onSwap(c.replacesExerciseId!, c.exerciseId),
    (r) => switch (r) {
      PlanResult.added =>
        '${c.name} swapped in for ${c.replacesName ?? 'that lift'}.',
      PlanResult.failed => 'Could not save. Nothing changed.',
      // unchanged: the lift has started, the new one is already queued, or
      // the swap cannot be planned now. The controller does not say which.
      _ => 'Nothing changed. That swap is not possible now.',
    },
  );

  Widget _chip(String label, bool on, VoidCallback onTap, {Key? key}) {
    const ink = SupremeColors.ink900;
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
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: ShapeDecoration(
            color: on ? ink : SupremeColors.bgStone,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SupremeShapes.rPill),
            ),
          ),
          child: Text(
            label,
            style: _body(15, on ? SupremeColors.bgPaper : ink, FontWeight.w700),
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
    final have = {for (final e in widget.equipment) e.id};
    final groups = [
      for (final g in _groups)
        if (g.ids.any(have.contains)) g,
    ];
    // IN YOUR PLAN stays in workout order, with the up-next lift guaranteed at
    // the top and clearly highlighted; other groups still omit the up-next lift.
    final plan = [
      for (final c in _rows)
        if (c.group == eng.PlanGroup.inPlan &&
            c.exerciseId == widget.nextExerciseId)
          c,
      for (final c in _rows)
        if (c.group == eng.PlanGroup.inPlan &&
            c.exerciseId != widget.nextExerciseId)
          c,
    ];
    List<eng.PlanCandidate> of(eng.PlanGroup g) => [
      for (final c in _rows)
        if (c.group == g && c.exerciseId != widget.nextExerciseId) c,
    ];
    final swaps = of(eng.PlanGroup.goodSwap);
    final not = of(eng.PlanGroup.notToday);
    final more = of(eng.PlanGroup.more);
    final hasAny =
        plan.isNotEmpty ||
        swaps.isNotEmpty ||
        not.isNotEmpty ||
        more.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('EVERYTHING ELSE', style: LedgerType.kicker(SupremeColors.ink600)),
        const SizedBox(height: 8),
        _strip([
          _chip(
            'All kit',
            _group == null,
            () => _setGroup(null),
            key: const Key('planner.equip.all'),
          ),
          for (final g in groups)
            _chip(
              g.label,
              _group == g,
              () => _setGroup(g),
              key: Key('planner.equip.${g.label}'),
            ),
        ]),
        const SizedBox(height: 12),
        if (!hasAny)
          LedgerCard(
            child: Text(
              'Nothing free matches. Try All kit.',
              key: const Key('planner.empty'),
              style: _body(15, SupremeColors.ink900, FontWeight.w600),
            ),
          ),
        if (plan.isNotEmpty)
          _groupCard(
            key: 'plan',
            icon: Icons.check_rounded,
            label: 'IN YOUR PLAN',
            accent: SupremeColors.ink600,
            rows: plan,
            orderedPlan: true,
          ),
        if (swaps.isNotEmpty) _swapsCard(plan: plan, swaps: swaps),
        if (not.isNotEmpty)
          _groupCard(
            key: 'not_today',
            icon: Icons.block_rounded,
            label: 'NOT TODAY',
            accent: Ledger.warning,
            rows: not,
          ),
        if (more.isNotEmpty) _moreCard(more),
      ],
    );
  }

  /// The card for one group: icon + word + count, then its rows.
  Widget _groupCard({
    required String key,
    required IconData icon,
    required String label,
    required Color accent,
    required List<eng.PlanCandidate> rows,
    bool orderedPlan = false,
  }) => LedgerCard(
    key: Key('planner.group.$key'),
    padding: const EdgeInsets.fromLTRB(14, 12, 10, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 8),
          child: Row(
            children: [
              ExcludeSemantics(child: Icon(icon, size: 16, color: accent)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('$label · ${rows.length}', style: _cap(accent)),
              ),
            ],
          ),
        ),
        for (var i = 0; i < rows.length; i++)
          _row(
            rows[i],
            icon: icon,
            accent: accent,
            first:
                i == 0 ||
                (orderedPlan &&
                    i == 1 &&
                    rows[0].exerciseId == widget.nextExerciseId),
            upNext: orderedPlan && rows[i].exerciseId == widget.nextExerciseId,
            planOrder: orderedPlan ? i + 1 : null,
          ),
      ],
    ),
  );

  /// GOOD SWAPS grouped by the planned exercise each swap replaces, ordered in
  /// the exact same sequence as IN YOUR PLAN above.
  Widget _swapsCard({
    required List<eng.PlanCandidate> plan,
    required List<eng.PlanCandidate> swaps,
  }) {
    final planIndex = <String, int>{
      for (var i = 0; i < plan.length; i++) plan[i].exerciseId: i,
    };
    final planNames = <String, String>{
      for (final p in plan) p.exerciseId: p.name,
    };
    final buckets = <String?, List<eng.PlanCandidate>>{};
    final targetOrder = <String?>[];
    for (final s in swaps) {
      final id = s.replacesExerciseId;
      if (!buckets.containsKey(id)) {
        buckets[id] = [];
        targetOrder.add(id);
      }
      buckets[id]!.add(s);
    }
    // Targets visible in IN YOUR PLAN come first in exact plan order; any
    // remaining target (e.g. hidden by a kit chip) keeps engine workout order.
    final fallbackPos = <String?, int>{
      for (var i = 0; i < targetOrder.length; i++) targetOrder[i]: i,
    };
    targetOrder.sort((a, b) {
      final pa = a == null ? null : planIndex[a];
      final pb = b == null ? null : planIndex[b];
      if (pa != null || pb != null) {
        if (pa == null) return 1;
        if (pb == null) return -1;
        return pa.compareTo(pb);
      }
      if (a == null && b != null) return 1;
      if (a != null && b == null) return -1;
      return fallbackPos[a]!.compareTo(fallbackPos[b]!);
    });

    return LedgerCard(
      key: const Key('planner.group.swaps'),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Row(
              children: [
                const ExcludeSemantics(
                  child: Icon(
                    Icons.swap_horiz_rounded,
                    size: 16,
                    color: SupremeColors.okText,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'GOOD SWAPS · ${swaps.length}',
                    style: _cap(SupremeColors.okText),
                  ),
                ),
              ],
            ),
          ),
          for (var g = 0; g < targetOrder.length; g++) ...[
            if (targetOrder[g] != null)
              _swapTargetHeader(
                targetId: targetOrder[g]!,
                targetName:
                    planNames[targetOrder[g]!] ??
                    buckets[targetOrder[g]!]!.first.replacesName ??
                    targetOrder[g]!,
                planOrder: planIndex[targetOrder[g]!] == null
                    ? null
                    : planIndex[targetOrder[g]!]! + 1,
                isUpNext: targetOrder[g] == widget.nextExerciseId,
                firstGroup: g == 0,
              ),
            for (var i = 0; i < buckets[targetOrder[g]]!.length; i++)
              _row(
                buckets[targetOrder[g]]![i],
                icon: Icons.swap_horiz_rounded,
                accent: SupremeColors.okText,
                first: i == 0,
              ),
          ],
        ],
      ),
    );
  }

  Widget _swapTargetHeader({
    required String targetId,
    required String targetName,
    required int? planOrder,
    required bool isUpNext,
    required bool firstGroup,
  }) => Container(
    key: Key('planner.swap_for.$targetId'),
    margin: EdgeInsets.only(top: firstGroup ? 0 : 8, bottom: 2),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: SupremeColors.bgStone,
      borderRadius: BorderRadius.circular(SupremeShapes.rSm),
    ),
    child: Row(
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isUpNext ? SupremeColors.ink900 : SupremeColors.bgCard,
            shape: BoxShape.circle,
          ),
          child: isUpNext
              ? const ExcludeSemantics(
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: 15,
                    color: SupremeColors.bgPaper,
                  ),
                )
              : planOrder != null
              ? ExcludeSemantics(
                  child: Text(
                    '$planOrder',
                    style: _body(12, SupremeColors.ink900, FontWeight.w800),
                  ),
                )
              : const ExcludeSemantics(
                  child: Icon(
                    Icons.swap_horiz_rounded,
                    size: 14,
                    color: SupremeColors.okText,
                  ),
                ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isUpNext ? 'SWAP FOR · UP NEXT' : 'SWAP FOR',
                style: LedgerType.kicker(SupremeColors.okText),
              ),
              Text(
                targetName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _body(14, SupremeColors.ink900, FontWeight.w800),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// "N more lifts": one line, tap to open (everything not in a group above).
  Widget _moreCard(List<eng.PlanCandidate> more) {
    final n = more.length;
    return LedgerCard(
      key: const Key('planner.group.more'),
      padding: const EdgeInsets.fromLTRB(14, 4, 10, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            expanded: _moreOpen,
            label: _moreOpen
                ? 'Hide $n more lifts'
                : 'Show $n more ${n == 1 ? 'lift' : 'lifts'}',
            excludeSemantics: true,
            onTap: () => setState(() => _moreOpen = !_moreOpen),
            child: InkWell(
              key: const Key('planner.more'),
              onTap: () => setState(() => _moreOpen = !_moreOpen),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    const ExcludeSemantics(
                      child: Icon(
                        Icons.more_horiz_rounded,
                        size: 18,
                        color: SupremeColors.ink600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$n more ${n == 1 ? 'lift' : 'lifts'}',
                        style: _body(15, SupremeColors.ink900, FontWeight.w700),
                      ),
                    ),
                    Icon(
                      _moreOpen
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: SupremeColors.ink600,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_moreOpen)
            for (var i = 0; i < more.length; i++)
              _row(
                more[i],
                icon: Icons.more_horiz_rounded,
                accent: SupremeColors.ink600,
                first: false,
              ),
        ],
      ),
    );
  }

  TextStyle _cap(Color c) => LedgerType.kicker(c);

  Widget _row(
    eng.PlanCandidate c, {
    required IconData icon,
    required Color accent,
    required bool first,
    bool upNext = false,
    int? planOrder,
  }) {
    final muted = c.group == eng.PlanGroup.notToday;
    final sub = switch (c.group) {
      eng.PlanGroup.goodSwap || eng.PlanGroup.notToday =>
        c.reason ?? c.primary.map(planMuscle).join(' · '),
      eng.PlanGroup.inPlan => [
        c.primary.map(planMuscle).join(', '),
        planLast(c),
      ].join(' · '),
      eng.PlanGroup.more => [
        c.primary.map(planMuscle).join(', '),
        c.equipment,
        c.done ? 'done today' : planLast(c),
      ].join(' · '),
    };
    final Widget action = upNext
        ? Container(
            key: Key('planner.up_next.${c.exerciseId}'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: ShapeDecoration(
              color: SupremeColors.ink900,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(SupremeShapes.rSm),
              ),
            ),
            child: Text(
              'UP NEXT',
              style: LedgerType.kicker(SupremeColors.bgPaper),
            ),
          )
        : switch (c.group) {
            eng.PlanGroup.goodSwap when c.replacesExerciseId != null => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _rowButton(
                  'Swap in',
                  filled: false,
                  muted: false,
                  semantic:
                      'Swap in ${c.name} instead of '
                      '${c.replacesName ?? 'the planned lift'}',
                  onTap: _busy ? null : () => _swap(c),
                  key: Key('planner.swap.${c.exerciseId}'),
                ),
                const SizedBox(width: 6),
                // Adds the lift to the end of the queue; the planned lift stays.
                _rowButton(
                  '+ Queue',
                  filled: false,
                  muted: true,
                  semantic: 'Queue ${c.name}',
                  onTap: _busy ? null : () => _tap(c, queue: true),
                  key: Key('planner.queue.${c.exerciseId}'),
                ),
              ],
            ),
            eng.PlanGroup.notToday => _rowButton(
              'Add anyway',
              filled: false,
              muted: true,
              semantic: 'Add ${c.name} anyway, to the end of the queue',
              onTap: _busy ? null : () => _tap(c, queue: true),
              key: Key('planner.add.${c.exerciseId}'),
            ),
            _ => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _rowButton(
                  'Next',
                  filled: false,
                  muted: false,
                  semantic: 'Do ${c.name} next',
                  onTap: _busy ? null : () => _tap(c, queue: false),
                  key: Key('planner.next.${c.exerciseId}'),
                ),
                const SizedBox(width: 6),
                _rowButton(
                  '+ Queue',
                  filled: false,
                  muted: true,
                  semantic: 'Add ${c.name} to the end of the queue',
                  onTap: _busy ? null : () => _tap(c, queue: true),
                  key: Key('planner.queue.${c.exerciseId}'),
                ),
              ],
            ),
          };
    final Widget leading = Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: upNext ? SupremeColors.ink900 : SupremeColors.bgStone,
        shape: BoxShape.circle,
      ),
      child: upNext
          ? const ExcludeSemantics(
              child: Icon(
                Icons.play_arrow_rounded,
                size: 20,
                color: SupremeColors.bgPaper,
              ),
            )
          : planOrder != null
          ? ExcludeSemantics(
              child: Text(
                '$planOrder',
                style: _body(14, SupremeColors.ink900, FontWeight.w800),
              ),
            )
          : ExcludeSemantics(child: Icon(icon, size: 18, color: accent)),
    );
    // Big text or a narrow screen (< 340 dp): the buttons drop under the name and subline (right-aligned)
    // so the name keeps its width; the default size keeps one line.
    final bigOrNarrow =
        MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.15 ||
        MediaQuery.sizeOf(context).width < 340;
    // A two-button row (Next / Swap in + + Queue) also stacks whenever the
    // text column beside the buttons would drop under [_minTextW] dp.
    final twoButtons =
        !upNext &&
        c.group != eng.PlanGroup.notToday &&
        (c.group != eng.PlanGroup.goodSwap || c.replacesExerciseId != null);
    return Container(
      key: Key('planner.row.${c.exerciseId}'),
      constraints: const BoxConstraints(minHeight: LedgerSpace.listRowMin),
      margin: upNext ? const EdgeInsets.only(bottom: 4) : null,
      padding: upNext
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 10)
          : const EdgeInsets.symmetric(vertical: 8),
      decoration: upNext
          ? BoxDecoration(
              color: SupremeColors.bgStone,
              borderRadius: BorderRadius.circular(SupremeShapes.rSm),
            )
          : BoxDecoration(
              border: first
                  ? null
                  : const Border(top: BorderSide(color: SupremeColors.line200)),
            ),
      child: LayoutBuilder(
        builder: (context, box) {
          // icon 36 + gap 12 + gap 8 beside the text.
          final textW = box.maxWidth - 56 - _twoButtonsW;
          final stacked = bigOrNarrow || (twoButtons && textW < _minTextW);
          return stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leading,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: _body(
                                  16,
                                  muted
                                      ? SupremeColors.ink600
                                      : SupremeColors.ink900,
                                  FontWeight.w800,
                                ),
                              ),
                              // The reason IS the point of a swap / not-today row: it wraps
                              // in full. Other sublines stop at two lines.
                              Text(
                                sub,
                                maxLines: c.reason != null ? null : 2,
                                overflow: c.reason != null
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                                style: _body(
                                  13,
                                  muted
                                      ? SupremeColors.ink600
                                      : SupremeColors.ink700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Align(alignment: Alignment.centerRight, child: action),
                  ],
                )
              : Row(
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _body(
                              16,
                              muted
                                  ? SupremeColors.ink600
                                  : SupremeColors.ink900,
                              FontWeight.w800,
                            ),
                          ),
                          // The reason IS the point of a swap / not-today row: it wraps
                          // in full. Other sublines stop at two lines.
                          Text(
                            sub,
                            maxLines: c.reason != null ? null : 2,
                            overflow: c.reason != null
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            style: _body(
                              13,
                              muted
                                  ? SupremeColors.ink600
                                  : SupremeColors.ink700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    action,
                  ],
                );
        },
      ),
    );
  }

  /// Two row buttons side by side: the wider pair ("Swap in" + "+ Queue",
  /// each 48 high with 12 dp padding) plus the 6 dp gap, about 152 dp.
  static const double _twoButtonsW = 152;

  /// The narrowest text column a two-button row keeps beside its buttons.
  static const double _minTextW = 160;

  Widget _rowButton(
    String label, {
    required bool filled,
    required bool muted,
    required String semantic,
    required VoidCallback? onTap,
    required Key key,
  }) {
    final ink = muted ? SupremeColors.ink600 : SupremeColors.ink900;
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
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            color: filled ? ink : SupremeColors.bgStone,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SupremeShapes.rPill),
            ),
          ),
          child: Text(label, style: _body(14, ink, FontWeight.w800)),
        ),
      ),
    );
  }
}
