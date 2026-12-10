import 'package:flutter/material.dart';

import 'supreme_theme.dart';

/// The one hero of a screen: a soft tint of the accent, a faint accent edge.
class SupremeHeroCard extends StatelessWidget {
  const SupremeHeroCard({
    super.key,
    required this.child,
    this.accent = SupremeColors.gym,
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
      color: SupremeColors.wash(accent),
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
