import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, LaneIconData, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../theme/supreme_theme.dart';
import '../../widgets/ledger/ledger_widgets.dart';

/// What he chose for a lift he adds (flag `flex`).
class AddChoice {
  const AddChoice({
    required this.exerciseId,
    required this.scope,
    required this.atStart,
    required this.sets,
  });
  final String exerciseId;
  final eng.KeptScope scope;

  /// In a running workout: next, instead of last.
  final bool atStart;
  final int sets;
}

/// Where the lift goes, which decides what is asked about it.
enum AddPlace {
  /// A plan on Today: how often, start or end, sets.
  plan,

  /// A running workout with lifts still to do: next or last, sets.
  running,

  /// A running workout with nothing left to do: sets.
  open,
}

/// Search text and names without spaces, dashes and case, so "pull-ups",
/// "pull ups" and "pullup" all find "Pullups".
String flexSearchKey(String s) =>
    s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

bool flexMatches(eng.FlexOption o, String query) {
  final name = flexSearchKey(o.name);
  return query
          .split(RegExp(r'\s+'))
          .map(flexSearchKey)
          .where((w) => w.isNotEmpty)
          .every(name.contains) ||
      name.contains(flexSearchKey(query));
}

enum _Show { all, todays, mine }

/// "ADD AN EXERCISE": every exercise, with search. Pops an [AddChoice].
class AddExerciseScreen extends StatefulWidget {
  const AddExerciseScreen({
    super.key,
    required this.options,
    required this.muscleNames,
    required this.place,
    this.typeName,
    this.allowKeep,
    this.disableInPlan = false,
    this.onMakeOwn,
    this.onOwnMenu,
    this.inPlan = const {},
  });

  /// Read again after he makes or changes an own exercise.
  final List<eng.FlexOption> Function() options;
  final Map<String, String> muscleNames;
  final AddPlace place;

  /// "Push" for "Every Push day"; null hides that choice (no type).
  final String? typeName;

  /// Whether "How often" (`Just today` / `Every <type> day` / `Every workout`)
  /// is offered. Defaults to `place == AddPlace.plan`; live planned workouts
  /// set this true so pinning an added lift works the same from Today and Live.
  final bool? allowKeep;

  /// Unified Edit exercises mode: lifts already in the workout are labelled
  /// "In workout" and cannot be re-added (reordering happens in Edit exercises
  /// instead of turning Add into a silent MOVE flow).
  final bool disableInPlan;

  /// Makes an own exercise (the text searched for is its first name) and
  /// returns its id; null hides the row.
  final Future<String?> Function(String name)? onMakeOwn;

  /// Opens the settings of an own exercise.
  final Future<void> Function(String exerciseId)? onOwnMenu;

  /// Already in the plan or still to do: said on the row.
  final Set<String> inPlan;

  @override
  State<AddExerciseScreen> createState() => _AddExerciseScreenState();
}

class _AddExerciseScreenState extends State<AddExerciseScreen> {
  final _search = TextEditingController();
  _Show _show = _Show.all;
  late List<eng.FlexOption> _all = widget.options();
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<eng.FlexOption> get _shown => [
    for (final o in _all)
      if (switch (_show) {
            _Show.all => true,
            _Show.todays => o.todays,
            _Show.mine => o.custom,
          } &&
          flexMatches(o, _search.text))
        o,
  ];

  /// One sheet or screen at a time: a second quick tap would stack another.
  Future<void> _once(Future<void> Function() run) async {
    if (_busy) return;
    _busy = true;
    try {
      await run();
    } finally {
      _busy = false;
    }
  }

  Future<void> _pick(eng.FlexOption o) async {
    final choice = await showModalBottomSheet<AddChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Ledger.bg,
      builder: (_) => AddOptionsSheet(
        option: o,
        muscleNames: widget.muscleNames,
        place: widget.place,
        typeName: widget.typeName,
        allowKeep: widget.allowKeep ?? widget.place == AddPlace.plan,
        moving:
            !widget.disableInPlan &&
            widget.place == AddPlace.running &&
            widget.inPlan.contains(o.exerciseId),
      ),
    );
    if (choice != null && mounted) Navigator.of(context).pop(choice);
  }

  Future<void> _make() async {
    final id = await widget.onMakeOwn!(_search.text.trim());
    if (id == null || !mounted) return;
    setState(() => _all = widget.options());
    final o = _all.where((x) => x.exerciseId == id).firstOrNull;
    if (o != null) await _pick(o);
  }

  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    final shown = _shown;
    final hasTodays = _all.any((o) => o.todays);
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side - 8, 8),
              child: FlexTitleRow('ADD AN EXERCISE'),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: TextField(
                key: const Key('add.search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                style: LedgerType.bodyL(),
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: const Padding(
                    padding: EdgeInsets.all(12),
                    child: LaneIcon(LaneIcons.search, color: Ledger.text2),
                  ),
                  filled: true,
                  fillColor: Ledger.card,
                  border: flexInputBorder(Ledger.divider),
                  enabledBorder: flexInputBorder(Ledger.divider),
                  focusedBorder: flexInputBorder(Ledger.text),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (s, label) in [
                      (_Show.all, 'All'),
                      if (hasTodays) (_Show.todays, "Today's muscles"),
                      (_Show.mine, 'Mine'),
                    ])
                      FlexChip(
                        key: Key('add.show.${s.name}'),
                        label: label,
                        on: _show == s,
                        onTap: () => setState(() => _show = s),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                key: const Key('add.list'),
                padding: EdgeInsets.fromLTRB(side, 0, side, 20),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: shown.length + 1,
                itemBuilder: (_, i) =>
                    i < shown.length ? _row(shown[i]) : _end(shown.isEmpty),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(eng.FlexOption o) {
    final sub = [
      o.primary.map((m) => widget.muscleNames[m] ?? m).join(', '),
      if (o.custom)
        'Yours'
      else if (o.equipment.isEmpty)
        'Bodyweight'
      else
        o.kitHere ? o.equipment : '${o.equipment}, not ticked at this gym',
    ].join(' · ');
    final there = widget.inPlan.contains(o.exerciseId);
    final blocked = there && widget.disableInPlan;
    final last = there && !widget.disableInPlan
        ? 'In the list'
        : o.bestReps != null
        ? 'Best ${o.bestReps}'
        : o.lastLine ?? 'New';
    final row = Semantics(
      container: true,
      button: !blocked,
      enabled: !blocked,
      label: blocked
          ? '${o.name}, $sub, already in this workout'
          : '${o.name}, $sub, $last. Add',
      excludeSemantics: true,
      onTap: blocked ? null : () => _once(() => _pick(o)),
      child: InkWell(
        key: Key('add.row.${o.exerciseId}'),
        onTap: blocked ? null : () => _once(() => _pick(o)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Ledger.divider)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.name,
                      style: LedgerType.bodyL(
                        blocked ? Ledger.text3 : Ledger.text,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(sub, style: LedgerType.caption(Ledger.text2)),
                    Text(last, style: LedgerType.caption(Ledger.text3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (blocked)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: const ShapeDecoration(
                    color: Ledger.card2,
                    shape: StadiumBorder(),
                  ),
                  child: Text(
                    'In workout',
                    style: LedgerType.caption(Ledger.text2)
                        .copyWith(fontWeight: FontWeight.w700),
                  ),
                )
              else
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Ledger.text,
                    shape: BoxShape.circle,
                  ),
                  child: const LaneIcon(
                    LaneIcons.plus,
                    size: 20,
                    color: Ledger.card,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!o.custom || widget.onOwnMenu == null) return row;
    // Its own node, so a screen reader can reach it.
    return Row(
      children: [
        Expanded(child: row),
        IconButton(
          key: Key('add.own.${o.exerciseId}'),
          tooltip: 'Change ${o.name}',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const LaneIcon(LaneIcons.more, color: Ledger.text2),
          onPressed: () => _once(() => _own(o.exerciseId)),
        ),
      ],
    );
  }

  Future<void> _own(String id) async {
    await widget.onOwnMenu!(id);
    if (mounted) setState(() => _all = widget.options());
  }

  Widget _end(bool nothing) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (nothing)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(
            _show == _Show.mine && _search.text.trim().isEmpty
                ? 'You have not made an exercise yet.'
                : 'Nothing found.',
            key: const Key('add.none'),
            style: LedgerType.bodyText(Ledger.text2),
          ),
        ),
      if (widget.onMakeOwn != null) ...[
        const SizedBox(height: 14),
        FlexOutlineRow(
          key: const Key('add.make'),
          title: 'Not in the list?',
          sub: 'Make your own exercise',
          icon: LaneIcons.chevronRight,
          onTap: () => _once(_make),
        ),
      ],
    ],
  );
}

/// How often, where and how many sets. Pops an [AddChoice].
class AddOptionsSheet extends StatefulWidget {
  const AddOptionsSheet({
    super.key,
    required this.option,
    required this.muscleNames,
    required this.place,
    this.typeName,
    this.allowKeep,
    this.moving = false,
  });

  /// Already to do in the running workout: only its place changes.
  final bool moving;
  final eng.FlexOption option;
  final Map<String, String> muscleNames;
  final AddPlace place;
  final String? typeName;
  final bool? allowKeep;

  @override
  State<AddOptionsSheet> createState() => _AddOptionsSheetState();
}

class _AddOptionsSheetState extends State<AddOptionsSheet> {
  eng.KeptScope _scope = eng.KeptScope.today;
  bool _atStart = true;
  int _sets = 3;

  @override
  Widget build(BuildContext context) {
    final o = widget.option;
    final side = ledgerSide(context);
    final plan = widget.place == AddPlace.plan;
    final keep = widget.allowKeep ?? plan;
    final reps = o.unit == eng.LoadUnit.bodyweight;
    return SafeArea(
      top: false,
      child: Column(
        key: const Key('add.options'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(side, 18, side, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    o.name.toUpperCase(),
                    semanticsLabel: o.name,
                    style: LedgerType.title(),
                  ),
                  Text(
                    [
                      o.primary
                          .map((m) => widget.muscleNames[m] ?? m)
                          .join(', '),
                      if (o.equipment.isNotEmpty) o.equipment,
                    ].join(' · '),
                    style: LedgerType.caption(Ledger.text2),
                  ),
                  const SizedBox(height: 12),
                  if (keep)
                    LedgerCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const LedgerKicker('HOW OFTEN'),
                          _often(
                            eng.KeptScope.today,
                            'Just today',
                            'Gone after this workout',
                          ),
                          if (widget.typeName != null)
                            _often(
                              eng.KeptScope.type,
                              'Every ${widget.typeName} day',
                              'Stays until you take it off',
                            ),
                          _often(
                            eng.KeptScope.all,
                            'Every workout',
                            'All planned days, until you take it off',
                          ),
                        ],
                      ),
                    ),
                  if (widget.place != AddPlace.open)
                    LedgerCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const LedgerKicker('WHERE'),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FlexChip(
                                key: const Key('add.where.start'),
                                label: plan ? 'At the start' : 'Next',
                                on: _atStart,
                                onTap: () => setState(() => _atStart = true),
                              ),
                              FlexChip(
                                key: const Key('add.where.end'),
                                label: 'At the end',
                                on: !_atStart,
                                onTap: () => setState(() => _atStart = false),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  if (!widget.moving)
                    LedgerCard(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const LedgerKicker('SETS'),
                                const SizedBox(height: 4),
                                Text(
                                  reps
                                      ? 'As many reps as you can'
                                      : 'Reps and weight from last time',
                                  style: LedgerType.caption(Ledger.text2),
                                ),
                              ],
                            ),
                          ),
                          _step(
                            const Key('add.sets.less'),
                            LaneIcons.minus,
                            'One set less',
                            _sets > 1 ? () => setState(() => _sets--) : null,
                          ),
                          SizedBox(
                            width: 52,
                            child: Text(
                              '$_sets',
                              key: const Key('add.sets'),
                              textAlign: TextAlign.center,
                              style: LedgerType.displayS(),
                            ),
                          ),
                          _step(
                            const Key('add.sets.more'),
                            LaneIcons.plus,
                            'One set more',
                            _sets < eng.flexMaxSets
                                ? () => setState(() => _sets++)
                                : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 4, side, 14),
            child: FlexBigButton(
              key: const Key('add.confirm'),
              label:
                  '${widget.moving ? 'MOVE' : 'ADD'} ${o.name.toUpperCase()}',
              onTap: () => Navigator.of(context).pop(
                AddChoice(
                  exerciseId: o.exerciseId,
                  scope: _scope,
                  atStart: _atStart,
                  sets: _sets,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _often(eng.KeptScope s, String title, String sub) => FlexRadioRow(
    key: Key('add.often.${s.name}'),
    title: title,
    sub: sub,
    on: _scope == s,
    onTap: () => setState(() => _scope = s),
  );

  Widget _step(Key key, LaneIconData icon, String label, VoidCallback? onTap) =>
      FlexRoundButton(key: key, icon: icon, label: label, onTap: onTap);
}

// ------------------------------------------------------- shared small parts

OutlineInputBorder flexInputBorder(Color c) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(SupremeShapes.rMd),
  borderSide: BorderSide(color: c, width: 1.5),
);

/// A screen title with a close button.
class FlexTitleRow extends StatelessWidget {
  const FlexTitleRow(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(title, style: LedgerType.title()),
        ),
      ),
      IconButton(
        key: const Key('flex.close'),
        tooltip: 'Close',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: const LaneIcon(LaneIcons.close, color: Ledger.text),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    ],
  );
}

class FlexChip extends StatelessWidget {
  const FlexChip({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      customBorder: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: ShapeDecoration(
          color: on ? Ledger.text : Ledger.card,
          shape: StadiumBorder(
            side: BorderSide(
              color: on ? Ledger.text : Ledger.divider,
              width: 1.5,
            ),
          ),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            style: LedgerType.bodyText(on ? Ledger.card : Ledger.text)
                .copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    ),
  );
}

class FlexRadioRow extends StatelessWidget {
  const FlexRadioRow({
    super.key,
    required this.title,
    required this.sub,
    required this.on,
    required this.onTap,
  });
  final String title;
  final String sub;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    inMutuallyExclusiveGroup: true,
    checked: on,
    label: '$title. $sub',
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: on ? Ledger.text : Ledger.text2,
                  width: on ? 8 : 2,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: LedgerType.bodyText().copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(sub, style: LedgerType.caption(Ledger.text2)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class FlexRoundButton extends StatelessWidget {
  const FlexRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final LaneIconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: onTap == null ? Ledger.card2 : Ledger.text,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Center(
            child: LaneIcon(
              icon,
              color: onTap == null ? Ledger.text3 : Ledger.card,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The one solid action of a sheet or screen.
class FlexBigButton extends StatelessWidget {
  const FlexBigButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: onTap == null ? Ledger.card2 : Ledger.text,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: LedgerType.displayS(
                onTap == null ? Ledger.text3 : Ledger.card,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// An outlined row that adds something.
class FlexOutlineRow extends StatelessWidget {
  const FlexOutlineRow({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.sub,
  });
  final String title;
  final String? sub;
  final LaneIconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: [title, ?sub].join('. '),
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SupremeShapes.rMd),
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: Ledger.card,
          borderRadius: BorderRadius.circular(SupremeShapes.rMd),
          border: Border.all(color: Ledger.text2, width: 1.5),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: LedgerType.bodyText().copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (sub != null)
                    Text(sub!, style: LedgerType.caption(Ledger.text2)),
                ],
              ),
            ),
            LaneIcon(icon, color: Ledger.text),
          ],
        ),
      ),
    ),
  );
}
