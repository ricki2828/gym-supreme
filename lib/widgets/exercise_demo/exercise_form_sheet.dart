import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../../theme/supreme_theme.dart';
import '../ledger/ledger_widgets.dart';
import '../lit_widgets.dart' show BigButton;
import 'exercise_demo_lazy.dart';
import 'exercise_demo_painter.dart';
import 'exercise_demo_repository.dart';

/// Opens the 1-tap Ledger Form Sheet for an exercise.
///
/// Displays the lazy-loaded 60 fps 2D vector animation, live Primary (`#C41E83`)
/// & Secondary (`#C87600`) muscle chips, and the coaching cue from
/// `assets/exercises.json`.
Future<void> showExerciseFormSheet(
  BuildContext context, {
  required ExerciseDemoInfo info,
  ExerciseDemoRepository? repository,
  AssetBundle? assetBundle,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Ledger.bg,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (ctx) => ExerciseFormSheet(
    info: info,
    repository: repository,
    assetBundle: assetBundle,
    onClose: () => Navigator.of(ctx).pop(),
  ),
);

/// Pure Ledger Form Sheet surface hosting the 3D-solved -> 2D vector player,
/// dynamic muscle legend chips, and form cue.
class ExerciseFormSheet extends StatefulWidget {
  const ExerciseFormSheet({
    super.key,
    required this.info,
    required this.onClose,
    this.repository,
    this.assetBundle,
  });

  final ExerciseDemoInfo info;
  final VoidCallback onClose;
  final ExerciseDemoRepository? repository;
  final AssetBundle? assetBundle;

  @override
  State<ExerciseFormSheet> createState() => _ExerciseFormSheetState();
}

class _ExerciseFormSheetState extends State<ExerciseFormSheet> {
  bool _playing = true;
  bool _hasDemo = true;

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final side = ledgerSide(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final screenH = MediaQuery.sizeOf(context).height;
    final maxH = screenH > 0 ? screenH * 0.92 : double.infinity;

    return Material(
      color: Ledger.bg,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Ledger.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                key: const Key('form.sheet'),
                padding: EdgeInsets.fromLTRB(side, 14, side, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const LedgerKicker('FORM GUIDE'),
                              const SizedBox(height: 4),
                              Text(
                                info.name.toUpperCase(),
                                key: const Key('form.title'),
                                style: LedgerType.title(),
                                semanticsLabel: info.name,
                              ),
                            ],
                          ),
                        ),
                        if (!reducedMotion && _hasDemo) ...[
                          const SizedBox(width: 8),
                          Semantics(
                            button: true,
                            label: _playing ? 'Pause demo' : 'Play demo',
                            excludeSemantics: true,
                            onTap: () => setState(() => _playing = !_playing),
                            child: InkWell(
                              key: const Key('form.toggle_play'),
                              onTap: () => setState(() => _playing = !_playing),
                              borderRadius: BorderRadius.circular(
                                SupremeShapes.rPill,
                              ),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Ledger.card2,
                                  borderRadius: BorderRadius.circular(
                                    SupremeShapes.rPill,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: LaneIcon(
                                  _playing ? LaneIcons.pause : LaneIcons.play,
                                  size: 20,
                                  color: Ledger.text,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    LedgerCard(
                      key: const Key('form.stage'),
                      padding: const EdgeInsets.all(12),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final demoSize = math
                              .min(box.maxWidth, 280.0)
                              .clamp(140.0, 280.0);
                          return Center(
                            child: LazyExerciseDemoPlayer(
                              info: info,
                              size: demoSize,
                              playing: _playing,
                              onAvailable: (ok) {
                                if (_hasDemo != ok) {
                                  setState(() => _hasDemo = ok);
                                }
                              },
                              backgroundColor: ExerciseDemoPalette.canvas,
                              borderRadius: 14,
                              repository: widget.repository,
                              assetBundle: widget.assetBundle,
                            ),
                          );
                        },
                      ),
                    ),
                    if (info.primary.isNotEmpty ||
                        info.secondary.isNotEmpty) ...[
                      ExerciseMuscleChips(
                        key: const Key('form.muscles'),
                        info: info,
                      ),
                      const SizedBox(height: LedgerSpace.cardGap),
                    ],
                    if (info.cue.trim().isNotEmpty)
                      LedgerCard(
                        key: const Key('form.cue'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const LedgerKicker('COACHING CUE'),
                            const SizedBox(height: 6),
                            Text(info.cue, style: LedgerType.bodyL()),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                side,
                8,
                side,
                12 + MediaQuery.paddingOf(context).bottom,
              ),
              child: BigButton(
                key: const Key('form.close'),
                label: 'GOT IT',
                colour: Ledger.text,
                ink: Ledger.accentSoft,
                fontSize: 22,
                height: 56,
                radius: SupremeShapes.rPill,
                onTap: widget.onClose,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Primary (`#C41E83`) and Secondary (`#C87600`) Ledger muscle chips following
/// `DESIGN.md` (`card2` fill, `text` ink, 10px colour dot).
class ExerciseMuscleChips extends StatelessWidget {
  const ExerciseMuscleChips({super.key, required this.info});

  final ExerciseDemoInfo info;

  @override
  Widget build(BuildContext context) {
    final items = <(String, Color, String)>[
      for (final slug in info.primary)
        (info.muscleLabel(slug), ExerciseDemoPalette.primary, 'Primary'),
      for (final slug in info.secondary)
        (info.muscleLabel(slug), ExerciseDemoPalette.secondary, 'Secondary'),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (label, dotColor, role) in items)
          Semantics(
            label: '$role muscle: $label',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Ledger.card2,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  // One wrapping text, so a long muscle name at a large text
                  // size breaks onto a second line instead of overflowing.
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        text: label,
                        style: LedgerType.caption(Ledger.text),
                        children: [
                          TextSpan(
                            text: ' · $role',
                            style: LedgerType.caption(Ledger.text3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
