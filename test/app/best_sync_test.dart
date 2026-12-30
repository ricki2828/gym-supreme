import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/best_sync.dart';
import 'package:gym_supreme/app/coach_sync.dart';
import 'package:gym_supreme/app/nl_client.dart';
import 'package:gym_supreme/app/nl_http.dart';
import 'package:gym_supreme/app/nl_link.dart';

/// Contract-faithful fake companion server for `/v1/gym/bests` plus the
/// coach-sync routes needed by shared-key tests.
class _Server {
  late final HttpServer http;

  /// `'$day|$metric'` -> latest value (`double`, `int`, or `null` tombstone).
  final Map<String, ({Object? value, String computedAt})> bests = {};

  /// Session rows for shared-key tests with [CoachSync].
  final Map<String, Map<String, Object?>?> sessions = {};

  final List<String> calls = [];
  final List<List<Map<String, Object?>>> postedBatches = [];

  bool deckFitness = true;
  bool deleteRouteExists = true;
  bool coachOverlay = true;
  int? force;
  int? forceBests;
  int? forceCoach;
  int forceRejected = 0;
  String? minDay;

  /// The call is carried out, but its answer never arrives (HTTP 500).
  bool loseAnswer = false;

  /// Runs before each answer.
  FutureOr<void> Function(String call)? before;

  static const Set<String> _allowedKeys = {
    'day',
    'metric',
    'value',
    'computed_at',
  };
  static const Set<String> _ownedMetrics = {'bench_1rm_kg', 'chin_ups'};

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((q) async {
      final body = await utf8.decoder.bind(q).join();
      final call = '${q.method} ${q.uri.path}';
      calls.add(call);
      await before?.call(call);
      var status = 200;
      Object? out;

      final isBests = q.uri.path == '/v1/gym/bests';
      final isCoach =
          q.uri.path.startsWith('/v1/gym/session/') ||
          q.uri.path == '/v1/overlay/app';

      if (q.headers.value('authorization') != 'Bearer key') {
        status = 401;
      } else if (force != null) {
        status = force!;
      } else if (isBests && forceBests != null) {
        status = forceBests!;
      } else if (isCoach && forceCoach != null) {
        status = forceCoach!;
      } else if (call == 'DELETE /v1/gym/bests') {
        if (!deleteRouteExists) {
          status = 404;
        } else {
          final removed = bests.length;
          bests.clear();
          out = {'status': 'ok', 'removed': removed};
        }
      } else if (call == 'POST /v1/gym/bests') {
        if (!deckFitness) {
          status = 404;
        } else {
          final decoded = jsonDecode(body) as Map;
          final rawItems = decoded['items'];
          if (rawItems is! List || rawItems.isEmpty || rawItems.length > 200) {
            status = 422;
          } else {
            final batch = <Map<String, Object?>>[];
            var bad = false;
            for (final raw in rawItems) {
              if (raw is! Map) {
                bad = true;
                break;
              }
              final item = raw.cast<String, Object?>();
              if (item.keys.length != _allowedKeys.length ||
                  !item.keys.every(_allowedKeys.contains)) {
                bad = true;
                break;
              }
              final metric = item['metric'];
              if (metric is! String || !_ownedMetrics.contains(metric)) {
                bad = true;
                break;
              }
              batch.add(item);
            }
            if (bad) {
              status = 422;
            } else {
              postedBatches.add(batch);
              var applied = 0;
              var stale = 0;
              if (forceRejected > 0) {
                out = {
                  'status': 'ok',
                  'applied': 0,
                  'stale': 0,
                  'rejected': forceRejected,
                };
              } else {
                var rejected = 0;
                for (final item in batch) {
                  final dayStr = item['day'] as String;
                  if (minDay != null && dayStr.compareTo(minDay!) < 0) {
                    rejected++;
                    continue;
                  }
                  final k = '$dayStr|${item['metric']}';
                  final at = item['computed_at'] as String;
                  final prev = bests[k];
                  if (prev == null || at.compareTo(prev.computedAt) >= 0) {
                    bests[k] = (value: item['value'], computedAt: at);
                    applied++;
                  } else {
                    stale++;
                  }
                }
                out = {
                  'status': 'ok',
                  'applied': applied,
                  'stale': stale,
                  'rejected': rejected,
                };
              }
            }
          }
        }
      } else if (call == 'DELETE /v1/overlay/app') {
        sessions.clear();
        bests.clear();
        out = {'status': 'ok'};
      } else if (q.uri.path.startsWith('/v1/gym/session/')) {
        if (!coachOverlay) {
          status = 404;
        } else {
          final id = q.uri.pathSegments.last;
          if (q.method == 'DELETE') {
            sessions[id] = null;
            out = {'status': 'deleted'};
          } else if (sessions.containsKey(id) && sessions[id] == null) {
            out = {'status': 'deleted'};
          } else {
            sessions[id] = (jsonDecode(body) as Map).cast<String, Object?>();
            out = {'status': 'applied'};
          }
        }
      } else {
        status = 404;
      }

      q.response.statusCode = loseAnswer ? 500 : status;
      q.response.write(jsonEncode(out ?? {}));
      await q.response.close();
    });
  }

  int get posts => calls.where((c) => c == 'POST /v1/gym/bests').length;

  /// Current non-tombstone values on the server (`'$day|$metric' -> value`).
  Map<String, Object?> get live => {
    for (final e in bests.entries)
      if (e.value.value != null) e.key: e.value.value,
  };
}

class _ThrowingStore extends eng.MemoryStore {
  @override
  List<eng.WorkoutRecord> workouts() => throw StateError('db locked');
}

class _FakeLink implements NlLinkApi {
  _FakeLink(this.tokens);
  final NlTokenStore tokens;
  int unlinks = 0;

  @override
  bool get linked => tokens.read() != null;
  @override
  Future<NlEnrolStart?> start() async => null;
  @override
  Future<NlEnrolPhase> status(NlEnrolStart e) async => NlEnrolPhase.pending;
  @override
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code) async =>
      NlConfirmOutcome.busy;
  @override
  Future<bool> unlink() async {
    unlinks++;
    tokens.clear();
    return true;
  }
}

Future<bool> _defaultUnlink() async => false;

void main() {
  final catalog = eng.Catalog.fromJson(
    File('assets/exercises_taxonomy.json').readAsStringSync(),
    File('assets/exercises.json').readAsStringSync(),
  );
  const bench = BestSync.benchExerciseId;
  const pullups = BestSync.pullupExerciseId;
  const other = 'machine-bench-press';

  final t0 = DateTime.utc(2030, 6, 20, 12).millisecondsSinceEpoch;
  const day = Duration.millisecondsPerDay;
  const a = 'aaaaaaaa-0000-4000-8000-000000000001';
  const b = 'bbbbbbbb-0000-4000-8000-000000000002';

  late _Server server;
  late eng.MemoryStore store;
  late MemoryNlTokenStore tokens;
  late Directory dir;
  late int now;
  late int tz;
  late int unlinked;

  eng.SetRecord setRec(
    String id,
    String exId, {
    int? loadG,
    int? reps,
    bool skipped = false,
    eng.SetKind kind = eng.SetKind.reps,
    eng.Completion? completion = eng.Completion.tapUnchanged,
  }) => eng.SetRecord(
    setId: id,
    exerciseId: exId,
    exerciseName: 'Secret Name',
    exercisePosition: 0,
    setOrdinal: 1,
    loadG: loadG,
    reps: reps,
    skipped: skipped,
    kind: kind,
    completion: skipped ? null : completion,
  );

  eng.WorkoutRecord w(
    String uuid, {
    int? startedAtMs,
    int daysAgo = 1,
    int tzOffsetMin = 0,
    List<eng.SetRecord> sets = const [],
  }) {
    final start = startedAtMs ?? (t0 - daysAgo * day);
    return eng.WorkoutRecord(
      uuid: uuid,
      gymId: 'g',
      startedAtMs: start,
      tzOffsetMin: tzOffsetMin,
      endedAtMs: start + 3600000,
      sets: sets,
    );
  }

  NlHttp makeHttp() => NlHttp(
    baseUrl: 'http://127.0.0.1:${server.http.port}',
    allowInsecureLoopback: true,
    timeout: const Duration(seconds: 5),
  );

  BestSync make({
    eng.HistoryStore? useStore,
    bool keepKey = false,
    Future<bool> Function()? unlinkFn = _defaultUnlink,
  }) {
    Future<bool> Function()? onUnlink;
    if (unlinkFn != _defaultUnlink) {
      onUnlink = unlinkFn;
    } else if (!keepKey) {
      onUnlink = () async {
        unlinked++;
        tokens.clear();
        return true;
      };
    }
    return BestSync(
      http: makeHttp(),
      tokens: tokens,
      store: useStore ?? store,
      file: File('${dir.path}/best_sync.json'),
      unlink: onUnlink,
      nowMs: () => now,
      tzOffsetMin: () => tz,
    );
  }

  CoachSync makeCoach({Future<bool> Function()? unlinkFn}) => CoachSync(
    http: makeHttp(),
    tokens: tokens,
    store: store,
    catalog: catalog,
    file: File('${dir.path}/coach_sync.json'),
    unlink: unlinkFn,
    nowMs: () => now,
  );

  setUp(() async {
    HttpOverrides.global = null; // flutter_test blocks sockets otherwise
    server = _Server();
    await server.start();
    store = eng.MemoryStore();
    tokens = MemoryNlTokenStore()..write('key');
    dir = Directory.systemTemp.createTempSync('best_sync');
    now = t0;
    tz = 0;
    unlinked = 0;
  });

  tearDown(() async {
    await server.http.close(force: true);
    dir.deleteSync(recursive: true);
  });

  test('off until turned on: nothing is sent', () async {
    store.upsertWorkout(
      w(a, sets: [setRec('s1', bench, loadG: 60000, reps: 5)]),
    );
    expect(await make().sync(), BestSyncResult.off);
    expect(server.calls, isEmpty);
  });

  test('bench_1rm_kg picks best solid e1rm (1 decimal); rough, skipped, timed, other and out-of-bounds left out', () async {
    // 60 kg x 5 -> 60 * (1 + 5/30) = 70.0 kg
    // 62 kg x 6 -> 62 * (1 + 6/30) = 74.4 kg (winner)
    // 70 kg x 11 -> rough (11 reps), would be 95.7 kg -> left out
    // 70 kg x 12 -> rough (12 reps) -> left out
    // 70 kg x 13 -> >12 reps -> left out
    // 90 kg x 5 skipped -> left out
    // 95 kg x 5 timed -> left out
    // 110 kg x 5 other exercise -> left out
    // 550 kg x 1 (>500 kg bound) -> left out
    // 500 g x 1 (<1 kg bound) -> left out
    store.upsertWorkout(
      w(
        a,
        daysAgo: 2,
        sets: [
          setRec('s1', bench, loadG: 60000, reps: 5),
          setRec('s2', bench, loadG: 62000, reps: 6),
          setRec('s3', bench, loadG: 70000, reps: 11),
          setRec('s4', bench, loadG: 70000, reps: 12),
          setRec('s5', bench, loadG: 70000, reps: 13),
          setRec('s6', bench, loadG: 90000, reps: 5, skipped: true),
          setRec('s7', bench, loadG: 95000, reps: 5, kind: eng.SetKind.timed),
          setRec('s8', other, loadG: 110000, reps: 5),
          setRec('s9', bench, loadG: 550000, reps: 1),
          setRec('s10', bench, loadG: 500, reps: 1),
        ],
      ),
    );
    // 10 reps is NOT rough: 55 kg x 10 -> 55 * (1 + 10/30) = 73.333... -> 73.3
    store.upsertWorkout(
      w(b, daysAgo: 1, sets: [setRec('s11', bench, loadG: 55000, reps: 10)]),
    );

    expect(await make().turnOn(), BestSyncResult.ok);
    expect(server.live, {
      '2030-06-18|bench_1rm_kg': 74.4,
      '2030-06-19|bench_1rm_kg': 73.3,
    });
  });

  test('chin_ups picks max bodyweight-only pullups; weighted, assisted, skipped, timed and out-of-bounds left out', () async {
    store.upsertWorkout(
      w(
        a,
        daysAgo: 2,
        sets: [
          setRec('p1', pullups, loadG: null, reps: 7),
          setRec('p2', pullups, loadG: 0, reps: 11), // bodyweight with 0 g
          setRec('p3', pullups, loadG: 10000, reps: 14), // weighted -> out
          setRec('p4', pullups, loadG: -15000, reps: 18), // assisted -> out
          setRec('p5', pullups, loadG: null, reps: 16, skipped: true),
          setRec('p6', pullups, loadG: null, reps: 30, kind: eng.SetKind.timed),
          setRec('p7', pullups, loadG: null, reps: 101), // >100 -> out
          setRec('p8', pullups, loadG: null, reps: 0), // <1 -> out
        ],
      ),
    );
    // Only weighted/assisted on another day -> nothing emitted for that day.
    store.upsertWorkout(
      w(
        b,
        daysAgo: 1,
        sets: [
          setRec('p9', pullups, loadG: 5000, reps: 9),
          setRec('p10', pullups, loadG: -10000, reps: 12),
        ],
      ),
    );

    expect(await make().turnOn(), BestSyncResult.ok);
    expect(server.live, {'2030-06-18|chin_ups': 11});
  });

  test('wire payload has only (day, metric, value, computed_at)', () async {
    store.upsertWorkout(
      w(
        a,
        daysAgo: 1,
        sets: [
          setRec('s1', bench, loadG: 50000, reps: 5),
          setRec('p1', pullups, loadG: null, reps: 8),
        ],
      ),
    );
    expect(await make().turnOn(), BestSyncResult.ok);
    expect(server.postedBatches, hasLength(1));
    for (final item in server.postedBatches.single) {
      expect(item.keys.toSet(), {'day', 'metric', 'value', 'computed_at'});
      expect(item['computed_at'], '2030-06-20T12:00:00.000Z');
    }
  });

  test('local day edges follow stored tzOffsetMin, not UTC day', () async {
    // now = 2030-06-20 12:00 UTC; phone zone = UTC+13 (+780 min) -> today is
    // 2030-06-21 01:00 local.
    tz = 780;
    // Started 2030-06-19 10:30 UTC -> 2030-06-19 23:30 local (UTC+13) -> June 19.
    final beforeMidnight = DateTime.utc(
      2030,
      6,
      19,
      10,
      30,
    ).millisecondsSinceEpoch;
    // Started 2030-06-19 11:30 UTC -> 2030-06-20 00:30 local (UTC+13) -> June 20.
    final afterMidnight = DateTime.utc(
      2030,
      6,
      19,
      11,
      30,
    ).millisecondsSinceEpoch;
    // Negative offset: 2030-06-19 02:00 UTC at UTC-5 (-300 min) -> June 18 21:00.
    final westSide = DateTime.utc(2030, 6, 19, 2, 0).millisecondsSinceEpoch;

    store
      ..upsertWorkout(
        w(
          a,
          startedAtMs: beforeMidnight,
          tzOffsetMin: 780,
          sets: [setRec('p1', pullups, reps: 6)],
        ),
      )
      ..upsertWorkout(
        w(
          b,
          startedAtMs: afterMidnight,
          tzOffsetMin: 780,
          sets: [setRec('p2', pullups, reps: 9)],
        ),
      )
      ..upsertWorkout(
        w(
          'cccccccc-0000-4000-8000-000000000003',
          startedAtMs: westSide,
          tzOffsetMin: -300,
          sets: [setRec('p3', pullups, reps: 5)],
        ),
      );

    expect(await make().turnOn(), BestSyncResult.ok);
    expect(server.live, {
      '2030-06-18|chin_ups': 5,
      '2030-06-19|chin_ups': 6,
      '2030-06-20|chin_ups': 9,
    });
  });

  test(
    '183-day window: today and today-183 included; -184 and +1 left out',
    () async {
      store
        ..upsertWorkout(
          w(
            'aaaaaaaa-0000-4000-8000-000000000001',
            daysAgo: 0,
            sets: [setRec('p0', pullups, reps: 7)],
          ),
        )
        ..upsertWorkout(
          w(
            'aaaaaaaa-0000-4000-8000-000000000002',
            daysAgo: 183,
            sets: [setRec('p183', pullups, reps: 8)],
          ),
        )
        ..upsertWorkout(
          w(
            'aaaaaaaa-0000-4000-8000-000000000003',
            daysAgo: 184,
            sets: [setRec('p184', pullups, reps: 9)],
          ),
        )
        ..upsertWorkout(
          w(
            'aaaaaaaa-0000-4000-8000-000000000004',
            daysAgo: -1,
            sets: [setRec('pfut', pullups, reps: 10)],
          ),
        );

      expect(await make().turnOn(), BestSyncResult.ok);
      expect(server.live, {'2029-12-19|chin_ups': 8, '2030-06-20|chin_ups': 7});
    },
  );

  test('batches over 200 items into chunks of at most 200', () async {
    for (var d = 0; d < 120; d++) {
      store.upsertWorkout(
        w(
          'aaaaaaaa-0000-4000-8000-${d.toString().padLeft(12, '0')}',
          daysAgo: d,
          sets: [
            setRec('b$d', bench, loadG: 50000, reps: 5),
            setRec('p$d', pullups, reps: 6),
          ],
        ),
      );
    }
    expect(await make().turnOn(), BestSyncResult.ok);
    expect(server.posts, 2);
    expect(server.postedBatches[0], hasLength(200));
    expect(server.postedBatches[1], hasLength(40));
    expect(server.live, hasLength(240));
  });

  test(
    'diffing: unchanged history is sent once; edit sends only what changed',
    () async {
      store.upsertWorkout(
        w(
          a,
          daysAgo: 1,
          sets: [
            setRec('b1', bench, loadG: 60000, reps: 5),
            setRec('p1', pullups, reps: 8),
          ],
        ),
      );
      final s = make();
      expect(await s.turnOn(), BestSyncResult.ok);
      expect(server.posts, 1);

      // Same history, including across a restart -> nothing sent.
      expect(await s.sync(), BestSyncResult.ok);
      expect(await make().sync(), BestSyncResult.ok);
      expect(server.posts, 1);

      // Edit only pullups on that day -> only chin_ups goes.
      store.upsertWorkout(
        w(
          a,
          daysAgo: 1,
          sets: [
            setRec('b1', bench, loadG: 60000, reps: 5),
            setRec('p1', pullups, reps: 10),
          ],
        ),
      );
      now += 60000;
      expect(await s.sync(), BestSyncResult.ok);
      expect(server.posts, 2);
      expect(server.postedBatches.last, hasLength(1));
      expect(server.postedBatches.last.single['metric'], 'chin_ups');
      expect(server.postedBatches.last.single['value'], 10);

      // Edit removes bench set -> value: null sent for bench_1rm_kg only.
      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 10)]),
      );
      now += 60000;
      expect(await s.sync(), BestSyncResult.ok);
      expect(server.postedBatches.last, hasLength(1));
      expect(server.postedBatches.last.single['metric'], 'bench_1rm_kg');
      expect(server.postedBatches.last.single['value'], isNull);
      expect(server.live, {'2030-06-19|chin_ups': 10});

      // Next sync sends nothing (tombstone confirmed and dropped from state).
      expect(await s.sync(), BestSyncResult.ok);
      expect(server.posts, 3);
    },
  );

  test('two workouts on one day: deleting the heavier drops to the other, not null', () async {
    store
      ..upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('b1', bench, loadG: 60000, reps: 5)]),
      )
      ..upsertWorkout(
        w(b, daysAgo: 1, sets: [setRec('b2', bench, loadG: 75000, reps: 5)]),
      );
    final s = make();
    expect(await s.turnOn(), BestSyncResult.ok);
    expect(server.live, {'2030-06-19|bench_1rm_kg': 87.5});

    store.deleteWorkout(b, now);
    now += 60000;
    expect(await s.sync(), BestSyncResult.ok);
    expect(server.live, {'2030-06-19|bench_1rm_kg': 70.0});
  });

  test(
    'delete, undo, delete, undo: removes with null and brings back',
    () async {
      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 9)]),
      );
      final s = make();
      expect(await s.turnOn(), BestSyncResult.ok);
      expect(server.live, {'2030-06-19|chin_ups': 9});

      for (var i = 0; i < 3; i++) {
        // Deleting the ONLY workout leaves workouts() empty, deletedWorkoutUuids() non-empty.
        store.deleteWorkout(a, now);
        now += 60000;
        expect(await s.sync(), BestSyncResult.ok);
        expect(server.live, isEmpty);
        expect(server.postedBatches.last.single['value'], isNull);

        store.restoreWorkout(a);
        now += 60000;
        expect(await s.sync(), BestSyncResult.ok);
        expect(server.live, {'2030-06-19|chin_ups': 9});
      }
    },
  );

  test('a day never sent never gets value: null on delete', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('b1', other, loadG: 60000, reps: 5)]),
    );
    final s = make();
    expect(await s.turnOn(), BestSyncResult.ok);
    expect(server.posts, 0);

    store.deleteWorkout(a, now);
    expect(await s.sync(), BestSyncResult.ok);
    expect(server.posts, 0);
  });

  test(
    'empty store (failed restore) removes nothing from the server',
    () async {
      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 9)]),
      );
      expect(await make().turnOn(), BestSyncResult.ok);
      expect(server.live, {'2030-06-19|chin_ups': 9});

      final empty = eng.MemoryStore();
      expect(await make(useStore: empty).sync(), BestSyncResult.ok);
      expect(server.live, {'2030-06-19|chin_ups': 9});
      expect(server.posts, 1);
    },
  );

  test('failed store read removes nothing and returns failed', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 9)]),
    );
    expect(await make().turnOn(), BestSyncResult.ok);

    expect(
      await make(useStore: _ThrowingStore()).sync(),
      BestSyncResult.failed,
    );
    expect(server.live, {'2030-06-19|chin_ups': 9});
    expect(server.posts, 1);
  });

  test(
    'lost answer on delete followed by undo still resends restored value',
    () async {
      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 9)]),
      );
      final s = make();
      expect(await s.turnOn(), BestSyncResult.ok);

      store.deleteWorkout(a, now);
      now += 60000;
      server.loseAnswer = true;
      expect(await s.sync(), BestSyncResult.failed);
      expect(server.live, isEmpty); // delete actually landed on server

      server.loseAnswer = false;
      store.restoreWorkout(a);
      now += 60000;
      expect(await s.sync(), BestSyncResult.ok);
      expect(server.live, {'2030-06-19|chin_ups': 9});
    },
  );

  test('day aging past 183 days does not send value: null', () async {
    store.upsertWorkout(
      w(a, daysAgo: 183, sets: [setRec('p1', pullups, reps: 8)]),
    );
    final s = make();
    expect(await s.turnOn(), BestSyncResult.ok);
    expect(server.posts, 1);

    // Move clock forward 2 days: the workout is now 185 days old.
    now += 2 * day;
    expect(await s.sync(), BestSyncResult.ok);
    expect(server.posts, 1);
    expect(server.live, {'2029-12-19|chin_ups': 8});
  });

  test(
    '404 on POST: notTaken, retries next time, keeps already-sent days',
    () async {
      store.upsertWorkout(
        w(a, daysAgo: 2, sets: [setRec('p1', pullups, reps: 8)]),
      );
      final s = make();
      expect(await s.turnOn(), BestSyncResult.ok);
      expect(server.posts, 1);

      // Server turns feature switch off -> 404 on POST.
      server.deckFitness = false;
      store.upsertWorkout(
        w(b, daysAgo: 1, sets: [setRec('p2', pullups, reps: 10)]),
      );
      expect(await s.sync(), BestSyncResult.notTaken);

      // Feature switch turns back on -> only day b is sent, not day a again.
      server.deckFitness = true;
      expect(await s.sync(), BestSyncResult.ok);
      expect(server.postedBatches.last, hasLength(1));
      expect(server.postedBatches.last.single['day'], '2030-06-19');
      expect(server.live, {
        '2030-06-18|chin_ups': 8,
        '2030-06-19|chin_ups': 10,
      });
    },
  );

  test('404 on initial turnOn (old server without route): notTaken, retries next time', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
    );
    server
      ..deckFitness = false
      ..deleteRouteExists = false;
    final s = make();
    expect(await s.turnOn(), BestSyncResult.notTaken);
    expect(s.on, isTrue);

    server
      ..deckFitness = true
      ..deleteRouteExists = true;
    expect(await make().sync(), BestSyncResult.ok);
    expect(server.live, {'2030-06-19|chin_ups': 8});
  });

  test(
    '401: same path as CoachSync (needsLink, clean start on next key)',
    () async {
      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
      );
      final s = make(keepKey: true);
      expect(await s.turnOn(), BestSyncResult.ok);

      // Another phone took the key -> 401.
      tokens.write('old');
      store.upsertWorkout(
        w(b, daysAgo: 2, sets: [setRec('p2', pullups, reps: 7)]),
      );
      expect(await s.sync(), BestSyncResult.unlinked);
      expect(s.needsLink, isTrue);

      // Server had stale row from the other phone.
      server.bests['2030-06-10|chin_ups'] = (
        value: 15,
        computedAt: '2030-06-10T12:00:00.000Z',
      );

      // Relinked (even without calling relinked(), restart starts clean).
      tokens.write('key');
      expect(await make(keepKey: true).sync(), BestSyncResult.ok);
      expect(server.live, {'2030-06-18|chin_ups': 7, '2030-06-19|chin_ups': 8});
    },
  );

  test('missing key once does not wipe on next sync', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
    );
    final s = make(keepKey: true);
    expect(await s.turnOn(), BestSyncResult.ok);
    server.bests['2030-06-10|chin_ups'] = (
      value: 15,
      computedAt: '2030-06-10T12:00:00.000Z',
    );
    tokens.clear();
    expect(await s.sync(), BestSyncResult.unlinked);
    tokens.write('key');
    expect(await make(keepKey: true).sync(), BestSyncResult.ok);
    expect(server.live, hasLength(2));
  });

  test('422 and rejected > 0 return refused and retry next time', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
    );
    final s = make();
    // Wipe runs first (200), then POST fails 422.
    server.before = (c) =>
        server.forceBests = c.startsWith('POST') ? 422 : null;
    expect(await s.turnOn(), BestSyncResult.refused);

    server
      ..before = null
      ..forceBests = null
      ..forceRejected = 1;
    expect(await s.sync(), BestSyncResult.refused);

    server.forceRejected = 0;
    expect(await s.sync(), BestSyncResult.ok);
    expect(server.live, {'2030-06-19|chin_ups': 8});
  });

  test('off calls DELETE /v1/gym/bests and gives the key back', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
    );
    final s = make();
    expect(await s.turnOn(), BestSyncResult.ok);
    // DELETE works even when the server switch is off.
    server.deckFitness = false;
    expect(await s.turnOff(), isTrue);
    expect(server.bests, isEmpty);
    expect(unlinked, 1);
    expect([s.on, s.removing, s.linked], [false, false, false]);
  });

  test('off without connection or on 404/401 retries DELETE until confirmed, also after restart', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
    );
    expect(await make().turnOn(), BestSyncResult.ok);

    // 503 on DELETE -> removing stays true across restart.
    server.force = 503;
    final s = make();
    expect(await s.turnOff(), isFalse);
    expect([s.on, s.removing, unlinked], [false, true, 0]);

    // 404 on DELETE is never taken as confirmed removed.
    server.force = 404;
    expect(await make().sync(), BestSyncResult.failed);
    expect(make().removing, isTrue);

    // 401 on DELETE needs relink.
    server.force = null;
    tokens.write('old');
    final dead = make();
    expect(await dead.sync(), BestSyncResult.unlinked);
    expect([dead.removing, dead.needsLink], [true, true]);

    // Relinked -> DELETE confirmed -> removing false, key given back.
    tokens.write('key');
    final later = make();
    expect(await later.relinked(), BestSyncResult.off);
    expect(server.bests, isEmpty);
    expect(later.removing, isFalse);
    expect(unlinked, 1);
  });

  test('off in the middle of a run leaves nothing behind', () async {
    for (var d = 0; d < 110; d++) {
      store.upsertWorkout(
        w(
          'aaaaaaaa-0000-4000-8000-${d.toString().padLeft(12, '0')}',
          daysAgo: d,
          sets: [
            setRec('b$d', bench, loadG: 50000, reps: 5),
            setRec('p$d', pullups, reps: 6),
          ],
        ),
      );
    }
    final s = make();
    Future<bool>? off;
    server.before = (c) {
      if (c == 'POST /v1/gym/bests') off ??= s.turnOff();
    };
    await s.turnOn();
    expect(await off!, isTrue);
    expect(server.bests, isEmpty);
    expect(server.posts, 1); // second chunk never went
    expect(unlinked, 1);
  });

  test('on again while removing: sent again and the key stays', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
    );
    final s = make();
    expect(await s.turnOn(), BestSyncResult.ok);
    Future<BestSyncResult>? onAgain;
    server.before = (c) {
      if (c == 'DELETE /v1/gym/bests') onAgain ??= s.turnOn();
    };
    await s.turnOff();
    await onAgain;
    expect([s.on, s.removing, unlinked, s.linked], [true, false, 0, true]);
    expect(server.live, {'2030-06-19|chin_ups': 8});
  });

  test(
    'broken state file reads as off; unwritable file still turns off',
    () async {
      File('${dir.path}/best_sync.json').writeAsStringSync('{"on": tr');
      expect(make().on, isFalse);

      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
      );
      final s = make();
      expect(await s.turnOn(), BestSyncResult.ok);
      Directory('${dir.path}/best_sync.json.tmp').createSync();
      server.force = 503;
      expect(await s.turnOff(), isFalse);
      expect(make().on, isFalse);
      server.force = null;
      expect(await s.turnOff(), isTrue);
      expect(server.bests, isEmpty);
      expect(unlinked, 1);
      tokens.write('key');
      expect(s.turnOn, throwsA(anything));
      expect(s.on, isFalse);
    },
  );

  test(
    'shared key both ways: neither switch revokes while the other is on',
    () async {
      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
      );
      final link = _FakeLink(tokens);
      late CoachSync coach;
      late BestSync best;
      final unlink = sharedUnlink(
        link: link,
        coachNl: false,
        coachSync: () => coach,
        bestSync: () => best,
      );
      coach = makeCoach(unlinkFn: unlink);
      best = make(unlinkFn: unlink);

      // Direction 1: both on -> CoachSync off (key stays!) -> BestSync off (key given back).
      expect(await coach.turnOn(), CoachSyncResult.ok);
      expect(await best.turnOn(), BestSyncResult.ok);
      expect(await coach.turnOff(), isTrue);
      expect(link.unlinks, 0);
      expect(tokens.read(), 'key');
      // BestSync still works with the kept key.
      store.upsertWorkout(
        w(b, daysAgo: 2, sets: [setRec('p2', pullups, reps: 9)]),
      );
      expect(await best.sync(), BestSyncResult.ok);
      expect(server.live['2030-06-18|chin_ups'], 9);
      // Now BestSync turns off -> key is given back.
      expect(await best.turnOff(), isTrue);
      expect(link.unlinks, 1);
      expect(tokens.read(), isNull);

      // Direction 2: both on -> BestSync off (key stays!) -> CoachSync off (key given back).
      tokens.write('key');
      expect(await coach.turnOn(), CoachSyncResult.ok);
      expect(await best.turnOn(), BestSyncResult.ok);
      expect(await best.turnOff(), isTrue);
      expect(link.unlinks, 1);
      expect(tokens.read(), 'key');
      // CoachSync still works with the kept key.
      store.upsertWorkout(
        w(
          'cccccccc-0000-4000-8000-000000000003',
          daysAgo: 3,
          sets: [setRec('p3', pullups, reps: 7)],
        ),
      );
      expect(await coach.sync(), CoachSyncResult.ok);
      // Now CoachSync turns off -> key is given back.
      expect(await coach.turnOff(), isTrue);
      expect(link.unlinks, 2);
      expect(tokens.read(), isNull);
    },
  );

  test('shared key both ways: neither switch revokes while the other is still removing', () async {
    store.upsertWorkout(
      w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
    );
    final link = _FakeLink(tokens);
    late CoachSync coach;
    late BestSync best;
    final unlink = sharedUnlink(
      link: link,
      coachNl: false,
      coachSync: () => coach,
      bestSync: () => best,
    );
    coach = makeCoach(unlinkFn: unlink);
    best = make(unlinkFn: unlink);

    // BestSync offline-off (removing: true), CoachSync online-off -> key stays.
    expect(await coach.turnOn(), CoachSyncResult.ok);
    expect(await best.turnOn(), BestSyncResult.ok);
    server.forceBests = 503;
    expect(await best.turnOff(), isFalse);
    expect(best.removing, isTrue);
    expect(await coach.turnOff(), isTrue);
    expect(link.unlinks, 0);
    expect(tokens.read(), 'key');
    // BestSync finishes removing -> key given back.
    server.forceBests = null;
    expect(await best.sync(), BestSyncResult.off);
    expect(link.unlinks, 1);
    expect(tokens.read(), isNull);

    // Reverse: CoachSync offline-off (removing: true), BestSync online-off -> key stays.
    tokens.write('key');
    expect(await coach.turnOn(), CoachSyncResult.ok);
    expect(await best.turnOn(), BestSyncResult.ok);
    server.forceCoach = 503;
    expect(await coach.turnOff(), isFalse);
    expect(coach.removing, isTrue);
    expect(await best.turnOff(), isTrue);
    expect(link.unlinks, 1);
    expect(tokens.read(), 'key');
    // CoachSync finishes removing -> key given back.
    server.forceCoach = null;
    expect(await coach.sync(), CoachSyncResult.off);
    expect(link.unlinks, 2);
    expect(tokens.read(), isNull);
  });

  test('shared key: sentence box (coachNl) keeps the key even when both switches turn off', () async {
    final link = _FakeLink(tokens);
    late CoachSync coach;
    late BestSync best;
    final unlink = sharedUnlink(
      link: link,
      coachNl: true,
      coachSync: () => coach,
      bestSync: () => best,
    );
    coach = makeCoach(unlinkFn: unlink);
    best = make(unlinkFn: unlink);
    expect(await coach.turnOn(), CoachSyncResult.ok);
    expect(await best.turnOn(), BestSyncResult.ok);
    expect(await coach.turnOff(), isTrue);
    expect(await best.turnOff(), isTrue);
    expect(link.unlinks, 0);
    expect(tokens.read(), 'key');
  });

  test(
    '404 on CoachSync does not touch BestSync state or make BestSync resend',
    () async {
      store.upsertWorkout(
        w(a, daysAgo: 1, sets: [setRec('p1', pullups, reps: 8)]),
      );
      final coach = makeCoach();
      final best = make(keepKey: true);
      expect(await coach.turnOn(), CoachSyncResult.ok);
      expect(await best.turnOn(), BestSyncResult.ok);
      expect(server.posts, 1);

      // CoachSync gets 404 (marks its own sessions for resend).
      server.coachOverlay = false;
      store.upsertWorkout(
        w(b, daysAgo: 2, sets: [setRec('x1', other, loadG: 40000, reps: 8)]),
      );
      expect(await coach.sync(), CoachSyncResult.notTaken);

      // BestSync state is unaffected: day a is not resent.
      expect(await best.sync(), BestSyncResult.ok);
      expect(server.posts, 1);
    },
  );

  test('24-hour full re-send restores server loss across restart', () async {
    store.upsertWorkout(
      w(a, daysAgo: 2, sets: [setRec('p1', pullups, reps: 8)]),
    );
    final coach = makeCoach();
    final best = make(keepKey: true);
    expect(await coach.turnOn(), CoachSyncResult.ok);
    expect(await best.turnOn(), BestSyncResult.ok);
    expect(server.live, {'2030-06-18|chin_ups': 8});
    expect(server.posts, 1);

    // Turning CoachSync off calls DELETE /v1/overlay/app, wiping bests too.
    expect(await coach.turnOff(), isTrue);
    expect(server.live, isEmpty);

    // Incremental send at +12h sends only the new day and does not push back
    // the 24-hour full re-send timer.
    now += 12 * Duration.millisecondsPerHour;
    store.upsertWorkout(
      w(b, daysAgo: 1, sets: [setRec('p2', pullups, reps: 10)]),
    );
    expect(await make(keepKey: true).sync(), BestSyncResult.ok);
    expect(server.posts, 2);
    expect(server.live, {'2030-06-19|chin_ups': 10});

    // Still before 24h (at +23h 59m) across a restart -> nothing sent.
    now = t0 + day - 60000;
    expect(await make(keepKey: true).sync(), BestSyncResult.ok);
    expect(server.posts, 2);
    expect(server.live, {'2030-06-19|chin_ups': 10});

    // At +24h across a restart -> whole window re-sent, restoring day a.
    now = t0 + day;
    expect(await make(keepKey: true).sync(), BestSyncResult.ok);
    expect(server.posts, 3);
    expect(server.live, {'2030-06-18|chin_ups': 8, '2030-06-19|chin_ups': 10});

    // Immediately after (+1m) across a restart -> fullSendAtMs was persisted.
    now += 60000;
    expect(await make(keepKey: true).sync(), BestSyncResult.ok);
    expect(server.posts, 3);

    // Clock jumps backwards before fullSendAtMs -> triggers full re-send.
    now = t0;
    expect(await make(keepKey: true).sync(), BestSyncResult.ok);
    expect(server.posts, 4);
  });

  test('fullSendAtMs does not advance when a batch fails', () async {
    for (var d = 0; d < 110; d++) {
      store.upsertWorkout(
        w(
          'aaaaaaaa-0000-4000-8000-${d.toString().padLeft(12, '0')}',
          daysAgo: d,
          sets: [
            setRec('b$d', bench, loadG: 50000, reps: 5),
            setRec('p$d', pullups, reps: 6),
          ],
        ),
      );
    }

    Future<void> checkNotAdvanced(
      BestSyncResult expected,
      void Function() armSecondBatch,
    ) async {
      final f = File('${dir.path}/best_sync.json');
      if (f.existsSync()) f.deleteSync();
      server
        ..bests.clear()
        ..calls.clear()
        ..postedBatches.clear()
        ..forceBests = null
        ..forceRejected = 0
        ..before = null;
      tokens.write('key');

      var postCount = 0;
      server.before = (c) {
        if (c == 'POST /v1/gym/bests') {
          postCount++;
          if (postCount == 2) armSecondBatch();
        }
      };

      expect(await make(keepKey: true).turnOn(), expected);
      final saved = jsonDecode(f.readAsStringSync()) as Map;
      expect(saved['full_send_at_ms'], isNull);

      // Clear server fault, keep clock within 24h: because the full send did
      // not complete cleanly, the next sync must still resend all 220 items
      // (including the 200 from batch 1).
      server
        ..before = null
        ..forceBests = null
        ..forceRejected = 0
        ..postedBatches.clear();
      tokens.write('key');
      now += 60000;
      expect(await make(keepKey: true).sync(), BestSyncResult.ok);
      final resent = server.postedBatches.fold<int>(
        0,
        (sum, b) => sum + b.length,
      );
      expect(resent, 220);
      final after = jsonDecode(f.readAsStringSync()) as Map;
      expect(after['full_send_at_ms'], now);
    }

    await checkNotAdvanced(
      BestSyncResult.failed,
      () => server.forceBests = 500,
    );
    await checkNotAdvanced(
      BestSyncResult.notTaken,
      () => server.forceBests = 404,
    );
    await checkNotAdvanced(
      BestSyncResult.unlinked,
      () => server.forceBests = 401,
    );
    await checkNotAdvanced(
      BestSyncResult.refused,
      () => server.forceBests = 422,
    );
    await checkNotAdvanced(
      BestSyncResult.refused,
      () => server.forceRejected = 1,
    );
  });

  test('partial batch rejection still records accepted days', () async {
    // Server window starts 1 day later than the phone (phone west of server):
    // phone's today-183 (2029-12-19) is rejected, while today-1 (2030-06-19)
    // in the same batch is applied.
    server.minDay = '2029-12-20';
    store
      ..upsertWorkout(
        w(a, daysAgo: 183, sets: [setRec('p1', pullups, reps: 8)]),
      )
      ..upsertWorkout(w(b, daysAgo: 1, sets: [setRec('p2', pullups, reps: 9)]));

    final s = make();
    expect(await s.turnOn(), BestSyncResult.refused);
    expect(server.live, {'2030-06-19|chin_ups': 9});

    final saved = jsonDecode(
      File('${dir.path}/best_sync.json').readAsStringSync(),
    ) as Map;
    expect(saved['full_send_at_ms'], isNull);

    // Deleting the accepted day must still send value: null and clear it on
    // the server.
    store.deleteWorkout(b, now);
    now += 60000;
    expect(await s.sync(), BestSyncResult.refused);
    expect(server.live, isEmpty);
  });
}
