import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;

import 'nl_http.dart';
import 'nl_link.dart';

/// Sends daily strength bests to the runner's desk deck (flag `best_sync`;
/// off until turned on in Settings).
///
/// What goes: per local day, the best non-rough `bench_1rm_kg` (1 decimal) of
/// `barbell-bench-press-medium-grip` and the best bodyweight-only `chin_ups`
/// set of `pullups`, up to 183 days back. Only `(day, metric, value,
/// computed_at)`. Never an exercise name, set list, note, body weight or heart
/// rate.
///
/// Own state file (`files/best_sync.json`) and own switch, independent of
/// `CoachSync`. Compares history with what was last confirmed sent and sends
/// only the difference, plus a full window re-send every 24 hours.
class BestSync {
  BestSync({
    required this.http,
    required this.tokens,
    required this.store,
    required this.file,
    this.unlink,
    int Function()? nowMs,
    int Function()? tzOffsetMin,
  }) : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _tzOffsetMin =
           tzOffsetMin ?? (() => DateTime.now().timeZoneOffset.inMinutes),
       _st = _State.read(file);

  final NlHttp http;
  final NlTokenStore tokens;
  final eng.HistoryStore store;

  /// `files/best_sync.json`: app-private and not in the Auto Backup
  /// allowlist, so a restored phone is off until turned on there.
  final File file;

  /// Gives the server key back once everything sent is removed. Null (or
  /// returns false) while another feature still uses the key.
  final Future<bool> Function()? unlink;
  final int Function() _nowMs;
  final int Function() _tzOffsetMin;
  final _State _st;

  /// Contract window: `[today - 183, today]` in the runner's local day.
  static const int kDays = 183;

  /// Everything in the window goes again this often: the server can lose it
  /// without telling Gym (overlay switched off and on in Run, or `CoachSync`
  /// calling `DELETE /v1/overlay/app`).
  static const int kAgainMs = Duration.millisecondsPerDay;

  /// Contract batch limit: `1..200` items per POST.
  static const int kMaxBatch = 200;

  static const String benchExerciseId = 'barbell-bench-press-medium-grip';
  static const String pullupExerciseId = 'pullups';
  static const String benchMetric = 'bench_1rm_kg';
  static const String chinUpMetric = 'chin_ups';

  static const double kBenchMinKg = 1.0;
  static const double kBenchMaxKg = 500.0;
  static const int kChinUpMin = 1;
  static const int kChinUpMax = 100;

  static final RegExp _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  bool get on => _st.on;
  bool get linked => tokens.read() != null;

  /// Turned off, but what was sent is still on the server.
  bool get removing => _st.removing;
  BestSyncResult? get last => _last;
  BestSyncResult? _last;

  Future<BestSyncResult>? _running;
  bool _again = false;

  /// The key is dead or missing: only linking again helps.
  bool get needsLink => !linked || _last == BestSyncResult.unlinked;

  /// Starts clean: what an earlier phone, or a stop that never got through,
  /// left on the server goes first.
  Future<BestSyncResult> turnOn() {
    final was = (_st.on, _st.removing, _st.wipe);
    _st
      ..on = true
      ..removing = false
      ..wipe = true;
    try {
      _st.write(file);
    } on Object {
      _st
        ..on = was.$1
        ..removing = was.$2
        ..wipe = was.$3;
      rethrow;
    }
    return sync();
  }

  /// This phone has a new key. Another phone may have replaced what this one
  /// sent, so sending starts from nothing; a removal just goes on.
  Future<BestSyncResult> relinked() => _st.on ? turnOn() : sync();

  /// Off at once; true when the server has removed everything. False: Gym
  /// tries again on the next start or resume.
  Future<bool> turnOff() async {
    _st
      ..on = false
      ..removing = _st.removing || linked || _st.sent.isNotEmpty;
    try {
      _st.write(file);
    } on Object {
      _forget(); // no file reads as off, also after a restart
    }
    await sync();
    return !_st.removing;
  }

  /// Never throws. One at a time: a call during a run makes it go once more.
  Future<BestSyncResult> sync() {
    final busy = _running;
    if (busy != null) {
      _again = true;
      return busy;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<BestSyncResult> _loop() async {
    BestSyncResult r;
    do {
      _again = false;
      try {
        r = _st.removing ? await _remove() : await _send();
      } on eng.NlOffline {
        r = BestSyncResult.offline;
      } on Object {
        r = BestSyncResult.failed;
      }
    } while (_again);
    // Another phone may have the key now. Noted here, so the next key starts
    // clean even if the link screen never gets to say it is linked.
    if (r == BestSyncResult.unlinked && linked && _st.on && !_st.wipe) {
      _st.wipe = true;
      try {
        _st.write(file);
      } on Object {
        // Still true until Gym closes; relinked() asks for it as well.
      }
    }
    return _last = r;
  }

  Future<BestSyncResult> _remove() async {
    final no = await _wipe(forSend: false);
    if (no != null) return no;
    // Turned on again meanwhile: the next round sends, and needs the key.
    if (_st.on) return BestSyncResult.off;
    _st
      ..removing = false
      ..wipe = false
      ..fullSendAtMs = null
      ..sent.clear();
    try {
      _st.write(file);
    } on Object {
      _forget();
    }
    await unlink?.call();
    return BestSyncResult.off;
  }

  /// Removes all Gym bests on the server. Null when confirmed gone. A dead
  /// key removes nothing, so that is never taken for "gone".
  ///
  /// Per contract, `DELETE /v1/gym/bests` works even with the server switch
  /// off; 404 only means an older server without the route. During removal
  /// (`forSend: false`), 404 is never taken as "gone". During a clean start
  /// (`forSend: true`), 404 means not taken yet.
  Future<BestSyncResult?> _wipe({required bool forSend}) async {
    final t = tokens.read();
    if (t == null) return BestSyncResult.unlinked;
    final r = await http.send('DELETE', ['v1', 'gym', 'bests'], token: t);
    if (r.ok) return null;
    if (r.status == 401) return BestSyncResult.unlinked;
    if (r.status == 404 && forSend) return BestSyncResult.notTaken;
    return BestSyncResult.failed;
  }

  void _forget() {
    if (file.existsSync()) file.deleteSync();
  }

  Future<BestSyncResult> _send() async {
    if (!_st.on) return BestSyncResult.off;
    final t = tokens.read();
    if (t == null) return BestSyncResult.unlinked;

    if (_st.wipe) {
      final no = await _wipe(forSend: true);
      if (no != null) return no;
      if (!_st.on) return BestSyncResult.off;
      _st
        ..wipe = false
        ..fullSendAtMs = null
        ..sent.clear()
        ..write(file);
    }

    // Read live workouts and deleted uuids before touching anything. A failed
    // read throws to _loop() as `failed` and removes nothing.
    final workouts = store.workouts();
    final deleted = store.deletedWorkoutUuids();

    // An empty store (neither live workouts nor soft-deleted ones, e.g. a
    // failed restore) must never remove previously sent days.
    if (workouts.isEmpty && deleted.isEmpty) {
      return BestSyncResult.ok;
    }

    final now = _nowMs();
    final tz = _tzOffsetMin();
    final today = _localDay(now, tz);
    final oldest = today.subtract(const Duration(days: kDays));
    final todayStr = _isoDay(today);
    final oldestStr = _isoDay(oldest);

    final current = dailyBests(workouts, nowMs: now, tzOffsetMin: tz);

    // Days that aged past the 183-day window are dropped from state without
    // sending tombstones.
    var pruned = false;
    for (final key in _st.sent.keys.toList()) {
      final day = _keyDay(key);
      if (day.compareTo(oldestStr) < 0 || day.compareTo(todayStr) > 0) {
        _st.sent.remove(key);
        pruned = true;
      }
    }
    if (pruned) _st.write(file);

    final fullDue =
        _st.fullSendAtMs == null ||
        now < _st.fullSendAtMs! ||
        now - _st.fullSendAtMs! >= kAgainMs;

    final changes = <_Change>[];
    for (final e in current.entries) {
      final hadBefore = _st.sent.containsKey(e.key);
      final had = _st.sent[e.key];
      if (!fullDue && hadBefore && had != null && had == e.value) continue;
      changes.add(_Change(e.key, e.value, hadBefore: hadBefore, prev: had));
    }
    for (final e in _st.sent.entries) {
      if (!current.containsKey(e.key)) {
        changes.add(_Change(e.key, null, hadBefore: true, prev: e.value));
      }
    }

    if (changes.isEmpty) return BestSyncResult.ok;

    changes.sort((a, b) => a.key.compareTo(b.key));

    var refused = false;
    for (var i = 0; i < changes.length; i += kMaxBatch) {
      final end = i + kMaxBatch < changes.length
          ? i + kMaxBatch
          : changes.length;
      final batch = changes.sublist(i, end);

      // For days already confirmed sent, clear the known value before sending:
      // if a delete or edit lands on the server and the answer is lost, a
      // later undo or revert still resends the restored value. Never add a
      // brand-new key before confirmation, so a 404 or offline run never
      // causes a tombstone for an unsent day.
      var marked = false;
      for (final c in batch) {
        if (c.hadBefore && _st.sent[c.key] != null) {
          _st.sent[c.key] = null;
          marked = true;
        }
      }
      if (marked) _st.write(file);

      final res = await _postBatch(batch, t, isSplit: false);
      if (res.refused) refused = true;
      if (res.stop != null) return res.stop!;
    }
    if (fullDue && !refused && _st.on) {
      _st
        ..fullSendAtMs = now
        ..write(file);
    }
    return refused ? BestSyncResult.refused : BestSyncResult.ok;
  }

  /// Posts [batch]. When a multi-item batch has both accepted and rejected
  /// items (for example, a boundary day outside the server's timezone window
  /// alongside valid days), binary-splits it so accepted days are still
  /// recorded in `_st.sent` and can be tombstoned if deleted later.
  Future<({BestSyncResult? stop, bool refused})> _postBatch(
    List<_Change> batch,
    String token, {
    required bool isSplit,
  }) async {
    final at = _iso(_nowMs());
    final body = <String, Object?>{
      'items': [
        for (final c in batch)
          <String, Object?>{
            'day': _keyDay(c.key),
            'metric': _keyMetric(c.key),
            'value': c.value,
            'computed_at': at,
          },
      ],
    };

    final r = await http.send(
      'POST',
      ['v1', 'gym', 'bests'],
      token: token,
      body: body,
    );
    if (r.status == 404) {
      if (!isSplit) _restorePrev(batch);
      return (stop: BestSyncResult.notTaken, refused: false);
    }
    if (r.status == 401) {
      if (!isSplit) _restorePrev(batch);
      return (stop: BestSyncResult.unlinked, refused: false);
    }
    if (r.status == 422) {
      if (!isSplit) _restorePrev(batch);
      return (stop: _st.on ? null : BestSyncResult.off, refused: true);
    }
    if (!r.ok) return (stop: BestSyncResult.failed, refused: false);

    final j = r.json;
    if (j is! Map || j['status'] != 'ok') {
      return (stop: BestSyncResult.failed, refused: false);
    }
    final applied = j['applied'] is num ? (j['applied'] as num).toInt() : 0;
    final stale = j['stale'] is num ? (j['stale'] as num).toInt() : 0;
    final rejected = j['rejected'] is num ? (j['rejected'] as num).toInt() : 0;

    if (rejected == 0) {
      for (final c in batch) {
        if (c.value == null) {
          _st.sent.remove(c.key);
        } else {
          _st.sent[c.key] = c.value;
        }
      }
      _st.write(file);
      return (stop: _st.on ? null : BestSyncResult.off, refused: false);
    }

    if (!_st.on) return (stop: BestSyncResult.off, refused: true);
    if (batch.length > 1 && applied + stale > 0) {
      final mid = batch.length ~/ 2;
      final left = await _postBatch(
        batch.sublist(0, mid),
        token,
        isSplit: true,
      );
      if (left.stop != null) return (stop: left.stop, refused: true);
      final right = await _postBatch(batch.sublist(mid), token, isSplit: true);
      if (right.stop != null) return (stop: right.stop, refused: true);
      return (stop: null, refused: left.refused || right.refused);
    }
    return (stop: null, refused: true);
  }

  void _restorePrev(List<_Change> batch) {
    var changed = false;
    for (final c in batch) {
      if (c.hadBefore && c.prev != null && _st.sent.containsKey(c.key)) {
        _st.sent[c.key] = c.prev;
        changed = true;
      }
    }
    if (changed) _st.write(file);
  }

  /// Daily bests in `[today - kDays, today]` from [workouts].
  /// Keys are `'$day|$metric'`; values are `double` (1 decimal) for
  /// [benchMetric] and `int` for [chinUpMetric].
  static Map<String, num> dailyBests(
    Iterable<eng.WorkoutRecord> workouts, {
    required int nowMs,
    required int tzOffsetMin,
  }) {
    final today = _localDay(nowMs, tzOffsetMin);
    final oldest = today.subtract(const Duration(days: kDays));

    final benchGrams = <String, double>{};
    final chinUps = <String, int>{};

    for (final w in workouts) {
      final d = w.localStart;
      final day = DateTime.utc(d.year, d.month, d.day);
      if (day.isBefore(oldest) || day.isAfter(today)) continue;
      final dayStr = _isoDay(day);

      for (final s in w.sets) {
        if (s.skipped || s.kind != eng.SetKind.reps) continue;
        if (s.exerciseId == benchExerciseId) {
          final est = eng.e1rm(s.loadG, s.reps);
          if (est == null || est.rough) continue;
          final kg = _round1(est.kg);
          if (kg < kBenchMinKg || kg > kBenchMaxKg) continue;
          final prev = benchGrams[dayStr];
          if (prev == null || est.grams > prev) {
            benchGrams[dayStr] = est.grams;
          }
        } else if (s.exerciseId == pullupExerciseId) {
          // Bodyweight only: weighted (loadG > 0) and assisted (loadG < 0)
          // sets are left out.
          if (s.loadG != null && s.loadG != 0) continue;
          final reps = s.reps;
          if (reps == null || reps < kChinUpMin || reps > kChinUpMax) continue;
          final prev = chinUps[dayStr];
          if (prev == null || reps > prev) {
            chinUps[dayStr] = reps;
          }
        }
      }
    }

    final out = <String, num>{};
    for (final e in benchGrams.entries) {
      out['${e.key}|$benchMetric'] = _round1(e.value / 1000);
    }
    for (final e in chinUps.entries) {
      out['${e.key}|$chinUpMetric'] = e.value;
    }
    return out;
  }

  static DateTime _localDay(int ms, int tzOffsetMin) {
    final d = DateTime.fromMillisecondsSinceEpoch(
      ms + tzOffsetMin * 60000,
      isUtc: true,
    );
    return DateTime.utc(d.year, d.month, d.day);
  }

  static String _isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _iso(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

  static double _round1(double v) => (v * 10).round() / 10;

  static String _keyDay(String key) => key.substring(0, key.indexOf('|'));

  static String _keyMetric(String key) => key.substring(key.indexOf('|') + 1);
}

/// How the last run came out.
enum BestSyncResult { ok, off, offline, unlinked, notTaken, refused, failed }

class _Change {
  const _Change(
    this.key,
    this.value, {
    required this.hadBefore,
    required this.prev,
  });

  final String key;
  final num? value;
  final bool hadBefore;
  final num? prev;
}

class _State {
  bool on = false;
  bool removing = false;

  /// The server may hold bests this file does not know: remove all first.
  bool wipe = false;

  /// Time (epoch ms) of the last full window send where every batch succeeded.
  int? fullSendAtMs;

  /// `'$day|$metric'` -> last confirmed value, or `null` when an edit/delete
  /// of a previously sent key is in flight.
  final Map<String, num?> sent = {};

  static _State read(File f) {
    final s = _State();
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map;
      s
        ..on = j['on'] == true
        ..removing = j['removing'] == true
        ..wipe = j['wipe'] == true;
      final fullAt = j['full_send_at_ms'];
      if (fullAt is int) s.fullSendAtMs = fullAt;
      final raw = j['sent'];
      if (raw is Map) {
        for (final e in raw.entries) {
          final k = '${e.key}';
          final sep = k.indexOf('|');
          if (sep <= 0) continue;
          final day = k.substring(0, sep);
          final metric = k.substring(sep + 1);
          final v = e.value;
          if (BestSync._dayPattern.hasMatch(day) &&
              (metric == BestSync.benchMetric ||
                  metric == BestSync.chinUpMetric) &&
              v is num?) {
            s.sent[k] = v;
          }
        }
      }
    } on Object {
      // No file yet, or a broken one: what could be read stands.
    }
    return s;
  }

  void write(File f) {
    final tmp = File('${f.path}.tmp')
      ..writeAsStringSync(
        jsonEncode({
          'v': 1,
          'on': on,
          'removing': removing,
          'wipe': wipe,
          'full_send_at_ms': fullSendAtMs,
          'sent': sent,
        }),
        flush: true,
      );
    tmp.renameSync(f.path);
  }
}
