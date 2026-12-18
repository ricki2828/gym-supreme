import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Health Supreme -> Gym session strain, contract v1
/// (`test/fixtures/session_strain_v1.json`).
///
/// Health Supreme scores a gym session's window from band heart rate and
/// pushes the result to Gym's local provider (Kotlin, caller-verified). Kotlin
/// appends the validated payload to a native queue; Dart drains it here,
/// re-validates with the same rules, and keeps the values in a store of its own
/// (a JSON file, not the workout schema). Screens only ever read the store.
const int kSessionStrainVersion = 1;

/// Slack for clocks that disagree, seconds (contract `rules.skew`).
const int kStrainSkewSec = 300;
const int kStrainMaxSessionSec = 24 * 3600;
const int kStrainKeepDays = 120;

/// The "waiting for band" note shows for this long after a workout ends.
const int kStrainWaitingMs = 24 * 3600 * 1000;

final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

/// One scored window.
@immutable
class SessionStrain {
  const SessionStrain({
    required this.id,
    required this.startTs,
    required this.endTs,
    required this.strain,
    required this.covered,
    required this.isFinal,
    required this.scoredAt,
    this.avgHr,
  });

  /// The workout `uuid` Gym gave Health Supreme in the sibling signal.
  final String id;
  final int startTs;
  final int endTs;

  /// 0..21.
  final double strain;

  /// Share of the window with band heart rate, 0.8..1.0.
  final double covered;
  final int? avgHr;
  final bool isFinal;

  /// Epoch seconds; the later one wins.
  final int scoredAt;

  /// Under 95% covered: shown with a `~`.
  bool get approximate => covered < 0.95;

  /// `11.4`, or `~11.4` when [approximate].
  String get label => '${approximate ? '~' : ''}${strain.toStringAsFixed(1)}';

  Map<String, Object> toJson() => {
    'id': id,
    'start_ts': startTs,
    'end_ts': endTs,
    'strain': strain,
    'covered': covered,
    'avg_hr': ?avgHr,
    'final': isFinal,
    'scored_at': scoredAt,
  };

  @override
  bool operator ==(Object other) =>
      other is SessionStrain &&
      other.id == id &&
      other.startTs == startTs &&
      other.endTs == endTs &&
      other.strain == strain &&
      other.covered == covered &&
      other.avgHr == avgHr &&
      other.isFinal == isFinal &&
      other.scoredAt == scoredAt;

  @override
  int get hashCode => Object.hash(
    id,
    startTs,
    endTs,
    strain,
    covered,
    avgHr,
    isFinal,
    scoredAt,
  );
}

int? _int(Object? v) => v is int ? v : null;

/// The record when [extras] satisfy the contract at [nowSec], else null.
/// [app] (when set) must also equal the payload's `app`: Gym passes `gym`, so
/// a payload meant for Run is dropped, while the bare contract (the fixture)
/// accepts both.
SessionStrain? decodeSessionStrain(
  Map<String, Object?> extras, {
  required int nowSec,
  String? app,
}) {
  if (_int(extras['v']) != kSessionStrainVersion) return null;
  final a = extras['app'];
  if (a != 'run' && a != 'gym') return null;
  if (app != null && a != app) return null;
  final id = extras['id'];
  if (id is! String || !_idPattern.hasMatch(id)) return null;
  final start = _int(extras['start_ts']);
  final end = _int(extras['end_ts']);
  final scoredAt = _int(extras['scored_at']);
  final sentAt = _int(extras['sent_at']);
  if (start == null || end == null || scoredAt == null || sentAt == null) {
    return null;
  }
  if (start <= 0 || end <= start || end - start > kStrainMaxSessionSec) {
    return null;
  }
  final limit = nowSec + kStrainSkewSec;
  if (start > limit || end > limit || scoredAt > limit || sentAt > limit) {
    return null;
  }
  if (scoredAt <= 0 || sentAt <= 0) return null;
  final strain = extras['strain'];
  if (strain is! num || !strain.isFinite) return null;
  if (strain < 0 || strain > 21) return null;
  final covered = extras['covered'];
  if (covered is! num || !covered.isFinite) return null;
  if (covered < 0.8 || covered > 1.0) return null;
  final hasAvg = extras.containsKey('avg_hr') && extras['avg_hr'] != null;
  final avgHr = _int(extras['avg_hr']);
  if (hasAvg && (avgHr == null || avgHr < 30 || avgHr > 250)) return null;
  final isFinal = extras['final'];
  if (isFinal is! bool) return null;
  return SessionStrain(
    id: id,
    startTs: start,
    endTs: end,
    strain: strain == 0 ? 0.0 : strain.toDouble(), // -0.0 -> 0.0
    covered: covered.toDouble(),
    avgHr: avgHr,
    isFinal: isFinal,
    scoredAt: scoredAt,
  );
}

/// A record read back from the store file: the stored shape, not the wire one.
SessionStrain? _fromStored(Object? j) {
  if (j is! Map) return null;
  final id = j['id'];
  final start = _int(j['start_ts']);
  final end = _int(j['end_ts']);
  final scoredAt = _int(j['scored_at']);
  final strain = j['strain'];
  final covered = j['covered'];
  final isFinal = j['final'];
  if (id is! String || !_idPattern.hasMatch(id)) return null;
  if (start == null || end == null || scoredAt == null) return null;
  if (strain is! num || !strain.isFinite || strain < 0 || strain > 21) {
    return null;
  }
  if (covered is! num || !covered.isFinite || covered < 0.8 || covered > 1.0) {
    return null;
  }
  if (isFinal is! bool) return null;
  final avg = _int(j['avg_hr']);
  return SessionStrain(
    id: id,
    startTs: start,
    endTs: end,
    strain: strain == 0 ? 0.0 : strain.toDouble(),
    covered: covered.toDouble(),
    avgHr: avg,
    isFinal: isFinal,
    scoredAt: scoredAt,
  );
}

/// Where the store keeps its JSON.
abstract class StrainStorage {
  Future<String?> read();
  Future<void> write(String json);
}

class MemoryStrainStorage implements StrainStorage {
  MemoryStrainStorage([this.text]);
  String? text;
  @override
  Future<String?> read() async => text;
  @override
  Future<void> write(String json) async => text = json;
}

/// A file, replaced atomically (temp file, then rename).
class FileStrainStorage implements StrainStorage {
  FileStrainStorage(this.file);
  final File file;
  static int _seq = 0;

  @override
  Future<String?> read() async {
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> write(String json) async {
    await file.parent.create(recursive: true);
    // Unique per save, and gone again if the save fails.
    final tmp = File('${file.path}.${_seq++}.tmp');
    try {
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(file.path);
    } on Object {
      try {
        if (await tmp.exists()) await tmp.delete();
      } on Object {
        // nothing more to do
      }
      rethrow;
    }
  }
}

/// session id -> latest strain. Last write wins by `scored_at` (equal: the
/// later arrival). Its own file, so the workout schema never changes. Listen to
/// repaint a screen when a value arrives.
class SessionStrainStore extends ChangeNotifier {
  SessionStrainStore._(this._storage, this._nowSec);

  final StrainStorage _storage;
  final int Function() _nowSec;
  final Map<String, SessionStrain> _byId = {};

  /// Whether Health Supreme is installed (set by [SessionStrainSync]); only the
  /// "waiting for band" note reads it.
  bool _hsInstalled = false;
  bool get hsInstalled => _hsInstalled;
  set hsInstalled(bool v) {
    if (v == _hsInstalled) return;
    _hsInstalled = v;
    notifyListeners();
  }

  /// Loads [storage], drops what is unreadable and what is older than
  /// [kStrainKeepDays]. A broken file reads as empty, never as an error.
  static Future<SessionStrainStore> open(
    StrainStorage storage, {
    int Function()? nowSec,
  }) async {
    final s = SessionStrainStore._(
      storage,
      nowSec ?? () => DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    try {
      final raw = await storage.read();
      if (raw != null) {
        final j = jsonDecode(raw);
        final list = j is Map ? j['items'] : null;
        if (list is List) {
          for (final item in list) {
            final r = _fromStored(item);
            if (r != null) s._byId[r.id] = r;
          }
        }
      }
    } on Object catch (e) {
      debugPrint('session strain: store unreadable ($e)');
    }
    // Never throws: a store that cannot tidy itself still opens.
    try {
      if (s._prune()) await s._write(s._byId);
    } on Object catch (e) {
      debugPrint('session strain: prune not saved ($e)');
    }
    return s;
  }

  SessionStrain? of(String id) => _byId[id];

  int get length => _byId.length;

  bool _prune() {
    final cutoff = _nowSec() - kStrainKeepDays * 86400;
    final before = _byId.length;
    _byId.removeWhere((_, r) => r.scoredAt < cutoff);
    return _byId.length != before;
  }

  Future<void> _tail = Future.value();

  /// One mutation at a time, in call order; a failure never wedges the next.
  Future<T> _serial<T>(Future<T> Function() f) {
    final run = _tail.then((_) => f());
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Stores [s] unless a newer score is already held (or it is older than the
  /// keep window). Runs in order with [remove]; everything is computed from
  /// the state when its turn starts. The file is written first and memory
  /// changes only when that worked, so a failed write leaves both as they were
  /// and throws. Completes once the file is written (callers ack the native
  /// queue only after that). True when the value held for the id changed.
  Future<bool> apply(SessionStrain s) => _serial(() async {
    final held = _byId[s.id];
    if (held != null && s.scoredAt < held.scoredAt) return false;
    final cutoff = _nowSec() - kStrainKeepDays * 86400;
    if (s.scoredAt < cutoff) return false;
    final next = Map<String, SessionStrain>.of(_byId)..[s.id] = s;
    next.removeWhere((_, r) => r.scoredAt < cutoff);
    final evicted = next.length != _byId.length + (held == null ? 1 : 0);
    await _write(next);
    _byId
      ..clear()
      ..addAll(next);
    final changed = held != s;
    if (changed || evicted) notifyListeners();
    return changed;
  });

  /// The workout was deleted: forget its value and return it (null: none), so
  /// an UNDO can put it back (Health Supreme does not resend an unchanged
  /// score). In order with [apply]: a score still being written for this id
  /// is removed after it lands. A failed write puts the value back and throws.
  Future<SessionStrain?> remove(String id) => _serial(() async {
    final held = _byId[id];
    if (held == null) return null;
    final next = Map<String, SessionStrain>.of(_byId)..remove(id);
    await _write(next);
    _byId.remove(id);
    notifyListeners();
    return held;
  });

  Future<void> _write(Map<String, SessionStrain> items) {
    final text = jsonEncode({
      'v': 1,
      'items': [for (final r in items.values) r.toJson()],
    });
    return _storage.write(text);
  }
}

/// One accepted payload waiting in the native queue.
class StrainEntry {
  const StrainEntry(this.seq, this.json);
  final int seq;
  final String json;
}

/// Dart's end of the native queue.
abstract class StrainTransport {
  Future<List<StrainEntry>> peek();
  Future<void> ack(int throughSeq);
  Future<bool> hsInstalled();

  /// Called when Kotlin accepted something while the app is running.
  set onPoke(void Function()? fn);
}

const MethodChannel _channel = MethodChannel('app.gymsupreme/strain');

class ChannelStrainTransport implements StrainTransport {
  ChannelStrainTransport() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'poke') _poke?.call();
      return null;
    });
  }

  void Function()? _poke;

  @override
  set onPoke(void Function()? fn) => _poke = fn;

  @override
  Future<List<StrainEntry>> peek() async {
    final raw = await _channel.invokeMethod<List<Object?>>('peek');
    final out = <StrainEntry>[];
    for (final e in raw ?? const <Object?>[]) {
      if (e is Map && e['seq'] is int && e['json'] is String) {
        out.add(StrainEntry(e['seq'] as int, e['json'] as String));
      }
    }
    return out;
  }

  @override
  Future<void> ack(int throughSeq) =>
      _channel.invokeMethod<void>('ack', {'seq': throughSeq});

  @override
  Future<bool> hsInstalled() async {
    try {
      return await _channel.invokeMethod<bool>('hs_installed') ?? false;
    } on Object {
      return false;
    }
  }
}

/// Drains the native queue into the [SessionStrainStore]: on start, on resume
/// and when Kotlin pokes. Never throws. An entry that fails validation is
/// dropped (acked) so it cannot block the queue; an entry whose write failed
/// is not acked, so it is retried.
class SessionStrainSync {
  SessionStrainSync({
    required this.store,
    required this.transport,
    int Function()? nowSec,
  }) : _nowSec =
           nowSec ?? (() => DateTime.now().millisecondsSinceEpoch ~/ 1000) {
    transport.onPoke = () => unawaited(drain());
  }

  final SessionStrainStore store;
  final StrainTransport transport;
  final int Function() _nowSec;
  Future<int>? _inflight;
  bool _again = false;

  /// Reads whether Health Supreme is installed, then drains.
  Future<void> start() async {
    store.hsInstalled = await transport.hsInstalled();
    await drain();
  }

  /// Number of values stored this pass.
  Future<int> drain() async {
    final running = _inflight;
    if (running != null) {
      // Coalesced: one more pass will run, and this caller waits for it.
      _again = true;
      await running;
      return 0;
    }
    final run = _drainLoop();
    _inflight = run;
    return run;
  }

  Future<int> _drainLoop() async {
    var stored = 0;
    try {
      do {
        _again = false;
        try {
          stored += await _pass();
        } on Object catch (e) {
          // A transient error (peek, ack) ends this pass, not a pending one.
          debugPrint('session strain: drain failed ($e)');
        }
      } while (_again);
    } finally {
      _inflight = null;
    }
    return stored;
  }

  Future<int> _pass() async {
    final entries = await transport.peek();
    if (entries.isEmpty) return 0;
    var stored = 0;
    var through = 0;
    for (final e in entries) {
      final r = _decode(e.json);
      if (r != null) {
        try {
          if (await store.apply(r)) stored++;
        } on Object {
          break; // not stored: leave it (and everything after it) queued
        }
      }
      through = e.seq;
    }
    if (through > 0) await transport.ack(through);
    return stored;
  }

  SessionStrain? _decode(String json) {
    try {
      final j = jsonDecode(json);
      if (j is! Map) return null;
      return decodeSessionStrain(
        {for (final e in j.entries) '${e.key}': e.value as Object?},
        nowSec: _nowSec(),
        app: 'gym',
      );
    } on Object {
      return null;
    }
  }
}

/// Whether to show "waiting for band": no value yet, Health Supreme is there
/// to score it, and the workout ended less than 24 hours ago.
bool strainWaiting({
  required SessionStrain? strain,
  required bool hsInstalled,
  required int endedAtMs,
  required int nowMs,
}) => strain == null && hsInstalled && nowMs - endedAtMs < kStrainWaitingMs;
