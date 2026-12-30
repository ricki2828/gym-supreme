import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../app/session_strain.dart' show SessionStrain;
import '../widgets/strain_chip.dart';
import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';
import '../widgets/after_reveal.dart';
import '../widgets/body_map.dart';
import '../widgets/lit_widgets.dart';
import '../widgets/pb_moment.dart';
import 'view_models.dart';

class PbView {
  const PbView({
    required this.exercise,
    required this.loadG,
    required this.reps,
    required this.unit,
    this.wasLoadG,
    this.wasReps,
  });
  final String exercise;
  final int? loadG;
  final int reps;
  final LoadUnit unit;
  final int? wasLoadG;
  final int? wasReps;
}

/// Engine WorkoutSummary, shaped for the screen.
class PostWorkoutView {
  const PostWorkoutView({
    required this.type,
    required this.gymName,
    required this.durationS,
    required this.volumeKg,
    required this.setCount,
    required this.musclesLit,
    required this.setsPerGroup,
    required this.weeklyStreak,
    this.volumeDeltaPct,
    this.pbs = const [],
    this.weekTypes = const {},
    this.strain,
  });
  final WorkoutType? type;
  final String gymName;
  final int durationS;
  final double volumeKg;

  /// Against the last session of the same type; null when there is none.
  final double? volumeDeltaPct;
  final int setCount;

  /// Muscle ids worked hard enough to light.
  final List<String> musclesLit;

  /// "chest" → 10 sets, by picker group label, largest first.
  final List<(String, int)> setsPerGroup;

  /// Weeks in a row with 2+ sessions (plan 18).
  final int weeklyStreak;
  final List<PbView> pbs;

  /// Types trained this week (Monday start), for the five-chip row.
  final Set<WorkoutType> weekTypes;

  /// Band-scored strain from Health Supreme; null hides it.
  final SessionStrain? strain;
}

/// The order the lit muscles ignite: the muscles of the group with the most
/// sets first ([PostWorkoutView.setsPerGroup] is already largest first), the
/// rest in [PostWorkoutView.musclesLit] order. Every lit muscle appears once.
List<String> ignitionOrderOf(PostWorkoutView view) {
  final lit = view.musclesLit.toSet();
  final out = <String>[];
  for (final (label, _) in view.setsPerGroup) {
    for (final g in MuscleGroup.picker) {
      if (g.label != label) continue;
      for (final m in g.muscleIds) {
        if (lit.contains(m) && !out.contains(m)) out.add(m);
      }
    }
  }
  for (final m in view.musclesLit) {
    if (!out.contains(m)) out.add(m);
  }
  return out;
}

/// Post-workout (plan item 6; b-post.png): volume, muscles lit, PBs, streak.
class PostWorkoutScreen extends StatelessWidget {
  const PostWorkoutScreen({
    super.key,
    this.onOpenStrain,
    required this.view,
    this.onDone,
    this.onShare,
    this.totalExtra,
  });

  /// A tap on the strain chip.
  final VoidCallback? onOpenStrain;
  final PostWorkoutView view;
  final VoidCallback? onDone;

  /// Hidden when null (cut 1 ships export, not a share card).
  final VoidCallback? onShare;

  /// Cut-2 slot under the stats (ghost session-total line, t61).
  final Widget? totalExtra;

  @override
  Widget build(BuildContext context) {
    final type = view.type;
    final colour = supremeAccent(type);
    final title = '${type?.label ?? 'Session'}, done'.toUpperCase();
    final lit = view.musclesLit.length;
    final moment = PbMoment.of(view.pbs);
    final delta = view.volumeDeltaPct;
    final volumeNote = delta == null
        ? 'volume'
        : delta.round() == 0
        ? 'volume, same as last time'
        : 'volume, ${delta > 0 ? 'up' : 'down'} ${delta.abs().round()}%';

    return Scaffold(
      backgroundColor: Ledger.bg,
      body: AfterReveal(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: _FadeOut(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      20,
                      16,
                      _FadeOut.height,
                    ),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(title, style: LitType.display(44)),
                          ),
                          if (view.weeklyStreak > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Ledger.card2,
                                borderRadius: BorderRadius.circular(
                                  SupremeShapes.rPill,
                                ),
                              ),
                              child: Text(
                                '${view.weeklyStreak} WK STREAK',
                                style: LitType.body(
                                  14,
                                  Lit.ink,
                                  FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _LitCard(
                        colour: colour,
                        caption:
                            '${view.gymName.toUpperCase()} · ${clock(view.durationS)}',
                        musclesLit: view.musclesLit,
                        ignitionOrder: ignitionOrderOf(view),
                        // Gives up what the best's card takes, so the numbers
                        // under it stay clear of DONE.
                        mapWidth: moment == null ? 260 : 216,
                        // Under 2 weighted sets a muscle is not lit (as on the
                        // Body tab): say so instead of "0 MUSCLES LIT".
                        headline: lit == 0
                            ? 'LIGHT SESSION'
                            : lit == 1
                            ? '1 MUSCLE LIT'
                            : '$lit MUSCLES LIT',
                      ),
                      for (final (i, pb) in view.pbs.indexed) ...[
                        const SizedBox(height: 8),
                        StackIn(
                          id: 'pb$i',
                          delay: Duration(milliseconds: 400 + 60 * i),
                          // One moment for the session: the first best that
                          // beat an old one, else a ring on the first.
                          child: identical(pb, moment)
                              ? PbMoment(
                                  pb: pb,
                                  delay: const Duration(milliseconds: 620),
                                )
                              : i == 0 && moment == null
                              ? BestRing(
                                  delay: const Duration(milliseconds: 620),
                                  child: _PbCard(pb: pb, index: i),
                                )
                              : _PbCard(pb: pb, index: i),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 28,
                        runSpacing: 12,
                        children: [
                          StackIn(
                            id: 'volume',
                            child: _Stat(
                              value: '${thousands(view.volumeKg.round())} KG',
                              count: view.volumeKg.round(),
                              label: volumeNote,
                            ),
                          ),
                          StackIn(
                            id: 'sets',
                            delay: const Duration(milliseconds: 60),
                            child: _Stat(
                              value: '${view.setCount}',
                              label: 'sets',
                            ),
                          ),
                          if (view.strain != null)
                            StackIn(
                              id: 'strain',
                              delay: const Duration(milliseconds: 90),
                              child: StrainChip(
                                strain: view.strain!,
                                onTap: onOpenStrain,
                              ),
                            ),
                          if (view.setsPerGroup.isNotEmpty)
                            StackIn(
                              id: 'groups',
                              delay: const Duration(milliseconds: 120),
                              child: _Stat(
                                value: view.setsPerGroup
                                    .take(3)
                                    .map((g) => '${g.$2}')
                                    .join(' · '),
                                label:
                                    'sets: ${view.setsPerGroup.take(3).map((g) => g.$1.toLowerCase()).join(', ')}',
                              ),
                            ),
                        ],
                      ),
                      ?totalExtra,
                      const SizedBox(height: 12),
                      Text(
                        _weekLine(),
                        style: LitType.body(
                          15,
                          Lit.inkSecondary,
                          FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final t in WorkoutType.values) ...[
                            if (t != WorkoutType.values.first)
                              const SizedBox(width: 8),
                            Expanded(
                              child: StackIn(
                                id: t,
                                delay: Duration(milliseconds: 60 * t.index),
                                child: _TypeChip(
                                  type: t,
                                  on: view.weekTypes.contains(t),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  children: [
                    if (onShare != null) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onShare,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Ledger.text,
                            minimumSize: const Size.fromHeight(
                              SupremeShapes.cta,
                            ),
                            side: const BorderSide(
                              color: Ledger.divider,
                              width: 1.5,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            'Share',
                            style: LitType.body(17, Lit.ink, FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: BigButton(
                        label: 'DONE',
                        colour: Ledger.text,
                        ink: Ledger.card,
                        height: SupremeShapes.cta,
                        fontSize: 36,
                        radius: SupremeShapes.rPill,
                        onTap: onDone,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _weekLine() {
    final n = view.weekTypes.length;
    final left = [
      for (final t in WorkoutType.values)
        if (!view.weekTypes.contains(t)) t.label,
    ];
    if (left.isEmpty) return 'This week: all 5 lit.';
    final rest = left.length == 1
        ? '${left.first} is left.'
        : '${left.join(', ')} are left.';
    return 'This week: $n of 5 lit. $rest';
  }
}

/// The end of the scrolling part fades into the page, so a line cut there does
/// not show as a sliver above DONE.
class _FadeOut extends StatelessWidget {
  const _FadeOut({required this.child});
  final Widget child;

  /// The list's own bottom padding too: at its end nothing is faded.
  static const double height = 24;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: height,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.6],
                colors: [Ledger.bg.withValues(alpha: 0), Ledger.bg],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// The hero: the muscles just worked, lit in the session's accent.
class _LitCard extends StatelessWidget {
  const _LitCard({
    required this.colour,
    required this.caption,
    required this.musclesLit,
    required this.headline,
    this.ignitionOrder,
    this.mapWidth = 260,
  });

  /// Lit muscles, hardest-worked group first; null keeps [musclesLit] order.
  final List<String>? ignitionOrder;
  final Color colour;
  final String caption;
  final List<String> musclesLit;
  final String headline;
  final double mapWidth;

  @override
  Widget build(BuildContext context) {
    final unlit = colour.withValues(alpha: 0.18);
    return Semantics(
      label: '$headline. ${musclesLit.join(', ')}',
      excludeSemantics: true,
      child: SupremeHeroCard(
        accent: colour,
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(caption, style: LitType.cap(14, Ledger.text3)),
            const SizedBox(height: 8),
            Center(
              child: BodyIgnition(
                order: ignitionOrder ?? musclesLit,
                builder: (order, t) => BodyMap(
                  fills: {for (final m in musclesLit) m: colour},
                  unlit: unlit,
                  outline: Colors.transparent,
                  width: mapWidth,
                  igniteOrder: order,
                  igniteT: t,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(headline, style: LitType.display(56)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PbCard extends StatelessWidget {
  const _PbCard({required this.pb, required this.index});
  final PbView pb;
  final int index;

  /// The set text; a heavier load than the old best climbs up to it.
  Widget _pbText(String big) {
    final style = LitType.display(60, Ledger.text);
    final from = pb.wasLoadG, to = pb.loadG;
    final climbs =
        from != null &&
        to != null &&
        from < to &&
        pb.wasReps != null &&
        (pb.unit == LoadUnit.kg || pb.unit == LoadUnit.kgEach);
    if (!climbs) return Text(big, style: style);
    return PbCountUp(
      index: index,
      reps: pb.reps,
      fromG: from,
      toG: to,
      unit: pb.unit,
      style: style,
    );
  }

  @override
  Widget build(BuildContext context) {
    // The one set notation (U40): "10 × 24 kg each hand", "0:45", "15 reps".
    final big = setText(pb.reps, pb.loadG, pb.unit);
    final was = pb.wasReps == null
        ? 'first time'
        : 'was ${setText(pb.wasReps, pb.wasLoadG, pb.unit)}';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        color: Ledger.glintLime,
        borderRadius: BorderRadius.circular(SupremeShapes.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'PB · ${pb.exercise.toUpperCase()}',
                  style: LitType.cap(14, Ledger.text),
                ),
              ),
              const SizedBox(width: 8),
              NewPbBadge(index: index),
            ],
          ),
          const SizedBox(height: 4),
          // Full width: the set text is long ("10 × 24 kg each hand"), so the
          // "was" line sits under it instead of squeezing it.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: _pbText(big),
          ),
          const SizedBox(height: 2),
          Text(was, style: LitType.body(16, Ledger.text, FontWeight.w700)),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.count});
  final String value;
  final String label;

  /// Set on the total weight: [value] counts up to it.
  final int? count;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 200),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (count == null)
          Text(value, style: LitType.display(48))
        else
          CountUp(value: count!, suffix: ' KG', style: LitType.display(48)),
        const SizedBox(height: 2),
        Text(label, style: LitType.body(15, Lit.inkSecondary)),
      ],
    ),
  );
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.type, required this.on});
  final WorkoutType type;
  final bool on;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '${type.label}, ${on ? 'trained this week' : 'not yet this week'}',
    excludeSemantics: true,
    child: Container(
      height: 48,
      alignment: Alignment.center,
      decoration: on
          ? BoxDecoration(
              color: type.colour,
              borderRadius: BorderRadius.circular(SupremeShapes.rSm),
            )
          : null,
      foregroundDecoration: on
          ? null
          : _DashedBox(radius: SupremeShapes.rSm, colour: Ledger.text3),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          type.label,
          style: LitType.body(
            15,
            on ? type.onColour : Lit.inkQuiet,
            FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

class _DashedBox extends Decoration {
  const _DashedBox({required this.radius, required this.colour});
  final double radius;
  final Color colour;
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _DashedPainter(radius, colour);
}

class _DashedPainter extends BoxPainter {
  _DashedPainter(this.radius, this.colour);
  final double radius;
  final Color colour;
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration cfg) {
    final rect = (offset & cfg.size!).deflate(1);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final paint = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }
}
