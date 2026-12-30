import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../../widgets/ledger/ledger_widgets.dart';
import 'add_exercise_screen.dart';

/// The muscle choices for an own exercise: what he reads, the muscle its sets
/// count for, and the ones they count half for.
const List<(String, List<String>, List<String>)> ownMuscleChoices = [
  ('Chest', ['chest'], ['triceps', 'front-delts']),
  ('Shoulders', ['side-delts'], ['front-delts']),
  ('Triceps', ['triceps'], []),
  ('Back', ['lats'], ['biceps', 'traps']),
  ('Biceps', ['biceps'], ['forearms']),
  ('Forearms', ['forearms'], []),
  ('Core', ['abs'], ['obliques']),
  ('Quads', ['quads'], ['glutes']),
  ('Hamstrings', ['hamstrings'], ['glutes']),
  ('Glutes', ['glutes'], ['hamstrings']),
  ('Calves', ['calves'], []),
];

/// "YOUR OWN EXERCISE": name, what he logs, main muscle, and whether the app
/// may plan it (off at first). Pops the exercise. With [editing], only the
/// switch can change (its logged sets depend on the rest), and it can be
/// taken off the list.
class OwnExerciseScreen extends StatefulWidget {
  const OwnExerciseScreen({
    super.key,
    required this.newId,
    required this.takenNames,
    this.name = '',
    this.editing,
  });
  final String newId;

  /// Names already in the list, as [flexSearchKey]s.
  final Set<String> takenNames;
  final String name;
  final eng.CustomExercise? editing;

  @override
  State<OwnExerciseScreen> createState() => _OwnExerciseScreenState();
}

class _OwnExerciseScreenState extends State<OwnExerciseScreen> {
  late final _name = TextEditingController(
    text: widget.editing?.name ?? widget.name,
  );
  eng.CustomLog _log = eng.CustomLog.reps;
  int? _muscle;
  late bool _plan = widget.editing?.appMayPlan ?? false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _clean => _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  bool get _taken => widget.takenNames.contains(flexSearchKey(_clean));

  bool get _ok =>
      flexSearchKey(_clean).isNotEmpty && !_taken && _muscle != null;

  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    final old = widget.editing;
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side - 8, 8),
              child: FlexTitleRow(
                old == null ? 'YOUR OWN EXERCISE' : old.name.toUpperCase(),
              ),
            ),
            Expanded(
              child: ListView(
                key: const Key('own.page'),
                padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  if (old == null) ..._form(),
                  LedgerCard(
                    child: MergeSemantics(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Let the app plan it',
                                  style: LedgerType.bodyText().copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  _plan
                                      ? 'It can turn up in planned workouts'
                                      : 'Off: it only shows up when you add it',
                                  style: LedgerType.caption(Ledger.text2),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            key: const Key('own.plan'),
                            value: _plan,
                            onChanged: (v) => setState(() => _plan = v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (old != null)
                    LedgerButton(
                      key: const Key('own.remove'),
                      label: 'Take it off the list',
                      color: Ledger.error,
                      onTap: () =>
                          Navigator.of(context).pop(old.copyWith(off: true)),
                    ),
                  if (old != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Workouts you logged with it stay as they are.',
                        style: LedgerType.caption(Ledger.text2),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 4, side, 14),
              child: FlexBigButton(
                key: const Key('own.save'),
                label: old == null ? 'SAVE AND ADD' : 'SAVE',
                onTap: old != null
                    ? () =>
                          Navigator.of(context)
                              .pop(old.copyWith(appMayPlan: _plan))
                    : !_ok
                    ? null
                    : () => Navigator.of(context).pop(
                        eng.CustomExercise(
                          id: widget.newId,
                          name: _clean,
                          log: _log,
                          primary: ownMuscleChoices[_muscle!].$2,
                          secondary: ownMuscleChoices[_muscle!].$3,
                          appMayPlan: _plan,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _form() => [
    LedgerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LedgerKicker('NAME'),
          TextField(
            key: const Key('own.name'),
            controller: _name,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            style: LedgerType.bodyL(),
            decoration: InputDecoration(
              border: InputBorder.none,
              counterText: '',
              hintText: 'Band pull-ups',
              errorText: _taken ? 'This name is already in the list' : null,
            ),
          ),
        ],
      ),
    ),
    LedgerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LedgerKicker('WHAT DO YOU LOG?'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (l, label) in const [
                (eng.CustomLog.weight, 'Weight + reps'),
                (eng.CustomLog.eachHand, 'Each hand + reps'),
                (eng.CustomLog.reps, 'Reps only'),
              ])
                FlexChip(
                  key: Key('own.log.${l.name}'),
                  label: label,
                  on: _log == l,
                  onTap: () => setState(() => _log = l),
                ),
            ],
          ),
        ],
      ),
    ),
    LedgerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LedgerKicker('MAIN MUSCLE'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, m) in ownMuscleChoices.indexed)
                FlexChip(
                  key: Key('own.muscle.$i'),
                  label: m.$1,
                  on: _muscle == i,
                  onTap: () => setState(() => _muscle = i),
                ),
            ],
          ),
        ],
      ),
    ),
  ];
}
