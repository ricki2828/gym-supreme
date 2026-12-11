import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';
import '../widgets/lit_widgets.dart';
import 'view_models.dart';
import 'weight_list_screen.dart';

/// Kit ids by section, in display order (b-gym.png). Bodyweight is implied
/// at every gym and never listed. Unknown ids from the catalog fall into
/// "Other" so a new taxonomy id still shows up.
const Map<String, List<String>> kitSections = {
  'Free weights': [
    'dumbbells',
    'adjustable-bench',
    'flat-bench',
    'kettlebells',
    'barbell',
    'squat-rack',
    'plates',
    'ez-bar',
    'trap-bar',
  ],
  'Machines': [
    'cable-stack',
    'overhead-cable-bench',
    'lat-pulldown',
    'seated-row',
    'leg-extension',
    'leg-curl',
    'leg-press',
    'chest-press',
    'shoulder-press',
    'smith',
    'pull-up-bar',
    'dip-station',
  ],
  'Engine': [
    'treadmill',
    'bike',
    'air-bike',
    'rower',
    'ski-machine',
    'sled',
    'wall-ball',
    'box',
  ],
  'Other': ['bands'],
};

class KitItem {
  const KitItem(this.id, this.name);
  final String id;
  final String name;
}

class PresetView {
  const PresetView(this.id, this.name);
  final String id;
  final String name;
}

/// "Where are you training?": first run and gym setup (plan item 1).
/// A preset only pre-ticks; he fixes what differs.
class GymSetupScreen extends StatelessWidget {
  const GymSetupScreen({
    super.key,
    required this.gyms,
    required this.currentGymId,
    required this.kit,
    required this.equipment,
    required this.presets,
    this.weights = const [],
    this.plateRows = const [],
    this.onEditPlates,
    this.firstRun = false,
    this.onPickGym,
    this.onAddGym,
    this.onPreset,
    this.onToggle,
    this.onEditWeights,
    this.onStartingWeights,
    this.onRename,
    this.onDelete,
    this.onSave,
  });

  final List<GymView> gyms;
  final String currentGymId;

  /// Ticked equipment ids for the current gym (the working copy).
  final Set<String> kit;

  /// Every equipment item from the catalog except bodyweight.
  final List<KitItem> equipment;
  final List<PresetView> presets;

  /// The ticked loaded items (dumbbells, cable and stack machines) and the
  /// weights each really has (P1-2).
  final List<WeightRow> weights;

  /// Bars and plates (0.3 P1, Features.plateMath): empty hides the section.
  final List<PlateRow> plateRows;

  /// Opens the bar weight or the plate pairs editor for a kit id.
  final ValueChanged<String>? onEditPlates;
  final bool firstRun;

  final ValueChanged<String>? onPickGym;
  final VoidCallback? onAddGym;
  final ValueChanged<String>? onPreset;
  final ValueChanged<String>? onToggle;

  /// Opens the weight list editor for a kit id.
  final ValueChanged<String>? onEditWeights;

  /// Opens the starting weights (0.3 S1). Null hides the entry (first run:
  /// the gym is not saved yet).
  final VoidCallback? onStartingWeights;

  /// Rename the current gym. Null hides it.
  final VoidCallback? onRename;

  /// Delete the current gym (its workouts stay in history). Null hides it:
  /// first run, an unsaved gym, or the only gym there is.
  final VoidCallback? onDelete;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final byId = {for (final e in equipment) e.id: e};
    final listed = {for (final ids in kitSections.values) ...ids};
    final sections = <String, List<KitItem>>{
      for (final s in kitSections.entries)
        s.key: [for (final id in s.value) ?byId[id]],
    };
    final others = [
      for (final e in equipment)
        if (!listed.contains(e.id) && e.id != 'bodyweight') e,
    ];
    sections['Other'] = [...?sections['Other'], ...others];
    final count = kit.where((k) => k != 'bodyweight').length;

    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                children: [
                  Text(
                    'WHERE ARE YOU TRAINING?',
                    style: LitType.display(56),
                    semanticsLabel: 'Where are you training?',
                  ),
                  if (firstRun) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Tick the kit your gym has. Sessions only use what is lit. '
                      'You can change it any time in Gyms.',
                      style: LitType.body(15, Lit.inkSecondary),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _GymCards(
                    gyms: gyms,
                    currentGymId: currentGymId,
                    kitCount: count,
                    onPick: onPickGym,
                    onAdd: onAddGym,
                  ),
                  if (onRename != null || onDelete != null)
                    Wrap(
                      children: [
                        if (onRename != null)
                          TextButton.icon(
                            key: const Key('gym.rename'),
                            onPressed: onRename,
                            icon: const Icon(Icons.edit, size: 18),
                            label: const Text('Rename'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                          ),
                        if (onDelete != null)
                          TextButton.icon(
                            key: const Key('gym.delete'),
                            onPressed: onDelete,
                            icon: const Icon(Icons.delete_outline, size: 18),
                            label: const Text('Delete gym'),
                            style: TextButton.styleFrom(
                              foregroundColor: Ledger.error,
                              minimumSize: const Size(48, 48),
                            ),
                          ),
                      ],
                    ),
                  if (presets.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _PresetBanner(presets: presets, onPreset: onPreset),
                  ],
                  for (final s in sections.entries)
                    if (s.value.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text(s.key.toUpperCase(), style: LitType.display(30)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final item in s.value)
                            _KitPill(
                              key: Key('kit.${item.id}'),
                              label: item.name,
                              on: kit.contains(item.id),
                              onTap: onToggle == null
                                  ? null
                                  : () => onToggle!(item.id),
                            ),
                        ],
                      ),
                    ],
                  if (weights.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text('WEIGHTS', style: LitType.display(30)),
                    const SizedBox(height: 4),
                    Text(
                      'What each one really has. +/- and progression only '
                      'use these.',
                      style: LitType.body(14, Lit.inkSecondary),
                    ),
                    const SizedBox(height: 6),
                    _TileCard(
                      children: [
                        for (final (i, w) in weights.indexed)
                          _WeightTile(
                            first: i == 0,
                            name: w.name,
                            summary: w.summary,
                            fromDefaults: w.fromDefaults,
                            onTap: onEditWeights == null
                                ? null
                                : () => onEditWeights!(w.id),
                          ),
                      ],
                    ),
                  ],
                  if (plateRows.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text('BAR & PLATES', style: LitType.display(30)),
                    const SizedBox(height: 4),
                    Text(
                      'The bar and the pairs of plates it really has. '
                      'Barbell loads only use what these can make.',
                      style: LitType.body(14, Lit.inkSecondary),
                    ),
                    const SizedBox(height: 6),
                    _TileCard(
                      children: [
                        for (final (i, p) in plateRows.indexed)
                          _WeightTile(
                            first: i == 0,
                            name: p.name,
                            summary: p.summary,
                            fromDefaults: p.fromDefaults,
                            onTap: onEditPlates == null
                                ? null
                                : () => onEditPlates!(p.id),
                          ),
                      ],
                    ),
                  ],
                  if (onStartingWeights != null) ...[
                    const SizedBox(height: 18),
                    Text('STARTING WEIGHTS', style: LitType.display(30)),
                    const SizedBox(height: 4),
                    Text(
                      'What you lift now, so first sessions start there.',
                      style: LitType.body(14, Lit.inkSecondary),
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      key: const Key('gym.starting_weights'),
                      onPressed: onStartingWeights,
                      icon: const Icon(Icons.edit),
                      label: const Text('Set starting weights'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'Tap to add or drop. Plans only use what is lit.',
                    style: LitType.body(14, Lit.inkSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: BigButton(
                // Bodyweight is always there, so 0 kit still saves (B31).
                label: count == 0
                    ? 'SAVE · BODYWEIGHT ONLY'
                    : 'SAVE · $count ON THE FLOOR',
                colour: SupremeColors.ink900,
                ink: SupremeColors.bgCard,
                height: SupremeShapes.cta,
                fontSize: 34,
                radius: SupremeShapes.rPill,
                onTap: onSave,
                semanticLabel: count == 0
                    ? 'Save gym, bodyweight only'
                    : 'Save gym, $count bits of kit',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GymCards extends StatelessWidget {
  const _GymCards({
    required this.gyms,
    required this.currentGymId,
    required this.kitCount,
    this.onPick,
    this.onAdd,
  });
  final List<GymView> gyms;
  final String currentGymId;
  final int kitCount;
  final ValueChanged<String>? onPick;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) => SizedBox(
    // Grows with large text so a two-line name and the kit line still fit.
    height: MediaQuery.textScalerOf(context).scale(120).clamp(120.0, 190.0),
    child: ListView(
      key: const Key('gym.cards'),
      scrollDirection: Axis.horizontal,
      children: [
        for (final g in gyms) ...[
          _card(g, g.id == currentGymId),
          const SizedBox(width: 12),
        ],
        Semantics(
          button: true,
          label: 'Add a gym',
          excludeSemantics: true,
          onTap: onAdd,
          child: InkWell(
            onTap: onAdd,
            borderRadius: BorderRadius.circular(SupremeShapes.rMd),
            child: CustomPaint(
              painter: _DashedRRect(),
              child: const SizedBox(
                width: 64,
                child: Icon(Icons.add, color: Lit.ink, size: 30),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _card(GymView g, bool on) {
    final n = on ? kitCount : g.kit.where((k) => k != 'bodyweight').length;
    const fg = SupremeColors.ink900;
    return Semantics(
      button: true,
      selected: on,
      label: '${g.name}, $n bits of kit',
      excludeSemantics: true,
      onTap: onPick == null ? null : () => onPick!(g.id),
      child: Material(
        color: on ? SupremeColors.gymSoft : SupremeColors.bgCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SupremeShapes.rMd),
          side: on
              ? const BorderSide(color: SupremeColors.gym, width: 2)
              : const BorderSide(color: SupremeColors.line200),
        ),
        child: InkWell(
          onTap: onPick == null ? null : () => onPick!(g.id),
          borderRadius: BorderRadius.circular(SupremeShapes.rMd),
          child: Container(
            width: 150,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  g.name.toUpperCase(),
                  style: LitType.display(30, fg),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const Spacer(),
                Text(
                  '$n bits of kit',
                  style: LitType.body(14, SupremeColors.ink600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PresetBanner extends StatelessWidget {
  const _PresetBanner({required this.presets, this.onPreset});
  final List<PresetView> presets;
  final ValueChanged<String>? onPreset;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: supremeCard(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Start from a preset? It only pre-ticks.',
          style: LitType.body(15, Lit.ink, FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in presets)
              _KitPill(
                label: p.name,
                on: false,
                outline: true,
                onTap: onPreset == null ? null : () => onPreset!(p.id),
              ),
          ],
        ),
      ],
    ),
  );
}

class _KitPill extends StatelessWidget {
  const _KitPill({
    super.key,
    required this.label,
    required this.on,
    this.onTap,
    this.outline = false,
  });
  final String label;
  final bool on;
  final bool outline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final border = on
        ? SupremeColors.ink900
        : outline
        ? SupremeColors.ink600
        : SupremeColors.line200;
    return Semantics(
      button: true,
      selected: outline ? null : on,
      label: outline ? 'Preset: $label' : '$label, ${on ? 'have' : 'not here'}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? SupremeColors.ink900 : SupremeColors.bgCard,
        shape: StadiumBorder(side: BorderSide(color: border, width: 1.5)),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (on) ...[
                    const Icon(Icons.check, size: 18, color: Lit.onInk),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: LitType.body(
                      17,
                      on ? Lit.onInk : (outline ? Lit.ink : Lit.inkSecondary),
                      FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One flat card holding a run of rows; ink splashes show on it.
class _TileCard extends StatelessWidget {
  const _TileCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: SupremeColors.bgCard,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(SupremeShapes.rMd),
      side: const BorderSide(color: SupremeColors.line200),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: SupremeShapes.cardPad),
      child: Column(children: children),
    ),
  );
}

class _WeightTile extends StatelessWidget {
  const _WeightTile({
    required this.name,
    required this.summary,
    required this.fromDefaults,
    this.first = false,
    this.onTap,
  });
  final bool first;
  final String name;
  final String summary;
  final bool fromDefaults;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label:
        '$name, $summary'
        '${fromDefaults ? ', app guesses' : ''}',
    onTapHint: 'edit weights',
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(
          border: first
              ? null
              : const Border(top: BorderSide(color: SupremeColors.line200)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: LitType.body(16, Lit.ink, FontWeight.w700)),
                  Text(
                    fromDefaults
                        ? '$summary · app guesses, set yours'
                        : summary,
                    style: LitType.body(
                      14,
                      fromDefaults ? Lit.inkQuiet : Lit.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Text('Edit', style: LitType.body(15, Lit.ink, FontWeight.w800)),
            const Icon(Icons.chevron_right, color: Lit.ink),
          ],
        ),
      ),
    ),
  );
}

class _DashedRRect extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(SupremeShapes.rMd),
        ),
      );
    final paint = Paint()
      ..color = SupremeColors.ink600
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRect old) => false;
}
