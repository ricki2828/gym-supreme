import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';
import '../widgets/ledger/ledger_widgets.dart';
import '../widgets/lit_widgets.dart' show BigButton;
import 'swap_model.dart';
import 'view_models.dart';

/// Pick a replacement for one lift; null when he cancels.
Future<SwapOffer?> showSwapSheet(BuildContext context, SwapView view) =>
    showModalBottomSheet<SwapOffer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Ledger.bg,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.96,
        child: SwapSheet(
          view: view,
          onCancel: () => Navigator.of(ctx).pop(),
          onUse: (o) => Navigator.of(ctx).pop(o),
        ),
      ),
    );

/// The lift being replaced, the best matches with what each works and the
/// weight he would start with, and one button for the chosen one.
class SwapSheet extends StatefulWidget {
  const SwapSheet({
    super.key,
    required this.view,
    required this.onCancel,
    required this.onUse,
  });
  final SwapView view;
  final VoidCallback onCancel;
  final ValueChanged<SwapOffer> onUse;

  /// Shown at once; the rest are behind "Show more".
  static const int first = 3;

  @override
  State<SwapSheet> createState() => _SwapSheetState();
}

class _SwapSheetState extends State<SwapSheet> {
  int _picked = 0;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final side = ledgerSide(context);
    final offers = v.offers;
    final shown = _all ? offers : offers.take(SwapSheet.first).toList();
    final more = offers.length - shown.length;
    return Material(
      color: Ledger.bg,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              key: const Key('swap.sheet'),
              padding: EdgeInsets.fromLTRB(side, 12, side, 16),
              children: [
                _header(v),
                const SizedBox(height: 12),
                _replacing(v),
                if (offers.isEmpty)
                  LedgerCard(
                    key: const Key('swap.empty'),
                    child: Text(
                      'Nothing else here trains those muscles.',
                      style: LedgerType.bodyText(Ledger.text2),
                    ),
                  )
                else ...[
                  const LedgerSection('BEST MATCHES'),
                  for (var i = 0; i < shown.length; i++)
                    _OfferCard(
                      key: Key('swap.offer.$i'),
                      offer: shown[i],
                      best: i == 0,
                      picked: i == _picked,
                      onTap: () => setState(() => _picked = i),
                    ),
                  if (more > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: LedgerButton(
                        key: const Key('swap.more'),
                        label: 'Show $more more',
                        onTap: () => setState(() => _all = true),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (offers.isNotEmpty) _use(offers[_picked], side),
        ],
      ),
    );
  }

  Widget _header(SwapView v) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('SWAP EXERCISE', style: LedgerType.title()),
            if (v.gymName.isNotEmpty)
              Text(v.gymName, style: LedgerType.caption(Ledger.text2)),
          ],
        ),
      ),
      const SizedBox(width: 12),
      LedgerButton(
        key: const Key('swap.cancel'),
        label: 'Cancel',
        onTap: widget.onCancel,
      ),
    ],
  );

  Widget _replacing(SwapView v) => SupremeHeroCard(
    key: const Key('swap.replacing'),
    accent: supremeAccent(v.type),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LedgerKicker('REPLACING', color: Ledger.text2),
        const SizedBox(height: 4),
        Text(v.replacing.name, style: LedgerType.bodyL()),
        Text(prescription(v.replacing), style: LedgerType.bodyText()),
        if (v.targets.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Works ${_list(v.targets)}',
            style: LedgerType.caption(Ledger.text2),
          ),
        ],
      ],
    ),
  );

  Widget _use(SwapOffer o, double side) => Padding(
    padding: EdgeInsets.fromLTRB(side, 12, side, 12),
    child: BigButton(
      key: const Key('swap.use'),
      label: 'USE THIS LIFT',
      sub: o.item.name,
      subColour: Ledger.accentSoft,
      semanticLabel: 'Use ${o.item.name}, ${_spoken(o)}',
      colour: Ledger.text,
      ink: Ledger.accentSoft,
      fontSize: 24,
      height: 72,
      radius: SupremeShapes.rPill,
      onTap: () => widget.onUse(o),
    ),
  );
}

/// "Chest, triceps and front delts" in running text, names in lower case.
String _list(List<String> names) {
  final n = [for (final x in names) x.toLowerCase()];
  return n.length < 2
      ? n.join()
      : '${n.sublist(0, n.length - 1).join(', ')} and ${n.last}';
}

String _spoken(SwapOffer o) => [
  o.work.replaceAll('×', 'times'),
  if (o.load != null) '${o.load}${o.estimate ? ', an estimate' : ''}',
].join(', ');

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    super.key,
    required this.offer,
    required this.best,
    required this.picked,
    required this.onTap,
  });
  final SwapOffer offer;
  final bool best;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final o = offer;
    final full = o.skips.isEmpty;
    final match = full
        ? 'Full match: ${_list(o.covers)}'
        : 'Works ${_list(o.covers)}. Skips ${_list(o.skips)}.';
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: picked,
      label: [
        o.item.name,
        if (best) 'best match',
        _spoken(o),
        match,
        o.kit,
        o.note,
      ].join('. '),
      excludeSemantics: true,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: LedgerSpace.cardGap),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(SupremeShapes.rMd),
          border: Border.all(
            color: picked ? Ledger.text : Colors.transparent,
            width: 2,
          ),
        ),
        child: LedgerCard(
          margin: EdgeInsets.zero,
          onTap: onTap,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Radio(on: picked),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.item.name, style: LedgerType.bodyL()),
                    Text(
                      [if (best) 'Best match', o.kit].join(' · '),
                      style: LedgerType.caption(Ledger.text2),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        [
                          o.load == null ? '${o.work} reps' : o.work,
                          ?o.load,
                        ].join(' · '),
                        style: LedgerType.displayS(),
                      ),
                    ),
                    if (o.estimate)
                      Text(
                        'Estimate',
                        key: const Key('swap.estimate'),
                        style: LedgerType.caption(Ledger.warning)
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                    Text(o.note, style: LedgerType.caption(Ledger.text2)),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LaneIcon(
                          full ? LaneIcons.checkCircle : LaneIcons.alertCircle,
                          size: 18,
                          color: full ? Ledger.success : Ledger.warning,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            match,
                            style: LedgerType.caption(Ledger.text),
                          ),
                        ),
                      ],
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
}

class _Radio extends StatelessWidget {
  const _Radio({required this.on});
  final bool on;
  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? Ledger.text : Colors.transparent,
      border: Border.all(color: on ? Ledger.text : Ledger.text3, width: 2),
    ),
    child: on
        ? const Center(
            child: LaneIcon(LaneIcons.check, size: 16, color: Ledger.card),
          )
        : null,
  );
}
