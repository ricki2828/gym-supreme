import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/coach_sync.dart';
import 'package:gym_supreme/app/nl_http.dart';
import 'package:gym_supreme/app/nl_link.dart';

/// The server's rules, small: a deleted id stays deleted; 404 when the
/// overlay is off, and for a PUT also when it takes no sessions yet.
class _Server {
  late final HttpServer http;
  final Map<String, Map<String, Object?>?> rows = {}; // null = deleted
  final List<String> calls = [];
  bool overlay = true;
  bool takes = true;
  int? force;

  /// The call is carried out, but its answer never arrives.
  bool loseAnswer = false;

  /// Sessions with this in their id are refused, as for a wrong time.
  String? rejects;

  /// Runs before each answer.
  FutureOr<void> Function(String call)? before;

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((q) async {
      final body = await utf8.decoder.bind(q).join();
      final call = '${q.method} ${q.uri.path}';
      calls.add(call);
      await before?.call(call);
      final id = q.uri.pathSegments.last;
      var status = 200;
      Object? out;
      if (q.headers.value('authorization') != 'Bearer key') {
        status = 401;
      } else if (force != null) {
        status = force!;
      } else if (call == 'DELETE /v1/overlay/app') {
        rows.clear();
        out = {'status': 'ok'};
      } else if (!overlay || (q.method == 'PUT' && !takes)) {
        status = 404;
      } else if (q.method == 'DELETE') {
        rows[id] = null;
        out = {'status': 'deleted'};
      } else if (rows.containsKey(id) && rows[id] == null) {
        out = {'status': 'deleted'};
      } else if (rejects != null && id.contains(rejects!)) {
        out = {'status': 'rejected', 'reason': 'time'};
      } else {
        rows[id] = (jsonDecode(body) as Map).cast<String, Object?>();
        out = {'status': 'applied'};
      }
      q.response.statusCode = loseAnswer ? 500 : status;
      q.response.write(jsonEncode(out ?? {}));
      await q.response.close();
    });
  }

  int get puts => calls.where((c) => c.startsWith('PUT')).length;

  List<String> get live => [
    for (final e in rows.entries)
      if (e.value != null) e.key,
  ];
}

void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  final legId = catalog.exercises
      .firstWhere((e) => e.primary.contains('quads'))
      .id;
  final armId = catalog.exercises
      .firstWhere((e) => e.primary.contains('biceps'))
      .id;
  final t0 = DateTime.utc(2026, 11, 25, 12).millisecondsSinceEpoch;
  const day = Duration.millisecondsPerDay;
  const a = 'aaaaaaaa-0000-4000-8000-000000000001';
  const b = 'bbbbbbbb-0000-4000-8000-000000000002';

  late _Server server;
  late eng.MemoryStore store;
  late MemoryNlTokenStore tokens;
  late Directory dir;
  late int now;
  late int unlinked;

  eng.WorkoutRecord w(
    String uuid, {
    int ago = day,
    int minutes = 60,
    int legSets = 0,
    int skippedLegs = 0,
    String? unknown,
    String? typeId,
  }) => eng.WorkoutRecord(
    uuid: uuid,
    gymId: 'g',
    typeId: typeId,
    startedAtMs: t0 - ago,
    tzOffsetMin: 780,
    endedAtMs: t0 - ago + minutes * 60000,
    sets: [
      for (var i = 0; i < 3 + legSets + skippedLegs; i++)
        eng.SetRecord(
          setId: '$uuid-$i',
          exerciseId: unknown ?? (i < 3 ? armId : legId),
          exerciseName: 'Secret exercise',
          exercisePosition: 0,
          setOrdinal: i + 1,
          loadG: 61000,
          reps: 8,
          skipped: i >= 3 + legSets,
        ),
    ],
  );

  CoachSync make({bool keepKey = false}) => CoachSync(
    http: NlHttp(
      baseUrl: 'http://127.0.0.1:${server.http.port}',
      allowInsecureLoopback: true,
      timeout: const Duration(seconds: 5),
    ),
    tokens: tokens,
    store: store,
    catalog: catalog,
    file: File('${dir.path}/coach_sync.json'),
    unlink: keepKey
        ? null
        : () async {
            unlinked++;
            tokens.clear();
            return true;
          },
    nowMs: () => now,
  );

  setUp(() async {
    HttpOverrides.global = null; // flutter_test blocks sockets otherwise
    server = _Server();
    await server.start();
    store = eng.MemoryStore();
    tokens = MemoryNlTokenStore()..write('key');
    dir = Directory.systemTemp.createTempSync('coach_sync');
    now = t0;
    unlinked = 0;
  });
  tearDown(() async {
    await server.http.close(force: true);
    dir.deleteSync(recursive: true);
  });

  test('off until he turns it on: nothing is sent', () async {
    store.upsertWorkout(w(a));
    expect(await make().sync(), CoachSyncResult.off);
    expect(server.calls, isEmpty);
  });

  test('sends start, end and legs of the last 14 days, nothing else', () async {
    store
      ..upsertWorkout(w(a, legSets: 3))
      ..upsertWorkout(w(b, ago: 13 * day))
      ..upsertWorkout(w('cccccccc-old', ago: 15 * day));
    expect(await make().turnOn(), CoachSyncResult.ok);
    expect(server.rows, {
      '$b-0': {
        'start': '2026-11-12T12:00:00.000Z',
        'end': '2026-11-12T13:00:00.000Z',
        'legs': false,
      },
      '$a-0': {
        'start': '2026-11-24T12:00:00.000Z',
        'end': '2026-11-24T13:00:00.000Z',
        'legs': true,
      },
    });
  });

  test('legs: three done sets; skipped ones do not count', () {
    bool legs(eng.WorkoutRecord r) => CoachSync.isLegs(r, catalog);
    expect(legs(w(a)), isFalse);
    expect(legs(w(a, legSets: 2)), isFalse);
    expect(legs(w(a, legSets: 2, skippedLegs: 2)), isFalse);
    expect(legs(w(a, legSets: 3)), isTrue);
    expect(legs(w(a, unknown: 'gone', typeId: 'legs')), isTrue);
    expect(legs(w(a, unknown: 'gone', typeId: 'push')), isFalse);
  });

  test('the same session is sent once, an edit again, all daily', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    await s.sync();
    await make().sync(); // the app was closed in between
    expect(server.puts, 1);
    store.upsertWorkout(w(a, minutes: 90));
    await s.sync();
    expect(server.puts, 2);
    expect(server.rows['$a-0']!['end'], '2026-11-24T13:30:00.000Z');
    now += day;
    await s.sync();
    expect(server.puts, 3);
  });

  test('delete, undo, delete, undo: one live copy or none', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    for (var i = 0; i < 3; i++) {
      store.deleteWorkout(a, now);
      await s.sync();
      expect(server.live, isEmpty);
      store.restoreWorkout(a);
      expect(await s.sync(), CoachSyncResult.ok);
      expect(server.live, hasLength(1));
    }
  });

  test('a session that is only missing here is never removed', () async {
    store.upsertWorkout(w(a));
    await make().turnOn();
    store = eng.MemoryStore(); // a restore that failed
    await make().sync();
    expect(server.live, ['$a-0']);
  });

  test('a delete waits for a connection and an overlay that is on', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    store.deleteWorkout(a, now);
    server.force = 503;
    expect(await s.sync(), CoachSyncResult.failed);
    server.force = null;
    server.overlay = false;
    expect(await s.sync(), CoachSyncResult.notTaken);
    server.overlay = true;
    expect(await make().sync(), CoachSyncResult.ok);
    expect(server.live, isEmpty);
  });

  test('an answer that never came: a later delete still goes', () async {
    store.upsertWorkout(w(a));
    server.before = (_) => server.force = null;
    final s = make();
    server.rows['$a-0'] = {'landed': true};
    server.before = (c) => server.force = 500;
    expect(await s.turnOn(), CoachSyncResult.failed);
    server
      ..before = null
      ..force = null;
    store.deleteWorkout(a, now);
    await make().sync();
    expect(server.live, isEmpty);
  });

  test('a coach that takes no sessions yet gets all of them later', () async {
    store
      ..upsertWorkout(w(a))
      ..upsertWorkout(w(b));
    final s = make();
    await s.turnOn();
    server
      ..rows.clear()
      ..takes = false;
    store.upsertWorkout(w(a, minutes: 70));
    expect(await s.sync(), CoachSyncResult.notTaken);
    server.takes = true;
    expect(await s.sync(), CoachSyncResult.ok);
    expect(server.live, hasLength(2));
  });

  test('off removes everything and gives the key back', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    expect(await s.turnOff(), isTrue);
    expect(server.rows, isEmpty);
    expect(unlinked, 1);
    expect([s.on, s.removing, s.linked], [false, false, false]);
    store.upsertWorkout(w(b));
    await s.sync();
    expect(server.rows, isEmpty);
  });

  test('off without a connection: removed on a later start', () async {
    store.upsertWorkout(w(a));
    await make().turnOn();
    server.force = 503;
    final s = make();
    expect(await s.turnOff(), isFalse);
    expect([s.on, s.removing, unlinked], [false, true, 0]);
    server.force = null;
    final later = make();
    expect(later.removing, isTrue);
    await later.sync();
    expect(server.rows, isEmpty);
    expect(later.removing, isFalse);
  });

  test('off keeps the key when the sentence box uses it', () async {
    final s = make(keepKey: true);
    await s.turnOn();
    await s.turnOff();
    expect(s.linked, isTrue);
  });

  test('off in the middle of a run: nothing is left behind', () async {
    store
      ..upsertWorkout(w(a))
      ..upsertWorkout(w(b));
    final s = make();
    Future<bool>? off;
    server.before = (c) {
      if (c.startsWith('PUT')) off ??= s.turnOff();
    };
    await s.turnOn();
    expect(await off!, isTrue);
    expect(server.rows, isEmpty);
    expect(server.calls.where((c) => c.startsWith('PUT')), hasLength(1));
  });

  test('off while it is still starting clean: nothing is sent', () async {
    store.upsertWorkout(w(a));
    final s = make();
    Future<bool>? off;
    server.before = (_) {
      off ??= s.turnOff();
    };
    await s.turnOn();
    expect(await off!, isTrue);
    expect(server.puts, 0);
  });

  test('an odd "not found" is not taken for removed', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    server.force = 404;
    expect(await s.turnOff(), isFalse);
    expect(s.removing, isTrue);
  });

  test('on again while removing: sent again, the key stays', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    Future<CoachSyncResult>? on;
    server.before = (c) {
      if (c.endsWith('/overlay/app')) on ??= s.turnOn();
    };
    await s.turnOff();
    await on;
    expect(server.live, ['$a-0']);
    expect([s.on, s.removing, unlinked], [true, false, 0]);
  });

  test('a session saved during a run goes in the same run', () async {
    store.upsertWorkout(w(a));
    final s = make();
    var once = true;
    server.before = (c) {
      if (!once) return;
      once = false;
      store.upsertWorkout(w(b));
      unawaited(s.sync());
    };
    await s.turnOn();
    expect(server.live, hasLength(2));
  });

  test('a dead key and no key are told apart from no connection', () async {
    store.upsertWorkout(w(a));
    final s = make();
    tokens.write('old');
    expect(await s.turnOn(), CoachSyncResult.unlinked);
    tokens.clear();
    expect(await s.sync(), CoachSyncResult.unlinked);
    expect(await s.turnOff(), isTrue);
  });

  test('off with a dead key: not removed, until he links again', () async {
    store.upsertWorkout(w(a));
    final s = make(keepKey: true);
    await s.turnOn();
    tokens.write('old');
    expect(await s.turnOff(), isFalse);
    expect([s.removing, s.needsLink], [true, true]);
    expect(server.live, ['$a-0']); // and he is told so
    tokens.write('key'); // linked again
    await s.sync();
    expect(server.live, isEmpty);
    expect(s.removing, isFalse);
  });

  test('a new phone first removes what the old one sent', () async {
    server.rows['$b-0'] = {'old': 'phone'};
    store.upsertWorkout(w(a));
    expect(await make().turnOn(), CoachSyncResult.ok);
    expect(server.live, ['$a-0']);
    server.rows['$b-0'] = {'other': 'x'};
    await make().sync();
    expect(server.live, hasLength(2)); // once, not at every start
  });

  test('linked again after another phone took over: all is sent', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    tokens.write('old');
    server.rows
      ..clear()
      ..['$b-0'] = {'other': 'phone'};
    now += day;
    expect(await s.sync(), CoachSyncResult.unlinked);
    now -= day;
    tokens.write('key');
    expect(await s.relinked(), CoachSyncResult.ok);
    expect(server.live, ['$a-0']);
  });

  test('linked again, but the screen was closed: still starts clean', () async {
    store.upsertWorkout(w(a));
    final s = make(keepKey: true);
    await s.turnOn();
    tokens.write('old');
    now += day;
    expect(await s.sync(), CoachSyncResult.unlinked);
    now -= day;
    server.rows
      ..clear()
      ..['$b-0'] = {'other': 'phone'};
    tokens.write('key'); // saved, and relinked() never ran
    expect(await make().sync(), CoachSyncResult.ok);
    expect(server.live, ['$a-0']);
  });

  test('a key that cannot be read once removes nothing', () async {
    store.upsertWorkout(w(a));
    final s = make(keepKey: true);
    await s.turnOn();
    server.rows['$b-0'] = {'older': 'than 14 days'};
    tokens.clear();
    expect(await s.sync(), CoachSyncResult.unlinked);
    tokens.write('key');
    expect(await make().sync(), CoachSyncResult.ok);
    expect(server.live, hasLength(2));
  });

  test('on without a connection still starts clean later', () async {
    server
      ..rows['$b-0'] = {'old': 'phone'}
      ..force = 503;
    store.upsertWorkout(w(a));
    expect(await make().turnOn(), CoachSyncResult.failed);
    server.force = null;
    await make().sync();
    expect(server.live, ['$a-0']);
  });

  test('a lost answer never hides a session: delete, then undo', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    store.deleteWorkout(a, now);
    server.loseAnswer = true;
    expect(await s.sync(), CoachSyncResult.failed);
    server.loseAnswer = false;
    store.restoreWorkout(a);
    expect(await s.sync(), CoachSyncResult.ok);
    expect(server.live, hasLength(1));
  });

  test('a lost answer never hides a session: stop, then on', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    server.loseAnswer = true;
    expect(await s.turnOff(), isFalse);
    expect(server.live, isEmpty);
    server.loseAnswer = false;
    expect(await s.turnOn(), CoachSyncResult.ok);
    expect(server.live, ['$a-0']);
  });

  test('no key left, but sessions were sent: not called removed', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    tokens.clear();
    expect(await s.turnOff(), isFalse);
    expect([s.removing, s.needsLink], [true, true]);
  });

  test('a state file that cannot be written: off is off', () async {
    store.upsertWorkout(w(a));
    final s = make();
    await s.turnOn();
    // The temporary file's name is taken by a folder: every write fails.
    Directory('${dir.path}/coach_sync.json.tmp').createSync();
    server.force = 503;
    expect(await s.turnOff(), isFalse);
    expect(make().on, isFalse); // also when he restarts before it is gone
    server.force = null;
    expect(await s.turnOff(), isTrue);
    expect(server.live, isEmpty);
    expect(unlinked, 1);
    expect(make().on, isFalse);
    tokens.write('key');
    expect(s.turnOn, throwsA(anything));
    expect(s.on, isFalse);
  });

  test('a session the server refuses does not block the next one', () async {
    store
      ..upsertWorkout(w(b, ago: 2 * day))
      ..upsertWorkout(w(a));
    server.before = (c) => server.force = c.contains(b) ? 422 : null;
    final s = make();
    expect(await s.turnOn(), CoachSyncResult.refused);
    expect(server.live, ['$a-0']);
    server
      ..before = null
      ..force = null
      ..rejects = b;
    expect(await s.sync(), CoachSyncResult.refused);
    server.rejects = null; // the clock is right again
    expect(await s.sync(), CoachSyncResult.ok);
    expect(server.live.toSet(), {'$a-0', '$b-0'});
  });

  test('odd ids and spans are left out, the rest goes', () async {
    store
      ..upsertWorkout(w('ab'))
      ..upsertWorkout(w('has/slash/in-it'))
      ..upsertWorkout(w('dddddddd-long', ago: 3 * day, minutes: 25 * 60))
      ..upsertWorkout(w('dddddddd-zero', minutes: 0))
      ..upsertWorkout(w(a));
    expect(await make().turnOn(), CoachSyncResult.ok);
    expect(server.live, ['$a-0']);
  });

  test('a broken state file reads as off', () async {
    File('${dir.path}/coach_sync.json').writeAsStringSync('{"on": tr');
    expect(make().on, isFalse);
  });
}
