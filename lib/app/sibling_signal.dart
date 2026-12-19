import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Health Supreme sibling signal, contract v1 (`sibling_signal_v1.json`).
///
/// Gym tells Health Supreme when a workout starts, ends, is edited or deleted so
/// Health can show it live and not count it twice. Fire and forget: the call
/// is a Binder `ContentResolver.call` made in Kotlin; Health identifies Gym by
/// its uid, so nothing secret travels. Never throws, never blocks the UI, and
/// is a no-op when Health Supreme is not installed. Independent of the
/// `health` flavour/flag, of Health Connect settings and of any link.
enum SiblingEvent { start, end, edit, delete }

const int kSiblingSignalVersion = 1;

/// The longest session Health Supreme accepts (24 h).
const int kSiblingMaxSessionSec = 24 * 3600;
final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

/// The extras Health expects, or null when the inputs break the contract
/// (bad id, an end/edit/delete without [end], an end before [start], a start
/// carrying an end). [app] is `run` or `gym`; `kind` always equals it.
Map<String, Object>? encodeSiblingSignal({
  required String app,
  required String id,
  required SiblingEvent event,
  required DateTime start,
  DateTime? end,
  required DateTime sentAt,
}) {
  // Sub-second or zero-length sessions truncate to equal seconds: send end =
  // start + 1 so a valid event still goes out.
  final startTs = _secs(start);
  var endTs = end == null ? null : _secs(end);
  if (event != SiblingEvent.start && endTs != null && endTs == startTs) {
    endTs = startTs + 1;
  }
  final extras = <String, Object>{
    'v': kSiblingSignalVersion,
    'app': app,
    'id': id,
    'event': event.name,
    'kind': app,
    'start_ts': startTs,
    if (event != SiblingEvent.start && endTs != null) 'end_ts': endTs,
    'sent_at': _secs(sentAt),
  };
  return validateSiblingExtras(extras) == null ? extras : null;
}

int _secs(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Null when [extras] satisfy the contract, else a short reason.
String? validateSiblingExtras(Map<String, Object?> extras) {
  if (extras['v'] != kSiblingSignalVersion) return 'version';
  final app = extras['app'];
  if (app != 'run' && app != 'gym') return 'app';
  if (extras['kind'] != app) return 'kind';
  final id = extras['id'];
  if (id is! String || !_idPattern.hasMatch(id)) return 'id';
  final event = extras['event'];
  if (event is! String || !SiblingEvent.values.any((e) => e.name == event)) {
    return 'event';
  }
  final start = extras['start_ts'];
  final sent = extras['sent_at'];
  if (start is! int || sent is! int) return 'ts';
  if (start <= 0 || sent <= 0) return 'ts';
  final end = extras['end_ts'];
  if (event == 'start') {
    if (end != null) return 'end_ts';
    return null;
  }
  if (end is! int) return 'end_ts';
  if (end <= start) return 'end_before_start';
  // Health Supreme refuses longer sessions (payload): do not send them.
  if (end - start > kSiblingMaxSessionSec) return 'too_long';
  return null;
}

/// How one send came out. [status]: `ok`, `refused` ([reason] is Health
/// Supreme's `caller|payload|storage`), `not_installed`, `error` (no provider,
/// security, other), or `invalid` (the extras broke the contract; never sent).
class SiblingResult {
  const SiblingResult(this.status, [this.reason]);
  final String status;
  final String? reason;
  bool get ok => status == 'ok';

  @override
  String toString() => reason == null ? status : '$status:$reason';
}

/// What native kept about the sync, for Settings.
class SiblingStatus {
  const SiblingStatus({
    required this.installed,
    required this.hsStamp,
    required this.status,
    required this.reason,
    required this.atMs,
    required this.okCount,
    required this.backfillStamp,
  });

  /// Health Supreme is on this phone (read live, not kept).
  final bool installed;

  /// Health Supreme's install time (0 when not installed); a new install or
  /// update changes it, which is when the backfill runs again.
  final int hsStamp;

  /// The last stored result (`ok`, `refused`, `error`) or null before any send.
  final String? status;
  final String? reason;
  final int atMs;

  /// Signals Health Supreme has accepted, ever.
  final int okCount;

  /// The [hsStamp] the last complete backfill ran against; 0 for none.
  final int backfillStamp;

  static SiblingStatus? fromMap(Object? m) {
    if (m is! Map) return null;
    int i(Object? v) => v is num ? v.toInt() : 0;
    return SiblingStatus(
      installed: m['installed'] == true,
      hsStamp: i(m['hsStamp']),
      status: m['status'] as String?,
      reason: m['reason'] as String?,
      atMs: i(m['at']),
      okCount: i(m['ok']),
      backfillStamp: i(m['backfillStamp']),
    );
  }
}

/// The value of Settings' "Health Supreme sync" row: why a session did or did
/// not land.
String describeSiblingStatus(SiblingStatus? s, {required int nowMs}) {
  if (s == null) return 'Unavailable';
  if (!s.installed) return 'Health Supreme not installed';
  final st = s.status;
  if (st == null) return 'Nothing sent yet';
  final ago = s.atMs <= 0 ? '' : ', ${_ago(nowMs - s.atMs)}';
  return switch (st) {
    'ok' => 'OK (${s.okCount} synced$ago)',
    'refused' => 'Refused: ${_refusal(s.reason)}$ago',
    _ => 'Failed: ${_failure(s.reason)}$ago',
  };
}

String _refusal(String? r) => switch (r) {
  'caller' => 'caller or signing cert not recognised',
  'payload' => 'Health Supreme rejected the data',
  'storage' => 'Health Supreme could not store it',
  _ => 'Health Supreme said no',
};

String _failure(String? r) => switch (r) {
  'no_provider' || 'no_reply' => 'Health Supreme is too old, update it',
  'security' => 'blocked by Android',
  _ => r ?? 'unknown error',
};

String _ago(int ms) {
  final m = ms ~/ 60000;
  if (m < 1) return 'just now';
  if (m < 60) return '${m}m ago';
  if (m < 48 * 60) return '${m ~/ 60}h ago';
  return '${m ~/ (24 * 60)}d ago';
}

/// Hands extras to native and reads its kept status.
abstract class SiblingSignalTransport {
  Future<SiblingResult> send(Map<String, Object> extras);
  Future<SiblingStatus?> status();

  /// Remembers that a complete backfill ran against Health Supreme install [stamp].
  Future<void> backfillDone(int stamp);
}

const MethodChannel _channel = MethodChannel('app.gymsupreme/sibling');

class ChannelSiblingSignalTransport implements SiblingSignalTransport {
  const ChannelSiblingSignalTransport();

  @override
  Future<SiblingResult> send(Map<String, Object> extras) async {
    try {
      final r = await _channel.invokeMethod<Object?>('signal', extras);
      if (r is Map) {
        return SiblingResult(
          '${r['status'] ?? 'error'}',
          r['reason'] as String?,
        );
      }
      return const SiblingResult('error', 'no_native');
    } on PlatformException {
      return const SiblingResult('error', 'platform');
    } on MissingPluginException {
      return const SiblingResult('error', 'no_native');
    }
  }

  @override
  Future<SiblingStatus?> status() async {
    try {
      return SiblingStatus.fromMap(
        await _channel.invokeMethod<Object?>('status'),
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> backfillDone(int stamp) async {
    try {
      await _channel.invokeMethod<void>('backfillDone', stamp);
    } on PlatformException {
      // Next launch tries again.
    } on MissingPluginException {
      // No native side (tests).
    }
  }
}

class SiblingSignal {
  SiblingSignal({
    this.app = 'gym',
    SiblingSignalTransport? transport,
    DateTime Function()? now,
  }) : _transport = transport ?? const ChannelSiblingSignalTransport(),
       _now = now ?? DateTime.now;

  final String app;
  final SiblingSignalTransport _transport;
  final DateTime Function() _now;

  Future<SiblingResult> start(String id, DateTime start) =>
      _emit(SiblingEvent.start, id, start, null);

  Future<SiblingResult> end(String id, DateTime start, DateTime end) =>
      _emit(SiblingEvent.end, id, start, end);

  /// After an edit of the session's times: the new [start] and [end].
  Future<SiblingResult> edit(String id, DateTime start, DateTime end) =>
      _emit(SiblingEvent.edit, id, start, end);

  /// A deleted session: its original [start] and [end].
  Future<SiblingResult> delete(String id, DateTime start, DateTime end) =>
      _emit(SiblingEvent.delete, id, start, end);

  /// Native's kept status; null when there is no native side.
  Future<SiblingStatus?> status() async {
    try {
      return await _transport.status();
    } catch (_) {
      return null;
    }
  }

  Future<void> backfillDone(int stamp) async {
    try {
      await _transport.backfillDone(stamp);
    } catch (_) {}
  }

  DateTime get now => _now();

  Future<SiblingResult> _emit(
    SiblingEvent event,
    String id,
    DateTime start,
    DateTime? end,
  ) async {
    try {
      final extras = encodeSiblingSignal(
        app: app,
        id: id,
        event: event,
        start: start,
        end: end,
        sentAt: _now(),
      );
      if (extras == null) return const SiblingResult('invalid');
      return await _transport.send(extras);
    } catch (e) {
      debugPrint('sibling signal: ${event.name} failed ($e)');
      return const SiblingResult('error', 'exception');
    }
  }
}
