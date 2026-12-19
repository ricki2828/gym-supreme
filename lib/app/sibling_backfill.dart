import 'package:gym_engine/gym_engine.dart' as eng;

import 'sibling_signal.dart';

/// Replays recently finished workouts to Health Supreme: the ones finished
/// before this build was installed, or while Health Supreme was missing or too
/// old, were never signalled. Idempotent on the Health side (one row per
/// session id, newest report wins), so a replay changes nothing it already has.
class SiblingBackfill {
  const SiblingBackfill._();

  static const int kDays = 30;

  /// Pause between sends: a backfill must not hammer Health Supreme's process.
  static const Duration kGap = Duration(milliseconds: 40);

  /// What a run did. [skipped]: why it did not run at all (`not_installed`,
  /// `done_for_install`, `no_status`); [stopped]: the first send that failed
  /// (the run stops there: the same cause would fail the rest).
  static bool _running = false;

  /// Sends an `end` for every non-deleted workout that finished in the last
  /// [kDays]. Without [force] it runs once per Health Supreme install: a new
  /// install or update of it runs it again. Never throws.
  static Future<SiblingBackfillResult> run({
    required SiblingSignal signal,
    required eng.HistoryStore store,
    required int nowMs,
    bool force = false,
    Duration gap = kGap,
  }) async {
    // One at a time: a start and a resume can overlap.
    if (_running) {
      return const SiblingBackfillResult(sent: 0, skipped: 'running');
    }
    _running = true;
    try {
      final st = await signal.status();
      if (st == null) {
        return const SiblingBackfillResult(sent: 0, skipped: 'no_status');
      }
      if (!st.installed) {
        return const SiblingBackfillResult(sent: 0, skipped: 'not_installed');
      }
      if (!force && st.backfillStamp == st.hsStamp) {
        return const SiblingBackfillResult(
          sent: 0,
          skipped: 'done_for_install',
        );
      }
      final since = nowMs - kDays * Duration.millisecondsPerDay;
      var sent = 0;
      for (final listed in store.workouts()) {
        if (listed.endedAtMs < since) continue;
        // Read again just before sending: the list was taken before earlier
        // sends awaited, and a workout deleted or edited meanwhile must not be
        // reported with its old state (HS lets the newest report win).
        final w = store.workout(listed.uuid);
        if (w == null || w.endedAtMs <= w.startedAtMs) continue;
        final r = await signal.end(
          w.uuid,
          DateTime.fromMillisecondsSinceEpoch(w.startedAtMs),
          DateTime.fromMillisecondsSinceEpoch(w.endedAtMs),
        );
        // A session the contract refuses (over 24 h, say) is skipped, not fatal.
        if (r.status == 'invalid' ||
            (r.status == 'refused' && r.reason == 'payload')) {
          continue;
        }
        if (!r.ok) return SiblingBackfillResult(sent: sent, stopped: r);
        sent++;
        if (gap > Duration.zero) await Future<void>.delayed(gap);
      }
      await signal.backfillDone(st.hsStamp);
      return SiblingBackfillResult(sent: sent);
    } catch (_) {
      return const SiblingBackfillResult(sent: 0, skipped: 'exception');
    } finally {
      _running = false;
    }
  }
}

class SiblingBackfillResult {
  const SiblingBackfillResult({required this.sent, this.skipped, this.stopped});
  final int sent;
  final String? skipped;
  final SiblingResult? stopped;
}

/// The snackbar line after a manual sync.
String siblingBackfillMessage(SiblingBackfillResult r) {
  final stop = r.stopped;
  if (stop != null) {
    final why = stop.status == 'not_installed'
        ? 'Health Supreme is not installed'
        : describeSiblingStatus(
            SiblingStatus(
              installed: true,
              hsStamp: 0,
              status: stop.status,
              reason: stop.reason,
              atMs: 0,
              okCount: 0,
              backfillStamp: 0,
            ),
            nowMs: 0,
          );
    return 'Stopped after ${r.sent} synced: $why';
  }
  return switch (r.skipped) {
    'not_installed' => 'Health Supreme is not installed',
    'running' => 'A sync is already running',
    'no_status' || 'exception' => 'Could not sync',
    _ =>
      r.sent == 0
          ? 'Nothing to sync in the last ${SiblingBackfill.kDays} days'
          : 'Synced ${r.sent} ${r.sent == 1 ? 'workout' : 'workouts'}',
  };
}
