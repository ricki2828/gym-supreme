import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../app/coach_sync.dart';
import '../theme/supreme_theme.dart';
import 'coach_nl_widgets.dart' show NlButton;
import 'lit_widgets.dart';

/// What goes, and what never does. It must match [CoachSync]: change both.
const String coachSyncText =
    'After each session, Gym sends your coach when it started and ended, and '
    'whether you trained legs. The first time it also sends the last 14 days. '
    'Your coach moves hard and long runs away from leg days.\n\n'
    'This switch never sends your exercises, weights, notes or heart rate. '
    'Sessions are kept on your coach\'s server. Stop here any time, and what '
    'was sent is removed. Server backups can keep it for up to 15 more days.';

const String coachSyncLinkText =
    'Links this phone to your coach so it can receive your gym sessions. The '
    'key stays on this phone only. You can stop any time.';

/// The line under the title: what is going on now, in words.
String coachSyncStatus(CoachSync s) {
  if (s.removing && s.needsLink) {
    return 'Off, but what was sent is still with your coach. Link this phone '
        'again to remove it.';
  }
  if (s.removing) {
    return 'Off. What was sent is not removed yet. Gym tries again when you '
        'open it.';
  }
  if (!s.on) return 'Off';
  return switch (s.last) {
    CoachSyncResult.ok => 'On. Your coach is up to date.',
    CoachSyncResult.unlinked =>
      'Not sending: this phone is not linked any more. Link it again.',
    CoachSyncResult.refused =>
      'On. Your coach did not take every session. Check the clock of this '
          'phone. Gym tries again when you open it.',
    CoachSyncResult.notTaken =>
      'On, but your coach is not taking gym sessions yet. Gym tries again '
          'when you open it.',
    CoachSyncResult.offline || CoachSyncResult.failed =>
      'On. Could not send just now. Gym tries again when you open it.',
    CoachSyncResult.off || null => 'On',
  };
}

/// Settings: gym sessions for the coach (flag `coach_sync`). Turning it on is
/// the consent, so the text is always there, above the button.
class CoachSyncCard extends StatefulWidget {
  const CoachSyncCard({
    super.key,
    required this.sync,
    required this.onLink,
    this.onLinked,
  });
  final CoachSync sync;

  /// Opens the link screen; true when this phone is linked afterwards.
  final Future<bool> Function() onLink;

  /// Runs after this card finishes using a new key, so sibling syncs refresh.
  final Future<void> Function()? onLinked;

  @override
  State<CoachSyncCard> createState() => _CoachSyncCardState();
}

class _CoachSyncCardState extends State<CoachSyncCard> {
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
      key: const Key('coachsync.card'),
      width: double.infinity,
      padding: const EdgeInsets.all(SupremeShapes.cardPad),
      decoration: BoxDecoration(
        color: Ledger.card,
        borderRadius: BorderRadius.circular(SupremeShapes.rMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('COACH', style: LedgerType.kicker()),
          const SizedBox(height: 4),
          Text('SEND MY GYM SESSIONS', style: LedgerType.title()),
          const SizedBox(height: 8),
          Text(
            _busy ? 'One moment' : coachSyncStatus(s),
            key: const Key('coachsync.status'),
            style: LitType.body(16, Ledger.text, FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(coachSyncText, style: LitType.body(15, Ledger.text)),
          const SizedBox(height: 12),
          if (s.needsLink && (s.on || s.removing)) ...[
            NlButton(
              key: const Key('coachsync.relink'),
              label: s.on ? 'Link again' : 'Link and remove',
              filled: true,
              onTap: _busy ? null : () => _run(_relink),
            ),
            const SizedBox(height: 8),
          ],
          s.on
              ? NlButton(
                  key: const Key('coachsync.off'),
                  label: 'Stop and remove',
                  onTap: _busy ? null : () => _run(s.turnOff),
                )
              : NlButton(
                  key: const Key('coachsync.on'),
                  label: 'Turn on',
                  filled: true,
                  onTap: _busy ? null : () => _run(_on),
                ),
        ],
      ),
    );
  }
}
