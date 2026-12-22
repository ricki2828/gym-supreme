import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../app/session_strain.dart';
import 'lit_widgets.dart';

/// How a screen reader says the value: "11.4", or "about 11.4" when under 95%
/// of the window had band heart rate.
String strainSpoken(SessionStrain s) =>
    '${s.approximate ? 'about ' : ''}${s.strain.toStringAsFixed(1)}';

/// Health Supreme's band-scored session strain: `11.4`, or `~11.4` when the
/// band covered under 95% of the window, with the label "strain". Callers
/// draw it only when there is a value.
class StrainChip extends StatelessWidget {
  const StrainChip({super.key, required this.strain, this.onTap});
  final SessionStrain strain;

  /// Opens the session in Health Supreme. Null: a plain label.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const VoidCallback? open = null;
    final chip = _chip();
    return Semantics(
      label: open == null
          ? 'Strain ${strainSpoken(strain)}'
          : 'Strain ${strainSpoken(strain)}. Opens Health Supreme',
      button: open != null,
      onTap: open,
      container: open != null,
      excludeSemantics: true,
      child: open == null
          ? chip
          : InkWell(
              onTap: open,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: Center(widthFactor: 1, heightFactor: 1, child: chip),
              ),
            ),
    );
  }

  Widget _chip() => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: Ledger.divider),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(strain.label, style: LitType.display(22)),
          const SizedBox(width: 4),
          Text('strain', style: LitType.body(12, Lit.inkSecondary)),
        ],
      ),
    ),
  );
}

/// Shown on the workout detail only: no value yet, Health Supreme is
/// installed, and the workout is under a day old.
class StrainWaitingNote extends StatelessWidget {
  const StrainWaitingNote({super.key});

  @override
  Widget build(BuildContext context) =>
      Text('waiting for band', style: LitType.body(13, Lit.inkSecondary));
}
