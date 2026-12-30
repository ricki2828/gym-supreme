import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart';

import '../screens/post_workout_screen.dart' show PbView;
import '../screens/view_models.dart';
import '../theme/kit_look.dart';
import 'after_reveal.dart';

/// The session's best as the kit's one big moment: the old figure clicks over
/// to the new one. It plays once, when it is on screen; after a tap, with
/// reduce motion, from History and on the way back up the list it is just the
/// settled card, with no haptic.
class PbMoment extends StatelessWidget {
  const PbMoment({super.key, required this.pb, this.delay = Duration.zero});
  final PbView pb;
  final Duration delay;

  /// The best to show this way, or null: only one that beat an old figure (a
  /// first time has nothing to click over from).
  static PbView? of(List<PbView> pbs) =>
      pbs.where((pb) => _figures(pb) != null).firstOrNull;

  /// What changed: before, after, and the words that follow it.
  static (String, String, List<String>)? _figures(PbView pb) {
    final wasReps = pb.wasReps;
    if (wasReps == null) return null;
    final loaded = pb.unit == LoadUnit.kg || pb.unit == LoadUnit.kgEach;
    final from = pb.wasLoadG, to = pb.loadG;
    if (loaded) {
      if (from == null || to == null) return null;
      final unit = pb.unit == LoadUnit.kgEach ? 'KG EACH' : 'KG';
      if (from != to) return (kg(from), kg(to), [unit, '×', '${pb.reps}']);
      if (wasReps == pb.reps) return null;
      return ('$wasReps', '${pb.reps}', ['×', kg(to), unit]);
    }
    if (wasReps == pb.reps) return null;
    return pb.unit == LoadUnit.timed
        ? (clock(wasReps), clock(pb.reps), const [])
        : ('$wasReps', '${pb.reps}', const ['REPS']);
  }

  @override
  Widget build(BuildContext context) {
    final (previous, value, rest) = _figures(pb)!;
    final now = setText(pb.reps, pb.loadG, pb.unit);
    final was = 'Before: ${setText(pb.wasReps, pb.wasLoadG, pb.unit)}';
    return Reveal(
      id: 'moment',
      delay: delay,
      // A little longer than the kit's own clock, which runs inside it.
      duration: const Duration(milliseconds: 1700),
      seen: 160,
      builder: (context, t) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: t >= 1 || MediaQuery.disableAnimationsOf(context),
        ),
        // Until it is seen the kit's clock waits at its first frame.
        child: TickerMode(
          enabled: t > 0,
          child: BestMoment(
            compact: true,
            title: 'NEW BEST',
            subject: pb.exercise.toUpperCase(),
            previous: previous,
            value: value,
            rest: rest,
            was: was,
            haptic: t < 1 ? SupremeHaptic.boundary : null,
            look: gymKitLook,
            semanticLabel: 'New best. ${pb.exercise}. $now. $was',
          ),
        ),
      ),
    );
  }
}
