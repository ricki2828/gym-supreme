import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_kit/supreme_kit.dart'
    show LaneIcon, LaneIcons, LaneKitGallery;
import 'package:supreme_ui/supreme_ui.dart';

import '../app/feature_flags.dart';
import '../app/sibling_backfill.dart';
import '../app/sibling_signal.dart';
import '../theme/kit_look.dart';
import '../widgets/best_sync_card.dart';
import '../widgets/coach_nl_widgets.dart';
import '../widgets/coach_sync_card.dart';
import '../widgets/ledger/ledger_widgets.dart';
import 'coach_nl_flow.dart';
import 'coach_nl_link.dart';
import 'flows/flows.dart' show GymDeps;
import 'progress_model.dart' show Profile, kgText;
import 'weight_list_screen.dart' show PlatePairsScreen, platePairsSummary;

/// The Settings tab (spec section 3, settings rows): one card per group,
/// each row a label with its value and a chevron, tapping opens the detail.
/// No toggles (nothing here is an instant on/off) and no prose under a row.
///
/// Rows: Profile, Gyms, Starting weights, Plates (flag `plates`, a gym with
/// plates), Notifications (when the host can open them), and Diagnostics
/// and the design kit preview last, only when [onOpenDiagnostics] is set
/// (dogfood and debug builds).
class SettingsTab extends StatefulWidget {
  const SettingsTab({
    super.key,
    required this.deps,
    required this.gym,
    required this.onOpenProfile,
    required this.onOpenGyms,
    required this.onOpenStartingWeights,
    this.onOpenDiagnostics,
  });

  final GymDeps deps;

  /// The current gym: Starting weights and Plates are about this one.
  final eng.Gym gym;
  final Future<void> Function() onOpenProfile;
  final Future<void> Function() onOpenGyms;
  final Future<void> Function() onOpenStartingWeights;

  /// Dogfood/debug only; null hides the row.
  final Future<void> Function()? onOpenDiagnostics;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool? _notificationsOn;
  SiblingStatus? _sibStatus;
  bool _sibBusy = false;
  final TextEditingController _nlText = TextEditingController();
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
    _loadSibling();
    // Back from the system page: show the new state.
    _life = AppLifecycleListener(
      onResume: () {
        _loadNotifications();
        _loadSibling();
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    _nlText.dispose();
    super.dispose();
  }

  Future<void> _loadNotifications() async {
    final n = widget.deps.notifications;
    if (n == null) return;
    bool? on;
    try {
      on = await n.enabled();
    } on Object {
      on = null; // unknown: no value rather than a wrong one
    }
    if (mounted && on != _notificationsOn) {
      setState(() => _notificationsOn = on);
    }
  }

  Future<void> _loadSibling() async {
    final sib = widget.deps.sibling;
    if (sib == null) return;
    final st = await sib.status();
    if (mounted) setState(() => _sibStatus = st);
  }

  /// Replays the last 30 days of finished workouts to Health Supreme, then
  /// shows what it came to.
  Future<void> _syncSibling() async {
    final sib = widget.deps.sibling, store = widget.deps.store;
    if (sib == null || store == null || _sibBusy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sibBusy = true);
    final r = await SiblingBackfill.run(
      signal: sib,
      store: store,
      nowMs: widget.deps.nowMs(),
      force: true,
    );
    final st = await sib.status();
    if (!mounted) return;
    setState(() {
      _sibBusy = false;
      _sibStatus = st;
    });
    messenger.showSnackBar(SnackBar(content: Text(siblingBackfillMessage(r))));
  }

  /// Runs a row's detail screen, then redraws (its value may have changed).
  Future<void> _then(Future<void> Function() open) async {
    await open();
    if (mounted) setState(() {});
  }

  String get _profileValue => profileSummary(Profile.load(widget.deps.store));

  String get _startingValue {
    final n = widget.deps.engine.startingWeights().length;
    return n == 0 ? 'Not set' : '$n set';
  }

  /// The current gym as stored (the tab's copy can be a step behind).
  eng.Gym get _gym => widget.deps.engine.gym(widget.gym.id) ?? widget.gym;

  bool get _showPlates => Features.plateMath && _gym.has('plates');

  Future<void> _openPlates() async {
    final stored = widget.deps.engine.gym(widget.gym.id);
    if (stored == null || !stored.has('plates')) return;
    final own = stored.kit['plates']?.weightsG ?? const <int>[];
    final list = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute(builder: (_) => PlatePairsScreen(pairsG: own)),
    );
    if (list == null || !mounted) return;
    widget.deps.engine.saveGym(stored.withWeights('plates', list));
    widget.deps.persist?.call();
  }

  bool _coachRelinkedOnOpen = false;

  Future<bool> _openLink(String? why) async {
    final ok =
        await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => NlLinkScreen(link: widget.deps.nlLink!, why: why),
          ),
        ) ??
        false;
    if (ok && mounted) setState(() {});
    return ok;
  }

  Future<void> _relinkSyncs({bool coach = true, bool best = true}) async {
    final c = coach ? widget.deps.coachSync : null;
    if (c != null && (c.on || c.removing)) {
      try {
        await c.relinked();
      } on Object {
        // The card shows the resulting state.
      }
    }
    final b = best ? widget.deps.bestSync : null;
    if (b != null && (b.on || b.removing)) {
      try {
        await b.relinked();
      } on Object {
        // The card shows the resulting state.
      }
    }
    if (mounted) setState(() {});
  }

  Future<bool> _openLinkForBest() async {
    _coachRelinkedOnOpen = false;
    if (!await _openLink(bestSyncLinkText)) return false;
    // When BestSync is already active/removing, relink CoachSync first so its
    // DELETE /v1/overlay/app finishes before BestSync uploads. When BestSync
    // is still off (turning on), wait until after BestSync turns on so a
    // removing CoachSync does not revoke the new shared key.
    final best = widget.deps.bestSync;
    if (best != null && (best.on || best.removing)) {
      _coachRelinkedOnOpen = true;
      await _relinkSyncs(best: false);
    }
    return true;
  }

  Future<void> _afterBestLinked() async {
    if (_coachRelinkedOnOpen) {
      _coachRelinkedOnOpen = false;
      return;
    }
    await _relinkSyncs(best: false);
  }

  @override
  Widget build(BuildContext context) {
    final side = ledgerSide(context);
    final n = widget.deps.notifications;
    final gymCount = widget.deps.engine.gyms().length;
    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(side, 20, side, 20),
        children: [
          Text('SETTINGS', style: LedgerType.title()),
          const SizedBox(height: 16),
          if (Features.coachSync &&
              widget.deps.coachSync != null &&
              widget.deps.nlLink != null) ...[
            CoachSyncCard(
              sync: widget.deps.coachSync!,
              onLink: () => _openLink(coachSyncLinkText),
              onLinked: () => _relinkSyncs(coach: false),
            ),
            const SizedBox(height: 20),
          ],
          if (Features.bestSync &&
              widget.deps.bestSync != null &&
              widget.deps.nlLink != null) ...[
            BestSyncCard(
              sync: widget.deps.bestSync!,
              onLink: _openLinkForBest,
              onLinked: _afterBestLinked,
            ),
            const SizedBox(height: 20),
          ],
          if (Features.coachNl &&
              widget.deps.store != null &&
              widget.deps.nlLink != null) ...[
            NlCoachCard(
              controller: _nlText,
              linked: widget.deps.nlLink!.linked,
              onExample: (t) => _nlText.text = t,
              onSend: () => _then(
                () => openCoachNl(
                  context,
                  widget.deps,
                  _nlText.text.trim(),
                  currentGymId: widget.gym.id,
                ),
              ),
              onLink: () async {
                if (await _openLink(null)) await _relinkSyncs();
              },
              onUnlink: widget.deps.nlLink!.linked
                  ? () => _then(() async {
                      final messenger = ScaffoldMessenger.of(context);
                      // Without the key Gym cannot remove what it sent.
                      final sync = widget.deps.coachSync;
                      if (sync != null &&
                          (sync.on || sync.removing) &&
                          !await sync.turnOff() &&
                          // A dead key removes nothing: the card says so.
                          !sync.needsLink) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Still linked: your gym sessions could not be '
                              'removed from the coach. Try again when you '
                              'have a connection.',
                            ),
                          ),
                        );
                        return;
                      }
                      final best = widget.deps.bestSync;
                      if (best != null &&
                          (best.on || best.removing) &&
                          !await best.turnOff() &&
                          !best.needsLink) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Still linked: your bests could not be removed '
                              'from your server. Try again when you have a '
                              'connection.',
                            ),
                          ),
                        );
                        return;
                      }
                      final ok = await widget.deps.nlLink!.unlink();
                      if (!ok && mounted) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Unlinked here; could not reach the coach to '
                              'cancel the key.',
                            ),
                          ),
                        );
                      }
                    })
                  : null,
              onUndoLast:
                  eng.hasNlUndo(
                    widget.deps.engine,
                    widget.deps.store!,
                    nowMs: widget.deps.nowMs(),
                  )
                  ? () {
                      final r = eng.undoLastNlReport(
                        widget.deps.engine,
                        widget.deps.store!,
                        nowMs: widget.deps.nowMs(),
                        currentGymId: widget.gym.id,
                      );
                      widget.deps.persist?.call();
                      setState(() {});
                      final what = r.undone == 0 && r.kept.isEmpty
                          ? 'Nothing left to undo'
                          : 'Undone: ${r.undone} '
                                '${r.undone == 1 ? 'change' : 'changes'}'
                                '${r.kept.isEmpty ? '' : '; kept ${r.kept.join(', ')}'}';
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(what)));
                    }
                  : null,
              revoke: eng.loadNlConsent(widget.deps.store!)
                  ? () => setState(() => revokeNlConsent(widget.deps))
                  : null,
            ),
            const SizedBox(height: 20),
          ],
          const LedgerKicker('YOU'),
          const SizedBox(height: 10),
          _Group(
            children: [
              _MenuRow(
                rowKey: const Key('settings.profile'),
                label: 'Profile',
                value: _profileValue,
                onTap: () => _then(widget.onOpenProfile),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const LedgerKicker('TRAINING'),
          const SizedBox(height: 10),
          _Group(
            children: [
              _MenuRow(
                rowKey: const Key('settings.gyms'),
                label: 'Gyms',
                value: gymCount > 1
                    ? '${widget.gym.name} +${gymCount - 1}'
                    : widget.gym.name,
                onTap: () => _then(widget.onOpenGyms),
              ),
              _MenuRow(
                rowKey: const Key('settings.starting_weights'),
                label: 'Starting weights',
                value: _startingValue,
                onTap: () => _then(widget.onOpenStartingWeights),
              ),
              if (_showPlates)
                _MenuRow(
                  rowKey: const Key('settings.plates'),
                  label: 'Plates',
                  value: platePairsSummary(
                    _gym.kit['plates']?.weightsG ?? const <int>[],
                  ),
                  onTap: () => _then(_openPlates),
                ),
            ],
          ),
          if (n != null) ...[
            const SizedBox(height: 20),
            const LedgerKicker('PHONE'),
            const SizedBox(height: 10),
            _Group(
              children: [
                _MenuRow(
                  rowKey: const Key('settings.notifications'),
                  label: 'Notifications',
                  value: switch (_notificationsOn) {
                    true => 'On',
                    false => 'Off',
                    null => null,
                  },
                  onTap: () async {
                    await n.openSettings();
                    await _loadNotifications();
                  },
                ),
              ],
            ),
          ],
          if (widget.deps.sibling != null && widget.deps.store != null) ...[
            const SizedBox(height: 20),
            const LedgerKicker('HEALTH SUPREME'),
            const SizedBox(height: 10),
            _Group(
              children: [
                _MenuRow(
                  rowKey: const Key('settings.sibling_sync'),
                  label: 'Sync now',
                  value: _sibBusy
                      ? 'Syncing…'
                      : describeSiblingStatus(
                          _sibStatus,
                          nowMs: widget.deps.nowMs(),
                        ),
                  onTap: _syncSibling,
                ),
              ],
            ),
          ],
          if (widget.onOpenDiagnostics != null) ...[
            const SizedBox(height: 20),
            const LedgerKicker('DEBUG'),
            const SizedBox(height: 10),
            _Group(
              children: [
                _MenuRow(
                  // Same key as the old Today button.
                  rowKey: const Key('home.diagnostics'),
                  label: 'Diagnostics',
                  onTap: () => _then(widget.onOpenDiagnostics!),
                ),
                _MenuRow(
                  rowKey: const Key('settings.design_kit'),
                  label: 'Design kit preview',
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => LaneKitGallery(look: gymKitLook),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// What the Profile row shows: whatever is set (latest weigh-in, birth year,
/// sex), joined by dots; 'Not set' only when nothing is.
String profileSummary(Profile p) {
  final parts = [
    if (p.log.isNotEmpty) '${kgText(p.log.last.kg)} kg',
    if (p.birthYear != null) 'Born ${p.birthYear}',
    if (p.sex == 'male') 'Male',
    if (p.sex == 'female') 'Female',
  ];
  return parts.isEmpty ? 'Not set' : parts.join(' · ');
}

/// A card of rows split by dividers.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LedgerCard(
    padding: EdgeInsets.zero,
    margin: EdgeInsets.zero,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const LedgerDivider(),
          children[i],
        ],
      ],
    ),
  );
}

/// Menu row: label left, value in `text2` and a chevron right. When the value
/// no longer fits beside the label (textScale 1.3) it wraps under it.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.rowKey,
    required this.label,
    required this.onTap,
    this.value,
  });
  final Key rowKey;
  final String label;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      key: rowKey,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: LedgerSpace.rowMin),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LedgerSpace.cardPad,
            vertical: 10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    Text(label, style: LedgerType.bodyL()),
                    if (value != null)
                      Text(value!, style: LedgerType.bodyText(Ledger.text2)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const LaneIcon(LaneIcons.chevronRight, color: Ledger.text3),
            ],
          ),
        ),
      ),
    ),
  );
}
