import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;

/// One answer: the status and, for a 2xx with a body, the decoded JSON.
class NlHttpResponse {
  const NlHttpResponse(this.status, this.json);
  final int status;
  final Object? json;
  bool get ok => status >= 200 && status < 300;
}

/// The only network code of the sentence box. https only, no redirects, a
/// whole-call deadline, a cap on the answer's size, and [abort] to drop
/// whatever is in flight. Every failure is [eng.NlOffline] (with a short
/// `why`: `status 404`, `timeout`, `aborted`, `too big`, `bad body`, ...).
///
/// [allowInsecureLoopback] exists for tests against a local server only; the
/// app never sets it.
class NlHttp {
  NlHttp({
    required this.baseUrl,
    this.timeout = const Duration(seconds: 45),
    this.connectTimeout = const Duration(seconds: 10),
    this.maxBody = 64 * 1024,
    this.allowInsecureLoopback = false,
  });
  final String baseUrl;

  /// Covers the whole call. The server can take ~35 s (claude-cli backend).
  final Duration timeout;
  final Duration connectTimeout;
  final int maxBody;
  final bool allowInsecureLoopback;

  final Set<HttpClient> _live = {};

  /// Closes every request in flight ON THIS INSTANCE (the sentence client and
  /// the link flow each own one, see nl_client.dart); each throws [eng.NlOffline]('aborted').
  void abort() {
    for (final c in _live.toList()) {
      c.close(force: true);
    }
    _live.clear();
  }

  Uri _uri(List<String> segments) {
    final base = Uri.parse(baseUrl);
    return base.replace(
      pathSegments: [
        ...base.pathSegments.where((s) => s.isNotEmpty),
        ...segments,
      ],
    );
  }

  Future<NlHttpResponse> send(
    String method,
    List<String> path, {
    String? token,
    Object? body,
  }) async {
    final uri = _uri(path);
    final loopback = uri.host == '127.0.0.1' || uri.host == 'localhost';
    if (uri.scheme != 'https' && !(allowInsecureLoopback && loopback)) {
      throw const eng.NlOffline('https only');
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    _live.add(client);
    try {
      return await _run(client, method, uri, token, body).timeout(timeout);
    } on eng.NlOffline {
      rethrow;
    } on TimeoutException {
      throw const eng.NlOffline('timeout');
    } on Object catch (e) {
      // A force-closed client surfaces as an HttpException or SocketException.
      throw eng.NlOffline(
        _live.contains(client) ? e.runtimeType.toString() : 'aborted',
      );
    } finally {
      _live.remove(client);
      client.close(force: true);
    }
  }

  Future<NlHttpResponse> _run(
    HttpClient client,
    String method,
    Uri uri,
    String? token,
    Object? body,
  ) async {
    final req = await client.openUrl(method, uri);
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close();
    final bytes = <int>[];
    await for (final chunk in res) {
      bytes.addAll(chunk);
      if (bytes.length > maxBody) throw const eng.NlOffline('too big');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return NlHttpResponse(res.statusCode, null);
    }
    if (bytes.isEmpty) return NlHttpResponse(res.statusCode, null);
    try {
      return NlHttpResponse(res.statusCode, jsonDecode(utf8.decode(bytes)));
    } on FormatException {
      throw const eng.NlOffline('bad body');
    }
  }
}
