import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;

import 'nl_http.dart';

/// Where the device token lives: on this phone only, in a private file that
/// the Auto Backup allowlist does not include (res/xml/*_rules.xml name only
/// the snapshot and the counters). Never in the database, never in the build.
abstract interface class NlTokenStore {
  String? read();
  void write(String token);
  void clear();
}

class MemoryNlTokenStore implements NlTokenStore {
  String? _t;
  @override
  String? read() => _t;
  @override
  void write(String token) => _t = token;
  @override
  void clear() => _t = null;
}

/// `files/coach_link` (app-private; written to a temp file and renamed).
class FileNlTokenStore implements NlTokenStore {
  FileNlTokenStore(this.path);
  final String path;

  @override
  String? read() {
    try {
      final t = File(path).readAsStringSync().trim();
      return t.isEmpty ? null : t;
    } on Object {
      return null;
    }
  }

  @override
  void write(String token) {
    final tmp = File('$path.tmp')..writeAsStringSync(token, flush: true);
    tmp.renameSync(path);
  }

  @override
  void clear() {
    try {
      File(path).deleteSync();
    } on Object {
      // Already gone.
    }
  }
}

class NlEnrolStart {
  const NlEnrolStart({
    required this.nonce,
    required this.pollSecret,
    required this.link,
  });
  final String nonce;

  /// In memory only; never in a link or a message.
  final String pollSecret;
  final Uri link;
}

enum NlEnrolPhase { pending, awaitingCode, claimed, expired, denied }

enum NlConfirmOutcome { ok, wrongCode, expired, malformed, busy }

/// Linking this phone to the coach: the same enrolment Run uses, with
/// `app: gym`. See companion-server/docs/gym-edit.md.
abstract interface class NlLinkApi {
  /// A token is stored on this phone.
  bool get linked;

  /// Null when the server said no or did not answer.
  Future<NlEnrolStart?> start();
  Future<NlEnrolPhase> status(NlEnrolStart e);

  /// Stores the token on [NlConfirmOutcome.ok].
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code);

  /// Revokes the token on the server and forgets it here. The token is
  /// forgotten even when the server cannot be reached; returns whether the
  /// server confirmed the revoke.
  Future<bool> unlink();
}

class NlLink implements NlLinkApi {
  NlLink(this.http, this.store);
  final NlHttp http;
  final NlTokenStore store;

  @override
  bool get linked => store.read() != null;

  @override
  Future<NlEnrolStart?> start() async {
    try {
      final r = await http.send(
        'POST',
        ['v1', 'enrol', 'start'],
        body: {'app': 'gym'},
      );
      final j = r.json;
      if (!r.ok || j is! Map) return null;
      final nonce = j['nonce'];
      final secret = j['poll_secret'];
      final links = j['links'];
      final link = links is Map ? links['telegram'] : null;
      if (nonce is! String || nonce.isEmpty) return null;
      if (secret is! String || secret.isEmpty || link is! String) return null;
      final uri = Uri.tryParse(link);
      if (uri == null || !uri.hasScheme) return null;
      return NlEnrolStart(nonce: nonce, pollSecret: secret, link: uri);
    } on eng.NlOffline {
      return null;
    }
  }

  @override
  Future<NlEnrolPhase> status(NlEnrolStart e) async {
    try {
      final r = await http.send(
        'POST',
        ['v1', 'enrol', 'status'],
        body: {'nonce': e.nonce, 'poll_secret': e.pollSecret},
      );
      final j = r.json;
      if (!r.ok || j is! Map) return NlEnrolPhase.pending;
      return switch (j['state']) {
        'awaiting_code' => NlEnrolPhase.awaitingCode,
        'claimed' => NlEnrolPhase.claimed,
        'denied' => NlEnrolPhase.denied,
        'expired' || 'unknown' => NlEnrolPhase.expired,
        _ => NlEnrolPhase.pending,
      };
    } on eng.NlOffline {
      return NlEnrolPhase.pending;
    }
  }

  @override
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code) async {
    try {
      final r = await http.send(
        'POST',
        ['v1', 'enrol', 'confirm'],
        body: {'nonce': e.nonce, 'poll_secret': e.pollSecret, 'code': code},
      );
      final j = r.json;
      if (r.ok) {
        final t = j is Map ? j['token'] : null;
        if (t is String && t.isNotEmpty) {
          store.write(t);
          return NlConfirmOutcome.ok;
        }
        return NlConfirmOutcome.busy;
      }
      return switch (r.status) {
        403 => NlConfirmOutcome.wrongCode,
        410 => NlConfirmOutcome.expired,
        422 => NlConfirmOutcome.malformed,
        _ => NlConfirmOutcome.busy,
      };
    } on eng.NlOffline {
      return NlConfirmOutcome.busy;
    }
  }

  @override
  Future<bool> unlink() async {
    final t = store.read();
    var revoked = false;
    if (t != null) {
      try {
        final r = await http.send('POST', [
          'v1',
          'devices',
          'self',
          'revoke',
        ], token: t);
        revoked = r.ok;
      } on eng.NlOffline {
        revoked = false;
      }
    }
    store.clear();
    return revoked;
  }
}

/// The sentence box's client: the token comes from [store] at call time.
class HttpNlClient implements eng.NlClient {
  HttpNlClient(this.http, this.store);
  final NlHttp http;
  final NlTokenStore store;

  @override
  Future<Object?> edit(Map<String, Object?> request) async {
    final t = store.read();
    if (t == null) throw const eng.NlOffline('unlinked');
    final r = await http.send(
      'POST',
      ['v1', 'gym', 'edit'],
      token: t,
      body: request,
    );
    if (!r.ok) throw eng.NlOffline('status ${r.status}');
    return r.json;
  }

  @override
  void abort() => http.abort();
}
