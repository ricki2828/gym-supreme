import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../widgets/boundary_morph.dart';
import '../widgets/dumbbell_slider.dart';
import '../widgets/live_clock.dart';
import '../widgets/ledger/ledger_widgets.dart';
import '../widgets/lit_widgets.dart';
import '../widgets/roll_text.dart';
import '../widgets/plate_sleeve.dart';
import '../widgets/rest_drain.dart';
import '../widgets/scroll_compress.dart';
import 'flex/add_exercise_screen.dart' show FlexOutlineRow;
import 'flex/own_workout_panel.dart';
import 'view_models.dart';
import '../theme/kit_look.dart';
import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart' show supremeAccent;

/// Ledger text for the live screens (spec section 2): display numerals are
/// Barlow with tabular figures; body and kickers are Jakarta with no tnum.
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

/// [_cap] for a running clock: equal-width digits so it does not jitter.
TextStyle _clock(double size, [Color colour = Ledger.text3]) =>
    _cap(size, colour).copyWith(fontFeatures: RunSoloType.tabular);

/// The gym hero tile: the gym wash with a faint edge, 28 px radius. One per live screen. [pad] is 22
/// (spec) except where a short phone needs the room back.
class _Hero extends StatelessWidget {
  const _Hero({required this.child, this.pad = LedgerSpace.heroPad});
  final Widget child;
  final double pad;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LedgerSpace.cardGap),
    child: Material(
      color: Ledger.accentSoft,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SupremeShapes.rLg),
        side: BorderSide(color: Ledger.accent.withValues(alpha: 0.18)),
      ),
      child: Padding(padding: EdgeInsets.all(pad), child: child),
    ),
  );
}

/// What is pinned under a scrolling live screen: solid paper with a hairline
/// on top, so a row passing under it reads as covered, not cut in half.
class _Dock extends StatelessWidget {
  const _Dock({required this.child, this.color = Ledger.bg});
  final Widget child;
  final Color color;

  /// Room under the last row of the list above a dock.
  static const double clearance = 24;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const Key('live.dock'),
    decoration: BoxDecoration(
      color: color,
      border: const Border(top: BorderSide(color: Ledger.divider)),
    ),
    child: Padding(padding: const EdgeInsets.only(top: 1), child: child),
  );
}

/// Under a dumbbell weight on the hero: who the number belongs to (D1). A
/// dumbbell and "EACH HAND", then the both-hands total in words so
/// 20 and 40 can't be mixed up. [compact] (a short screen) drops the
/// sentence and keeps the tag; the zones layout hides both at big text on a
/// short phone (see tight), where DONE's caption says "each hand".
class _EachHand extends StatelessWidget {
  const _EachHand({required this.loadG, this.compact = false});
  final int? loadG;
  final bool compact;

  /// Screens shorter than this (dp) get the compact tag.
  static bool shortScreen(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 700;
  @override
  Widget build(BuildContext context) {
    final g = loadG;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          decoration: BoxDecoration(
            color: Ledger.text,
            borderRadius: BorderRadius.circular(SupremeShapes.rSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LaneIcon(
                LaneIcons.strength,
                size: 20,
                color: Ledger.accentSoft,
              ),
              const SizedBox(width: 8),
              Text('EACH HAND', style: _cap(12, Ledger.accentSoft)),
            ],
          ),
        ),
        if (g != null && !compact) ...[
          const SizedBox(height: 6),
          Text(
            'Weight of one dumbbell · ${kg(g * 2)} kg both hands together',
            key: const Key('live.both_hands'),
            textAlign: TextAlign.center,
            style: _body(13, Ledger.text3, FontWeight.w600),
          ),
        ],
      ],
    );
  }
}

/// The weight slider under the KG stepper, always before DONE. Open where the
/// phone has room; else behind a Slider button, so DONE stays on screen.
class _WeightSlider extends StatefulWidget {
  const _WeightSlider({
    required this.slider,
    required this.loadG,
    required this.eachHand,
    this.gap = 6,
  });

  /// Null with nothing to slide between: only the EACH HAND tag is drawn.
  final Widget? slider;
  final int? loadG;
  final bool eachHand;

  /// Between the stepper and the tag.
  final double gap;

  /// Room for the open slider with DONE still on screen: 740 dp and the foot
  /// of its end labels, and more as the text grows (measured in
  /// dumbbell_slider_test).
  static bool fits(BuildContext context) {
    final q = MediaQuery.of(context);
    final grown = q.textScaler.scale(10) / 10 - 1;
    return q.size.height - q.padding.vertical >=
        740 + LoadSlider.footOf(context) + 260 * (grown < 0 ? 0 : grown);
  }

  @override
  State<_WeightSlider> createState() => _WeightSliderState();
}

class _WeightSliderState extends State<_WeightSlider> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final slider = widget.slider;
    if (slider == null || _WeightSlider.fits(context)) {
      return Column(
        children: [
          if (widget.eachHand) ...[
            SizedBox(height: widget.gap),
            _EachHand(
              loadG: widget.loadG,
              compact: _EachHand.shortScreen(context),
            ),
          ],
          ?slider,
        ],
      );
    }
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Only the tag shrinks at big text: the button keeps its 48 dp.
              if (widget.eachHand) ...[
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _EachHand(loadG: widget.loadG, compact: true),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              // The button stops growing where the row ends (huge text on a tiny
              // screen) and leaves the tag 40 dp; its label shrinks inside.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: max(
                    SupremeShapes.target,
                    box.maxWidth - (widget.eachHand ? 48 : 0),
                  ),
                ),
                child: Semantics(
                  button: true,
                  expanded: _open,
                  label: 'Weight slider',
                  excludeSemantics: true,
                  onTap: _toggle,
                  child: InkWell(
                    key: const Key('live.slider_toggle'),
                    onTap: _toggle,
                    borderRadius: BorderRadius.circular(SupremeShapes.rPill),
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: SupremeShapes.target,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'Slider',
                                style: _body(14, Ledger.text, FontWeight.w800),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          LaneIcon(
                            _open ? LaneIcons.chevronUp : LaneIcons.chevronDown,
                            size: 16,
                            color: Ledger.text,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_open) slider,
      ],
    );
  }

  void _toggle() => setState(() => _open = !_open);
}

/// The workout type as data: a dot in its colour and its name. Never a
/// background.
class _TypeKicker extends StatelessWidget {
  const _TypeKicker(this.type);
  final WorkoutType? type;
  @override
  Widget build(BuildContext context) {
    final t = type;
    if (t == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: t.colour, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(t.label.toUpperCase(), style: _cap(12, Ledger.text3)),
          ),
        ],
      ),
    );
  }
}

enum SetTile { done, current, pending, skipped }

/// One set of the lift on screen, for the rest screen's table: what was
/// logged, or what is still to come.
class LiveSetRow {
  const LiveSetRow({
    required this.ordinal,
    required this.tile,
    required this.reps,
    required this.loadG,
    this.short = 0,
  });
  final int ordinal;
  final SetTile tile;

  /// Seconds on a timed set.
  final int? reps;
  final int? loadG;

  /// Reps missing against the plan (logged sets only); 0 = none.
  final int short;
}

/// The lighter next set after missed reps (gym_engine `easierNextOf`), and
/// the weight he just used beside it.
class EasierChoice {
  const EasierChoice({
    required this.afterSet,
    required this.plannedReps,
    required this.short,
    required this.loadG,
    required this.reps,
    required this.keepLoadG,
    required this.keepReps,
    required this.using,
  });
  final int afterSet, plannedReps, short;
  final int loadG, reps, keepLoadG, keepReps;

  /// The next set holds the lighter choice now.
  final bool using;

  String get reason =>
      'Set $afterSet was $short reps short of $plannedReps. '
      'At ${kg(loadG)} kg you can aim for $reps.';
}

/// Everything the live screen shows. Built from the session snapshot plus
/// the screen's draft (the +/- before Done) by the live controller.
class LiveView {
  const LiveView({
    required this.type,
    required this.exerciseName,
    required this.lift,
    required this.lifts,
    required this.set,
    required this.sets,
    required this.rail,
    required this.reps,
    required this.loadG,
    required this.unit,
    required this.targetReps,
    required this.targetLoadG,
    required this.restS,
    required this.upNext,
    this.queue = const [],
    this.canDoLater = false,
    this.atExerciseEnd = false,
    required this.elapsedS,
    this.lastTime,
    this.startingWeightG,
    this.doneElsewhere = false,
    this.canLoadUp = true,
    this.canLoadDown = true,
    this.restLeftS,
    this.restTotalS,
    this.platesG,
    this.paused = false,
    this.allDone = false,
    this.open = false,
    this.timerBlock = false,
    this.setId,
    this.blockTitle,
    this.undoLabel,
    this.justDone,
    this.canSwap = false,
    this.canSwapThen = false,
    this.doneSets = 0,
    this.volumeKg = 0,
    this.leftSets = 0,
    this.plateLine,
    this.loadStepsG = const [],
    this.setRows = const [],
    this.easier,
  });

  /// The sets of the current exercise with their numbers, first to last.
  final List<LiveSetRow> setRows;

  /// A lighter next set after missed reps, or null: nothing to suggest.
  final EasierChoice? easier;

  /// The gym's loads for this lift in grams, ascending: what - / + walk, and
  /// the stops of the dumbbell slider. Empty: no slider.
  final List<int> loadStepsG;

  /// Per-side plates for the current barbell load ("Per side 20 + 1.25"), or
  /// null: not a barbell lift, or plate math is off (0.3 P1).
  final String? plateLine;

  final WorkoutType? type;
  final String exerciseName;

  /// 1-based.
  final int lift, lifts, set, sets;

  /// Sets of the current exercise, first to last.
  final List<SetTile> rail;

  /// What Done will log.
  final int reps;
  final int? loadG;
  final LoadUnit unit;

  /// The plan for this set; null load = cold start: no weight to suggest,
  /// mostly because it is the [firstTime].
  final int? targetReps;
  final int? targetLoadG;

  /// "Last time 3 sets · 10 × 22 kg each hand", or null.
  final String? lastTime;

  /// The starting weight he typed for this lift (0.3 S1) when it seeded
  /// this session: no history anywhere. Still a cold start for the one-tap
  /// metric, but the screen says where the load came from instead of
  /// "first time".
  final int? startingWeightG;

  /// Logged at another gym and not at this one.
  final bool doneElsewhere;
  final bool canLoadUp, canLoadDown;

  /// Rest after this set, seconds.
  final int restS;

  /// Exercises after the current one that still have sets to do, in order.
  final List<PlanItem> upNext;

  /// Every exercise with sets to do, the current one first: the drag-to-
  /// reorder list. Logged sets stay with their exercise.
  final List<PlanItem> queue;

  /// "Do later" is offered: another exercise is waiting, and the current set
  /// is not a timer block (a block in progress cannot move).
  final bool canDoLater;

  /// The last set of an exercise was just logged and the current exercise has
  /// nothing logged yet, with others still waiting: "WHAT'S NEXT?" is offered.
  /// Picking uses the same rule (and block lock) as [canDoLater].
  final bool atExerciseEnd;

  /// Seconds left in the running rest; null = not resting.
  final int? restLeftS;

  /// The running rest's whole length, seconds (±15 moves it): what the
  /// draining bar is a share of. Null when not resting.
  final int? restTotalS;

  /// The plates [plateLine] names, one side, heaviest first (empty = bare
  /// bar). Null when there is no exact load to draw.
  final List<int>? platesG;
  final int elapsedS;
  final bool paused;

  /// Every set is logged or skipped: only Finish is left.
  final bool allDone;

  /// A workout with no plan (flag `flex`): with [allDone] there is nothing to
  /// do yet, not nothing left to do.
  final bool open;

  /// The current set is a cut-2 timer block (EMOM, AMRAP, intervals). Its
  /// controls come from the caller's setExtra (the timer panel), so the
  /// reps/load steppers, last-time line, DONE and the rest panel are hidden.
  final bool timerBlock;

  /// The current set's id, so a typed value lands on the set the number pad
  /// was opened on, never the next one.
  final String? setId;

  /// The block's own name ("EMOM 20 × 1:00"); null when not a block or
  /// unreadable. Shown wherever a set would show "reps × load".
  final String? blockTitle;

  /// The last logged set, e.g. "Dumbbell bench press 10 × 22 kg each hand"; null
  /// when nothing is logged yet (no Undo).
  final String? undoLabel;

  /// "Dumbbell bench press · set 3 of 3": the set just logged, for the rest
  /// screen's "Just done" line. Null when nothing is logged or the last act
  /// was a skip.
  final String? justDone;

  /// The current exercise has nothing logged yet, so it can be swapped.
  final bool canSwap;

  /// The lift after this one has no logged set yet, so it can be swapped too.
  final bool canSwapThen;

  /// For the Finish confirm: sets logged, and sets still pending (dropped).
  final int doneSets;

  /// Sum of load x reps over the logged sets, in kg (the All done card).
  final double volumeKg;
  final int leftSets;

  bool get coldStart =>
      targetLoadG == null && (unit == LoadUnit.kg || unit == LoadUnit.kgEach);

  /// No weight, and never logged anywhere he trains.
  bool get firstTime => coldStart && lastTime == null && !doneElsewhere;

  /// The line under the lift's name: last time, or why there is no weight.
  String get lastLine => coldStart && startingWeightG != null
      ? 'Starting weight you set: ${loadLabel(startingWeightG, unit)}.'
      : firstTime
      ? 'First time here. Pick a starting weight.'
      : coldStart && lastTime != null
      ? 'Done here before, but there is no weight to go by today. Pick one.'
      : coldStart
      ? 'Not done at this gym yet. Pick a starting weight.'
      : lastTime ?? 'No history for this lift at this gym yet.';

  bool get asPlanned => reps == targetReps && loadG == targetLoadG;
}

enum _FinishChoice { keep, finish, discard }

const _destructive = Ledger.error;

/// "Discard this workout? N sets will be lost." True when he confirms. One
/// copy for the live screen and the Resume card on Today.
Future<bool> askDiscard(BuildContext context, int doneSets) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Discard this workout?'),
      content: Text(
        doneSets == 0
            ? 'Nothing has been logged.'
            : '$doneSets ${doneSets == 1 ? 'set' : 'sets'} will be lost.',
      ),
      actions: [
        TextButton(
          key: const Key('discard.keep'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep it'),
        ),
        TextButton(
          key: const Key('discard.confirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          style: TextButton.styleFrom(foregroundColor: _destructive),
          child: const Text('Discard'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Live logging (plan item 4; b-live.png): prefill from last time, one-tap
/// Done, +/- on the gym's real weights, auto rest, drag to reorder.
class LiveScreen extends StatelessWidget {
  const LiveScreen({
    super.key,
    required this.view,
    this.onReps,
    this.onLoad,
    this.onTypeReps,
    this.onTypeLoad,
    this.onDone,
    this.onSlideLoad,
    this.onSkipSet,
    this.onRestDelta,
    this.onRestPlanDelta,
    this.onSkipRest,
    this.onReorder,
    this.onDoLater,
    this.onPickNext,
    this.onMoveItem,
    this.onChangeOrder,
    this.onPause,
    this.onFinish,
    this.onDiscard,
    this.onUndo,
    this.onEasier,
    this.onSwap,
    this.onSwapThen,
    this.onForm,
    this.onAddSet,
    this.onOpenLog,
    this.setExtra,
    this.actions = const [],
    this.restPlanner,
    this.restStats,
    this.restStatsFull,
    this.restStatsOpen = false,
    this.onRestStatsOpen,
    this.zones = false,
    this.onAddTimer,
    this.voiceButton,
    this.onStats,
    this.restNextStats = false,
    this.onAddExercise,
    this.ownWorkout,
    this.unifiedEdit = false,
  });

  /// Flag `flex`: unified "Edit exercises" framework — one "Edit exercises"
  /// button on Live set and Rest (always visible), no "Everything else" on
  /// Rest, no "What's next?" card, no duplicate Add/Do-later in menus, and
  /// 1-tap Swap kept on the current lift.
  final bool unifiedEdit;

  /// Flag `flex`: opens the full exercise list. Null hides every way in.
  final VoidCallback? onAddExercise;

  /// What [_AllDone] shows for a workout with no plan ([LiveView.open]).
  final OwnWorkoutPanel? ownWorkout;

  final LiveView view;

  /// The rest screen's NEXT lift is not the one its STATS side is about, so
  /// the NEXT card gets its own way in ([onStats]).
  final bool restNextStats;

  /// Features.restStats: opens the stats of a lift still to do (the current
  /// one too), by exercise id. Null hides every way in.
  final ValueChanged<String>? onStats;

  /// F2 (Features.planner): the "Plan next" section of the rest screen
  /// ([RestPlanner]). When set, the rest screen is the planner layout; null
  /// keeps the classic one.
  final Widget? restPlanner;

  /// Features.restStats: the trend card on the rest screen, above NEXT.
  final Widget? restStats;

  /// The full-screen stats of the planner rest screen; non-null shows the
  /// PLAN | STATS switch. [restStatsOpen] picks the side.
  final Widget? restStatsFull;
  final bool restStatsOpen;
  final ValueChanged<bool>? onRestStatsOpen;

  /// F4 (Features.zones): the set screen as clear one-job zones (top bar,
  /// stage, NEXT strip). False keeps the classic layout.
  final bool zones;

  /// V-ui (Features.voice): builds HOLD TO SAY beside DONE (under it when
  /// stacked: text scale >= 1.15 or width < 340). `stacked` and the DONE
  /// height are given. Null hides it (flag off, voice unavailable, a timed
  /// set, the rest screen).
  final Widget Function(bool stacked, double height)? voiceButton;

  /// Zones: "Add timer" in the menu (the classic layout builds its own
  /// button in [actions]). Null hides it.
  final VoidCallback? onAddTimer;

  /// Cut-2 slot under the last-time line (ghost line for the current set).
  final Widget? setExtra;

  /// Cut-2 slot: extra actions above Pause/Finish (e.g. "Add timer block").
  final List<Widget> actions;

  /// +1 / -1 rep.
  final ValueChanged<int>? onReps;

  /// +1 / -1 step along the gym's weight list.
  final ValueChanged<int>? onLoad;

  /// A typed rep count (seconds on a timed set), with the set id it was
  /// typed for.
  final void Function(int value, String? setId)? onTypeReps;

  /// A typed load in grams (any value, on the gym's list or not).
  final void Function(int grams, String? setId)? onTypeLoad;

  /// May answer a `Future<bool>`: false when the log was refused (no burst).
  final FutureOr<void> Function()? onDone;

  /// The slider's weight for the set [setId], in grams.
  final Future<void> Function(int grams, String? setId)? onSlideLoad;
  final VoidCallback? onSkipSet;

  /// ±15 s on the planned or running rest.
  final ValueChanged<int>? onRestDelta;

  /// ±15 s on the rest planned for after this set (the set screen's THEN
  /// REST card); there is no running rest to move yet.
  final ValueChanged<int>? onRestPlanDelta;
  final VoidCallback? onSkipRest;

  /// Indexes within [LiveView.queue] (the current exercise is index 0).
  final void Function(int from, int to)? onReorder;

  /// Move the current exercise to just after the next one.
  final VoidCallback? onDoLater;

  /// "What's next?": do the exercise at this [LiveView.queue] index now. It
  /// becomes the first pending one; the others keep their order.
  final ValueChanged<String>? onPickNext;

  /// Move up / down from a row's menu, by exercise id.
  final void Function(String exerciseId, int delta)? onMoveItem;

  /// Opens the reorder sheet (see [showReorderSheet]).
  final VoidCallback? onChangeOrder;
  final VoidCallback? onPause;

  /// Called after he confirms (with sets left) or straight away (all done).
  final VoidCallback? onFinish;

  /// Throw the whole workout away (journal deleted, nothing saved). Offered
  /// inside the Finish confirm, after a second "are you sure".
  final VoidCallback? onDiscard;

  /// Undo the last logged set (P1-6).
  final VoidCallback? onUndo;

  /// The rest screen's choice after missed reps: true = the lighter weight,
  /// false = the weight he just used ([LiveView.easier]).
  final ValueChanged<bool>? onEasier;

  /// Swap the current exercise (only offered while nothing of it is logged).
  final VoidCallback? onSwap;

  /// Swap the lift that follows this one (its id), from the rest screen.
  final void Function(String exerciseId)? onSwapThen;

  /// Opens the 1-tap Ledger Form Sheet for the current exercise.
  final VoidCallback? onForm;

  /// One more set on the current exercise.
  final VoidCallback? onAddSet;

  /// F3: open the session log (the header's LOG pill and the set rail).
  final VoidCallback? onOpenLog;

  /// Finish with sets still pending asks first (P1-6: Finish used to sit
  /// beside Pause and end the workout in one tap).
  Future<void> _confirmFinish(BuildContext context) async {
    final f = onFinish;
    if (f == null) return;
    final d = onDiscard;
    if (view.doneSets == 0 && d != null) {
      // Nothing logged: storing an empty workout helps nobody.
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Nothing logged'),
          content: const Text('Discard this workout?'),
          actions: [
            TextButton(
              key: const Key('finish.keep'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep going'),
            ),
            TextButton(
              key: const Key('finish.nothing_discard'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(foregroundColor: _destructive),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard == true) d();
      return;
    }
    if (view.leftSets == 0) return f();
    final choice = await showDialog<_FinishChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Finish this workout?'),
        content: Text(
          '${view.doneSets} ${view.doneSets == 1 ? 'set' : 'sets'} logged. '
          '${view.leftSets} not done ${view.leftSets == 1 ? 'is' : 'are'} '
          'dropped.',
        ),
        actions: [
          if (d != null)
            TextButton(
              key: const Key('finish.discard'),
              onPressed: () => Navigator.of(ctx).pop(_FinishChoice.discard),
              style: TextButton.styleFrom(foregroundColor: _destructive),
              child: const Text('Discard workout'),
            ),
          TextButton(
            key: const Key('finish.keep'),
            onPressed: () => Navigator.of(ctx).pop(_FinishChoice.keep),
            child: const Text('Keep going'),
          ),
          TextButton(
            key: const Key('finish.confirm'),
            onPressed: () => Navigator.of(ctx).pop(_FinishChoice.finish),
            child: const Text('Finish'),
          ),
        ],
      ),
    );
    if (choice == _FinishChoice.finish) f();
    if (choice == _FinishChoice.discard && d != null && context.mounted) {
      if (await askDiscard(context, view.doneSets)) d();
    }
  }

  /// Finish, pinned to the bottom of the rest screen. The set screens have it
  /// in the menu, away from the thumb that taps DONE.
  /// [onOrder] puts Edit exercises (or Change order) beside it.
  Widget _finishBar(BuildContext context, {VoidCallback? onOrder}) {
    final finish = _barButton(
      'Finish workout',
      key: const Key('live.finish'),
      onTap: onFinish == null ? null : () => _confirmFinish(context),
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          ledgerSide(context),
          6,
          ledgerSide(context),
          10,
        ),
        child: onOrder == null
            ? finish
            : Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: unifiedEdit
                          ? 'Edit exercises: reorder, swap, remove or add'
                          : 'Change order of the exercises still to do',
                      excludeSemantics: true,
                      onTap: onOrder,
                      child: _barButton(
                        unifiedEdit ? 'Edit exercises' : 'Change order',
                        key: const Key('live.change_order'),
                        icon: unifiedEdit ? LaneIcons.edit : LaneIcons.reorder,
                        filled: unifiedEdit,
                        onTap: onOrder,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: finish),
                ],
              ),
      ),
    );
  }

  Widget _barButton(
    String label, {
    required Key key,
    required VoidCallback? onTap,
    LaneIconData? icon,
    bool filled = false,
  }) => OutlinedButton(
    key: key,
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      foregroundColor: filled ? Ledger.card : Ledger.text,
      backgroundColor: filled ? Ledger.text : Ledger.card2,
      minimumSize: const Size.fromHeight(LedgerSpace.secondaryButtonMin),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SupremeShapes.rPill),
      ),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            LaneIcon(icon, size: 18, color: filled ? Ledger.card : Ledger.text),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: _body(
              17,
              filled ? Ledger.card : Ledger.text,
              FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );

  /// DONE with HOLD TO SAY beside it (or under it when stacked).
  Widget _withVoice(BuildContext context, double height, Widget done) {
    final make = voiceButton;
    if (make == null) return done;
    final stacked =
        MediaQuery.textScalerOf(context).scale(16) / 16 >= 1.15 ||
        MediaQuery.sizeOf(context).width < 340;
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [done, const SizedBox(height: 8), make(true, 56)],
      );
    }
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: done),
          const SizedBox(width: 10),
          SizedBox(width: 88, child: make(false, height)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (view.allDone) {
      return _AllDone(
        view: view,
        onFinish: onFinish == null ? null : () => _confirmFinish(context),
        onUndo: onUndo,
        onAddExercise: onAddExercise,
        own: view.open ? ownWorkout : null,
      );
    }
    if (view.restLeftS != null) {
      return _RestScreen(
        view: view,
        unifiedEdit: unifiedEdit,
        onRestDelta: onRestDelta,
        onSkipRest: onSkipRest,
        onPickNext: unifiedEdit ? null : onPickNext,
        onEasier: onEasier,
        onSwapThen: !unifiedEdit && view.canSwapThen ? onSwapThen : null,
        menu: _restMenu(),
        planner: unifiedEdit ? null : restPlanner,
        onNextStats: restNextStats ? _statsOfCurrent : null,
        stats: restStats,
        statsFull: restStatsFull,
        statsOpen: restStatsOpen,
        onStatsOpen: onRestStatsOpen,
        // Edit the next set while resting (X1): the current set is the next
        // one, so the same steppers apply. Not for a timer block.
        nextEdit: view.timerBlock || (onReps == null && onLoad == null)
            ? null
            : Column(
                children: [
                  const SizedBox(height: 10),
                  _repsStepper(
                    context,
                    ink: Ledger.text,
                    bg: Ledger.card,
                    size: 56,
                  ),
                  if (view.unit == LoadUnit.kg ||
                      view.unit == LoadUnit.kgEach) ...[
                    const SizedBox(height: 6),
                    _loadStepper(
                      context,
                      ink: Ledger.text,
                      bg: Ledger.card,
                      size: 56,
                    ),
                  ],
                ],
              ),
        finishBar: _finishBar(
          context,
          onOrder: (unifiedEdit || view.queue.length > 1)
              ? onChangeOrder
              : null,
        ),
      );
    }
    if (zones) return _zonesSet(context);
    const ink = Ledger.text;
    final side = ledgerSide(context);
    final loaded = view.unit == LoadUnit.kg || view.unit == LoadUnit.kgEach;
    // Hand the set to the timer panel only when one is given: a block opened
    // in a build without it falls back to the normal set controls.
    final blockUi = view.timerBlock && setExtra != null;
    final lastLine = view.firstTime && view.startingWeightG == null
        ? 'First time here. Pick a starting weight; the app remembers it.'
        : view.lastLine;
    final slider = blockUi ? null : _loadSlider();
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        bottom: false,
        child: ScrollCompress(
          title: view.exerciseName.toUpperCase(),
          style: _num(24, ink),
          side: side,
          // The big title sits below the header and the set strip here, so
          // the strip waits until it has actually left the top.
          start: 130,
          end: 190,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              side,
              16,
              side,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              _Header(
                view: view,
                ink: Ledger.text3,
                onPause: onPause,
                onOpenLog: onOpenLog,
                menu: _menu(context),
              ),
              const SizedBox(height: 8),
              // The set strip runs across the screen (it used to be a column
              // on the right edge that collided with the content).
              _SetRail(
                key: ValueKey(view.setId),
                rail: view.rail,
                accent: supremeAccent(view.type),
                onTap: onOpenLog,
                label: _logLabel(view),
                freshKey: view.setId,
              ),
              const SizedBox(height: 16),
              _TypeKicker(view.type),
              BoundaryMorphTarget(
                name: view.exerciseName,
                child: Text(
                  view.exerciseName.toUpperCase(),
                  style: _num(view.exerciseName.length > 18 ? 32 : 44, ink),
                  semanticsLabel: view.exerciseName,
                ),
              ),
              const SizedBox(height: 14),
              if (blockUi) ...[
                ?setExtra,
                const SizedBox(height: LedgerSpace.cardGap),
              ] else
                _Hero(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _repsStepper(
                        context,
                        ink: Ledger.text,
                        bg: Ledger.accentSoft,
                        size: 64,
                      ),
                      if (loaded) ...[
                        const SizedBox(height: 8),
                        _loadStepper(
                          context,
                          ink: Ledger.text,
                          bg: Ledger.accentSoft,
                          size: 84,
                        ),
                        Center(
                          child: _WeightSlider(
                            slider: slider,
                            loadG: view.loadG,
                            eachHand: view.unit == LoadUnit.kgEach,
                          ),
                        ),
                        if (view.plateLine != null) ...[
                          const SizedBox(height: 6),
                          PlateLine(
                            text: view.plateLine!,
                            platesG: view.platesG,
                            textKey: const Key('live.plates'),
                            style: _body(16, Ledger.text, FontWeight.w800),
                          ),
                        ],
                      ],
                      const SizedBox(height: 10),
                      Text(
                        lastLine,
                        style: _body(15, Ledger.text3, FontWeight.w600),
                      ),
                      ?setExtra,
                      const SizedBox(height: 14),
                      _withVoice(
                        context,
                        96,
                        Builder(
                          builder: (button) => BigButton(
                            label: 'DONE',
                            sub: _doneSub(),
                            colour: Ledger.text,
                            ink: Ledger.accentSoft,
                            subColour: Ledger.accentSoft,
                            height: 96,
                            fontSize: 64,
                            radius: SupremeShapes.rLg,
                            sidePad: voiceButton == null ? 12 : 14,
                            onTap: _doneTap(button),
                            weighted: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (!blockUi)
                _RestPanel(seconds: view.restS, onDelta: onRestPlanDelta),
              if (view.atExerciseEnd && onPickNext != null)
                _WhatsNext(view: view, ink: ink, onPick: onPickNext),
              if (view.queue.length > 1 &&
                  (onChangeOrder != null || onDoLater != null)) ...[
                const SizedBox(height: 6),
                _OrderActions(
                  view: view,
                  ink: ink,
                  onChangeOrder: onChangeOrder,
                  onDoLater: view.canDoLater ? onDoLater : null,
                ),
              ],
              _SetLinks(
                ink: Ledger.text3,
                undoLabel: view.undoLabel,
                onUndo: onUndo,
                onForm: onForm,
                onSwap: view.canSwap ? onSwap : null,
                onAddSet: onAddSet,
                onSkipSet: onSkipSet,
              ),
              if (view.queue.length > 1) ...[
                const SizedBox(height: 14),
                Text(
                  'ORDER · HOLD A ROW TO DRAG, OR USE ITS MENU',
                  style: _cap(12),
                ),
                const SizedBox(height: 8),
                LedgerCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: PlanList(
                    items: view.queue,
                    markFirst: true,
                    lockFirst: view.timerBlock,
                    moveMenu: true,
                    dark: true,
                    onReorder: onReorder,
                    onMoveItem: onMoveItem,
                    onStats: onStats,
                    ruleColour: Ledger.divider,
                  ),
                ),
              ],
              for (final a in actions) ...[const SizedBox(height: 12), a],
            ],
          ),
        ),
      ),
    );
  }

  /// The reps (or seconds) stepper for the current set: the set screen at 96,
  /// and under NEXT on the rest screen (the next set is the current one).
  Widget _repsStepper(
    BuildContext context, {
    required Color ink,
    required Color bg,
    required double size,
  }) => _Stepper(
    value: view.unit == LoadUnit.timed ? clock(view.reps) : '${view.reps}',
    // A minute or more reads as M:SS, which needs no unit ('1:30 SEC').
    unit: view.unit == LoadUnit.timed ? (view.reps >= 60 ? '' : 'SEC') : 'REPS',
    size: size,
    ink: ink,
    bg: bg,
    label: view.unit == LoadUnit.timed ? 'seconds' : 'reps',
    onMinus: onReps == null || view.reps <= 1 ? null : () => onReps!(-1),
    onPlus: onReps == null ? null : () => onReps!(1),
    onEdit: onTypeReps == null
        ? null
        : () async {
            final timed = view.unit == LoadUnit.timed;
            final forSet = view.setId;
            final v = await askNumber(
              context,
              title: timed ? 'Seconds' : 'Reps',
              unit: timed ? 'sec' : 'reps',
              initial: view.reps,
              max: timed ? 3600 : 200,
            );
            if (v != null && v >= 1) {
              onTypeReps!(v.round(), forSet);
            }
          },
  );

  /// The load stepper for the current set (kg or kg each).
  Widget _loadStepper(
    BuildContext context, {
    required Color ink,
    required Color bg,
    required double size,
  }) => _Stepper(
    value: view.loadG == null ? '–' : kg(view.loadG!),
    // 'KG' only: the EACH HAND tag under the number says whose weight.
    unit: 'KG',
    size: size,
    ink: ink,
    bg: bg,
    label: 'kilograms',
    onMinus: onLoad == null || !view.canLoadDown ? null : () => onLoad!(-1),
    onPlus: onLoad == null || !view.canLoadUp ? null : () => onLoad!(1),
    onEdit: onTypeLoad == null
        ? null
        : () async {
            final forSet = view.setId;
            final v = await askNumber(
              context,
              title: view.unit == LoadUnit.kgEach
                  ? 'Kilograms, each hand'
                  : 'Kilograms',
              unit: 'kg',
              initial: view.loadG == null ? null : view.loadG! / 1000,
              decimals: true,
            );
            if (v != null) {
              onTypeLoad!((v * 1000).round(), forSet);
            }
          },
  );

  /// The dumbbell slider for the current set, wherever the weight stepper is;
  /// null with fewer than two weights to slide between.
  Widget? _loadSlider() {
    final loaded = view.unit == LoadUnit.kg || view.unit == LoadUnit.kgEach;
    final slide = onSlideLoad;
    if (!loaded || onLoad == null || slide == null) return null;
    if (view.loadStepsG.length < 2) return null;
    final each = view.unit == LoadUnit.kgEach ? ' each hand' : '';
    return LoadSlider(
      // A new set starts a new slider: a drag never carries over.
      key: ValueKey('slider ${view.setId} ${view.exerciseName}'),
      loadsG: view.loadStepsG,
      loadG: view.loadG,
      label: (g) => '${kg(g)} kg',
      spoken: (g) => '${kg(g)} kilograms$each',
      onPick: (g) => slide(g, view.setId),
    );
  }

  /// DONE, then its two lanes and the check: the set is logged before anything is drawn.
  VoidCallback? _doneTap(BuildContext button) {
    final done = onDone;
    final loaded = view.unit == LoadUnit.kg || view.unit == LoadUnit.kgEach;
    final g = view.loadG;
    if (done == null ||
        (view.coldStart && g == null) ||
        (loaded && g != null && g <= 0)) {
      return null;
    }
    return () {
      // Measured before the log swaps the screen; shown once it is accepted.
      final burst = doneBurst(button);
      final FutureOr<void> logged = done();
      SupremeHaptics.done();
      if (logged is Future<bool>) {
        logged.then((ok) {
          if (ok) burst?.call();
        });
      } else {
        burst?.call();
      }
    };
  }

  // ---- F4: the set screen in zones -----------------------------------------

  Future<void> _discardFromMenu(BuildContext context) async {
    final d = onDiscard;
    if (d == null) return;
    if (await askDiscard(context, view.doneSets) && context.mounted) d();
  }

  /// Opens the current lift's stats; null for a timed lift (it has none).
  VoidCallback? get _statsOfCurrent {
    final open = onStats;
    if (open == null || view.unit == LoadUnit.timed || view.queue.isEmpty) {
      return null;
    }
    final id = view.queue.first.exerciseId;
    return () => open(id);
  }

  /// Top bar (back = pause, lift and set, clock, menu), the stage (name,
  /// last time, THIS SET, DONE, rest pill, set segments, small links), and a
  /// NEXT strip pinned under it. Finish lives in the menu (and on All done).
  Widget _zonesSet(BuildContext context) {
    const ink = Ledger.text;
    final side = ledgerSide(context);
    final blockUi = view.timerBlock && setExtra != null;
    final loaded = view.unit == LoadUnit.kg || view.unit == LoadUnit.kgEach;
    final lastLine = view.lastLine;
    // Short phone and big text together: smaller steppers and DONE keep DONE
    // fully above the NEXT strip.
    final tight =
        MediaQuery.sizeOf(context).height < 620 &&
        MediaQuery.textScalerOf(context).scale(10) > 11.5;
    final slider = blockUi ? null : _loadSlider();
    // The stats line and the Form button are 48 dp high, 14 dp more than plain
    // text: a short phone gives that back from the padding, so DONE stays
    // where it fits.
    final squeeze =
        MediaQuery.sizeOf(context).height < 620 &&
        ((_statsOfCurrent != null && !blockUi) || onForm != null);
    final nameSize = view.exerciseName.length > 18
        ? (tight ? 28.0 : 32.0)
        : (tight ? 34.0 : 44.0);
    return Scaffold(
      backgroundColor: Ledger.bg,
      bottomNavigationBar: _NextStrip(
        view: view,
        unifiedEdit: unifiedEdit,
        onChangeOrder: onChangeOrder,
        onStats: onStats,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(
              view: view,
              onPause: onPause,
              menu: _menu(context),
              onOpenLog: onOpenLog,
              logCount: view.doneSets,
            ),
            Expanded(
              child: ScrollCompress(
                title: view.exerciseName.toUpperCase(),
                style: _num(24, ink),
                side: side,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    squeeze ? 0 : 10,
                    side,
                    _Dock.clearance,
                  ),
                  children: [
                    if (!tight) _TypeKicker(view.type),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: BoundaryMorphTarget(
                            name: view.exerciseName,
                            child: Text(
                              view.exerciseName.toUpperCase(),
                              style: _num(nameSize, ink),
                              semanticsLabel: view.exerciseName,
                            ),
                          ),
                        ),
                        if (view.canSwap && onSwap != null) ...[
                          const SizedBox(width: 8),
                          _ZoneButton(
                            label: 'Swap',
                            icon: LaneIcons.swap,
                            ink: ink,
                            onTap: onSwap,
                            buttonKey: const Key('live.swap'),
                            semantic: 'Swap this exercise',
                          ),
                        ],
                      ],
                    ),
                    // Form sits on this line, not next to Swap: there it took
                    // 56 dp from the name and cut words like DUMBBELL in two.
                    Row(
                      children: [
                        Expanded(
                          child: switch (_statsOfCurrent) {
                            final open? when !blockUi => _LastLine(
                              lastLine,
                              onStats: open,
                            ),
                            _ => Padding(
                              padding: const EdgeInsets.only(
                                top: 4,
                                bottom: 10,
                              ),
                              child: Text(
                                lastLine,
                                style: _body(14, Ledger.text3, FontWeight.w600),
                              ),
                            ),
                          },
                        ),
                        if (onForm != null) ...[
                          const SizedBox(width: 8),
                          _ZoneIconButton(
                            icon: LaneIcons.help,
                            ink: ink,
                            onTap: onForm,
                            buttonKey: const Key('live.form'),
                            semantic: 'Form guide for ${view.exerciseName}',
                          ),
                        ],
                      ],
                    ),
                    if (blockUi) ...[
                      ?setExtra,
                      const SizedBox(height: LedgerSpace.cardGap),
                    ] else
                      _Hero(
                        pad: tight ? 12 : LedgerSpace.heroPad,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('THIS SET', style: _cap(12, Ledger.text3)),
                            _repsStepper(
                              context,
                              ink: Ledger.text,
                              bg: Ledger.accentSoft,
                              size: tight ? 44 : 60,
                            ),
                            if (loaded) ...[
                              // Room between the two rows of round buttons, so
                              // a tired thumb does not change the weight; a
                              // short phone needs it for DONE.
                              SizedBox(height: tight || squeeze ? 4 : 12),
                              _loadStepper(
                                context,
                                ink: Ledger.text,
                                bg: Ledger.accentSoft,
                                size: tight ? 44 : 60,
                              ),
                              // Short phone at big text: DONE's caption says
                              // "each hand" and there is no room for the tag.
                              Center(
                                child: _WeightSlider(
                                  slider: slider,
                                  loadG: view.loadG,
                                  eachHand:
                                      view.unit == LoadUnit.kgEach && !tight,
                                  gap: 4,
                                ),
                              ),
                              if (view.plateLine != null)
                                PlateLine(
                                  text: view.plateLine!,
                                  platesG: view.platesG,
                                  textKey: const Key('live.plates'),
                                  style: _body(
                                    15,
                                    Ledger.text,
                                    FontWeight.w800,
                                  ),
                                ),
                            ],
                            ?setExtra,
                            SizedBox(height: tight || squeeze ? 8 : 12),
                            _withVoice(
                              context,
                              tight ? 72 : 96,
                              Builder(
                                builder: (button) => BigButton(
                                  label: 'DONE',
                                  sub: _doneSub(),
                                  colour: Ledger.text,
                                  ink: Ledger.accentSoft,
                                  subColour: Ledger.accentSoft,
                                  height: tight ? 72 : 96,
                                  fontSize: tight ? 48 : 64,
                                  radius: SupremeShapes.rLg,
                                  sidePad: voiceButton == null ? 12 : 14,
                                  onTap: _doneTap(button),
                                  weighted: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (!blockUi)
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Then rest',
                              style: _body(14, Ledger.text3, FontWeight.w600),
                            ),
                          ),
                          _RestPill(
                            seconds: view.restS,
                            ink: ink,
                            onDelta: onRestPlanDelta,
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    _SetRail(
                      key: ValueKey(view.setId),
                      rail: view.rail,
                      accent: supremeAccent(view.type),
                      freshKey: view.setId,
                      slim: true,
                    ),
                    if (!unifiedEdit &&
                        view.atExerciseEnd &&
                        onPickNext != null) ...[
                      const SizedBox(height: 12),
                      _WhatsNext(view: view, ink: ink, onPick: onPickNext),
                    ],
                    _SetLinks(
                      ink: Ledger.text3,
                      undoLabel: view.undoLabel,
                      onUndo: onUndo,
                      onAddSet: onAddSet,
                      onSkipSet: onSkipSet,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The top bar's menu: Pause, Add timer, Do later, Finish, Discard.
  Widget _menu(BuildContext context) => PopupMenuButton<String>(
    key: const Key('live.menu'),
    tooltip: 'Menu',
    icon: const LaneIcon(LaneIcons.more, color: Ledger.text),
    onSelected: (v) {
      switch (v) {
        case 'pause':
          onPause?.call();
        case 'timer':
          onAddTimer?.call();
        case 'add':
          onAddExercise?.call();
        case 'later':
          onDoLater?.call();
        case 'finish':
          _confirmFinish(context);
        case 'discard':
          _discardFromMenu(context);
      }
    },
    itemBuilder: (_) => [
      PopupMenuItem(
        key: const Key('menu.pause'),
        value: 'pause',
        enabled: onPause != null,
        child: const Text('Pause'),
      ),
      if (!unifiedEdit && onAddExercise != null)
        const PopupMenuItem(
          key: Key('menu.add'),
          value: 'add',
          child: Text('Add exercise'),
        ),
      if (onAddTimer != null)
        const PopupMenuItem(
          key: Key('menu.timer'),
          value: 'timer',
          child: Text('Add timer'),
        ),
      if (!unifiedEdit &&
          view.canDoLater &&
          onDoLater != null &&
          view.queue.length > 1)
        const PopupMenuItem(
          key: Key('live.do_later'),
          value: 'later',
          child: Text('Do this lift later'),
        ),
      PopupMenuItem(
        key: const Key('live.finish'),
        value: 'finish',
        enabled: onFinish != null,
        child: const Text('Finish workout'),
      ),
      if (onDiscard != null)
        PopupMenuItem(
          key: const Key('live.discard'),
          value: 'discard',
          child: Text('Discard workout', style: TextStyle(color: _destructive)),
        ),
    ],
  );

  /// The rest screen's menu: Undo last set and Do this lift later. Null when
  /// neither applies. Do later is not offered between lifts: What's next and
  /// the plan list are the choice there.
  Widget? _restMenu() {
    final undo = onUndo == null ? null : view.undoLabel;
    if (unifiedEdit) {
      if (undo == null) return null;
      final skipped = undo.startsWith('skip: ');
      return _PillButton(
        'Undo set',
        onUndo!,
        key: const Key('live.undo'),
        semantic: skipped ? 'Undo $undo' : 'Undo last set: $undo',
      );
    }
    final later =
        view.canDoLater &&
        onDoLater != null &&
        view.queue.length > 1 &&
        !view.atExerciseEnd;
    if (undo == null && !later && onAddExercise == null) return null;
    final skipped = undo != null && undo.startsWith('skip: ');
    return PopupMenuButton<String>(
      key: const Key('live.menu'),
      tooltip: 'Menu',
      onSelected: (v) => switch (v) {
        'undo' => onUndo?.call(),
        'add' => onAddExercise?.call(),
        _ => onDoLater?.call(),
      },
      itemBuilder: (_) => [
        if (undo != null)
          PopupMenuItem(
            key: const Key('live.undo'),
            value: 'undo',
            child: Text(skipped ? 'Undo $undo' : 'Undo last set: $undo'),
          ),
        if (onAddExercise != null)
          const PopupMenuItem(
            key: Key('menu.add'),
            value: 'add',
            child: Text('Add exercise'),
          ),
        if (later)
          const PopupMenuItem(
            key: Key('live.do_later'),
            value: 'later',
            child: Text('Do this lift later'),
          ),
      ],
      child: const _PillLabel('Menu', icon: LaneIcons.more),
    );
  }

  String _doneSub() {
    if (view.blockTitle != null) return view.blockTitle!;
    final what = setText(view.reps, view.loadG, view.unit);
    if (view.coldStart) {
      if (view.loadG == null) return 'Set a weight first';
      // "starting weight" only while the load is still it; once he has
      // changed the load it is a first time at a new weight.
      return view.startingWeightG != null && view.loadG == view.startingWeightG
          ? '$what, starting weight'
          : view.firstTime
          ? '$what, first time'
          : what;
    }
    return view.asPlanned ? '$what, as planned' : '$what, changed';
  }
}

/// "Session log, 7 sets logged": the pill and the rail say the same.
String _logLabel(LiveView v) =>
    'Session log, ${v.doneSets} ${v.doneSets == 1 ? 'set' : 'sets'} logged';

/// F4 top bar: back (pause), lift and set, clock, menu. A LOG pill (F3, key
/// 'live.log') goes between the clock and the menu.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.view,
    required this.menu,
    this.onPause,
    this.onOpenLog,
    this.logCount = 0,
  });
  final LiveView view;
  final Widget menu;
  final VoidCallback? onPause;
  final VoidCallback? onOpenLog;
  final int logCount;
  @override
  Widget build(BuildContext context) {
    // With the LOG pill there is less room: drop to "SET 3/3" below 400 dp.
    final narrow =
        _narrowHeader(context) ||
        (onOpenLog != null && MediaQuery.sizeOf(context).width < 400);
    final line = narrow
        ? 'SET ${view.set}/${view.sets}'
        : 'LIFT ${view.lift}/${view.lifts} · SET ${view.set}/${view.sets}';
    return Container(
      color: Ledger.bg,
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: 'Pause workout',
            excludeSemantics: true,
            onTap: onPause,
            child: IconButton(
              key: const Key('live.pause'),
              onPressed: onPause,
              icon: const LaneIcon(LaneIcons.chevronLeft, color: Ledger.text),
              iconSize: 30,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                line,
                semanticsLabel:
                    'Lift ${view.lift} of ${view.lifts}, set ${view.set} of ${view.sets}',
                style: _cap(13, Ledger.text3),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _ElapsedText(view, style: _clock(13, Ledger.text3)),
          if (onOpenLog != null) ...[
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label:
                  'Session log, $logCount ${logCount == 1 ? 'set' : 'sets'} logged',
              excludeSemantics: true,
              onTap: onOpenLog,
              child: InkWell(
                key: const Key('live.log'),
                onTap: onOpenLog,
                customBorder: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SupremeShapes.rPill),
                ),
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: SupremeShapes.target,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: Ledger.card2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SupremeShapes.rPill),
                    ),
                  ),
                  child: Text(
                    'LOG $logCount',
                    style: _body(13, Ledger.text, FontWeight.w800),
                  ),
                ),
              ),
            ),
          ],
          menu,
        ],
      ),
    );
  }
}

/// The last-time line of the set screen, and the way into the lift's stats:
/// the whole line is the button.
class _LastLine extends StatelessWidget {
  const _LastLine(this.text, {required this.onStats});
  final String text;
  final VoidCallback onStats;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$text. See stats',
    excludeSemantics: true,
    onTap: onStats,
    child: InkWell(
      key: const Key('live.stats'),
      onTap: onStats,
      borderRadius: BorderRadius.circular(SupremeShapes.rSm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SupremeShapes.target),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: _body(14, Ledger.text3, FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Text('Stats', style: _body(14, Ledger.text, FontWeight.w800)),
            const LaneIcon(
              LaneIcons.chevronRight,
              size: 18,
              color: Ledger.text,
            ),
          ],
        ),
      ),
    ),
  );
}

/// A compact outlined pill button (Swap).
class _ZoneButton extends StatelessWidget {
  const _ZoneButton({
    required this.label,
    required this.icon,
    required this.ink,
    required this.onTap,
    required this.buttonKey,
    required this.semantic,
  });
  final String label;
  final LaneIconData icon;
  final Color ink;
  final VoidCallback? onTap;
  final Key buttonKey;
  final String semantic;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: semantic,
    excludeSemantics: true,
    onTap: onTap,
    child: OutlinedButton.icon(
      key: buttonKey,
      onPressed: onTap,
      icon: LaneIcon(icon, size: 18),
      label: Text(label, style: _body(14, ink, FontWeight.w800)),
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: Ledger.card2,
        minimumSize: const Size(0, 48),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
      ),
    ),
  );
}

/// A 48 dp round icon button at the end of the last-time line (Form guide `?`).
class _ZoneIconButton extends StatelessWidget {
  const _ZoneIconButton({
    required this.icon,
    required this.ink,
    required this.onTap,
    required this.buttonKey,
    required this.semantic,
  });
  final LaneIconData icon;
  final Color ink;
  final VoidCallback? onTap;
  final Key buttonKey;
  final String semantic;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: semantic,
    excludeSemantics: true,
    onTap: onTap,
    child: IconButton(
      key: buttonKey,
      onPressed: onTap,
      tooltip: semantic,
      icon: LaneIcon(icon, size: 20, color: ink),
      style: IconButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: Ledger.card2,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
      ),
    ),
  );
}

/// "Rest 1:30": the planned rest after this set; tap for -15 / +15. The
/// sheet reads the value through [_seconds], which follows the screen's view
/// (so it shows what the controller saved, not a local guess).
class _RestPill extends StatefulWidget {
  const _RestPill({required this.seconds, required this.ink, this.onDelta});
  final int seconds;
  final Color ink;
  final ValueChanged<int>? onDelta;
  @override
  State<_RestPill> createState() => _RestPillState();
}

class _RestPillState extends State<_RestPill> {
  late final ValueNotifier<int> _seconds = ValueNotifier(widget.seconds);

  @override
  void didUpdateWidget(_RestPill old) {
    super.didUpdateWidget(old);
    // After this frame: the sheet listens from another route, and a listener
    // must not be told in the middle of a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _seconds.value = widget.seconds;
    });
  }

  @override
  void dispose() {
    _seconds.dispose();
    super.dispose();
  }

  Future<void> _open(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _RestSheet(seconds: _seconds, onDelta: widget.onDelta!),
  );

  @override
  Widget build(BuildContext context) {
    final ink = widget.ink;
    final onDelta = widget.onDelta;
    return Semantics(
      button: true,
      enabled: onDelta != null,
      label: 'Rest after this set, ${clock(widget.seconds)}. Change',
      excludeSemantics: true,
      onTap: onDelta == null ? null : () => _open(context),
      child: OutlinedButton(
        key: const Key('live.rest'),
        onPressed: onDelta == null ? null : () => _open(context),
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: Ledger.card2,
          minimumSize: const Size(0, 48),
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SupremeShapes.rPill),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Rest ${clock(widget.seconds)}',
              style: _body(15, ink, FontWeight.w800),
            ),
            // An icon, not a ▾: the bundled fonts lack that glyph (tofu).
            const SizedBox(width: 6),
            LaneIcon(LaneIcons.chevronDown, color: ink, size: 18),
          ],
        ),
      ),
    );
  }
}

/// The -15 / +15 sheet. It shows the rest the screen's view holds (0..600 s,
/// like the engine); a tap asks the controller, and the number follows when
/// the new snapshot arrives.
class _RestSheet extends StatelessWidget {
  const _RestSheet({required this.seconds, required this.onDelta});
  final ValueListenable<int> seconds;
  final ValueChanged<int> onDelta;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: ValueListenableBuilder<int>(
        valueListenable: seconds,
        builder: (_, s, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('REST AFTER THIS SET', style: _cap(13)),
            const SizedBox(height: 4),
            Text(clock(s), key: const Key('rest.sheet.value'), style: _num(64)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _Pill(
                    '\u221215',
                    Ledger.text,
                    s <= 0 ? null : () => onDelta(-15),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Pill(
                    '+15',
                    Ledger.text,
                    s >= 600 ? null : () => onDelta(15),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// One segment per set: done filled, current thick outline, pending thin.
/// The pinned NEXT strip: the lift after this one, and the order sheet.
class _NextStrip extends StatelessWidget {
  const _NextStrip({
    required this.view,
    this.unifiedEdit = false,
    this.onChangeOrder,
    this.onStats,
  });
  final LiveView view;
  final bool unifiedEdit;

  /// A tap on the next lift opens its stats.
  final ValueChanged<String>? onStats;
  final VoidCallback? onChangeOrder;
  @override
  Widget build(BuildContext context) {
    final next = view.queue.length > 1 ? view.queue[1] : null;
    final open = onStats;
    final VoidCallback? stats =
        next == null || open == null || next.unit == LoadUnit.timed
        ? null
        : () => open(next.exerciseId);
    Widget tappable(Widget child) => stats == null
        ? child
        : Semantics(
            button: true,
            label: 'Next: ${next!.name}, ${prescription(next)}. See stats',
            excludeSemantics: true,
            onTap: stats,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const Key('live.next_stats'),
                onTap: stats,
                child: child,
              ),
            ),
          );
    return _Dock(
      color: Ledger.card,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: tappable(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (stats == null)
                        Text('NEXT', style: _cap(12, Ledger.text3))
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'NEXT · STATS',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _cap(12, Ledger.text3),
                              ),
                            ),
                            const LaneIcon(
                              LaneIcons.chevronRight,
                              size: 14,
                              color: Ledger.text3,
                            ),
                          ],
                        ),
                      Text(
                        next?.name ?? 'Last lift',
                        key: const Key('live.up_next'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _body(16, Ledger.text, FontWeight.w800),
                      ),
                      if (next != null)
                        Text(
                          prescription(next),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(13, Ledger.text3),
                        ),
                    ],
                  ),
                ),
              ),
              if ((unifiedEdit || next != null) && onChangeOrder != null) ...[
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: unifiedEdit
                      ? 'Edit exercises: reorder, swap, remove or add'
                      : 'Change order of the exercises still to do',
                  excludeSemantics: true,
                  onTap: onChangeOrder,
                  child: OutlinedButton(
                    key: const Key('live.change_order'),
                    onPressed: onChangeOrder,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: unifiedEdit ? Ledger.card : Ledger.text,
                      backgroundColor: unifiedEdit ? Ledger.text : Ledger.card2,
                      minimumSize: const Size(0, 48),
                      padding: unifiedEdit
                          ? const EdgeInsets.symmetric(horizontal: 14)
                          : null,
                      side: BorderSide.none,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SupremeShapes.rPill,
                        ),
                      ),
                    ),
                    child: unifiedEdit
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const LaneIcon(
                                LaneIcons.edit,
                                size: 16,
                                color: Ledger.card,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Edit exercises',
                                style: _body(14, Ledger.card, FontWeight.w800),
                              ),
                            ],
                          )
                        : Text(
                            'Order \u00b7 ${view.queue.length - 1} left',
                            style: _body(14, Ledger.text, FontWeight.w800),
                          ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.view,
    required this.ink,
    required this.menu,
    this.onPause,
    this.onOpenLog,
  });
  final LiveView view;
  final Color ink;

  /// Finish and Discard live here.
  final Widget menu;
  final VoidCallback? onPause;
  final VoidCallback? onOpenLog;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        // The long line only when it fits unscaled at this text scale;
        // otherwise the short one at full size. The FittedBox is the last
        // resort for the short line. The gap keeps it from running into the
        // clock ("OF 312:40").
        child: LayoutBuilder(
          builder: (context, box) {
            final full =
                'LIFT ${view.lift} OF ${view.lifts} · '
                'SET ${view.set} OF ${view.sets}';
            final painter = TextPainter(
              text: TextSpan(text: full, style: _cap(14, ink)),
              textDirection: TextDirection.ltr,
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout();
            // Narrow phones always get the short line (see _narrowHeader);
            // wider ones get the long line only when it fits unscaled.
            final fits =
                !_narrowHeader(context) && painter.width <= box.maxWidth;
            painter.dispose();
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                fits ? full : 'SET ${view.set} OF ${view.sets}',
                semanticsLabel:
                    'Lift ${view.lift} of ${view.lifts}, '
                    'set ${view.set} of ${view.sets}',
                style: _cap(14, ink),
              ),
            );
          },
        ),
      ),
      const SizedBox(width: 10),
      _ElapsedText(view, style: _clock(14, ink)),
      if (onOpenLog != null) ...[
        const SizedBox(width: 4),
        Semantics(
          button: true,
          label: _logLabel(view),
          excludeSemantics: true,
          onTap: onOpenLog,
          child: InkWell(
            key: const Key('live.log'),
            onTap: onOpenLog,
            customBorder: const StadiumBorder(),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: ShapeDecoration(
                  color: Ledger.card2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                  ),
                ),
                child: Text(
                  'LOG ${view.doneSets}',
                  style: _cap(12, Ledger.text),
                ),
              ),
            ),
          ),
        ),
      ],
      // A narrow phone with the LOG pill has no room for both: Pause is the
      // menu's first row there.
      if (onPause != null && !(onOpenLog != null && _tightHeader(context))) ...[
        const SizedBox(width: 4),
        TextButton.icon(
          key: const Key('live.pause'),
          onPressed: onPause,
          style: TextButton.styleFrom(
            foregroundColor: ink,
            minimumSize: const Size(48, 48),
          ),
          // Icon only where the label would squeeze the set count (the icon
          // then carries the name for screen readers).
          icon: LaneIcon(
            LaneIcons.pauseSolid,
            size: 20,
            semanticLabel: _tightHeader(context) ? 'Pause' : null,
          ),
          label: _tightHeader(context)
              ? const SizedBox.shrink()
              : Text('Pause', style: _body(14, ink, FontWeight.w700)),
        ),
      ],
      menu,
    ],
  );
}

/// The small actions under the set: Undo the last set, Swap this exercise,
/// Add a set, Skip this set. Each 48 dp.
class _SetLinks extends StatelessWidget {
  const _SetLinks({
    required this.ink,
    this.undoLabel,
    this.onUndo,
    this.onForm,
    this.onSwap,
    this.onAddSet,
    this.onSkipSet,
  });
  final Color ink;
  final String? undoLabel;
  final VoidCallback? onUndo;
  final VoidCallback? onForm;
  final VoidCallback? onSwap;
  final VoidCallback? onAddSet;
  final VoidCallback? onSkipSet;

  Widget _link(
    String text,
    LaneIconData icon,
    VoidCallback onTap, {
    Key? key,
    String? semantic,
  }) => Semantics(
    button: true,
    label: semantic ?? text,
    excludeSemantics: true,
    onTap: onTap,
    child: TextButton.icon(
      key: key,
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
      ),
      icon: LaneIcon(icon, size: 18),
      label: Text(text, style: _body(14, ink, FontWeight.w700)),
    ),
  );

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    children: [
      if (undoLabel != null && onUndo != null)
        _link(
          'Undo last set',
          LaneIcons.undo,
          onUndo!,
          key: const Key('live.undo'),
          semantic: undoLabel!.startsWith('skip: ')
              ? 'Undo ${undoLabel!}'
              : 'Undo last set: $undoLabel',
        ),
      if (onForm != null)
        _link(
          'Form',
          LaneIcons.help,
          onForm!,
          key: const Key('live.form'),
          semantic: 'Form guide for this exercise',
        ),
      if (onSwap != null)
        _link(
          'Swap',
          LaneIcons.swap,
          onSwap!,
          key: const Key('live.swap'),
          semantic: 'Swap this exercise',
        ),
      if (onAddSet != null)
        _link(
          'Add a set',
          LaneIcons.plus,
          onAddSet!,
          key: const Key('live.add_set'),
        ),
      if (onSkipSet != null) _link('Skip this set', LaneIcons.skip, onSkipSet!),
    ],
  );
}

/// Under DONE and the rest panel, never above it (DONE must stay on screen):
/// a one-line "Up next: name" and two side-by-side buttons, "Do later" and
/// "Change order", each at least 48 dp tall.
class _OrderActions extends StatelessWidget {
  const _OrderActions({
    required this.view,
    required this.ink,
    this.onChangeOrder,
    this.onDoLater,
  });
  final LiveView view;
  final Color ink;
  final VoidCallback? onChangeOrder;
  final VoidCallback? onDoLater;

  Widget _button(
    String label,
    LaneIconData icon,
    VoidCallback onTap, {
    required Key key,
    required String semantic,
  }) => Semantics(
    button: true,
    label: semantic,
    excludeSemantics: true,
    onTap: onTap,
    child: OutlinedButton(
      key: key,
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: Ledger.card2,
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LaneIcon(icon, size: 18),
            const SizedBox(width: 6),
            Text(label, style: _body(15, ink, FontWeight.w800)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (view.queue.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            'Up next: ${view.queue[1].name}',
            key: const Key('live.up_next'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _body(14, ink, FontWeight.w700),
          ),
        ),
      Row(
        children: [
          if (onDoLater != null)
            Expanded(
              child: _button(
                'Do later',
                LaneIcons.down,
                onDoLater!,
                key: const Key('live.do_later'),
                semantic: 'Do this exercise later: move it after the next one',
              ),
            ),
          if (onDoLater != null && onChangeOrder != null)
            const SizedBox(width: 8),
          if (onChangeOrder != null)
            Expanded(
              child: _button(
                'Change order',
                LaneIcons.reorder,
                onChangeOrder!,
                key: const Key('live.change_order'),
                semantic: 'Change order of the exercises still to do',
              ),
            ),
        ],
      ),
    ],
  );
}

/// "WHAT'S NEXT?": after an exercise's last set. On the rest screen
/// the default is a big card that starts by itself when the
/// rest ends, with Start now; on the set screen the current exercise is
/// already the default, so only the alternatives show. Each row, tapped, makes
/// that exercise the current one (the others keep their order).
class _WhatsNext extends StatelessWidget {
  const _WhatsNext({
    required this.view,
    required this.ink,
    this.onRest = false,
    this.card = true,
    this.rows = true,
    this.onPick,
    this.extra,
  });

  /// Under the default lift's name: Edit and its steppers.
  final Widget? extra;
  final LiveView view;
  final Color ink;

  /// Drawn on the rest screen, in two parts: the default [card] where the
  /// NEXT block was, and the [rows] below Skip rest. On the set screen
  /// ([onRest] false) the current exercise is already the default, so a hint
  /// and the rows are all there is. The card has no button of its own: the
  /// rest screen's one SKIP REST action starts the default (G3).
  final bool onRest;
  final bool card;
  final bool rows;
  final ValueChanged<String>? onPick;

  @override
  Widget build(BuildContext context) {
    final def = view.queue.first;
    final canPick = view.canDoLater && onPick != null;
    final showCard = onRest && card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showCard || !onRest) ...[
          Text(
            "WHAT'S NEXT?",
            key: const Key('whatsnext.title'),
            style: _cap(14, Ledger.text3),
          ),
          const SizedBox(height: 8),
        ],
        if (showCard)
          LedgerCard(
            key: const Key('whatsnext.default'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'STARTS WHEN THE REST ENDS',
                  style: _cap(12, Ledger.text3),
                ),
                const SizedBox(height: 4),
                BoundaryMorphSource(
                  name: def.name,
                  child: Text(
                    def.name.toUpperCase(),
                    style: _num(36, Ledger.text),
                    semanticsLabel: def.name,
                  ),
                ),
                Text(
                  view.blockTitle ?? prescription(def),
                  style: _body(15, Ledger.text3, FontWeight.w600),
                ),
                ?extra,
              ],
            ),
          )
        else if (!onRest)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Machine taken? Start one of these now instead.',
              style: _body(15, Ledger.text3, FontWeight.w600),
            ),
          ),
        if (rows && view.queue.length > 1) ...[
          SizedBox(height: onRest ? 0 : 8),
          Text(
            onRest ? 'OR DO ONE OF THESE NOW' : 'DO ONE OF THESE NOW',
            style: _cap(12, Ledger.text3),
          ),
          const SizedBox(height: 8),
          LedgerCard(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: [
                for (var i = 1; i < view.queue.length; i++)
                  _PickRow(
                    key: Key('whatsnext.pick.$i'),
                    item: view.queue[i],
                    ink: ink,
                    first: i == 1,
                    onTap: canPick
                        ? () => onPick!(view.queue[i].exerciseId)
                        : null,
                  ),
              ],
            ),
          ),
          if (!view.canDoLater && view.timerBlock)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'A timer block is next and cannot be moved.',
                style: _body(14, Ledger.text3, FontWeight.w600),
              ),
            ),
        ],
      ],
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    super.key,
    required this.item,
    required this.ink,
    required this.onTap,
    this.first = false,
  });
  final PlanItem item;
  final Color ink;
  final VoidCallback? onTap;

  /// The first row of a card has no rule above it.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = onTap == null ? ink.withValues(alpha: 0.45) : ink;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: 'Do ${item.name} now, ${prescription(item)}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: LedgerSpace.rowMin),
          padding: const EdgeInsets.symmetric(vertical: 6),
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
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(item.name, style: _body(15, c, FontWeight.w800)),
                    Text(
                      prescription(item),
                      style: _body(
                        13,
                        onTap == null ? c : Ledger.text3,
                        FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text('DO NOW', style: _cap(12, c)),
              LaneIcon(LaneIcons.chevronRight, color: c),
            ],
          ),
        ),
      ),
    );
  }
}

/// The reorder sheet: every exercise still to do, the current one tagged
/// NOW. Live: [view] is read again on every change of [listenable], so moves
/// show at once (a builder that captured the view at open time went stale).
Future<void> showReorderSheet(
  BuildContext context, {
  required Listenable listenable,
  required LiveView? Function() view,
  required void Function(int from, int to) onMove,
  void Function(String exerciseId, int delta)? onMoveItem,
  ValueChanged<String>? onStats,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Ledger.card,
  builder: (ctx) => ListenableBuilder(
    listenable: listenable,
    builder: (ctx, _) => ReorderSheet(
      view: view(),
      onMove: onMove,
      onMoveItem: onMoveItem,
      onStats: onStats,
    ),
  ),
);

class ReorderSheet extends StatelessWidget {
  const ReorderSheet({
    super.key,
    required this.view,
    required this.onMove,
    this.onMoveItem,
    this.onStats,
  });

  /// A tap on a row opens that lift's stats.
  final ValueChanged<String>? onStats;
  final LiveView? view;
  final void Function(int from, int to) onMove;
  final void Function(String exerciseId, int delta)? onMoveItem;

  @override
  Widget build(BuildContext context) {
    final v = view;
    final h = MediaQuery.sizeOf(context).height;
    // Header + hint + padding take about 150 dp; the list scrolls in the rest.
    final listH = (h * 0.75 - 150).clamp(120.0, 600.0);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('CHANGE ORDER', style: _num(30, Ledger.text)),
                ),
                TextButton(
                  key: const Key('order.close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: TextButton.styleFrom(
                    foregroundColor: Ledger.text,
                    minimumSize: const Size(64, 48),
                  ),
                  child: Text(
                    'Done',
                    style: _body(16, Ledger.text, FontWeight.w800),
                  ),
                ),
              ],
            ),
            Text(
              'Hold a row and drag it, or open its menu to move it up or down. '
              'NOW is the exercise on screen.'
              '${onStats == null ? '' : ' Tap a lift for its stats.'}',
              style: _body(14, Ledger.text, FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (v == null || v.queue.length < 2)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Nothing else to reorder.',
                  style: _body(15, Ledger.text, FontWeight.w700),
                ),
              )
            else
              PlanList(
                items: v.queue,
                markFirst: true,
                lockFirst: v.timerBlock,
                moveMenu: true,
                maxHeight: listH,
                onReorder: onMove,
                onMoveItem: onMoveItem,
                onStats: onStats,
                dark: true,
                ruleColour: Ledger.text.withValues(alpha: 0.25),
              ),
          ],
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.unit,
    required this.size,
    required this.ink,
    required this.bg,
    required this.label,
    this.onMinus,
    this.onPlus,
    this.onEdit,
  });
  final String value;
  final String unit;
  final double size;
  final Color ink;
  final Color bg;
  final String label;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  /// Tap the number to type it (P1-1).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _Round(
        icon: LaneIcons.minus,
        tip: 'Less $label',
        fill: ink,
        glyph: bg,
        onTap: onMinus,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Semantics(
          button: onEdit != null,
          label: '$value $label',
          onTapHint: onEdit == null ? null : 'type a value',
          excludeSemantics: true,
          onTap: onEdit,
          child: InkWell(
            onTap: onEdit,
            borderRadius: BorderRadius.circular(16),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  RollText(value, style: _num(size, ink)),
                  if (unit.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(unit, style: _num(size * 0.42, ink)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      _Round(
        icon: LaneIcons.plus,
        tip: 'More $label',
        fill: ink,
        glyph: bg,
        onTap: onPlus,
      ),
    ],
  );
}

/// A 60 dp round +/- button. Hold it to repeat (P1-1): after the long-press
/// delay, one step and then about 8 a second until released or the end of
/// the range.
class _Round extends StatefulWidget {
  const _Round({
    required this.icon,
    required this.tip,
    required this.fill,
    required this.glyph,
    this.onTap,
  });
  final LaneIconData icon;
  final String tip;

  /// The circle, and the glyph on it: ink on the surface the stepper sits on.
  final Color fill;
  final Color glyph;
  final VoidCallback? onTap;

  @override
  State<_Round> createState() => _RoundState();
}

class _RoundState extends State<_Round> {
  Timer? _repeat;

  void _start() {
    _stop(); // a second finger must not leave the first timer running
    final tap = widget.onTap;
    if (tap == null) return;
    tap();
    _repeat = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final t = widget.onTap;
      if (t == null) {
        _stop();
      } else {
        t();
      }
    });
  }

  void _stop() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: widget.onTap != null,
    label: widget.tip,
    excludeSemantics: true,
    onTap: widget.onTap,
    child: GestureDetector(
      onLongPressStart: (_) => _start(),
      onLongPressEnd: (_) => _stop(),
      onLongPressCancel: _stop,
      child: Material(
        color: widget.onTap == null
            ? widget.fill.withValues(alpha: 0.35)
            : widget.fill,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: widget.onTap,
          child: SizedBox(
            width: 60,
            height: 60,
            child: LaneIcon(
              widget.icon,
              size: 30,
              stroke: LaneIcon.bold,
              color: widget.glyph,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The number pad for a typed value. Null on cancel or a value out of range.
Future<num?> askNumber(
  BuildContext context, {
  required String title,
  required String unit,
  num? initial,
  bool decimals = false,
  num max = 500,
}) {
  final text = TextEditingController(
    text: initial == null
        ? ''
        : (decimals ? _trimNum(initial.toDouble()) : '${initial.round()}'),
  );
  num? parse() {
    final v = num.tryParse(text.text.trim().replaceAll(',', '.'));
    if (v == null || !v.isFinite || v < 0 || v > max) return null;
    return decimals ? v : v.round();
  }

  return showDialog<num>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('live.keypad'),
        controller: text,
        autofocus: true,
        keyboardType: TextInputType.numberWithOptions(decimal: decimals),
        style: _num(48),
        decoration: InputDecoration(
          suffixText: unit,
          // Unstyled it takes the 48 px input style and squeezes the number
          // out ('kg each hand' left it no width on a 360 dp phone).
          suffixStyle: _body(16, Ledger.text3, FontWeight.w700),
        ),
        onSubmitted: (_) {
          final v = parse();
          if (v != null) Navigator.of(ctx).pop(v);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('live.keypad.set'),
          onPressed: () {
            final v = parse();
            if (v != null) Navigator.of(ctx).pop(v);
          },
          child: const Text('Set'),
        ),
      ],
    ),
  );
}

String _trimNum(double v) => v == v.roundToDouble()
    ? v.toStringAsFixed(0)
    : v
          .toStringAsFixed(3)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');

class _RestPanel extends StatelessWidget {
  const _RestPanel({required this.seconds, this.onDelta});
  final int seconds;
  final ValueChanged<int>? onDelta;
  @override
  Widget build(BuildContext context) => LedgerCard(
    padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
    child: Row(
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('THEN REST ${clock(seconds)}', style: _num(30)),
          ),
        ),
        const SizedBox(width: 8),
        _Pill(
          '\u221215',
          Ledger.text,
          onDelta == null ? null : () => onDelta!(-15),
        ),
        const SizedBox(width: 6),
        _Pill('+15', Ledger.text, onDelta == null ? null : () => onDelta!(15)),
      ],
    ),
  );
}

/// A -15 / +15 button: `card2` with a `text` label, or on the hero tile an
/// `ink` fill with the hero colour as the label.
class _Pill extends StatelessWidget {
  const _Pill(this.label, this.ink, this.onTap, {this.onHero = false});
  final String label;
  final Color ink;
  final VoidCallback? onTap;
  final bool onHero;
  @override
  Widget build(BuildContext context) {
    final fg = onHero ? Ledger.accentSoft : ink;
    return Semantics(
      button: true,
      // No callback: announced as disabled, not as a button that does nothing.
      enabled: onTap != null,
      label: label.startsWith('+')
          ? '15 seconds more rest'
          : '15 seconds less rest',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: onHero ? Ledger.text : Ledger.card2,
        borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 52, minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: _body(
                15,
                onTap == null ? fg.withValues(alpha: 0.4) : fg,
                FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The set strip across the screen: one pip per set. The current one is
/// filled in the lane colour, logged ones carry a quiet check, the rest an outline.
class _SetRail extends StatefulWidget {
  const _SetRail({
    super.key,
    required this.rail,
    required this.accent,
    this.onTap,
    this.label = 'Session log',
    this.freshKey,
    this.slim = false,
  });
  final String label;
  final List<SetTile> rail;

  /// The workout's lane colour, the current set's fill (as on the resume card).
  final Color accent;

  /// F3: a tap on any pip opens the session log.
  final VoidCallback? onTap;

  /// The set screen this rail belongs to: the pip just before the current one
  /// turns from its number to the check the first time the screen shows.
  final Object? freshKey;

  /// Bars with no numbers, for the zones layout: its links stay on screen.
  final bool slim;

  @override
  State<_SetRail> createState() => _SetRailState();
}

class _SetRailState extends State<_SetRail> {
  List<SetTile> get rail => widget.rail;

  /// The first frame shows the set just logged as it was left (its number);
  /// the next one has it logged.
  late bool _asLeft = _logged != null && claimFreshSet(widget.freshKey);

  /// The pip of the set done just before the current one, or null.
  int? get _logged {
    final before = rail.indexOf(SetTile.current) - 1;
    return before >= 0 && rail[before] == SetTile.done ? before : null;
  }

  @override
  void initState() {
    super.initState();
    if (!_asLeft) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _asLeft = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final logged = _logged;
    final tiles = ExcludeSemantics(
      child: SizedBox(
        height: widget.slim ? SetPip.slimHeight : 48,
        child: Row(
          children: [
            for (var i = 0; i < rail.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: _pip(i, i == logged)),
            ],
          ],
        ),
      ),
    );
    final onTap = widget.onTap;
    if (onTap == null) return tiles;
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: const Key('live.rail'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: tiles,
      ),
    );
  }

  Widget _pip(int i, bool logged) {
    final tile = rail[i];
    // The kit has no skipped set, and a long rail leaves no room for a check.
    if (!widget.slim && (tile == SetTile.skipped || rail.length > 8)) {
      return _plain(i + 1, tile);
    }
    final accent = widget.accent;
    final state = switch (tile) {
      SetTile.done when logged && _asLeft => SetPipState.now,
      // A mixed session has no lane colour: its check would be ink on ink.
      SetTile.done when logged && accent != Ledger.text => SetPipState.logged,
      SetTile.done => SetPipState.done,
      SetTile.current => SetPipState.now,
      SetTile.pending || SetTile.skipped => SetPipState.todo,
    };
    return SetPip(
      number: i + 1,
      slim: widget.slim,
      look: gymKitLook.copyWith(
        accent: accent,
        ink: state == SetPipState.now ? Ledger.labelOn(accent) : null,
      ),
      state: state,
    );
  }

  Widget _plain(int number, SetTile t) {
    final (Color fill, Color border, Color text) = switch (t) {
      SetTile.done => (Ledger.card2, Ledger.card2, Ledger.text2),
      SetTile.current => (
        widget.accent,
        widget.accent,
        Ledger.labelOn(widget.accent),
      ),
      SetTile.pending => (Colors.transparent, Ledger.text3, Ledger.text2),
      SetTile.skipped => (Colors.transparent, Ledger.divider, Ledger.text3),
    };
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: border, width: 1.5),
        borderRadius: BorderRadius.circular(SupremeShapes.rSm),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          t == SetTile.skipped ? '\u2013' : '$number',
          style: _body(14, text, FontWeight.w800),
        ),
      ),
    );
  }
}

/// One turn per set screen: true the first time [key] is seen, so coming back
/// to the same screen (a resume, a rebuild) does not replay it.
@visibleForTesting
bool claimFreshSet(Object? key) {
  if (key == null || key == _lastFreshSet) return false;
  _lastFreshSet = key;
  return true;
}

Object? _lastFreshSet;

@visibleForTesting
void resetFreshSet() => _lastFreshSet = null;

/// What a screen reader says about the rest clock. The label only changes at
/// a minute mark (over a minute left) or a 10 s mark, so the live region does
/// not read the clock every second (B17): "over 1:00 rest left" until the next
/// mark, exact on it.
String restAnnounce(int left) {
  final mark = left > 60 ? left ~/ 60 * 60 : left ~/ 10 * 10;
  return mark == left
      ? '${clock(left)} rest left'
      : 'over ${clock(mark)} rest left';
}

/// The session clock. Rebuilds itself each second, not the screen around it.
class _ElapsedText extends StatelessWidget {
  const _ElapsedText(this.view, {required this.style, this.spoken = true});
  final LiveView view;
  final TextStyle style;

  /// Says "N minutes in" to a screen reader; off where the text reads fine.
  final bool spoken;

  @override
  Widget build(BuildContext context) => LiveClockBuilder(
    fallback: LiveClock(view.elapsedS, view.restLeftS),
    builder: (context, c) => Text(
      clock(c.elapsedS),
      style: style,
      semanticsLabel: spoken ? '${c.elapsedS ~/ 60} minutes in' : null,
    ),
  );
}

/// A quiet pill: Menu, Edit, Stats. 48 dp high.
class _PillLabel extends StatelessWidget {
  const _PillLabel(this.label, {this.icon, this.on = false});
  final String label;
  final LaneIconData? icon;
  final bool on;
  @override
  Widget build(BuildContext context) {
    final fg = on ? Ledger.bg : Ledger.text;
    return Container(
      constraints: const BoxConstraints(
        minWidth: 72,
        minHeight: SupremeShapes.target,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: ShapeDecoration(
        color: on ? Ledger.text : Ledger.card2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            LaneIcon(icon!, size: 18, color: fg),
            const SizedBox(width: 6),
          ],
          Text(label, style: _body(15, fg, FontWeight.w800)),
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton(
    this.label,
    this.onTap, {
    super.key,
    required this.semantic,
    this.icon,
    this.on = false,
  });
  final String label;
  final String semantic;
  final LaneIconData? icon;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semantic,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SupremeShapes.rPill),
      child: _PillLabel(label, icon: icon, on: on),
    ),
  );
}

/// The rest screen: the clock first, then the next set with what he did
/// before it, then what follows. Undo and Do later are in the menu, the
/// steppers behind Edit, the drag list behind Change order.
class _RestScreen extends StatelessWidget {
  const _RestScreen({
    required this.view,
    this.unifiedEdit = false,
    this.onRestDelta,
    this.onSkipRest,
    this.onPickNext,
    this.onEasier,
    this.onSwapThen,
    this.menu,
    this.finishBar,
    this.nextEdit,
    this.planner,
    this.stats,
    this.statsFull,
    this.statsOpen = false,
    this.onStatsOpen,
    this.onNextStats,
  });

  /// Unified Edit exercises mode: uses the modern PLAN/STATS layout without
  /// the inline "EVERYTHING ELSE" planner.
  final bool unifiedEdit;

  /// The NEXT lift's stats, when STATS is about another one.
  final VoidCallback? onNextStats;

  /// F2: the planner section; non-null switches to [_plannerLayout].
  final Widget? planner;

  /// [LiveScreen.restStats].
  final Widget? stats;

  /// [LiveScreen.restStatsFull]; the planner layout only.
  final Widget? statsFull;
  final bool statsOpen;
  final ValueChanged<bool>? onStatsOpen;

  /// Steppers for the next set's reps and load; null hides them.
  final Widget? nextEdit;
  final LiveView view;
  final ValueChanged<int>? onRestDelta;
  final VoidCallback? onSkipRest;
  final ValueChanged<String>? onPickNext;
  final ValueChanged<bool>? onEasier;
  final void Function(String exerciseId)? onSwapThen;

  /// Undo last set and Do this lift later; null when neither applies.
  final Widget? menu;
  final Widget? finishBar;

  /// The one rest action (G3: START NOW and SKIP REST were the same call).
  /// At an exercise boundary it also starts the default exercise, so it
  /// carries the old Start-now key and says so to a screen reader. The label
  /// matches the lock-screen notification's "Skip rest".
  Widget _skip({
    required bool choose,
    required double fontSize,
    required double height,
  }) => BigButton(
    key: choose ? const Key('whatsnext.start') : null,
    label: 'SKIP REST',
    colour: Ledger.text,
    ink: Ledger.accentSoft,
    fontSize: fontSize,
    height: height,
    radius: SupremeShapes.rPill,
    // The round ends eat into the label at big text.
    sidePad: 22,
    semanticLabel: choose && view.queue.isNotEmpty
        ? 'Skip rest and start ${view.queue.first.name} now'
        : null,
    onTap: onSkipRest,
  );

  /// The rest clock with the draining lanes in its descender space, so they
  /// add no height: SKIP REST and the rows below stay where they were. The
  /// digits roll one at a time; only this block rebuilds each second.
  Widget _restClock(
    double size, {
    Alignment alignment = Alignment.centerLeft,
    bool rested = false,
  }) => LiveClockBuilder(
    fallback: LiveClock(view.elapsedS, view.restLeftS),
    builder: (context, c) {
      final left = c.restLeftS ?? 0;
      return RepaintBoundary(
        child: Stack(
          // The lanes sit in the space under the figures' baseline and hang
          // below the line: further for the small clock, which has less of it.
          clipBehavior: Clip.none,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    label: restAnnounce(left),
                    excludeSemantics: true,
                    child: RestKick(
                      total: view.restTotalS,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: alignment,
                        child: RollDigits(
                          clock(left),
                          seconds: left,
                          style: _num(size, Ledger.text),
                        ),
                      ),
                    ),
                  ),
                ),
                if (rested && view.restTotalS != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 14),
                    // The clock's live region already speaks the time left.
                    child: ExcludeSemantics(
                      child: Text(
                        _rested(view.restTotalS! - left),
                        style: _body(
                          13,
                          Ledger.text3,
                          FontWeight.w600,
                        ).copyWith(fontFeatures: RunSoloType.tabular),
                      ),
                    ),
                  ),
              ],
            ),
            if (view.restTotalS case final total?)
              Positioned(
                left: 0,
                right: 0,
                bottom: size < 100 ? -8 : -5,
                child: RestDrain(left: left, total: total, ink: Ledger.text),
              ),
          ],
        ),
      );
    },
  );

  static String _rested(int s) {
    final v = s < 0 ? 0 : s;
    return v < 60 ? '$v s rested' : '${clock(v)} rested';
  }

  /// Which workout, how long it has run, and the menu.
  Widget _top() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SupremeShapes.target),
      child: Row(
        children: [
          if (view.type != null) ...[
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: view.type!.colour,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Text(
                    view.type?.label ?? 'Workout',
                    style: _body(20, Ledger.text, FontWeight.w800),
                  ),
                  const SizedBox(width: 10),
                  _ElapsedText(view, style: _clock(14, Ledger.text3)),
                ],
              ),
            ),
          ),
          if (menu != null) ...[const SizedBox(width: 12), menu!],
        ],
      ),
    ),
  );

  /// The hero: rest target, this lift's sets, the clock with its draining
  /// bar, and -15 / +15 / SKIP REST. [brief] is the STATS side.
  Widget _hero(
    BuildContext context, {
    required double clockSize,
    required bool choose,
    bool brief = false,
  }) {
    final total = view.restTotalS;
    // Before a lift's first set the count would be 0 of N right after he
    // logged another lift: left out.
    final sets =
        !brief &&
        !view.timerBlock &&
        view.rail.any((t) => t == SetTile.done || t == SetTile.skipped);
    return _Hero(
      pad: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Two lines when they do not fit on one (narrow phone, big text).
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(
                  total == null ? 'REST' : 'REST · ${clock(total)} TARGET',
                  semanticsLabel: total == null
                      ? 'Rest'
                      : 'Rest, ${clock(total)} target',
                  style: _clock(12, Ledger.text3),
                ),
                if (sets) _LiftSets(rail: view.rail),
              ],
            ),
          ),
          _restClock(clockSize, rested: !brief),
          // The bar hangs further under the small clock.
          SizedBox(height: clockSize < 100 ? 14 : 10),
          if (!brief) ...[
            Row(
              children: [
                const LaneIcon(LaneIcons.lock, size: 16, color: Ledger.text3),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Buzz and a tone when it ends, even locked.',
                    style: LedgerType.caption(Ledger.text3),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              _Pill(
                '\u221215',
                Ledger.text,
                onRestDelta == null ? null : () => onRestDelta!(-15),
                onHero: true,
              ),
              const SizedBox(width: 8),
              _Pill(
                '+15',
                Ledger.text,
                onRestDelta == null ? null : () => onRestDelta!(15),
                onHero: true,
              ),
              const SizedBox(width: 12),
              Expanded(child: _skip(choose: choose, fontSize: 28, height: 56)),
            ],
          ),
          if (!brief && view.justDone != null && !_tableShowsLast) ...[
            const SizedBox(height: 10),
            // The check is an Icon, not the character: the Ledger body font
            // has no glyph for it (it drew a box).
            Semantics(
              label: 'Just done: ${view.justDone}',
              excludeSemantics: true,
              child: Text.rich(
                TextSpan(
                  text: 'Just done: ${view.justDone} ',
                  children: const [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: LaneIcon(
                        LaneIcons.check,
                        size: 16,
                        color: Ledger.text3,
                      ),
                    ),
                  ],
                ),
                key: const Key('rest.just_done'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _body(14, Ledger.text3, FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The next card's table already has the set just logged.
  bool get _tableShowsLast =>
      !view.atExerciseEnd && view.setRows.any((r) => r.tile == SetTile.done);

  /// Short phone or big text: a smaller clock and name keep SKIP REST and the
  /// next set in reach.
  static bool _small(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 620 ||
      MediaQuery.textScalerOf(context).scale(10) > 11.5;

  @override
  Widget build(BuildContext context) {
    final choose = view.atExerciseEnd && onPickNext != null;
    if (planner != null || unifiedEdit) return _plannerLayout(context);
    final side = ledgerSide(context);
    final small = _small(context);
    return Scaffold(
      backgroundColor: Ledger.bg,
      bottomNavigationBar: finishBar == null ? null : _Dock(child: finishBar!),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(side, 8, side, _Dock.clearance),
          children: [
            _top(),
            _hero(context, clockSize: small ? 96 : 128, choose: choose),
            ?stats,
            if (choose) ...[
              // Zero extra taps: this card is the default, and it starts by
              // itself when the rest ends (SKIP REST starts it now).
              _WhatsNext(
                view: view,
                ink: Ledger.text,
                onRest: true,
                rows: false,
                extra: nextEdit == null ? null : _EditNext(nextEdit!),
              ),
              if (view.plateLine != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: PlateLine(
                    text: view.plateLine!,
                    platesG: view.platesG,
                    textKey: const Key('rest.plates'),
                    style: _body(18, Ledger.text, FontWeight.w800),
                  ),
                ),
              _WhatsNext(
                view: view,
                ink: Ledger.text,
                onRest: true,
                card: false,
                onPick: onPickNext,
              ),
            ] else
              _NextSetCard(
                view: view,
                small: small,
                nextEdit: nextEdit,
                onEasier: onEasier,
                onStats: onNextStats,
              ),
            _AfterCard(view: view, onSwap: onSwapThen),
          ],
        ),
      ),
    );
  }

  /// F2 layout: the same hero and next set, then the planner. No duplicate
  /// Start now (U11), no second set of steppers (U12), no inline order list.
  // NEXT/+ Queue live only here, on the rest screen: with nothing of the
  // current exercise logged, the engine puts NEXT in front of it, which is
  // right between exercises but not on the set screen (pinned in the
  // controller tests).
  Widget _plannerLayout(BuildContext context) {
    final side = ledgerSide(context);
    final small = _small(context);
    final full = statsOpen ? statsFull : null;
    final canSwitch = statsFull != null && onStatsOpen != null;
    // One side of the rest screen; [full] null is the plan.
    Widget list(Widget? full, ValueChanged<bool>? onEditing) => ListView(
      // Each side keeps its own scroll position.
      key: Key(full == null ? 'rest.planner' : 'rest.stats'),
      padding: EdgeInsets.fromLTRB(side, 8, side, _Dock.clearance),
      children: [
        _top(),
        _hero(
          context,
          clockSize: full == null ? (small ? 96 : 128) : (small ? 64 : 80),
          choose: false,
          brief: full != null,
        ),
        ?full,
        if (full == null) ...[
          _NextSetCard(
            onEditing: onEditing,
            view: view,
            small: small,
            nextEdit: nextEdit,
            onEasier: onEasier,
            onStats: onNextStats,
          ),
          _AfterCard(view: view, onSwap: onSwapThen),
          ?stats,
          ?planner,
        ],
      ],
    );

    Widget screen(ValueChanged<bool>? onEditing) => Scaffold(
      backgroundColor: Ledger.bg,
      bottomNavigationBar: !canSwitch
          ? (finishBar == null ? null : _Dock(child: finishBar!))
          : _Dock(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 6),
                  _PlanStats(stats: full != null, onChanged: onStatsOpen!),
                  ?finishBar,
                ],
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: !canSwitch
            ? list(null, null)
            : IndexedStack(
                index: full == null ? 0 : 1,
                sizing: StackFit.expand,
                children: [list(null, onEditing), list(statsFull, onEditing)],
              ),
      ),
    );
    if (!canSwitch) return screen(null);
    return _StatsSwipe(
      open: full != null,
      onChanged: onStatsOpen!,
      builder: screen,
    );
  }
}

/// A sideways swipe moves between PLAN and STATS. Off on the plan side while
/// the next set's editor is open, so an edit is never swiped away.
class _StatsSwipe extends StatefulWidget {
  const _StatsSwipe({
    required this.open,
    required this.onChanged,
    required this.builder,
  });
  final bool open;
  final ValueChanged<bool> onChanged;
  final Widget Function(ValueChanged<bool> onEditing) builder;

  @override
  State<_StatsSwipe> createState() => _StatsSwipeState();
}

class _StatsSwipeState extends State<_StatsSwipe> {
  bool _editing = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    // A shortcut for the switch; a screen reader uses the switch.
    excludeFromSemantics: true,
    onHorizontalDragEnd: _editing && !widget.open
        ? null
        : (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -300 && !widget.open) widget.onChanged(true);
            if (v > 300 && widget.open) widget.onChanged(false);
          },
    child: widget.builder((e) => setState(() => _editing = e)),
  );
}

/// The PLAN | STATS switch, in thumb reach above Finish.
class _PlanStats extends StatelessWidget {
  const _PlanStats({required this.stats, required this.onChanged});
  final bool stats;
  final ValueChanged<bool> onChanged;

  Widget _side(String label, bool value, Key key) => Expanded(
    child: Semantics(
      button: true,
      selected: stats == value,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        onTap: () => onChanged(value),
        child: Ink(
          decoration: BoxDecoration(
            color: stats == value ? Ledger.text : null,
            borderRadius: BorderRadius.circular(SupremeShapes.rPill),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              heightFactor: 1,
              child: Text(
                label,
                style: _cap(14, stats == value ? Ledger.card : Ledger.text),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: ledgerSide(context)),
    child: Material(
      color: Ledger.card2,
      borderRadius: BorderRadius.circular(SupremeShapes.rPill),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            _side('PLAN', false, const Key('reststats.plan')),
            _side('STATS', true, const Key('reststats.stats')),
          ],
        ),
      ),
    ),
  );
}

/// "2 OF 3 SETS DONE" for the lift on screen, with one mark per set: only a
/// logged set is filled, so the set still to come is never counted.
class _LiftSets extends StatelessWidget {
  const _LiftSets({required this.rail});
  final List<SetTile> rail;

  @override
  Widget build(BuildContext context) {
    final done = rail.where((t) => t == SetTile.done).length;
    if (rail.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      label: 'This lift: $done of ${rail.length} sets done',
      excludeSemantics: true,
      child: Row(
        key: const Key('rest.lift_sets'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$done OF ${rail.length} SETS DONE',
            style: _cap(12, Ledger.text),
          ),
          // A long lift has no room for marks; the count says it.
          if (rail.length <= 5) ...[
            const SizedBox(width: 6),
            for (final t in rail)
              Container(
                width: 11,
                height: 6,
                margin: const EdgeInsets.only(left: 2),
                decoration: BoxDecoration(
                  color: t == SetTile.done ? Ledger.text : null,
                  border: Border.all(
                    color: t == SetTile.skipped ? Ledger.text3 : Ledger.text,
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The whole workout's set count ("WORKOUT · 6 OF 15 SETS DONE", what is
/// left, and the same two lanes as the rest clock, filling).
class _RestSetsProgress extends StatelessWidget {
  const _RestSetsProgress({required this.done, required this.left});
  final int done;
  final int left;

  @override
  Widget build(BuildContext context) {
    final total = done + left;
    final frac = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    return Semantics(
      container: true,
      label:
          'Workout: $done of $total sets done${left > 0 ? ', $left left' : ''}',
      excludeSemantics: true,
      child: Column(
        key: const Key('rest.sets_progress'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'WORKOUT · $done OF $total SETS DONE',
                    style: _cap(13, Ledger.text),
                  ),
                ),
              ),
              if (left > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '$left left',
                  style: _body(13, Ledger.text3, FontWeight.w700),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          CustomPaint(
            size: const Size(double.infinity, RestDrainPainter.height),
            painter: RestDrainPainter(
              fraction: frac,
              pulse: 0,
              ink: Ledger.text,
            ),
          ),
        ],
      ),
    );
  }
}

/// Edit, and the next set's steppers under it once open.
class _EditNext extends StatefulWidget {
  const _EditNext(this.edit);
  final Widget edit;
  @override
  State<_EditNext> createState() => _EditNextState();
}

class _EditNextState extends State<_EditNext> {
  bool _open = false;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      _editPill(_open, () => setState(() => _open = !_open)),
      if (_open) widget.edit,
    ],
  );
}

Widget _editPill(bool open, VoidCallback onTap) => _PillButton(
  open ? 'Done' : 'Edit',
  onTap,
  key: const Key('rest.change_set'),
  semantic: open ? 'Close the set editor' : 'Edit the next set',
  icon: open ? null : LaneIcons.edit,
  on: open,
);

/// The next set in one place: the lift, reps and weight, Edit (its steppers),
/// a lighter choice after missed reps, and the sets before it.
class _NextSetCard extends StatefulWidget {
  const _NextSetCard({
    required this.view,
    required this.small,
    this.onEditing,
    this.nextEdit,
    this.onEasier,
    this.onStats,
  });

  /// This lift's stats, when the STATS side is about another one.
  final VoidCallback? onStats;
  final LiveView view;
  final bool small;
  final Widget? nextEdit;
  final ValueChanged<bool>? onEditing;
  final ValueChanged<bool>? onEasier;

  @override
  State<_NextSetCard> createState() => _NextSetCardState();
}

class _NextSetCardState extends State<_NextSetCard>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  // An open editor is not lost to a long scroll while the swipe is off for it.
  @override
  bool get wantKeepAlive => _open && widget.onEditing != null;

  void _toggle() {
    setState(() => _open = !_open);
    updateKeepAlive();
    widget.onEditing?.call(_open);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final v = widget.view;
    const ink = Ledger.text;
    final edit = widget.nextEdit;
    final each = v.unit == LoadUnit.kgEach && v.loadG != null;
    final easier = widget.onEasier == null ? null : v.easier;
    final table =
        !v.atExerciseEnd &&
        !v.timerBlock &&
        v.setRows.any((r) => r.tile == SetTile.done);
    return LedgerCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  v.atExerciseEnd
                      ? 'NEXT · STARTS WHEN THE REST ENDS'
                      : 'NEXT · SET ${v.set} OF ${v.sets}',
                  style: _cap(12, Ledger.text3),
                ),
              ),
              if (easier != null && easier.using) ...[
                const SizedBox(width: 8),
                Text(
                  '\u2212${kg(easier.keepLoadG - easier.loadG)} KG',
                  style: _cap(12, Ledger.warning),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          // No morph source here: PLAN and STATS share an IndexedStack, and a
          // hidden tab would hand over a rect that is not on screen (U5 covers
          // the classic rest screen's What's next card only).
          Row(
            children: [
              Expanded(
                child: Text(
                  v.exerciseName.toUpperCase(),
                  key: const Key('rest.up_next_name'),
                  semanticsLabel: v.exerciseName,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: _num(widget.small ? 24 : 28, ink),
                ),
              ),
              if (widget.onStats != null) ...[
                const SizedBox(width: 8),
                _PillButton(
                  'Stats',
                  widget.onStats!,
                  key: const Key('rest.next_stats'),
                  semantic: 'See stats for ${v.exerciseName}',
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  key: const Key('rest.up_next_set'),
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Semantics(
                    label: v.blockTitle ?? setText(v.reps, v.loadG, v.unit),
                    excludeSemantics: true,
                    child: Row(
                      children: [
                        Text(
                          v.blockTitle ??
                              setText(
                                v.reps,
                                v.loadG,
                                each ? LoadUnit.kg : v.unit,
                              ),
                          style: _num(widget.small ? 36 : 44, ink),
                        ),
                        if (each) ...[
                          const SizedBox(width: 8),
                          Text(
                            'each hand',
                            style: _body(15, ink, FontWeight.w700),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (edit != null) ...[
                const SizedBox(width: 10),
                _editPill(_open, _toggle),
              ],
            ],
          ),
          if (_open && edit != null) edit,
          if (v.plateLine != null)
            PlateLine(
              text: v.plateLine!,
              platesG: v.platesG,
              textKey: const Key('rest.plates'),
              style: _body(14, ink, FontWeight.w800),
            ),
          if (easier != null) ...[
            const SizedBox(height: 6),
            Text(
              easier.reason,
              key: const Key('rest.easier.reason'),
              style: _body(14, Ledger.text2),
            ),
            // Above the table: on a 760 dp phone the choice has to be in view
            // without a scroll.
            const SizedBox(height: 10),
            _EasierSwitch(easier, widget.onEasier!),
          ],
          if (table) ...[
            const SizedBox(height: 10),
            _SetTable(rows: v.setRows, unit: v.unit),
          ],
        ],
      ),
    );
  }
}

/// This lift's sets: what was logged, how it went, what is next.
class _SetTable extends StatelessWidget {
  const _SetTable({required this.rows, required this.unit});
  final List<LiveSetRow> rows;
  final LoadUnit unit;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('rest.set_table'),
    children: [for (final r in rows) _row(r)],
  );

  Widget _row(LiveSetRow r) {
    final next = r.tile == SetTile.current;
    final ink = next ? Ledger.text : Ledger.text2;
    final (String word, Color colour) = switch (r.tile) {
      SetTile.done when r.short > 0 => (
        '\u2212${r.short} ${unit == LoadUnit.timed ? 's' : (r.short == 1 ? 'rep' : 'reps')}',
        Ledger.warning,
      ),
      SetTile.done => ('Logged', Ledger.success),
      SetTile.skipped => ('Skipped', Ledger.text3),
      SetTile.current => ('Next', Ledger.text),
      SetTile.pending => ('To do', Ledger.text3),
    };
    final what = r.tile == SetTile.skipped
        ? '\u2013'
        : setText(
            r.reps,
            r.loadG,
            unit == LoadUnit.kgEach ? LoadUnit.kg : unit,
          );
    return Semantics(
      container: true,
      label: r.tile == SetTile.skipped
          ? 'Set ${r.ordinal}, skipped'
          : 'Set ${r.ordinal}, ${setText(r.reps, r.loadG, unit)}, '
                '${r.short > 0 ? '${r.short} short of the plan' : word.toLowerCase()}',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 30),
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Ledger.divider)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Text(
                'Set ${r.ordinal}',
                style: _body(14, ink, next ? FontWeight.w800 : FontWeight.w600),
              ),
            ),
            Expanded(
              flex: 5,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(what, style: _num(20, ink)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  word,
                  style: _body(
                    14,
                    colour,
                    next ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Use the lighter weight, or keep the one he just used. The filled side is
/// what the next set holds now, on this screen and on the lock screen.
class _EasierSwitch extends StatelessWidget {
  const _EasierSwitch(this.choice, this.onChoose);
  final EasierChoice choice;
  final ValueChanged<bool> onChoose;

  Widget _side(String verb, int loadG, int reps, bool use) {
    final on = choice.using == use;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        label: '$verb ${kg(loadG)} kilograms, $reps reps',
        excludeSemantics: true,
        onTap: () => onChoose(use),
        child: InkWell(
          key: Key(use ? 'rest.easier.use' : 'rest.easier.keep'),
          borderRadius: BorderRadius.circular(SupremeShapes.rSm),
          onTap: () => onChoose(use),
          child: Ink(
            decoration: BoxDecoration(
              color: on ? Ledger.card : null,
              borderRadius: BorderRadius.circular(SupremeShapes.rSm),
              border: Border.all(
                color: on ? Ledger.text : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$verb ${kg(loadG)} kg',
                        style: _body(15, Ledger.text, FontWeight.w800),
                      ),
                    ),
                    Text(
                      '$reps ${reps == 1 ? 'rep' : 'reps'}',
                      style: _body(13, Ledger.text2, FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Ledger.card2,
    borderRadius: BorderRadius.circular(SupremeShapes.rMd),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          _side('Use', choice.loadG, choice.reps, true),
          const SizedBox(width: 3),
          _side('Keep', choice.keepLoadG, choice.keepReps, false),
        ],
      ),
    ),
  );
}

/// What follows the lift on screen, and the whole workout's set count.
/// Between lifts the choice above already names what follows.
class _AfterCard extends StatelessWidget {
  const _AfterCard({required this.view, this.onSwap});
  final LiveView view;

  /// Swap the lift that follows; null hides the button.
  final void Function(String exerciseId)? onSwap;

  @override
  Widget build(BuildContext context) {
    final q = view.queue;
    final then = !view.atExerciseEnd && q.length > 1 ? q[1] : null;
    final last = then != null && q.length > 2 ? q[2] : null;
    final count = view.doneSets + view.leftSets > 0;
    if (then == null && !count) return const SizedBox.shrink();
    return LedgerCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (then != null) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('AFTER THIS LIFT', style: _cap(12, Ledger.text3)),
                      const SizedBox(height: 2),
                      Text(
                        then.name,
                        key: const Key('rest.then'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _body(17, Ledger.text, FontWeight.w800),
                      ),
                      Text(
                        prescription(then),
                        style: _body(14, Ledger.text2, FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                if (onSwap != null) ...[
                  const SizedBox(width: 10),
                  _PillButton(
                    'Swap',
                    () => onSwap!(then.exerciseId),
                    key: const Key('rest.then.swap'),
                    semantic: 'Swap ${then.name}',
                    icon: LaneIcons.swap,
                  ),
                ],
              ],
            ),
          ],
          if (last != null) ...[
            const SizedBox(height: 6),
            Text(
              q.length > 3
                  ? 'Then ${last.name} and ${q.length - 3} more'
                  : 'Then ${last.name}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _body(13, Ledger.text3, FontWeight.w600),
            ),
          ],
          if (then != null && count) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: Ledger.divider),
            const SizedBox(height: 10),
          ],
          if (count)
            _RestSetsProgress(done: view.doneSets, left: view.leftSets),
        ],
      ),
    );
  }
}

class _AllDone extends StatelessWidget {
  const _AllDone({
    required this.view,
    this.onFinish,
    this.onUndo,
    this.onAddExercise,
    this.own,
  });
  final VoidCallback? onAddExercise;
  final OwnWorkoutPanel? own;
  final LiveView view;
  final VoidCallback? onFinish;
  final VoidCallback? onUndo;
  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        // Scrolls when large text or a banner leaves too little height; the
        // Spacer look stays when there is room.
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(side, 20, side, 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 40),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ElapsedText(view, style: _clock(14), spoken: false),
                    if (own != null) ...[const SizedBox(height: 8), own!],
                    const Spacer(),
                    if (own == null)
                      _Hero(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'EVERY SET LOGGED',
                              style: _num(56, Ledger.text),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Finish to save it and see what lit up.',
                              style: _body(17, Ledger.text3, FontWeight.w600),
                            ),
                            const SizedBox(height: 16),
                            _SummaryCard(view: view),
                          ],
                        ),
                      ),
                    if (onAddExercise != null && own == null) ...[
                      const SizedBox(height: 16),
                      FlexOutlineRow(
                        key: const Key('live.add'),
                        title: 'Add exercise',
                        icon: LaneIcons.plus,
                        onTap: onAddExercise,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (own != null && view.doneSets == 0)
                      LedgerButton(
                        key: const Key('own.workout.discard'),
                        label: 'Discard workout',
                        color: _destructive,
                        onTap: onFinish ?? () {},
                      )
                    else
                      BigButton(
                        label: 'FINISH',
                        colour: Ledger.text,
                        ink: Ledger.bg,
                        height: 88,
                        fontSize: 56,
                        radius: SupremeShapes.rLg,
                        onTap: onFinish,
                      ),
                    if (view.undoLabel != null && onUndo != null)
                      _SetLinks(
                        ink: Ledger.text3,
                        undoLabel: view.undoLabel,
                        onUndo: onUndo,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All done (U9): what the session added up to. Sets, volume and time come
/// from the logged sets; PBs are only known once it is saved, so they show on
/// the post-workout screen, not here.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.view});
  final LiveView view;
  @override
  Widget build(BuildContext context) => LiveClockBuilder(
    fallback: LiveClock(view.elapsedS, view.restLeftS),
    builder: (context, c) => _card(c.elapsedS),
  );

  Widget _card(int elapsedS) {
    final n = view.doneSets;
    final kg = view.volumeKg.round();
    final parts = [
      '$n ${n == 1 ? 'set' : 'sets'}',
      if (kg > 0) '${_thousands(kg)} kg',
      clock(elapsedS),
    ];
    return SizedBox(
      key: const Key('live.allDoneSummary'),
      width: double.infinity,
      child: Semantics(
        container: true,
        label: parts.join(', '),
        excludeSemantics: true,
        child: Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            for (final p in parts) Text(p, style: _num(28, Ledger.text)),
          ],
        ),
      ),
    );
  }

  static String _thousands(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }
}

/// Short live header: narrow phones (320 dp) at any text size, and 360 dp
/// phones at large text, where the full line would shrink to ~0.6x.
/// The classic header also holds the menu: below 400 dp Pause gives way.
bool _tightHeader(BuildContext context) =>
    _narrowHeader(context) || MediaQuery.sizeOf(context).width < 400;

bool _narrowHeader(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w < 360 || w / MediaQuery.textScalerOf(context).scale(1) < 300;
}
