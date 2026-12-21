import 'package:flutter/material.dart';

import '../screens/view_models.dart';
import 'supreme_theme.dart';

import 'package:supreme_ui/supreme_ui.dart' show Ledger;

/// A session type's accent: its data colour, so heroes, the picker and the
/// chips agree. A mixed session is ink.
Color supremeAccent(WorkoutType? type) => type?.colour ?? Ledger.text;

/// The flat bordered card.
BoxDecoration supremeCard({
  double radius = SupremeShapes.rMd,
  Color color = Ledger.card,
}) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: Ledger.divider),
);

/// The one hero of a screen: a soft tint of the accent, a faint accent edge.
class SupremeHeroCard extends StatelessWidget {
  const SupremeHeroCard({
    super.key,
    required this.child,
    this.accent = Ledger.accent,
    this.padding = const EdgeInsets.all(SupremeShapes.heroPad),
    this.margin = const EdgeInsets.only(bottom: SupremeShapes.cardGap),
  });
  final Widget child;
  final Color accent;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: margin,
    padding: padding,
    decoration: BoxDecoration(
      color: Ledger.wash(accent),
      borderRadius: BorderRadius.circular(SupremeShapes.rLg),
      border: Border.all(color: accent.withValues(alpha: 0.18)),
    ),
    child: child,
  );
}

/// The 3D art spots, for empty and cold states only. Decorative.
enum SupremeArt {
  gymMascot('assets/art/gym_mascot_flex.webp');

  const SupremeArt(this.asset);
  final String asset;
}

class SupremeSpotArt extends StatelessWidget {
  const SupremeSpotArt(this.art, {super.key, this.size = 96});
  final SupremeArt art;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    art.asset,
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}
