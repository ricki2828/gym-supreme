import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/nl_http.dart';
import 'package:gym_supreme/app/nl_link.dart';

/// The sentence box's network code against a local server. No real network.
void main() {
  late HttpServer server;
  late String base;
  final seen = <({String method, String path, String? auth, String body})>[];
  Future<void> Function(HttpRequest)? handler;

  setUp(() async {
    HttpOverrides.global = null; // flutter_test blocks sockets otherwise
    seen.clear();
    handler = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      seen.add((
        method: req.method,
        path: req.uri.path,
        auth: req.headers.value('authorization'),
        body: body,
      ));
      if (handler != null) {
        await handler!(req);
      } else {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write('{"ok":true}');
        await req.response.close();
      }
    });
  });
  tearDown(() => server.close(force: true));

  NlHttp http({Duration? timeout, int? maxBody}) => NlHttp(
    baseUrl: base,
    allowInsecureLoopback: true,
    timeout: timeout ?? const Duration(seconds: 5),
    maxBody: maxBody ?? 64 * 1024,
  );

  test(
    'plain http is refused (https only) and never reaches the server',
    () async {
      final h = NlHttp(baseUrl: base);
      await expectLater(
        h.send('POST', ['v1', 'gym', 'edit'], token: 'T', body: {'a': 1}),
        throwsA(isA<eng.NlOffline>().having((e) => e.why, 'why', 'https only')),
      );
      expect(seen, isEmpty);
    },
  );

  test('sends a bearer token, JSON, to /v1/gym/edit', () async {
    final c = HttpNlClient(http(), MemoryNlTokenStore()..write('tok123'));
    final out = await c.edit({'sentence': 's'});
    expect(out, {'ok': true});
    final r = seen.single;
    expect(r.method, 'POST');
    expect(r.path, '/v1/gym/edit');
    expect(r.auth, 'Bearer tok123');
    expect(jsonDecode(r.body), {'sentence': 's'});
  });

  test('without a token nothing is sent', () async {
    final c = HttpNlClient(http(), MemoryNlTokenStore());
    await expectLater(
      c.edit({'sentence': 's'}),
      throwsA(isA<eng.NlOffline>().having((e) => e.why, 'why', 'unlinked')),
    );
    expect(seen, isEmpty);
  });

  for (final code in [401, 404, 422, 429, 500]) {
    test('status $code is NlOffline("status $code")', () async {
      handler = (req) async {
        req.response.statusCode = code;
        await req.response.close();
      };
      final c = HttpNlClient(http(), MemoryNlTokenStore()..write('t'));
      await expectLater(
        c.edit({'sentence': 's'}),
        throwsA(
          isA<eng.NlOffline>().having((e) => e.why, 'why', 'status $code'),
        ),
      );
    });
  }

  test('a redirect is not followed', () async {
    handler = (req) async {
      req.response
        ..statusCode = 302
        ..headers.set('location', '$base/elsewhere');
      await req.response.close();
    };
    final c = HttpNlClient(http(), MemoryNlTokenStore()..write('t'));
    await expectLater(
      c.edit({'sentence': 's'}),
      throwsA(isA<eng.NlOffline>().having((e) => e.why, 'why', 'status 302')),
    );
    expect(seen.map((r) => r.path), ['/v1/gym/edit']);
  });

  test('a slow server times out', () async {
    handler = (req) async {
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        await req.response.close();
      } on Object {
        // client gone
      }
    };
    final c = HttpNlClient(
      http(timeout: const Duration(milliseconds: 200)),
      MemoryNlTokenStore()..write('t'),
    );
    await expectLater(
      c.edit({'sentence': 's'}),
      throwsA(isA<eng.NlOffline>().having((e) => e.why, 'why', 'timeout')),
    );
  });

  test('an oversized answer is refused', () async {
    handler = (req) async {
      req.response
        ..statusCode = 200
        ..write('x' * 5000);
      await req.response.close();
    };
    final c = HttpNlClient(
      http(maxBody: 1000),
      MemoryNlTokenStore()..write('t'),
    );
    await expectLater(
      c.edit({'sentence': 's'}),
      throwsA(isA<eng.NlOffline>().having((e) => e.why, 'why', 'too big')),
    );
  });

  test('an unreadable 200 body is refused', () async {
    handler = (req) async {
      req.response
        ..statusCode = 200
        ..write('not json');
      await req.response.close();
    };
    final c = HttpNlClient(http(), MemoryNlTokenStore()..write('t'));
    await expectLater(
      c.edit({'sentence': 's'}),
      throwsA(isA<eng.NlOffline>().having((e) => e.why, 'why', 'bad body')),
    );
  });

  test('abort drops the request in flight', () async {
    final gate = Completer<void>();
    handler = (req) async {
      await gate.future;
      try {
        await req.response.close();
      } on Object {
        // client gone
      }
    };
    final c = HttpNlClient(http(), MemoryNlTokenStore()..write('t'));
    final f = c.edit({'sentence': 's'});
    final check = expectLater(
      f,
      throwsA(isA<eng.NlOffline>().having((e) => e.why, 'why', 'aborted')),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    c.abort();
    await check;
    gate.complete();
  });

  group('enrolment', () {
    test(
      'start, status, confirm store the token; unlink revokes and forgets',
      () async {
        handler = (req) async {
          final p = req.uri.path;
          Map<String, Object?> out;
          var code = 200;
          if (p == '/v1/enrol/start') {
            out = {
              'nonce': 'n1',
              'poll_secret': 'ps',
              'links': {'telegram': 'https://t.me/bot?start=n1'},
            };
          } else if (p == '/v1/enrol/status') {
            out = {'state': 'awaiting_code'};
          } else if (p == '/v1/enrol/confirm') {
            out = {'state': 'claimed', 'token': 'DEVICE-TOKEN'};
          } else if (p == '/v1/devices/self/revoke') {
            out = {'status': 'ok'};
          } else {
            out = {};
            code = 404;
          }
          req.response
            ..statusCode = code
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(out));
          await req.response.close();
        };
        final store = MemoryNlTokenStore();
        final link = NlLink(http(), store);
        expect(link.linked, isFalse);
        final s = await link.start();
        expect(s!.nonce, 'n1');
        expect(jsonDecode(seen.first.body), {'app': 'gym'});
        expect(await link.status(s), NlEnrolPhase.awaitingCode);
        expect(await link.confirm(s, '123456'), NlConfirmOutcome.ok);
        expect(store.read(), 'DEVICE-TOKEN');
        expect(link.linked, isTrue);
        expect(await link.unlink(), isTrue);
        expect(seen.last.path, '/v1/devices/self/revoke');
        expect(seen.last.auth, 'Bearer DEVICE-TOKEN');
        expect(store.read(), isNull);
      },
    );

    test('confirm maps 403, 410, 422, and a missing token', () async {
      var code = 403;
      Object body = {};
      handler = (req) async {
        req.response
          ..statusCode = code
          ..write(jsonEncode(body));
        await req.response.close();
      };
      final link = NlLink(http(), MemoryNlTokenStore());
      const e = NlEnrolStart(nonce: 'n', pollSecret: 'p', link: _u);
      expect(await link.confirm(e, '111111'), NlConfirmOutcome.wrongCode);
      code = 410;
      expect(await link.confirm(e, '111111'), NlConfirmOutcome.expired);
      code = 422;
      expect(await link.confirm(e, '111111'), NlConfirmOutcome.malformed);
      code = 200;
      body = {'state': 'claimed'};
      expect(await link.confirm(e, '111111'), NlConfirmOutcome.busy);
      expect(link.linked, isFalse);
    });

    test(
      'unlink forgets the key even when the server is unreachable',
      () async {
        final store = MemoryNlTokenStore()..write('t');
        await server.close(force: true);
        final link = NlLink(http(), store);
        expect(await link.unlink(), isFalse);
        expect(store.read(), isNull);
      },
    );

    test('a server that says no to start gives null', () async {
      handler = (req) async {
        req.response.statusCode = 403;
        await req.response.close();
      };
      expect(await NlLink(http(), MemoryNlTokenStore()).start(), isNull);
    });
  });

  group('token file', () {
    test('write, read, clear; nothing else on disk', () {
      final d = Directory.systemTemp.createTempSync('nltok');
      addTearDown(() => d.deleteSync(recursive: true));
      final s = FileNlTokenStore('${d.path}/coach_link');
      expect(s.read(), isNull);
      s.write('abc');
      expect(s.read(), 'abc');
      expect(d.listSync().map((f) => f.path.split('/').last), ['coach_link']);
      s.clear();
      expect(s.read(), isNull);
    });
  });
}

final Uri _u = Uri.parse('https://t.me/x');
