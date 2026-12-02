import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../../screens/view_models.dart';
import '../lit_widgets.dart';

/// Today's rotation hero (F1): the next workout type in its flood colour,
/// the lifts the engine would pick, and one big START. Pure widget over
/// plain data; the flow in flows.dart owns the state.
class RotationHeroCard extends StatelessWidget {
  const RotationHeroCard({
    super.key,
    required this.type,
    required this.title,
    required this.dayLine,
    required this.muscleLine,
    required this.plan,
    required this.gymName,
    required this.alternatives,
    required this.onStart,
    required this.onAlternative,
    required this.onPickMuscles,
    this.onGymTap,
    this.onRotation,
    this.onStartingWeights,
  });

  final WorkoutType type;

  /// "Push".
  final String title;

  /// "ROTATION · DAY 1 OF 3".
  final String dayLine;

  /// "Chest · Front delts · Triceps".
  final String muscleLine;
  final SessionPlanView plan;
  final String gymName;

  /// Other rotation types: (id, label).
  final List<(String, String)> alternatives;
  final VoidCallback onStart;
  final void Function(String typeId) onAlternative;
  final VoidCallback onPickMuscles;
  final VoidCallback? onGymTap;
  final VoidCallback? onRotation;

  /// First run (no history, no starting weights): a pill under START, so a
  /// new user sets weights before the cold-start sets.
  final VoidCallback? onStartingWeights;

  @override
  Widget build(BuildContext context) {
    final bg = type.colour;
    final ink = type.onColour;
    final n = plan.items.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('today.hero'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(dayLine, style: LitType.cap(12, ink))),
                  GymChip(name: gymName, onTap: onGymTap),
                ],
              ),
              Text(
                '${title.toUpperCase()} DAY',
                style: LitType.display(64, ink),
              ),
              Text(
                '$muscleLine  ·  $n ${n == 1 ? 'lift' : 'lifts'} · '
                '${plan.minutes} min',
                style: LitType.body(15, ink, FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Container(
                key: const Key('today.hero.lifts'),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < plan.items.length; i++)
                      Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        decoration: BoxDecoration(
                          border: i == 0
                              ? null
                              : Border(
                                  top: BorderSide(
                                    color: Lit.ink.withValues(alpha: 0.15),
                                  ),
                                ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                plan.items[i].name,
                                style: LitType.body(
                                  15,
                                  Lit.ink,
                                  FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Text(
                                  prescription(plan.items[i]).toUpperCase(),
                                  style: LitType.display(18, Lit.ink),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (plan.uncovered.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'No kit here for ${plan.uncovered.join(', ')}.',
                  key: const Key('today.hero.uncovered'),
                  style: LitType.body(13, ink, FontWeight.w700),
                ),
              ],
              const SizedBox(height: 14),
              BigButton(
                key: const Key('today.hero.start'),
                label: 'START ${title.toUpperCase()}',
                colour: Lit.ink,
                ink: Colors.white,
                height: 80,
                fontSize: 44,
                radius: 24,
                onTap: onStart,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Lit.ink, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NOT FEELING ${title.toUpperCase()}?',
                style: LitType.cap(12, Lit.ink),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (id, label) in alternatives)
                    HeroPill(
                      key: Key('today.hero.alt.$id'),
                      label: 'Do $label instead',
                      onTap: () => onAlternative(id),
                    ),
                  HeroPill(
                    key: const Key('today.hero.pick'),
                    label: 'Pick muscles',
                    onTap: onPickMuscles,
                  ),
                  if (onStartingWeights != null)
                    HeroPill(
                      key: const Key('today.hero.starting_weights'),
                      label: 'Set starting weights',
                      onTap: onStartingWeights!,
                    ),
                  if (onRotation != null)
                    HeroPill(
                      key: const Key('today.hero.rotation'),
                      label: 'Rotation ›',
                      onTap: onRotation!,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Picking muscles is the exception. The rotation moves on '
                'when you finish.',
                style: LitType.body(13, Lit.inkSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// An outlined 48 dp pill button.
class HeroPill extends StatelessWidget {
  const HeroPill({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      customBorder: const StadiumBorder(),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          shape: StadiumBorder(side: BorderSide(color: Lit.ink, width: 1.5)),
        ),
        child: Text(label, style: LitType.body(14, Lit.ink, FontWeight.w800)),
      ),
    ),
  );
}
