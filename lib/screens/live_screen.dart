import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../widgets/dumbbell_slider.dart';
import '../widgets/ledger/ledger_widgets.dart';
import '../widgets/lit_widgets.dart';
import '../widgets/roll_text.dart';
import '../widgets/plate_sleeve.dart';
import '../widgets/rest_drain.dart';
import 'view_models.dart';
import '../theme/supreme_theme.dart';

/// Ledger text for the live screens (spec section 2): display numerals are
/// Barlow with tabular figures; body and kickers are Jakarta with no tnum.
TextStyle _num(double size, [Color colour = SupremeColors.ink900]) =>
    LedgerType.displayXL(colour).copyWith(fontSize: size);

TextStyle _body(
  double size, [
  Color colour = SupremeColors.ink900,
  FontWeight weight = FontWeight.w400,
]) =>
    LedgerType.bodyText(colour)
        .copyWith(fontSize: size, fontWeight: weight, height: 1.35);

TextStyle _cap(double size, [Color colour = SupremeColors.ink600]) =>
    LedgerType.kicker(colour).copyWith(fontSize: size);

/// [_cap] for a running clock: equal-width digits so it does not jitter.
TextStyle _clock(double size, [Color colour = SupremeColors.ink600]) =>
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
      color: SupremeColors.gymSoft,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SupremeShapes.rLg),
        side: BorderSide(color: SupremeColors.gym.withValues(alpha: 0.18)),
      ),
      child: Padding(padding: EdgeInsets.all(pad), child: child),
    ),
  );
}

/// Under a dumbbell weight on the hero: who the number belongs to (D1). A
/// two-dumbbell glyph and "EACH HAND", then the both-hands total in words so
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: SupremeColors.ink900,
            borderRadius: BorderRadius.circular(SupremeShapes.rSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fitness_center,
                      size: 14,
                      color: SupremeColors.gymSoft,
                    ),
                    Icon(
                      Icons.fitness_center,
                      size: 14,
                      color: SupremeColors.gymSoft,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text('EACH HAND', style: _cap(12, SupremeColors.gymSoft)),
            ],
          ),
        ),
        if (g != null && !compact) ...[
          const SizedBox(height: 6),
          Text(
            'Weight of one dumbbell · ${kg(g * 2)} kg both hands together',
            key: const Key('live.both_hands'),
            textAlign: TextAlign.center,
            style: _body(13, SupremeColors.ink600, FontWeight.w600),
          ),
        ],
      ],
    );
  }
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
            child: Text(
              t.label.toUpperCase(),
              style: _cap(12, SupremeColors.ink600),
            ),
          ),
        ],
      ),
    );
  }
}

enum SetTile { done, current, pending, skipped }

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
    this.canLoadUp = true,
    this.canLoadDown = true,
    this.restLeftS,
    this.restTotalS,
    this.platesG,
    this.paused = false,
    this.allDone = false,
    this.timerBlock = false,
    this.setId,
    this.blockTitle,
    this.undoLabel,
    this.justDone,
    this.canSwap = false,
    this.doneSets = 0,
    this.volumeKg = 0,
    this.leftSets = 0,
    this.plateLine,
    this.loadStepsG = const [],
  });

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

  /// The plan for this set; null load = cold start (first time here).
  final int? targetReps;
  final int? targetLoadG;

  /// "Last time 3 sets · 10 × 22 kg each hand", or null.
  final String? lastTime;

  /// The starting weight he typed for this lift (0.3 S1) when it seeded
  /// this session: no history anywhere. Still a cold start for the one-tap
  /// metric, but the screen says where the load came from instead of
  /// "first time".
  final int? startingWeightG;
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

  /// For the Finish confirm: sets logged, and sets still pending (dropped).
  final int doneSets;

  /// Sum of load x reps over the logged sets, in kg (the All done card).
  final double volumeKg;
  final int leftSets;

  bool get coldStart =>
      targetLoadG == null && (unit == LoadUnit.kg || unit == LoadUnit.kgEach);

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
    this.onRestPlanSet,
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
    this.onSwap,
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
  });

  final LiveView view;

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

  /// F12: a preset (seconds) for the planned rest. TODO(F4 zones): the zones
  /// layout has no preset row yet.
  final ValueChanged<int>? onRestPlanSet;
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

  /// Swap the current exercise (only offered while nothing of it is logged).
  final VoidCallback? onSwap;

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

  /// Finish, pinned to the bottom of every live screen so it never needs a
  /// scroll; Pause lives in the header, away from it. A secondary button, so
  /// it never competes with DONE.
  Widget _finishBar(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        ledgerSide(context),
        6,
        ledgerSide(context),
        10,
      ),
      child: OutlinedButton(
        key: const Key('live.finish'),
        onPressed: onFinish == null ? null : () => _confirmFinish(context),
        style: OutlinedButton.styleFrom(
          foregroundColor: SupremeColors.ink900,
          backgroundColor: SupremeColors.bgStone,
          minimumSize: const Size.fromHeight(LedgerSpace.secondaryButtonMin),
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SupremeShapes.rPill),
          ),
        ),
        child: Text(
          'Finish workout',
          style: _body(17, SupremeColors.ink900, FontWeight.w700),
        ),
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
      );
    }
    if (view.restLeftS != null) {
      return _RestScreen(
        view: view,
        onRestDelta: onRestDelta,
        onSkipRest: onSkipRest,
        onReorder: onReorder,
        onDoLater: view.canDoLater ? onDoLater : null,
        onPickNext: onPickNext,
        onMoveItem: onMoveItem,
        onChangeOrder: onChangeOrder,
        onUndo: onUndo,
        planner: restPlanner,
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
                    ink: SupremeColors.ink900,
                    bg: SupremeColors.bgCard,
                    size: 56,
                  ),
                  if (view.unit == LoadUnit.kg ||
                      view.unit == LoadUnit.kgEach) ...[
                    const SizedBox(height: 6),
                    _loadStepper(
                      context,
                      ink: SupremeColors.ink900,
                      bg: SupremeColors.bgCard,
                      size: 56,
                    ),
                  ],
                ],
              ),
        finishBar: _finishBar(context),
      );
    }
    if (zones) return _zonesSet(context);
    const ink = SupremeColors.ink900;
    final side = ledgerSide(context);
    final loaded = view.unit == LoadUnit.kg || view.unit == LoadUnit.kgEach;
    // Hand the set to the timer panel only when one is given: a block opened
    // in a build without it falls back to the normal set controls.
    final blockUi = view.timerBlock && setExtra != null;
    final lastLine = view.coldStart && view.startingWeightG != null
        ? 'Starting weight you set: '
              '${loadLabel(view.startingWeightG, view.unit)}.'
        : view.coldStart
        ? 'First time here. Pick a starting weight; '
              'the app remembers it.'
        : (view.lastTime ?? 'No history for this lift at this gym yet.');
    final slider = blockUi ? null : _loadSlider();
    final beside = _sliderBesideStepper(context);
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      bottomNavigationBar: _finishBar(context),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(side, 16, side, 24),
          children: [
            _Header(
              view: view,
              ink: SupremeColors.ink600,
              onPause: onPause,
              onOpenLog: onOpenLog,
            ),
            const SizedBox(height: 8),
            // The set strip runs across the screen (it used to be a column
            // on the right edge that collided with the content).
            _SetRail(
              rail: view.rail,
              accent: view.type?.colour ?? SupremeColors.ink900,
              onTap: onOpenLog,
              label: _logLabel(view),
            ),
            const SizedBox(height: 16),
            _TypeKicker(view.type),
            Text(
              view.exerciseName.toUpperCase(),
              style: _num(view.exerciseName.length > 18 ? 32 : 44, ink),
              semanticsLabel: view.exerciseName,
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
                      ink: SupremeColors.ink900,
                      bg: SupremeColors.gymSoft,
                      size: 64,
                    ),
                    if (loaded) ...[
                      const SizedBox(height: 8),
                      _loadStepper(
                        context,
                        ink: SupremeColors.ink900,
                        bg: SupremeColors.gymSoft,
                        size: 84,
                      ),
                      if (view.unit == LoadUnit.kgEach) ...[
                        const SizedBox(height: 6),
                        Center(
                          child: _EachHand(
                            loadG: view.loadG,
                            compact: _EachHand.shortScreen(context),
                          ),
                        ),
                      ],
                      if (view.plateLine != null) ...[
                        const SizedBox(height: 6),
                        PlateLine(
                          text: view.plateLine!,
                          platesG: view.platesG,
                          textKey: const Key('live.plates'),
                          style: _body(
                            16,
                            SupremeColors.ink900,
                            FontWeight.w800,
                          ),
                        ),
                      ],
                      if (beside) ?slider,
                    ],
                    const SizedBox(height: 10),
                    Text(
                      lastLine,
                      style: _body(15, SupremeColors.ink600, FontWeight.w600),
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
                          colour: SupremeColors.ink900,
                          ink: SupremeColors.gymSoft,
                          subColour: SupremeColors.gymSoft,
                          height: 96,
                          fontSize: 64,
                          radius: SupremeShapes.rLg,
                          onTap: _doneTap(button),
                        ),
                      ),
                    ),
                    if (!beside) ?slider,
                  ],
                ),
              ),
            if (!blockUi)
              _RestPanel(
                seconds: view.restS,
                onDelta: onRestPlanDelta,
                onPreset: onRestPlanSet,
              ),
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
              ink: SupremeColors.ink600,
              undoLabel: view.undoLabel,
              onUndo: onUndo,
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: PlanList(
                  items: view.queue,
                  markFirst: true,
                  lockFirst: view.timerBlock,
                  moveMenu: true,
                  dark: true,
                  onReorder: onReorder,
                  onMoveItem: onMoveItem,
                  ruleColour: SupremeColors.line200,
                ),
              ),
            ],
            for (final a in actions) ...[const SizedBox(height: 12), a],
          ],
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

  /// A tall phone has room for the slider under the stepper. On a short one
  /// or with big text it goes under DONE, so DONE stays where it was.
  static bool _sliderBesideStepper(BuildContext context) =>
      MediaQuery.sizeOf(context).height -
              MediaQuery.paddingOf(context).vertical >=
          740 &&
      MediaQuery.textScalerOf(context).scale(10) <= 11.5;

  /// DONE, then the chalk burst: the set is logged before anything is drawn.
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
      HapticFeedback.mediumImpact();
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

  /// Top bar (back = pause, lift and set, clock, menu), the stage (name,
  /// last time, THIS SET, DONE, rest pill, set segments, small links), and a
  /// NEXT strip pinned under it. Finish lives in the menu (and on All done).
  Widget _zonesSet(BuildContext context) {
    const ink = SupremeColors.ink900;
    final side = ledgerSide(context);
    final blockUi = view.timerBlock && setExtra != null;
    final loaded = view.unit == LoadUnit.kg || view.unit == LoadUnit.kgEach;
    final lastLine = view.coldStart && view.startingWeightG != null
        ? 'Starting weight you set: '
              '${loadLabel(view.startingWeightG, view.unit)}.'
        : view.coldStart
        ? 'First time here. Pick a starting weight.'
        : (view.lastTime ?? 'No history for this lift at this gym yet.');
    // Short phone and big text together: smaller steppers and DONE keep DONE
    // fully above the NEXT strip.
    final tight =
        MediaQuery.sizeOf(context).height < 620 &&
        MediaQuery.textScalerOf(context).scale(10) > 11.5;
    final slider = blockUi ? null : _loadSlider();
    final beside = _sliderBesideStepper(context);
    final nameSize = view.exerciseName.length > 18
        ? (tight ? 28.0 : 32.0)
        : (tight ? 34.0 : 44.0);
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      bottomNavigationBar: _NextStrip(view: view, onChangeOrder: onChangeOrder),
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
              child: ListView(
                padding: EdgeInsets.fromLTRB(side, 10, side, 16),
                children: [
                  if (!tight) _TypeKicker(view.type),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          view.exerciseName.toUpperCase(),
                          style: _num(nameSize, ink),
                          semanticsLabel: view.exerciseName,
                        ),
                      ),
                      if (view.canSwap && onSwap != null) ...[
                        const SizedBox(width: 8),
                        _ZoneButton(
                          label: 'Swap',
                          icon: Icons.swap_horiz,
                          ink: ink,
                          onTap: onSwap,
                          buttonKey: const Key('live.swap'),
                          semantic: 'Swap this exercise',
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    lastLine,
                    style: _body(14, SupremeColors.ink600, FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  if (blockUi) ...[
                    ?setExtra,
                    const SizedBox(height: LedgerSpace.cardGap),
                  ] else
                    _Hero(
                      pad: tight ? 12 : LedgerSpace.heroPad,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'THIS SET',
                            style: _cap(12, SupremeColors.ink600),
                          ),
                          _repsStepper(
                            context,
                            ink: SupremeColors.ink900,
                            bg: SupremeColors.gymSoft,
                            size: tight ? 44 : 60,
                          ),
                          if (loaded) ...[
                            const SizedBox(height: 4),
                            _loadStepper(
                              context,
                              ink: SupremeColors.ink900,
                              bg: SupremeColors.gymSoft,
                              size: tight ? 44 : 60,
                            ),
                            // Short phone at big text: DONE's caption says
                            // "each hand" and there is no room for the tag.
                            if (view.unit == LoadUnit.kgEach && !tight) ...[
                              const SizedBox(height: 4),
                              Center(
                                child: _EachHand(
                                  loadG: view.loadG,
                                  compact: _EachHand.shortScreen(context),
                                ),
                              ),
                            ],
                            if (view.plateLine != null)
                              PlateLine(
                                text: view.plateLine!,
                                platesG: view.platesG,
                                textKey: const Key('live.plates'),
                                style: _body(
                                  15,
                                  SupremeColors.ink900,
                                  FontWeight.w800,
                                ),
                              ),
                            if (beside) ?slider,
                          ],
                          ?setExtra,
                          SizedBox(height: tight ? 8 : 12),
                          _withVoice(
                            context,
                            tight ? 72 : 96,
                            Builder(
                              builder: (button) => BigButton(
                                label: 'DONE',
                                sub: _doneSub(),
                                colour: SupremeColors.ink900,
                                ink: SupremeColors.gymSoft,
                                subColour: SupremeColors.gymSoft,
                                height: tight ? 72 : 96,
                                fontSize: tight ? 48 : 64,
                                radius: SupremeShapes.rLg,
                                onTap: _doneTap(button),
                              ),
                            ),
                          ),
                          if (!beside) ?slider,
                        ],
                      ),
                    ),
                  if (!blockUi)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Then rest',
                            style: _body(
                              14,
                              SupremeColors.ink600,
                              FontWeight.w600,
                            ),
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
                  _SetSegments(rail: view.rail, ink: ink),
                  if (view.atExerciseEnd && onPickNext != null) ...[
                    const SizedBox(height: 12),
                    _WhatsNext(view: view, ink: ink, onPick: onPickNext),
                  ],
                  _SetLinks(
                    ink: SupremeColors.ink600,
                    undoLabel: view.undoLabel,
                    onUndo: onUndo,
                    onAddSet: onAddSet,
                    onSkipSet: onSkipSet,
                  ),
                ],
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
    icon: const Icon(Icons.more_vert, color: SupremeColors.ink900),
    onSelected: (v) {
      switch (v) {
        case 'pause':
          onPause?.call();
        case 'timer':
          onAddTimer?.call();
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
      if (onAddTimer != null)
        const PopupMenuItem(
          key: Key('menu.timer'),
          value: 'timer',
          child: Text('Add timer'),
        ),
      if (view.canDoLater && onDoLater != null && view.queue.length > 1)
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

  String _doneSub() {
    if (view.blockTitle != null) return view.blockTitle!;
    final what = setText(view.reps, view.loadG, view.unit);
    if (view.coldStart) {
      if (view.loadG == null) return 'Set a weight first';
      // "starting weight" only while the load is still it; once he has
      // changed the load it is a first time at a new weight.
      return view.startingWeightG != null && view.loadG == view.startingWeightG
          ? '$what, starting weight'
          : '$what, first time';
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
      color: SupremeColors.bgPaper,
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
              icon: const Icon(Icons.chevron_left, color: SupremeColors.ink900),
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
                style: _cap(13, SupremeColors.ink600),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            clock(view.elapsedS),
            style: _clock(13, SupremeColors.ink600),
            semanticsLabel: '${view.elapsedS ~/ 60} minutes in',
          ),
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
                    minHeight: 40,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: SupremeColors.bgStone,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SupremeShapes.rPill),
                    ),
                  ),
                  child: Text(
                    'LOG $logCount',
                    style: _body(13, SupremeColors.ink900, FontWeight.w800),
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
  final IconData icon;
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
      icon: Icon(icon, size: 18),
      label: Text(label, style: _body(14, ink, FontWeight.w800)),
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: SupremeColors.bgStone,
        minimumSize: const Size(0, 48),
        side: BorderSide.none,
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
          backgroundColor: SupremeColors.bgStone,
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
            Icon(Icons.arrow_drop_down, color: ink, size: 24),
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
                    SupremeColors.ink900,
                    s <= 0 ? null : () => onDelta(-15),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Pill(
                    '+15',
                    SupremeColors.ink900,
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
class _SetSegments extends StatelessWidget {
  const _SetSegments({required this.rail, required this.ink});
  final List<SetTile> rail;
  final Color ink;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      children: [
        for (var i = 0; i < rail.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 10,
              decoration: BoxDecoration(
                color: rail[i] == SetTile.done ? ink : Colors.transparent,
                border: Border.all(
                  color:
                      rail[i] == SetTile.pending || rail[i] == SetTile.skipped
                      ? ink.withValues(alpha: 0.45)
                      : ink,
                  width: rail[i] == SetTile.current ? 3 : 2,
                ),
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// The pinned NEXT strip: the lift after this one, and the order sheet.
class _NextStrip extends StatelessWidget {
  const _NextStrip({required this.view, this.onChangeOrder});
  final LiveView view;
  final VoidCallback? onChangeOrder;
  @override
  Widget build(BuildContext context) {
    final next = view.queue.length > 1 ? view.queue[1] : null;
    return Container(
      decoration: const BoxDecoration(color: SupremeColors.bgCard),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('NEXT', style: _cap(12, SupremeColors.ink600)),
                    Text(
                      next?.name ?? 'Last lift',
                      key: const Key('live.up_next'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _body(16, SupremeColors.ink900, FontWeight.w800),
                    ),
                    if (next != null)
                      Text(
                        prescription(next),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _body(13, SupremeColors.ink600),
                      ),
                  ],
                ),
              ),
              if (next != null && onChangeOrder != null) ...[
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Change order of the exercises still to do',
                  excludeSemantics: true,
                  onTap: onChangeOrder,
                  child: OutlinedButton(
                    key: const Key('live.change_order'),
                    onPressed: onChangeOrder,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: SupremeColors.ink900,
                      backgroundColor: SupremeColors.bgStone,
                      minimumSize: const Size(0, 48),
                      side: BorderSide.none,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SupremeShapes.rPill,
                        ),
                      ),
                    ),
                    child: Text(
                      'Order \u00b7 ${view.queue.length - 1} left',
                      style: _body(14, SupremeColors.ink900, FontWeight.w800),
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
    this.onPause,
    this.onOpenLog,
  });
  final LiveView view;
  final Color ink;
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
      Text(
        clock(view.elapsedS),
        style: _clock(14, ink),
        semanticsLabel: '${view.elapsedS ~/ 60} minutes in',
      ),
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
                  color: SupremeColors.bgStone,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(SupremeShapes.rSm),
                  ),
                ),
                child: Text(
                  'LOG ${view.doneSets}',
                  style: _cap(12, SupremeColors.ink900),
                ),
              ),
            ),
          ),
        ),
      ],
      if (onPause != null) ...[
        const SizedBox(width: 4),
        TextButton.icon(
          key: const Key('live.pause'),
          onPressed: onPause,
          style: TextButton.styleFrom(
            foregroundColor: ink,
            minimumSize: const Size(48, 48),
          ),
          // With the LOG pill on a narrow phone or at large text the label
          // would squeeze the set count out of the header: icon only (the
          // icon then carries the name for screen readers).
          icon: Icon(
            Icons.pause,
            size: 20,
            semanticLabel: onOpenLog != null && _narrowHeader(context)
                ? 'Pause'
                : null,
          ),
          label: onOpenLog != null && _narrowHeader(context)
              ? const SizedBox.shrink()
              : Text('Pause', style: _body(14, ink, FontWeight.w700)),
        ),
      ],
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
    this.onSwap,
    this.onAddSet,
    this.onSkipSet,
  });
  final Color ink;
  final String? undoLabel;
  final VoidCallback? onUndo;
  final VoidCallback? onSwap;
  final VoidCallback? onAddSet;
  final VoidCallback? onSkipSet;

  Widget _link(
    String text,
    IconData icon,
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
      icon: Icon(icon, size: 18),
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
          Icons.undo,
          onUndo!,
          key: const Key('live.undo'),
          semantic: undoLabel!.startsWith('skip: ')
              ? 'Undo ${undoLabel!}'
              : 'Undo last set: $undoLabel',
        ),
      if (onSwap != null)
        _link(
          'Swap',
          Icons.swap_horiz,
          onSwap!,
          key: const Key('live.swap'),
          semantic: 'Swap this exercise',
        ),
      if (onAddSet != null)
        _link(
          'Add a set',
          Icons.add,
          onAddSet!,
          key: const Key('live.add_set'),
        ),
      if (onSkipSet != null)
        _link('Skip this set', Icons.skip_next, onSkipSet!),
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
    IconData icon,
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
        backgroundColor: SupremeColors.bgStone,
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
            Icon(icon, size: 18),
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
                Icons.arrow_downward,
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
                Icons.swap_vert,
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
  });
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
            style: _cap(14, SupremeColors.ink600),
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
                  style: _cap(12, SupremeColors.ink600),
                ),
                const SizedBox(height: 4),
                Text(
                  def.name.toUpperCase(),
                  style: _num(36, SupremeColors.ink900),
                  semanticsLabel: def.name,
                ),
                Text(
                  view.blockTitle ?? prescription(def),
                  style: _body(15, SupremeColors.ink600, FontWeight.w600),
                ),
              ],
            ),
          )
        else if (!onRest)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Machine taken? Start one of these now instead.',
              style: _body(15, SupremeColors.ink600, FontWeight.w600),
            ),
          ),
        if (rows && view.queue.length > 1) ...[
          SizedBox(height: onRest ? 0 : 8),
          Text(
            onRest ? 'OR DO ONE OF THESE NOW' : 'DO ONE OF THESE NOW',
            style: _cap(12, SupremeColors.ink600),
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
                style: _body(14, SupremeColors.ink600, FontWeight.w600),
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
                : const Border(top: BorderSide(color: SupremeColors.line200)),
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
                        onTap == null ? c : SupremeColors.ink600,
                        FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text('DO NOW', style: _cap(12, c)),
              Icon(Icons.chevron_right, color: c),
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
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: SupremeColors.bgCard,
  builder: (ctx) => ListenableBuilder(
    listenable: listenable,
    builder: (ctx, _) =>
        ReorderSheet(view: view(), onMove: onMove, onMoveItem: onMoveItem),
  ),
);

class ReorderSheet extends StatelessWidget {
  const ReorderSheet({
    super.key,
    required this.view,
    required this.onMove,
    this.onMoveItem,
  });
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
                  child: Text(
                    'CHANGE ORDER',
                    style: _num(30, SupremeColors.ink900),
                  ),
                ),
                TextButton(
                  key: const Key('order.close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: TextButton.styleFrom(
                    foregroundColor: SupremeColors.ink900,
                    minimumSize: const Size(64, 48),
                  ),
                  child: Text(
                    'Done',
                    style: _body(16, SupremeColors.ink900, FontWeight.w800),
                  ),
                ),
              ],
            ),
            Text(
              'Hold a row and drag it, or open its menu to move it up or down. '
              'NOW is the exercise on screen.',
              style: _body(14, SupremeColors.ink900, FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (v == null || v.queue.length < 2)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Nothing else to reorder.',
                  style: _body(15, SupremeColors.ink900, FontWeight.w700),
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
                dark: true,
                ruleColour: SupremeColors.ink900.withValues(alpha: 0.25),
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
        icon: Icons.remove,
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
        icon: Icons.add,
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
  final IconData icon;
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
            child: Icon(widget.icon, size: 30, color: widget.glyph),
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
          suffixStyle: _body(16, SupremeColors.ink600, FontWeight.w700),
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
  const _RestPanel({required this.seconds, this.onDelta, this.onPreset});
  final int seconds;
  final ValueChanged<int>? onDelta;
  final ValueChanged<int>? onPreset;
  @override
  Widget build(BuildContext context) => LedgerCard(
    padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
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
              SupremeColors.ink900,
              onDelta == null ? null : () => onDelta!(-15),
            ),
            const SizedBox(width: 6),
            _Pill(
              '+15',
              SupremeColors.ink900,
              onDelta == null ? null : () => onDelta!(15),
            ),
          ],
        ),
        if (onPreset != null) ...[
          const SizedBox(height: 8),
          _PresetRow(
            keyPrefix: 'rest.plan.preset',
            current: seconds,
            ink: SupremeColors.ink900,
            onPick: onPreset!,
          ),
        ],
      ],
    ),
  );
}

/// F12: 1:00 / 1:30 / 2:00 / 3:00 chips. [current] is filled.
class _PresetRow extends StatelessWidget {
  const _PresetRow({
    required this.keyPrefix,
    required this.ink,
    required this.onPick,
    this.current,
  });
  static const presets = [60, 90, 120, 180];
  final String keyPrefix;
  final int? current;
  final Color ink;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final p in presets)
        Semantics(
          button: true,
          selected: current == p,
          label: 'Rest ${clock(p)}',
          excludeSemantics: true,
          onTap: () => onPick(p),
          child: Material(
            key: Key('$keyPrefix.$p'),
            color: current == p ? SupremeColors.ink900 : SupremeColors.bgStone,
            borderRadius: BorderRadius.circular(SupremeShapes.rPill),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onPick(p),
              child: Container(
                constraints: const BoxConstraints(minWidth: 52, minHeight: 48),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  clock(p),
                  style: _body(
                    15,
                    current == p ? SupremeColors.bgPaper : ink,
                    FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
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
    final fg = onHero ? SupremeColors.gymSoft : ink;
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
        color: onHero ? SupremeColors.ink900 : SupremeColors.bgStone,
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

/// The set strip across the screen (it was a column on the right edge, which
/// collided with the content). One tile per set; the current one wears the
/// workout type's colour (data), the rest are greyscale.
class _SetRail extends StatelessWidget {
  const _SetRail({
    required this.rail,
    required this.accent,
    this.onTap,
    this.label = 'Session log',
  });
  final String label;
  final List<SetTile> rail;
  final Color accent;

  /// F3: a tap on any tile opens the session log.
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final tiles = ExcludeSemantics(
      child: SizedBox(
        height: 48,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < rail.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: _tile(i + 1, rail[i])),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return tiles;
    return Semantics(
      button: true,
      label: label,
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

  Widget _tile(int number, SetTile t) {
    final (Color fill, Color border, Color text) = switch (t) {
      SetTile.done => (
        SupremeColors.bgStone,
        SupremeColors.bgStone,
        SupremeColors.ink900,
      ),
      SetTile.current => (accent, accent, Ledger.labelOn(accent)),
      SetTile.pending => (
        Colors.transparent,
        SupremeColors.ink600,
        SupremeColors.ink700,
      ),
      SetTile.skipped => (
        Colors.transparent,
        SupremeColors.line200,
        SupremeColors.ink600,
      ),
    };
    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: border, width: 1.5),
        borderRadius: BorderRadius.circular(SupremeShapes.rSm),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          t == SetTile.skipped ? '–' : '$number',
          style: _body(14, text, FontWeight.w800),
        ),
      ),
    );
  }
}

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

class _RestScreen extends StatelessWidget {
  const _RestScreen({
    required this.view,
    this.onRestDelta,
    this.onSkipRest,
    this.onReorder,
    this.onDoLater,
    this.onPickNext,
    this.onMoveItem,
    this.onChangeOrder,
    this.onUndo,
    this.finishBar,
    this.nextEdit,
    this.planner,
    this.stats,
    this.statsFull,
    this.statsOpen = false,
    this.onStatsOpen,
  });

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
  final void Function(int from, int to)? onReorder;
  final VoidCallback? onDoLater;
  final ValueChanged<String>? onPickNext;
  final void Function(String exerciseId, int delta)? onMoveItem;
  final VoidCallback? onChangeOrder;
  final VoidCallback? onUndo;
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
    colour: SupremeColors.ink900,
    ink: SupremeColors.gymSoft,
    fontSize: fontSize,
    height: height,
    radius: SupremeShapes.rPill,
    semanticLabel: choose && view.queue.isNotEmpty
        ? 'Skip rest and start ${view.queue.first.name} now'
        : null,
    onTap: onSkipRest,
  );

  /// The draining bar sits in the clock's descender space, so it adds no
  /// height: SKIP REST and the rows below stay where they were.
  Widget _drainUnder(Widget clockText) => Stack(
    // Barlow's figures sit low in their line: the bar hangs 3 dp under it.
    clipBehavior: Clip.none,
    children: [
      SizedBox(width: double.infinity, child: clockText),
      if (view.restTotalS case final total?)
        Positioned(
          left: 0,
          right: 0,
          bottom: -3,
          child: RestDrain(
            left: view.restLeftS!,
            total: total,
            ink: SupremeColors.ink900,
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final left = view.restLeftS!;
    final choose = view.atExerciseEnd && onPickNext != null;
    final next = view.blockTitle ?? setText(view.reps, view.loadG, view.unit);
    if (planner != null) return _plannerLayout(context, next);
    final side = ledgerSide(context);
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      bottomNavigationBar: finishBar,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(side, 16, side, 24),
          children: [
            _Hero(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'REST',
                          style: _cap(13, SupremeColors.ink600),
                        ),
                      ),
                      Text(
                        clock(view.elapsedS),
                        style: _clock(13, SupremeColors.ink600),
                      ),
                    ],
                  ),
                  _drainUnder(
                    Semantics(
                      liveRegion: true,
                      label: restAnnounce(left),
                      excludeSemantics: true,
                      child: RestKick(
                        total: view.restTotalS,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            clock(left),
                            style: _num(128, SupremeColors.ink900),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Buzz and a tone when it ends, even locked.',
                    style: LedgerType.caption(SupremeColors.ink600),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _Pill(
                        '\u221215',
                        SupremeColors.ink900,
                        onRestDelta == null ? null : () => onRestDelta!(-15),
                        onHero: true,
                      ),
                      const SizedBox(width: 8),
                      _Pill(
                        '+15',
                        SupremeColors.ink900,
                        onRestDelta == null ? null : () => onRestDelta!(15),
                        onHero: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _skip(choose: choose, fontSize: 28, height: 56),
                      ),
                    ],
                  ),
                  if (onRestDelta != null) ...[
                    const SizedBox(height: 10),
                    _PresetRow(
                      keyPrefix: 'rest.preset',
                      ink: SupremeColors.ink900,
                      onPick: (p) => onRestDelta!(p - left),
                    ),
                  ],
                  if (view.doneSets + view.leftSets > 0) ...[
                    const SizedBox(height: 12),
                    _RestSetsProgress(done: view.doneSets, left: view.leftSets),
                  ],
                ],
              ),
            ),
            ?stats,
            if (choose)
              // Zero extra taps: this card is the default, and it starts by
              // itself when the rest ends (SKIP REST starts it now).
              _WhatsNext(
                view: view,
                ink: SupremeColors.ink900,
                onRest: true,
                rows: false,
              )
            else
              LedgerCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NEXT · SET ${view.set} OF ${view.sets}',
                      style: _cap(13, SupremeColors.ink600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      view.exerciseName.toUpperCase(),
                      style: _num(36, SupremeColors.ink900),
                    ),
                    Text(
                      next.toUpperCase(),
                      style: _num(36, SupremeColors.ink600),
                    ),
                  ],
                ),
              ),
            if (view.plateLine != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: PlateLine(
                  text: view.plateLine!,
                  platesG: view.platesG,
                  textKey: const Key('rest.plates'),
                  style: _body(18, SupremeColors.ink900, FontWeight.w800),
                ),
              ),
            if (choose)
              _WhatsNext(
                view: view,
                ink: SupremeColors.ink900,
                onRest: true,
                card: false,
                onPick: onPickNext,
              ),
            // Below Skip rest, so editing the next set never pushes it off a
            // small screen (the UI e2e looks for it).
            if (nextEdit != null)
              LedgerCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('CHANGE THE NEXT SET', style: _cap(12)),
                    nextEdit!,
                  ],
                ),
              ),
            if (view.undoLabel != null && onUndo != null)
              Align(
                alignment: Alignment.centerLeft,
                child: _SetLinks(
                  ink: SupremeColors.ink600,
                  undoLabel: view.undoLabel,
                  onUndo: onUndo,
                ),
              ),
            if (view.queue.length > 1 &&
                (onChangeOrder != null || onDoLater != null)) ...[
              const SizedBox(height: 6),
              _OrderActions(
                view: view,
                ink: SupremeColors.ink900,
                onChangeOrder: onChangeOrder,
                onDoLater: choose ? null : onDoLater,
              ),
            ],
            if (view.queue.length > 1 && !choose) ...[
              const SizedBox(height: 18),
              Text(
                'ORDER · HOLD A ROW TO DRAG, OR USE ITS MENU',
                style: _cap(12),
              ),
              const SizedBox(height: 8),
              LedgerCard(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: PlanList(
                  items: view.queue,
                  markFirst: true,
                  lockFirst: view.timerBlock,
                  moveMenu: true,
                  dark: true,
                  onReorder: onReorder,
                  onMoveItem: onMoveItem,
                  ruleColour: SupremeColors.line200,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// F2 layout: a compact Rest Dock (clock, -15 / +15, SKIP REST) in the hero
  /// tile, the UP NEXT card (the next set, with its steppers behind "Change
  /// set", and the order actions), then the planner. No duplicate Start now
  /// (U11), no second set of steppers (U12), no inline order list.
  // NEXT/+ Queue live only here, on the rest screen: with nothing of the
  // current exercise logged, the engine puts NEXT in front of it, which is
  // right between exercises but not on the set screen (pinned in the
  // controller tests).
  Widget _plannerLayout(BuildContext context, String next) {
    final left = view.restLeftS!;
    final side = ledgerSide(context);
    // Short phone or big text: a smaller clock and name keep SKIP REST and the
    // first candidate on screen (80 sp at 1.3x reads as 104).
    final small =
        MediaQuery.sizeOf(context).height < 620 ||
        MediaQuery.textScalerOf(context).scale(10) > 11.5;
    final full = statsOpen ? statsFull : null;
    final canSwitch = statsFull != null && onStatsOpen != null;
    // One side of the rest screen; [full] null is the plan.
    Widget list(Widget? full, ValueChanged<bool>? onEditing) {
      final clockSize = full == null
          ? (small ? 72.0 : 96.0)
          : (small ? 64.0 : 80.0);
      return ListView(
        // Each side keeps its own scroll position.
        key: Key(full == null ? 'rest.planner' : 'rest.stats'),
        padding: EdgeInsets.fromLTRB(side, 12, side, 16),
        children: [
          _Hero(
            pad: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'REST · ${clock(view.elapsedS)}',
                            style: _clock(13, SupremeColors.ink600),
                          ),
                          _drainUnder(
                            Semantics(
                              liveRegion: true,
                              label: restAnnounce(left),
                              excludeSemantics: true,
                              child: RestKick(
                                total: view.restTotalS,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    clock(left),
                                    style: _num(
                                      clockSize,
                                      SupremeColors.ink900,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 5,
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _Pill(
                                '\u221215',
                                SupremeColors.ink900,
                                onRestDelta == null
                                    ? null
                                    : () => onRestDelta!(-15),
                                onHero: true,
                              ),
                              _Pill(
                                '+15',
                                SupremeColors.ink900,
                                onRestDelta == null
                                    ? null
                                    : () => onRestDelta!(15),
                                onHero: true,
                              ),
                            ],
                          ),
                          if (full == null && onRestDelta != null) ...[
                            const SizedBox(height: 8),
                            _PresetRow(
                              keyPrefix: 'rest.preset',
                              ink: SupremeColors.ink900,
                              onPick: (p) => onRestDelta!(p - left),
                            ),
                          ],
                          const SizedBox(height: 8),
                          _skip(choose: false, fontSize: 24, height: 52),
                        ],
                      ),
                    ),
                  ],
                ),
                if (full == null && view.doneSets + view.leftSets > 0) ...[
                  const SizedBox(height: 10),
                  _RestSetsProgress(done: view.doneSets, left: view.leftSets),
                ],
                if (full == null && view.justDone != null) ...[
                  const SizedBox(height: 8),
                  // The check is an Icon, not the character: the Ledger
                  // body font has no glyph for it (it drew a box).
                  Semantics(
                    label: 'Just done: ${view.justDone}',
                    excludeSemantics: true,
                    child: Text.rich(
                      TextSpan(
                        text: 'Just done: ${view.justDone} ',
                        children: const [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: SupremeColors.ink600,
                            ),
                          ),
                        ],
                      ),
                      key: const Key('rest.just_done'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _body(14, SupremeColors.ink600, FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?full,
          if (full == null) ?stats,
          if (full == null)
            _UpNextCard(
              onEditing: onEditing,
              view: view,
              next: next,
              inPlan: true,
              small: small,
              nextEdit: nextEdit,
              onChangeOrder: view.queue.length > 1 ? onChangeOrder : null,
              onDoLater: view.queue.length > 1 && !view.atExerciseEnd
                  ? onDoLater
                  : null,
            ),
          if (full == null) planner!,
          if (full == null && view.undoLabel != null && onUndo != null)
            Align(
              alignment: Alignment.centerLeft,
              child: _SetLinks(
                ink: SupremeColors.ink600,
                undoLabel: view.undoLabel,
                onUndo: onUndo,
              ),
            ),
        ],
      );
    }

    Widget screen(ValueChanged<bool>? onEditing) => Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      bottomNavigationBar: !canSwitch
          ? finishBar
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlanStats(stats: full != null, onChanged: onStatsOpen!),
                ?finishBar,
              ],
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
            color: stats == value ? SupremeColors.ink900 : null,
            borderRadius: BorderRadius.circular(SupremeShapes.rPill),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              heightFactor: 1,
              child: Text(
                label,
                style: _cap(
                  14,
                  stats == value ? SupremeColors.bgCard : SupremeColors.ink900,
                ),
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
      color: SupremeColors.bgStone,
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

/// Overall workout set progress on the rest hero tile ("6 OF 15 SETS DONE",
/// remaining count, and a slim progress bar).
class _RestSetsProgress extends StatelessWidget {
  const _RestSetsProgress({required this.done, required this.left});
  final int done;
  final int left;

  @override
  Widget build(BuildContext context) {
    final total = done + left;
    final frac = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final semantic = left > 0
        ? '$done of $total sets done, $left left'
        : '$done of $total sets done';
    return Semantics(
      container: true,
      label: semantic,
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
                    '$done OF $total SETS DONE',
                    style: _cap(13, SupremeColors.ink900),
                  ),
                ),
              ),
              if (left > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '$left left',
                  style: _body(13, SupremeColors.ink600, FontWeight.w700),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 6,
              width: double.infinity,
              color: SupremeColors.ink900.withValues(alpha: 0.18),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: frac,
                heightFactor: 1,
                child: const ColoredBox(color: SupremeColors.ink900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// UP NEXT (F2): the next set in one place. "Change set" opens its reps and
/// weight steppers in the card; Do later and Change order sit beside it.
class _UpNextCard extends StatefulWidget {
  const _UpNextCard({
    required this.view,
    required this.next,
    required this.small,
    this.inPlan = false,
    this.onEditing,
    this.nextEdit,
    this.onChangeOrder,
    this.onDoLater,
  });
  final LiveView view;
  final String next;

  /// Says "in your plan" after the prescription (the planner layout).
  final bool inPlan;
  final bool small;
  final Widget? nextEdit;
  final ValueChanged<bool>? onEditing;
  final VoidCallback? onChangeOrder;
  final VoidCallback? onDoLater;

  @override
  State<_UpNextCard> createState() => _UpNextCardState();
}

class _UpNextCardState extends State<_UpNextCard>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  // An open editor is not lost to a long scroll while the swipe is off for it.
  @override
  bool get wantKeepAlive => _open && widget.onEditing != null;

  Widget _btn(
    String label,
    VoidCallback? onTap, {
    required Key key,
    required String semantic,
    bool on = false,
  }) => Semantics(
    button: true,
    enabled: onTap != null,
    label: semantic,
    excludeSemantics: true,
    onTap: onTap,
    child: OutlinedButton(
      key: key,
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: on ? SupremeColors.bgPaper : SupremeColors.ink900,
        backgroundColor: on ? SupremeColors.ink900 : SupremeColors.bgStone,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SupremeShapes.rPill),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          style: _body(
            14,
            on ? SupremeColors.bgPaper : SupremeColors.ink900,
            FontWeight.w800,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final v = widget.view;
    const ink = SupremeColors.ink900;
    final edit = widget.nextEdit;
    final buttons = [
      if (edit != null)
        _btn(
          _open ? 'Done' : 'Change set',
          () {
            setState(() => _open = !_open);
            updateKeepAlive();
            widget.onEditing?.call(_open);
          },
          key: const Key('rest.change_set'),
          semantic: _open ? 'Close the set editor' : 'Change the next set',
          on: _open,
        ),
      if (widget.onDoLater != null)
        _btn(
          'Do later',
          widget.onDoLater,
          key: const Key('live.do_later'),
          semantic: 'Do this exercise later: move it after the next one',
        ),
      if (widget.onChangeOrder != null)
        _btn(
          'Order',
          widget.onChangeOrder,
          key: const Key('live.change_order'),
          semantic: 'Change order of the exercises still to do',
        ),
    ];
    return LedgerCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (v.type != null) ...[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: v.type!.colour,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  v.atExerciseEnd
                      ? 'NEXT · STARTS WHEN THE REST ENDS'
                      : 'NEXT · SET ${v.set} OF ${v.sets}',
                  style: _cap(12, SupremeColors.ink600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            v.exerciseName.toUpperCase(),
            key: const Key('rest.up_next_name'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _num(widget.small ? 26 : 32, ink),
          ),
          Text(
            widget.inPlan ? '${widget.next} · in your plan' : widget.next,
            key: const Key('rest.up_next_set'),
            style: _body(15, SupremeColors.ink600, FontWeight.w700),
          ),
          // Mid-exercise the card is the lift in progress: say what follows,
          // so a planner NEXT is visible as the one after it.
          if (!v.atExerciseEnd && v.queue.length > 1)
            Text(
              'Then: ${v.queue[1].name}',
              key: const Key('rest.then'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _body(13, SupremeColors.ink600, FontWeight.w600),
            ),
          if (v.plateLine != null)
            PlateLine(
              text: v.plateLine!,
              platesG: v.platesG,
              textKey: const Key('rest.plates'),
              style: _body(14, ink, FontWeight.w800),
            ),
          if (buttons.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < buttons.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(child: buttons[i]),
                ],
              ],
            ),
          ],
          if (_open && edit != null) edit,
        ],
      ),
    );
  }
}

class _AllDone extends StatelessWidget {
  const _AllDone({required this.view, this.onFinish, this.onUndo});
  final LiveView view;
  final VoidCallback? onFinish;
  final VoidCallback? onUndo;
  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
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
                    Text(clock(view.elapsedS), style: _clock(14)),
                    const Spacer(),
                    _Hero(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'EVERY SET LOGGED',
                            style: _num(56, SupremeColors.ink900),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Finish to save it and see what lit up.',
                            style: _body(
                              17,
                              SupremeColors.ink600,
                              FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _SummaryCard(view: view),
                        ],
                      ),
                    ),
                    BigButton(
                      label: 'FINISH',
                      colour: SupremeColors.ink900,
                      ink: SupremeColors.bgPaper,
                      height: 88,
                      fontSize: 56,
                      radius: SupremeShapes.rLg,
                      onTap: onFinish,
                    ),
                    if (view.undoLabel != null && onUndo != null)
                      _SetLinks(
                        ink: SupremeColors.ink600,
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
  Widget build(BuildContext context) {
    final n = view.doneSets;
    final kg = view.volumeKg.round();
    final parts = [
      '$n ${n == 1 ? 'set' : 'sets'}',
      if (kg > 0) '${_thousands(kg)} kg',
      clock(view.elapsedS),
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
            for (final p in parts)
              Text(p, style: _num(28, SupremeColors.ink900)),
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
bool _narrowHeader(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w < 360 || w / MediaQuery.textScalerOf(context).scale(1) < 300;
}
