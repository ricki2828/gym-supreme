import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../app/best_sync.dart';
import '../theme/supreme_theme.dart';
import 'coach_nl_widgets.dart' show NlButton;
import 'lit_widgets.dart';

const String bestSyncTitle = 'Send my bests to my desk deck';

/// What goes, and what never does. It must match [BestSync]: change both.
const String bestSyncText =
    'Sends one bench press figure (estimated one-rep max) and one pull-up '
    'count per training day, up to 6 months back, so your desk deck can show '
    'them.\n\n'
    'Nothing else goes: no exercise list, notes, body weight or heart rate. '
    'Stop here any time, and what was sent is removed. Server backups can '
    'keep it for up to 15 more days.';

const String bestSyncLinkText =
    'Links this phone to your server so it can receive your bench press and '
    'pull-up bests for your desk deck. The key stays on this phone only. You '
    'can stop any time.';

/// The line under the title: what is going on now, in words.
String bestSyncStatus(BestSync s) {
  if (s.removing && s.needsLink) {
    return 'Off, but what was sent is still on your server. Link this phone '
        'again to remove it.';
  }
  if (s.removing) {
    return 'Off. What was sent is not removed yet. Gym tries again when you '
        'open it.';
  }
  if (!s.on) return 'Off';
  return switch (s.last) {
    BestSyncResult.ok => 'On. Your desk deck is up to date.',
    BestSyncResult.unlinked =>
      'Not sending: this phone is not linked any more. Link it again.',
    BestSyncResult.refused =>
      'On. The server did not take every day. Check the clock of this phone. '
          'Gym tries again when you open it.',
    BestSyncResult.offline || BestSyncResult.failed =>
      'On. Could not send just now. Gym tries again when you open it.',
    // 404: not taken yet, say nothing, try next time.
    BestSyncResult.notTaken || BestSyncResult.off || null => 'On',
  };
}

/// Settings: bench press and pull-up bests for the desk deck (flag
/// `best_sync`). Turning it on is the consent, so the text is always there,
/// above the button.
class BestSyncCard extends StatefulWidget {
  const BestSyncCard({
    super.key,
    required this.sync,
    required this.onLink,
    this.onLinked,
  });
  final BestSync sync;

  /// Opens the link screen; true when this phone is linked afterwards.
  final Future<bool> Function() onLink;

  /// Runs after this card finishes using a new key, so sibling syncs refresh.
  final Future<void> Function()? onLinked;

  @override
  State<BestSyncCard> createState() => _BestSyncCardState();
}

class _BestSyncCardState extends State<BestSyncCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That did not work. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _on() async {
    final linkedNow = widget.sync.needsLink;
    if (linkedNow && !await widget.onLink()) return;
    await widget.sync.turnOn();
    if (linkedNow) await widget.onLinked?.call();
  }

  /// A new key: go on with what was waiting, sending or removing.
  Future<void> _relink() async {
    if (!await widget.onLink()) return;
    await widget.sync.relinked();
    await widget.onLinked?.call();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sync;
    return Container(
      key: const Key('bestsync.card'),
      width: double.infinity,
      padding: const EdgeInsets.all(SupremeShapes.cardPad),
      decoration: BoxDecoration(
        color: Ledger.card,
        borderRadius: BorderRadius.circular(SupremeShapes.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('DESK DECK', style: LedgerType.kicker()),
          const SizedBox(height: 4),
          Text(bestSyncTitle.toUpperCase(), style: LedgerType.title()),
          const SizedBox(height: 8),
          Text(
            _busy ? 'One moment' : bestSyncStatus(s),
            key: const Key('bestsync.status'),
            style: LitType.body(16, Ledger.text, FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(bestSyncText, style: LitType.body(15, Ledger.text)),
          const SizedBox(height: 12),
          if (s.needsLink && (s.on || s.removing)) ...[
            NlButton(
              key: const Key('bestsync.relink'),
              label: s.on ? 'Link again' : 'Link and remove',
              filled: true,
              onTap: _busy ? null : () => _run(_relink),
            ),
            const SizedBox(height: 8),
          ],
          s.on
              ? NlButton(
                  key: const Key('bestsync.off'),
                  label: 'Stop and remove',
                  onTap: _busy ? null : () => _run(s.turnOff),
                )
              : NlButton(
                  key: const Key('bestsync.on'),
                  label: 'Turn on',
                  filled: true,
                  onTap: _busy ? null : () => _run(_on),
                ),
        ],
      ),
    );
  }
}
