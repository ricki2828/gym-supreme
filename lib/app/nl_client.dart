import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart' as eng;

import 'feature_flags.dart';

/// Where the sentence box talks to, from the build (`--dart-define`), like
/// GS_FEATURES. Both empty = no server configured: the box behaves as
/// offline and the guided editor opens.
const String nlBaseUrl = String.fromEnvironment('GS_NL_URL');
const String nlToken = String.fromEnvironment('GS_NL_TOKEN');

/// POST {base}/v1/gym/edit with `Authorization: Bearer <token>`. Any failure
/// (no network, timeout, non-200, unreadable body) is [eng.NlOffline]. The
/// body is exactly what [eng.buildNlRequest] made: the sentence and names.
class HttpNlClient implements eng.NlClient {
  HttpNlClient({
    required this.baseUrl,
    required this.token,
    this.timeout = const Duration(seconds: 45),
  });
  final String baseUrl;
  final String token;
  final Duration timeout;

  @override
  Future<Object?> edit(Map<String, Object?> request) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      return await _post(client, request).timeout(timeout);
    } on eng.NlOffline {
      rethrow;
    } on Object catch (e) {
      throw eng.NlOffline(e.runtimeType.toString());
    } finally {
      client.close(force: true);
    }
  }

  /// The server can take ~35 s (claude-cli backend), so [timeout] covers the
  /// whole call and is longer than that. Any non-200 (401, 404 gate off or
  /// not allowed, 422, 429 rate limit, 5xx) is [eng.NlOffline] with its code.
  Future<Object?> _post(HttpClient client, Map<String, Object?> request) async {
    try {
      final uri = Uri.parse(
        '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/v1/gym/edit',
      );
      if (uri.scheme != 'https') throw const eng.NlOffline('https only');
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $token');
      req.add(utf8.encode(jsonEncode(request)));
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw eng.NlOffline('status ${res.statusCode}');
      }
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      return jsonDecode(text);
    } on eng.NlOffline {
      rethrow;
    } on Object catch (e) {
      throw eng.NlOffline(e.runtimeType.toString());
    } finally {
      client.close(force: true);
    }
  }
}

/// The client for this build, or null (flag off, or no server configured).
eng.NlClient? nlClientForBuild() =>
    Features.coachNl && nlBaseUrl.isNotEmpty && nlToken.isNotEmpty
    ? HttpNlClient(baseUrl: nlBaseUrl, token: nlToken)
    : null;
