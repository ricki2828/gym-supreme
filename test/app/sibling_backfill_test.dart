import 'package:flutter_test/flutter_test.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:gym_supreme/app/sibling_backfill.dart';
import 'package:gym_supreme/app/sibling_signal.dart';

const int _day = Duration.millisecondsPerDay;

class _Hs implements SiblingSignalTransport {
  _Hs({this.status0, this.reply = const SiblingResult('ok')});
  SiblingStatus? status0;
  SiblingResult reply;
  final List<Map<String, Object>> sent = [];
  final List<int> done = [];

  /// Runs on each send, to change the store while a backfill is in flight.
  void Function(Map<String, Object> extras)? onSend;

  /// Replies by workout id when set (else [reply]).
  final Map<String, SiblingResult> replies = {};

  @override
  Future<SiblingResult> send(Map<String, Object> extras) async {
    sent.add(extras);
    onSend?.call(extras);
    return replies['${extras['id']}'] ?? reply;
  }

  @override
  Future<SiblingStatus?> status() async => status0;

  @override
  Future<void> backfillDone(int stamp) async => done.add(stamp);
}

SiblingStatus _status({
  bool installed = true,
  int hsStamp = 111,
  int backfillStamp = 0,
  String? status,
  String? reason,
  int atMs = 0,
  int okCount = 0,
}) => SiblingStatus(
  installed: installed,
  hsStamp: hsStamp,
  status: status,
  reason: reason,
  atMs: atMs,
  okCount: okCount,
  backfillStamp: backfillStamp,
);

eng.WorkoutRecord _w(String uuid, int startMs, {int minutes = 50}) =>
    eng.WorkoutRecord(
      uuid: uuid,
      gymId: 'g',
      startedAtMs: startMs,
      tzOffsetMin: 0,
      endedAtMs: startMs + minutes * 60000,
      sets: const [],
    );

void main() {
  final now = DateTime.utc(2026, 12, 19, 3).millisecondsSinceEpoch;

  group('describeSiblingStatus', () {
    String d(SiblingStatus? s) => describeSiblingStatus(s, nowMs: now);

    test('says what it knows', () {
      expect(d(null), 'Unavailable');
      expect(d(_status(installed: false)), 'Health Supreme not installed');
      expect(d(_status()), 'Nothing sent yet');
      expect(
        d(_status(status: 'ok', okCount: 12, atMs: now - 2 * 60000)),
        'OK (12 synced, 2m ago)',
      );
      expect(
        d(_status(status: 'refused', reason: 'caller', atMs: now - 5000)),
        'Refused: caller or signing cert not recognised, just now',
      );
      expect(
        d(
          _status(
            status: 'error',
            reason: 'no_provider',
            atMs: now - 3 * 3600000,
          ),
        ),
        'Failed: Health Supreme is too old, update it, 3h ago',
      );
      expect(
        d(_status(status: 'error', reason: 'security')),
        'Failed: blocked by Android',
      );
    });
  });

  group('SiblingBackfill', () {
    late eng.MemoryStore store;

    setUp(() => store = eng.MemoryStore());

    Future<SiblingBackfillResult> run(_Hs hs, {bool force = false}) =>
        SiblingBackfill.run(
          signal: SiblingSignal(
            transport: hs,
            now: () => DateTime.fromMillisecondsSinceEpoch(now),
          ),
          store: store,
          nowMs: now,
          force: force,
          gap: Duration.zero,
        );

    test(
      'replays the last 30 days as end signals, then remembers the install',
      () async {
        store.upsertWorkout(_w('recent-00001', now - 2 * _day));
        store.upsertWorkout(_w('edge-0000001', now - 29 * _day));
        store.upsertWorkout(_w('old-000000001', now - 31 * _day));
        final hs = _Hs(status0: _status());
        final r = await run(hs);
        expect(r.sent, 2);
        expect(hs.sent.map((e) => e['id']), ['edge-0000001', 'recent-00001']);
        expect(
          hs.sent.every((e) => e['event'] == 'end' && e['app'] == 'gym'),
          isTrue,
        );
        expect(hs.done, [111]);
      },
    );

    test('runs once per Health Supreme install', () async {
      store.upsertWorkout(_w('recent-00001', now - _day));
      final hs = _Hs(status0: _status(backfillStamp: 111));
      final r = await run(hs);
      expect(r.sent, 0);
      expect(r.skipped, 'done_for_install');
      expect(hs.sent, isEmpty);

      // A new install or update of Health Supreme changes the stamp: again.
      hs.status0 = _status(hsStamp: 222, backfillStamp: 111);
      expect((await run(hs)).sent, 1);
      expect(hs.done, [222]);
    });

    test('force replays even when already done', () async {
      store.upsertWorkout(_w('recent-00001', now - _day));
      final hs = _Hs(status0: _status(backfillStamp: 111));
      expect((await run(hs, force: true)).sent, 1);
    });

    test('sends nothing when Health Supreme is not installed', () async {
      store.upsertWorkout(_w('recent-00001', now - _day));
      final hs = _Hs(status0: _status(installed: false));
      final r = await run(hs);
      expect(r.skipped, 'not_installed');
      expect(hs.sent, isEmpty);
      expect(hs.done, isEmpty);
    });

    test('no native status means no run', () async {
      store.upsertWorkout(_w('recent-00001', now - _day));
      final hs = _Hs();
      expect((await run(hs)).skipped, 'no_status');
      expect(hs.sent, isEmpty);
    });

    test(
      'stops at the first refusal and does not mark the install done',
      () async {
        store.upsertWorkout(_w('first-000001', now - 3 * _day));
        store.upsertWorkout(_w('second-00001', now - 2 * _day));
        final hs = _Hs(
          status0: _status(),
          reply: const SiblingResult('refused', 'caller'),
        );
        final r = await run(hs);
        expect(hs.sent, hasLength(1));
        expect(r.sent, 0);
        expect(r.stopped?.reason, 'caller');
        expect(hs.done, isEmpty);
      },
    );

    test('skips deleted workouts and ones with no length', () async {
      store.upsertWorkout(_w('deleted-0001', now - _day));
      store.deleteWorkout('deleted-0001', now);
      store.upsertWorkout(_w('zero-0000001', now - _day, minutes: 0));
      store.upsertWorkout(_w('kept-0000001', now - _day));
      final hs = _Hs(status0: _status());
      expect((await run(hs)).sent, 1);
      expect(hs.sent.single['id'], 'kept-0000001');
    });

    test('a workout deleted while the backfill runs is not reported', () async {
      store.upsertWorkout(_w('first-000001', now - 3 * _day));
      store.upsertWorkout(_w('second-00001', now - 2 * _day));
      final hs = _Hs(status0: _status());
      hs.onSend = (e) {
        if (e['id'] == 'first-000001') store.deleteWorkout('second-00001', now);
      };
      final r = await run(hs);
      expect(hs.sent.map((e) => e['id']), ['first-000001']);
      expect(r.sent, 1);
    });

    test(
      'a session HS refuses as payload is skipped, the rest still go',
      () async {
        store.upsertWorkout(_w('long-0000001', now - 3 * _day));
        store.upsertWorkout(_w('after-000001', now - 2 * _day));
        final hs = _Hs(status0: _status());
        hs.replies['long-0000001'] = const SiblingResult('refused', 'payload');
        final r = await run(hs);
        expect(hs.sent, hasLength(2));
        expect(r.sent, 1);
        expect(r.stopped, isNull);
        expect(hs.done, [111]);
      },
    );

    test('a session over 24 h is never sent', () async {
      store.upsertWorkout(_w('long-0000001', now - 3 * _day, minutes: 25 * 60));
      store.upsertWorkout(_w('after-000001', now - 2 * _day));
      final hs = _Hs(status0: _status());
      final r = await run(hs);
      expect(hs.sent.map((e) => e['id']), ['after-000001']);
      expect(r.sent, 1);
    });

    test('a second run while one is going does nothing', () async {
      store.upsertWorkout(_w('recent-00001', now - _day));
      final hs = _Hs(status0: _status());
      final both = await Future.wait([run(hs), run(hs)]);
      expect(both.map((r) => r.sent).toList()..sort(), [0, 1]);
      expect(hs.sent, hasLength(1));
    });
  });

  test('siblingBackfillMessage', () {
    expect(
      siblingBackfillMessage(const SiblingBackfillResult(sent: 3)),
      'Synced 3 workouts',
    );
    expect(
      siblingBackfillMessage(const SiblingBackfillResult(sent: 1)),
      'Synced 1 workout',
    );
    expect(
      siblingBackfillMessage(const SiblingBackfillResult(sent: 0)),
      'Nothing to sync in the last 30 days',
    );
    expect(
      siblingBackfillMessage(
        const SiblingBackfillResult(sent: 0, skipped: 'not_installed'),
      ),
      'Health Supreme is not installed',
    );
    expect(
      siblingBackfillMessage(
        const SiblingBackfillResult(
          sent: 2,
          stopped: SiblingResult('refused', 'caller'),
        ),
      ),
      startsWith('Stopped after 2 synced: Refused:'),
    );
  });
}
