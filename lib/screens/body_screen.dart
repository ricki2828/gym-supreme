import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_widgets.dart';
import '../widgets/body_map.dart';
import '../widgets/disclosure.dart';
import '../widgets/ledger/ledger_widgets.dart';
import '../widgets/recency.dart';
import 'progress_model.dart' show Readiness, majorMuscles;
import 'view_models.dart';

/// One muscle on the Body tab.
class BodyMuscle {
  const BodyMuscle({
    required this.id,
    required this.name,
    required this.days,
    required this.resting,
    this.lastType,
  });
  final String id;
  final String name;

  /// Null = never trained.
  final int? days;

  /// The type of the session that last trained it, for its colour.
  final WorkoutType? lastType;

  /// The engine's flag (MuscleStatus.resting), same as the picker uses.
  final bool resting;

  /// Filled on the map: trained in the last 4 days (plan 18).
  bool get filled => days != null && days! < 4 && !resting;
}

/// The Body tab (b2-body.png, approved M2), in Ledger: days since per muscle.
/// [muscles] in body order (the taxonomy's order).
class BodyScreen extends StatelessWidget {
  const BodyScreen({super.key, required this.muscles, this.weeklyStreak = 0});
  final List<BodyMuscle> muscles;
  final int weeklyStreak;

  /// A muscle's map colour: its last workout type, a mid grey if unknown.
  static Color _fill(BodyMuscle m) =>
      m.lastType == null ? Ledger.text2 : ledgerTypeColour(m.lastType!);

  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    return Scaffold(
      backgroundColor: Ledger.bg,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(side, 20, side, 20),
          children: [
            Row(
              children: [
                Expanded(child: Text('DAYS SINCE', style: LedgerType.title())),
                if (weeklyStreak > 0) ...[
                  const SizedBox(width: 12),
                  LedgerTag('$weeklyStreak WK STREAK', color: Ledger.success),
                ],
              ],
            ),
            const SizedBox(height: 16),
            BodySection(
              muscles: muscles,
              weeklyStreak: weeklyStreak,
              showStreak: false,
            ),
          ],
        ),
      ),
    );
  }
}

/// The Body tab's content without a Scaffold or title: the map card, then
/// every muscle's days since. Embeddable in another screen. With
/// [showStreak] a streak tag sits above the map when [weeklyStreak] > 0.
class BodySection extends StatelessWidget {
  const BodySection({
    super.key,
    required this.muscles,
    this.weeklyStreak = 0,
    this.showStreak = true,
    this.verdict,
    this.collapseList = false,
    this.recency = false,
    this.noKit = const {},
    this.onTapMuscle,
  });

  /// Stats tidy (card b_dd409e3762a9 D3): the map shows how recently each
  /// muscle was trained (fatigue colours, no resting hatch), a colour key and
  /// the big muscle that has waited longest. No per-muscle list: Progress's
  /// groups carry it.
  final bool recency;

  /// Muscles with no kit at this gym: never named as "longest without".
  final Set<String> noKit;

  /// A tap on a muscle (recency mode: Progress scrolls to it).
  final ValueChanged<String>? onTapMuscle;

  /// Progress: the line above the map saying what to train.
  final Readiness? verdict;

  /// Progress: the per-muscle days list sits behind a tap.
  final bool collapseList;
  final List<BodyMuscle> muscles;
  final int weeklyStreak;
  final bool showStreak;

  /// The map is the screen's hero when it carries the verdict.
  Widget _frame(Widget child) => verdict == null
      ? LedgerCard(child: child)
      : SupremeHeroCard(child: child);

  Widget _list() => LedgerCard(
    padding: const EdgeInsets.symmetric(horizontal: LedgerSpace.cardPad),
    child: Column(
      children: [
        for (var i = 0; i < muscles.length; i++) ...[
          if (i > 0) const LedgerDivider(),
          _MuscleRow(m: muscles[i]),
        ],
      ],
    ),
  );

  Widget _recencyBuild() {
    final days = {for (final m in muscles) m.id: m.days};
    final names = {for (final m in muscles) m.id: m.name};
    final waiting = longestWithout({
      for (final m in muscles)
        if (majorMuscles.contains(m.id) && !noKit.contains(m.id)) m.id: m.days,
    });
    final fills = recencyFills(days);
    // A neutral card: the blush hero ground would tint the scale's steps
    // (design review, 17-Dec).
    return LedgerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (verdict != null) ...[
            Column(
              key: const Key('body.verdict'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  verdict!.headline.toUpperCase(),
                  style: LedgerType.title(),
                ),
                if (verdict!.detail.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    verdict!.detail,
                    style: LedgerType.bodyText(Ledger.text2),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
          ],
          Center(
            child: LayoutBuilder(
              builder: (context, box) => BodyMap(
                key: const Key('body.recencyMap'),
                ledger: true,
                fills: fills,
                edgeOf: RecencyColours.edgeOf,
                onTapMuscle: onTapMuscle,
                width: box.maxWidth < 260 ? box.maxWidth : 260,
                semanticLabel:
                    'Body map by how recently each muscle was trained. '
                    '${fills.length} of ${muscles.length} trained in the last '
                    '30 days. ${recencySemantics(days, names)} '
                    'Each muscle is listed under its group below.',
              ),
            ),
          ),
          const SizedBox(height: 14),
          const RecencyLegend(),
          if (waiting != null) ...[
            const SizedBox(height: 10),
            Text(
              'Longest without: ${(names[waiting.$1] ?? waiting.$1).toLowerCase()}'
              ', ${waiting.$2 == null ? 'never trained' : daysLabel(waiting.$2)}',
              key: const Key('body.longest'),
              style: LedgerType.bodyText(Ledger.text2),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (recency) return _recencyBuild();
    final fills = {
      for (final m in muscles)
        if (m.filled) m.id: BodyScreen._fill(m),
    };
    final resting = {
      for (final m in muscles)
        if (m.resting) m.id,
    };
    final legend = <(Color?, String)>[];
    // One entry per type, with the fewest days among its filled muscles (B25).
    final fewest = <WorkoutType, int>{};
    for (final m in muscles) {
      final t = m.lastType;
      if (m.filled && t != null && m.days != null) {
        final d = fewest[t];
        if (d == null || m.days! < d) fewest[t] = m.days!;
      }
    }
    for (final e in fewest.entries) {
      legend.add((ledgerTypeColour(e.key), '${e.key.label}, ${_ago(e.value)}'));
    }
    final restingTypes = {
      for (final m in muscles)
        if (m.resting && m.lastType != null) m.lastType!,
    };
    for (final t in restingTypes) {
      final d = muscles
          .where((m) => m.resting && m.lastType == t)
          .map((m) => m.days!)
          .reduce((a, b) => a < b ? a : b);
      legend.add((null, '${t.label}, ${_ago(d)}'));
    }
    final longest = [
      for (final m in muscles)
        if (m.days != null) m,
    ]..sort((a, b) => b.days!.compareTo(a.days!));
    final restLine = longest.isEmpty
        ? null
        : 'longest rest: ${longest.first.name.toLowerCase()}, '
              '${daysLabel(longest.first.days)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showStreak && weeklyStreak > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: LedgerSpace.cardGap),
            child: LedgerTag('$weeklyStreak WK STREAK', color: Ledger.success),
          ),
        _frame(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (verdict != null) ...[
                Column(
                  key: const Key('body.verdict'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      verdict!.headline.toUpperCase(),
                      style: LedgerType.title(),
                    ),
                    if (verdict!.detail.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        verdict!.detail,
                        style: LedgerType.bodyText(Ledger.text2),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
              ],
              Center(
                child: LayoutBuilder(
                  builder: (context, box) => BodyMap(
                    ledger: true,
                    fills: fills,
                    resting: resting,
                    width: box.maxWidth < 260 ? box.maxWidth : 260,
                    semanticLabel:
                        'Body map. ${fills.length} muscles trained in the '
                        'last 4 days, ${resting.length} resting.',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  for (final (c, l) in legend) _Key(colour: c, label: l),
                  const _Key(colour: Ledger.card2, ring: true, label: 'Ready'),
                ],
              ),
            ],
          ),
        ),
        if (collapseList)
          Disclosure(
            rowKey: const Key('body.every'),
            title: 'Every muscle',
            summary: restLine ?? 'Nothing trained yet',
            child: _list(),
          )
        else ...[
          LedgerSection('EVERY MUSCLE', sub: restLine),
          _list(),
        ],
      ],
    );
  }
}

String _ago(int days) => switch (days) {
  0 => 'today',
  1 => 'yesterday',
  _ => '$days days ago',
};

class _Key extends StatelessWidget {
  const _Key({required this.colour, required this.label, this.ring = false});

  /// Null = the resting hatch.
  final Color? colour;
  final String label;

  /// Draw a text3 outline (the "ready" well).
  final bool ring;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Swatch(colour: colour, ring: ring),
      const SizedBox(width: 6),
      Text(label, style: LedgerType.caption(Ledger.text2)),
    ],
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({this.colour, this.ring = false});
  final Color? colour;
  final bool ring;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 12,
    height: 12,
    child: CustomPaint(painter: _SwatchPainter(colour, ring)),
  );
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter(this.colour, this.ring);
  final Color? colour;
  final bool ring;
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    if (colour == null) {
      canvas.save();
      canvas.clipRRect(r);
      canvas.drawRRect(r, Paint()..color = Ledger.card2);
      final ink = Paint()
        ..color = Ledger.text3
        ..strokeWidth = 1.3;
      for (double t = -size.height; t < size.width; t += 4) {
        canvas.drawLine(
          Offset(t, size.height),
          Offset(t + size.height, 0),
          ink,
        );
      }
      canvas.restore();
    } else {
      canvas.drawRRect(r, Paint()..color = colour!);
      if (ring) {
        canvas.drawRRect(
          r.deflate(0.65),
          Paint()
            ..color = Ledger.text3
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SwatchPainter old) =>
      old.colour != colour || old.ring != ring;
}

class _MuscleRow extends StatelessWidget {
  const _MuscleRow({required this.m});
  final BodyMuscle m;
  @override
  Widget build(BuildContext context) {
    final fg = m.resting ? Ledger.text3 : Ledger.text;
    return Semantics(
      label: [
        m.name,
        m.days == null ? 'not trained yet' : '${daysLabel(m.days)} since',
        if (m.resting) 'resting',
      ].join(', '),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            _Swatch(
              colour: m.resting
                  ? null
                  : (m.filled ? BodyScreen._fill(m) : Ledger.card2),
              ring: !m.resting && !m.filled,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: m.name,
                  style: LedgerType.bodyText(fg)
                      .copyWith(fontWeight: FontWeight.w600),
                  children: [
                    if (m.resting)
                      TextSpan(
                        text: '  resting',
                        style: LedgerType.caption(Ledger.text3),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 96),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  daysLabel(m.days).toUpperCase(),
                  style: LedgerType.displayS(fg),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
