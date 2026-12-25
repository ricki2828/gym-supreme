import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;

import 'nl_http.dart';
import 'nl_link.dart';

/// Sends finished sessions to the runner's coach, so it can plan runs around
/// them (flag `coach_sync`; off until he turns it on in Settings).
///
/// What goes: start, end, and whether legs were trained. Never an exercise,
/// a weight, a note or heart rate. Contract: run-solo
/// companion-server/OVERLAY_API.md, `PUT|DELETE /v1/gym/session/{op_id}`.
///
/// There is no queue of events. Each run compares history with what was sent
/// last and sends the difference, so finish, edit, delete, undo and a missed
/// connection all take the same path.
class CoachSync {
  CoachSync({
    required this.http,
    required this.tokens,
    required this.store,
    required this.catalog,
    required this.file,
    this.unlink,
    int Function()? nowMs,
  }) : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _st = _State.read(file);

  final NlHttp http;
  final NlTokenStore tokens;
  final eng.HistoryStore store;
  final eng.Catalog catalog;

  /// `files/coach_sync.json`: app-private and not in the Auto Backup
  /// allowlist, so a restored phone is off until he says yes there.
  final File file;

  /// Gives the server key back once everything sent is removed. Null when
  /// another feature still uses the key.
  final Future<bool> Function()? unlink;
  final int Function() _nowMs;
  final _State _st;

  /// The coach looks at last week and on; older sessions change nothing.
  static const int kDays = 14;

  /// Everything in the window goes again this often: the server forgets it
  /// when he turns the overlay off and on in Run, and cannot tell Gym.
  static const int kAgainMs = Duration.millisecondsPerDay;

  /// Sets on leg exercises that make it a leg day (a full-body session
  /// counts; one set of calf raises does not).
  static const int kLegSets = 3;
  static const Set<String> _legs = {'quads', 'hamstrings', 'glutes', 'calves'};
  static final RegExp _id = RegExp(r'^[A-Za-z0-9-]{8,60}$');

  bool get on => _st.on;
  bool get linked => tokens.read() != null;

  /// Turned off, but what was sent is still on the server.
  bool get removing => _st.removing;
  CoachSyncResult? get last => _last;
  CoachSyncResult? _last;

  Future<CoachSyncResult>? _running;
  bool _again = false;

  /// The key is dead or missing: only linking again helps.
  bool get needsLink => !linked || _last == CoachSyncResult.unlinked;

  /// Starts clean: what an earlier phone, or a stop that never got through,
  /// left on the server goes first.
  Future<CoachSyncResult> turnOn() {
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
  Future<CoachSyncResult> relinked() => _st.on ? turnOn() : sync();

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
  Future<CoachSyncResult> sync() {
    final busy = _running;
    if (busy != null) {
      _again = true;
      return busy;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<CoachSyncResult> _loop() async {
    CoachSyncResult r;
    do {
      _again = false;
      try {
        r = _st.removing ? await _remove() : await _send();
      } on eng.NlOffline {
        r = CoachSyncResult.offline;
      } on Object {
        r = CoachSyncResult.failed;
      }
    } while (_again);
    // Another phone may have the key now. Noted here, so the next key starts
    // clean even if the link screen never gets to say it is linked.
    if (r == CoachSyncResult.unlinked && linked && _st.on && !_st.wipe) {
      _st.wipe = true;
      try {
        _st.write(file);
      } on Object {
        // Still true until Gym closes; relinked() asks for it as well.
      }
    }
    return _last = r;
  }

  Future<CoachSyncResult> _remove() async {
    final no = await _wipe();
    if (no != null) return no;
    // Turned on again meanwhile: the next round sends, and needs the key.
    if (_st.on) return CoachSyncResult.off;
    _st
      ..removing = false
      ..wipe = false
      ..sent.clear();
    try {
      _st.write(file);
    } on Object {
      _forget();
    }
    await unlink?.call();
    return CoachSyncResult.off;
  }

  /// Removes all Gym ever sent, from any phone. Null when it is gone. A dead
  /// key removes nothing, so that is never taken for "gone".
  Future<CoachSyncResult?> _wipe() async {
    final t = tokens.read();
    if (t == null) return CoachSyncResult.unlinked;
    final r = await http.send('DELETE', ['v1', 'overlay', 'app'], token: t);
    // Never a 404 from the server itself, so that is not "gone" either.
    if (r.ok) return null;
    return r.status == 401 ? CoachSyncResult.unlinked : CoachSyncResult.failed;
  }

  void _forget() {
    if (file.existsSync()) file.deleteSync();
  }

  Future<CoachSyncResult> _send() async {
    if (!_st.on) return CoachSyncResult.off;
    final t = tokens.read();
    if (t == null) return CoachSyncResult.unlinked;

    if (_st.wipe) {
      final no = await _wipe();
      if (no != null) return no;
      if (!_st.on) return CoachSyncResult.off;
      _st
        ..wipe = false
        ..sent.clear()
        ..write(file);
    }

    // Only what he deleted. A session that is merely not here (a restore that
    // failed, an empty store) is never removed from the server.
    final gone = store.deletedWorkoutUuids().toSet();
    for (final uuid in _st.sent.keys.where(gone.contains).toList()) {
      // Noted first: if the answer is lost and he undoes the delete, the
      // session is not taken for one the server still has.
      _st
        ..sent[uuid] = _Sent(_st.sent[uuid]!.n, '', 0)
        ..write(file);
      final r = await http.send('DELETE', _path(uuid), token: t);
      if (!r.ok) return _stop(r.status);
      _st
        ..sent.remove(uuid)
        ..write(file);
      if (!_st.on) return CoachSyncResult.off;
    }

    var refused = false;
    final now = _nowMs();
    for (final listed in store.workouts()) {
      if (listed.endedAtMs < now - kDays * Duration.millisecondsPerDay) {
        continue;
      }
      // Read again just before sending: it may have changed meanwhile.
      final w = store.workout(listed.uuid);
      if (w == null || !_id.hasMatch(w.uuid) || !_spanOk(w)) continue;
      final body = <String, Object?>{
        'start': _iso(w.startedAtMs),
        'end': _iso(w.endedAtMs),
        'legs': isLegs(w, catalog),
      };
      final key = jsonEncode(body);
      final had = _st.sent[w.uuid];
      if (had != null &&
          had.key == key &&
          now >= had.atMs &&
          now - had.atMs < kAgainMs) {
        continue;
      }
      // Noted before it goes: if the answer never comes, a later delete still
      // knows there may be a copy.
      _st
        ..sent[w.uuid] = _Sent(had?.n ?? 0, '', 0)
        ..write(file);
      switch (await _put(w.uuid, body, key, t)) {
        case _Put.taken:
          break;
        case _Put.refused:
          refused = true;
        case _Put.failed:
          return _stop(_status);
      }
      if (!_st.on) return CoachSyncResult.off;
    }
    return refused ? CoachSyncResult.refused : CoachSyncResult.ok;
  }

  int _status = 0;

  /// The server never brings a deleted session back under its old id. So
  /// when he undoes a delete, it says `deleted`, and the next id is used.
  Future<_Put> _put(
    String uuid,
    Map<String, Object?> body,
    String key,
    String t,
  ) async {
    for (var tries = 0; tries < 10; tries++) {
      final r = await http.send('PUT', _path(uuid), token: t, body: body);
      _status = r.status;
      if (r.status == 422) return _Put.refused;
      if (!r.ok) return _Put.failed;
      final n = _st.sent[uuid]!.n;
      final j = r.json;
      final answer = j is Map ? j['status'] : null;
      if (answer == 'applied') {
        _st
          ..sent[uuid] = _Sent(n, key, _nowMs())
          ..write(file);
        return _Put.taken;
      }
      // Refused (say this phone's clock is ahead): offered again next time.
      if (answer != 'deleted') return _Put.refused;
      _st
        ..sent[uuid] = _Sent(n + 1, '', 0)
        ..write(file);
    }
    return _Put.refused;
  }

  CoachSyncResult _stop(int status) {
    if (status == 404) {
      // Overlay off, or the coach does not take sessions yet: once it does,
      // everything goes again.
      for (final e in _st.sent.entries.toList()) {
        _st.sent[e.key] = _Sent(e.value.n, '', 0);
      }
      _st.write(file);
      return CoachSyncResult.notTaken;
    }
    return status == 401 ? CoachSyncResult.unlinked : CoachSyncResult.failed;
  }

  List<String> _path(String uuid) => [
    'v1',
    'gym',
    'session',
    '$uuid-${_st.sent[uuid]!.n}',
  ];

  static bool _spanOk(eng.WorkoutRecord w) =>
      w.endedAtMs > w.startedAtMs &&
      w.endedAtMs - w.startedAtMs <= Duration.millisecondsPerDay;

  static String _iso(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

  static bool isLegs(eng.WorkoutRecord w, eng.Catalog catalog) {
    var n = 0;
    for (final s in w.sets) {
      final e = catalog.exercise(s.exerciseId);
      final legs = e == null
          ? w.typeId == 'legs'
          : e.primary.any(_legs.contains);
      if (!s.skipped && legs) n++;
    }
    return n >= kLegSets;
  }
}

/// How the last run came out.
enum CoachSyncResult { ok, off, offline, unlinked, notTaken, refused, failed }

enum _Put { taken, refused, failed }

class _Sent {
  const _Sent(this.n, this.key, this.atMs);

  /// Part of the id on the server; rises when an undo needs a new one.
  final int n;

  /// What the server last took; '' = not known.
  final String key;
  final int atMs;
}

class _State {
  bool on = false;
  bool removing = false;

  /// The server may hold sessions this file does not know: remove all first.
  bool wipe = false;
  final Map<String, _Sent> sent = {};

  static _State read(File f) {
    final s = _State();
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map;
      s
        ..on = j['on'] == true
        ..removing = j['removing'] == true
        ..wipe = j['wipe'] == true;
      for (final e in (j['sent'] as Map).entries) {
        final v = e.value as List;
        s.sent['${e.key}'] = _Sent(v[0] as int, v[1] as String, v[2] as int);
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
          'sent': {
            for (final e in sent.entries)
              e.key: [e.value.n, e.value.key, e.value.atMs],
          },
        }),
        flush: true,
      );
    tmp.renameSync(f.path);
  }
}
