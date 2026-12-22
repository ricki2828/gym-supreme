import 'package:flutter/material.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import 'ledger/ledger_widgets.dart';

/// A title row with a one-line answer; a tap opens the detail under it. For
/// what is worth keeping but not worth a screenful.
class Disclosure extends StatefulWidget {
  const Disclosure({
    super.key,
    required this.rowKey,
    required this.title,
    required this.summary,
    required this.child,
  });

  /// Key of the tappable row.
  final Key rowKey;
  final String title;
  final String summary;
  final Widget child;

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure>
    with AutomaticKeepAliveClientMixin {
  bool _open = false;

  // Stays open when it scrolls out of a lazy list.
  @override
  bool get wantKeepAlive => _open;

  void _toggle() {
    setState(() => _open = !_open);
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          label: '${widget.title}, ${widget.summary}',
          excludeSemantics: true,
          onTap: _toggle,
          child: LedgerCard(
            key: widget.rowKey,
            onTap: _toggle,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title, style: LedgerType.bodyL()),
                      const SizedBox(height: 2),
                      Text(
                        widget.summary,
                        style: LedgerType.caption(Ledger.text2),
                      ),
                    ],
                  ),
                ),
                LaneIcon(
                  _open ? LaneIcons.chevronUp : LaneIcons.chevronDown,
                  color: Ledger.text3,
                ),
              ],
            ),
          ),
        ),
        if (_open) widget.child,
      ],
    );
  }
}
