import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// How recently a muscle was trained, for the attention map (stats tidy,
/// Ricki 17-Dec, card b_dd409e3762a9). Days are the engine's
/// `MuscleStatus.daysSince`: whole local days, 0 = today, null = never. The
/// engine's rule decides "trained" (a workout's done sets weigh at least 2.0
/// for the muscle, primary 1, secondary 0.5), the same rule readiness and
/// resting use.
enum RecencyBand {
  /// 0-3 days: the engine's existing "lit" window (plan 18).
  recent,

  /// 4-7 days.
  week,

  /// 8-30 days.
  month,

  /// Over 30 days, or never.
  neglected,
}

/// The band for [days] (null = never trained).
RecencyBand recencyBand(int? days) {
  if (days == null || days > 30) return RecencyBand.neglected;
  if (days <= 3) return RecencyBand.recent;
  if (days <= 7) return RecencyBand.week;
  return RecencyBand.month;
}

/// The fatigue scale: darkest = trained lately (wine, amber, gold).
/// Kept at least 60 RGB units (but for [week], see there) from every workout-type colour, the resting
/// hatch ground, PB cyan, the unlit well and the error red, so no fill reads
/// as "a pull day", "resting" or a warning. A different consumer of
/// `BodyMap.fills`, not a new meaning for the map: recency maps pass no
/// `resting` and no `noKit`, so the hatch and the dashed outline keep their
/// meanings on the picker and summary maps. Neglected has no fill (the map's
/// unlit well).
abstract final class RecencyColours {
  static const Color recent = Color(0xFF8A1538);

  /// 3.47:1 on white. Ricki's choice (29-Dec, card b_330fef06b5fa) over a
  /// darker amber, knowing it is close to the Core orange: 49 units from it,
  /// and 45 from [month], which has its edge.
  static const Color week = Color(0xFFC87600);

  /// Lighter than 3:1 on white by itself, so it is always drawn with
  /// [monthEdge] (4.28:1) round it.
  static const Color month = Color(0xFFD4A100);
  static const Color monthEdge = Color(0xFF9C7400);

  /// The outline a fill needs to reach 3:1 (null = none).
  static Color? edgeOf(Color? fill) => fill == month ? monthEdge : null;

  /// Null for [RecencyBand.neglected]: drawn unlit.
  static Color? of(RecencyBand b) => switch (b) {
    RecencyBand.recent => recent,
    RecencyBand.week => week,
    RecencyBand.month => month,
    RecencyBand.neglected => null,
  };
}

/// Muscle id to fill for a recency map; neglected muscles are left out so
/// they draw unlit.
Map<String, Color> recencyFills(Map<String, int?> daysByMuscle) => {
  for (final e in daysByMuscle.entries)
    e.key: ?RecencyColours.of(recencyBand(e.value)),
};

/// The muscle that has waited longest: never trained first (first in
/// [daysByMuscle]'s order), then the most days. Null when nothing has been
/// trained at all (a new lifter: no line to show) or the map is empty.
///
/// Callers pass major muscles only, without the ones this gym has no kit
/// for (`MuscleStatus.uncoveredAtGym`): otherwise a small or no-kit muscle
/// sits at "never" for good and the line never changes.
(String id, int? days)? longestWithout(Map<String, int?> daysByMuscle) {
  if (daysByMuscle.values.every((d) => d == null)) return null;
  (String, int?)? best;
  for (final e in daysByMuscle.entries) {
    final d = e.value;
    if (d == null) return (e.key, null);
    if (best == null || d > best.$2!) best = (e.key, d);
  }
  return best;
}

/// The colour word for each band, for screen readers and the key.
String recencyColourName(RecencyBand b) => switch (b) {
  RecencyBand.recent => 'dark red',
  RecencyBand.week => 'dark amber',
  RecencyBand.month => 'gold',
  RecencyBand.neglected => 'unfilled',
};

/// What a recency map shows, in words, for its screen-reader label: the
/// muscles in each band ("Trained 0-3 days ago: chest, triceps. ..."). The
/// map itself is one node, so this is how the colours are read out.
String recencySemantics(
  Map<String, int?> daysByMuscle,
  Map<String, String> names,
) {
  final out = <String>[];
  for (final b in RecencyBand.values) {
    final ms = [
      for (final e in daysByMuscle.entries)
        if (recencyBand(e.value) == b) (names[e.key] ?? e.key).toLowerCase(),
    ];
    if (ms.isEmpty) continue;
    final when = b == RecencyBand.neglected
        ? 'Over 30 days or never'
        : 'Trained ${recencyLabel(b)} ago';
    out.add('$when: ${ms.join(', ')}.');
  }
  return out.join(' ');
}

/// The words for each band. [compact] for Home's small map.
String recencyLabel(RecencyBand b, {bool compact = false}) => switch (b) {
  RecencyBand.recent => compact ? '0-3 d' : '0-3 days',
  RecencyBand.week => compact ? '4-7 d' : '4-7 days',
  RecencyBand.month => compact ? '8-30 d' : '8-30 days',
  RecencyBand.neglected => compact ? 'older' : 'Over 30 days or never',
};

/// The key under a recency map: one swatch per band, words beside each, so
/// the colour is never the only signal.
class RecencyLegend extends StatelessWidget {
  const RecencyLegend({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    // Built from the bands, so it cannot drift from the swatches.
    label:
        'Colour key: ${[for (final b in RecencyBand.values) '${recencyColourName(b)} ${recencyLabel(b).toLowerCase()}'].join(', ')}.',
    excludeSemantics: true,
    child: Wrap(
      spacing: compact ? 10 : 16,
      runSpacing: 8,
      children: [
        for (final b in RecencyBand.values)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Swatch(RecencyColours.of(b)),
              const SizedBox(width: 6),
              Text(
                recencyLabel(b, compact: compact),
                style: LedgerType.caption(Ledger.text2),
              ),
            ],
          ),
      ],
    ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.colour);

  /// Null = unlit: the map's card2 well with a text3 ring.
  final Color? colour;

  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(
      color: colour ?? Ledger.card2,
      borderRadius: BorderRadius.circular(6),
      border: switch (RecencyColours.edgeOf(colour)) {
        _ when colour == null => Border.all(color: Ledger.text3, width: 1.3),
        final edge? => Border.all(color: edge, width: 1.3),
        null => null,
      },
    ),
  );
}
