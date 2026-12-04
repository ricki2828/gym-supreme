// 0.3 I1: import, the counterpart of export (plan gym-supreme-0.3 §2 I1).
// Every test runs on both stores; SQLite-only checks are marked. The
// fixture (six workouts, two gyms) comes from delete_edit_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:gym_engine/sqlite_store.dart';
import 'package:test/test.dart';

import 'delete_edit_test.dart' as d;

GymEngine engineOn(HistoryStore store, {int Function()? now}) => GymEngine(
  catalog: d.catalog,
  store: store,
  nowMs: now ?? () => d.monday + 2 * 3600 * 1000,
  tzOffsetMin: () => 480,
);

Map<String, Object?> decode(String json) =>
    (jsonDecode(json) as Map).cast<String, Object?>();

/// The export minus what legitimately differs between two phones.
Map<String, Object?> comparable(GymEngine e) {
  final j = decode(e.export(appVersion: 'x').json)..remove('exported_at_ms');
  return j;
}

/// Everything a stat reads, keyed by the source rig's gym ids.
String view(GymEngine e, String g1, String g2) => jsonEncode({
  'history': [
    for (final h in e.history()) [h.uuid, h.gymName, h.volumeKg, h.setCount],
  ],
  'muscles': {
    for (final m in e.muscleStatus(gymId: g1).values)
      m.muscleId: [m.lastTrainedAtMs, m.daysSince, m.resting],
  },
  'summaries': {
    for (final w in e.store.workouts())
      w.uuid: () {
        final s = e.summary(w.uuid);
        return [
          s.volumeKg,
          s.volumeDeltaPct,
          s.weeklyStreak,
          [for (final p in s.pbs) '${p.exerciseId}/${p.kind}/${p.loadG}'],
        ];
      }(),
  },
  'last': [
    for (final g in [g1, g2])
      for (final x in [d.bench, d.row])
        e.lastTime(gymId: g, exerciseId: x)?.workoutUuid,
  ],
  'suggest': [
    for (final g in [g1, g2])
      for (final item
          in e.suggest(gymId: g, muscleIds: ['chest', 'lats'], seed: 3).items)
        [
          item.exerciseId,
          item.reason,
          [for (final s in item.sets) '${s.loadG}x${s.reps}'],
        ],
  ],
  'counters': () {
    final c = e.counters();
    return [c.sessionsTotal, c.sessionsLast14Days, c.doneSets, c.oneTapRate];
  }(),
});

void main() {
  test('importMaxSchemaVersion tracks the SQLite schema', () {
    expect(importMaxSchemaVersion, latestSchemaVersion);
    expect(importMaxExportFormat, exportFormat);
  });

  for (final (name, make) in <(String, HistoryStore Function())>[
    ('memory store', MemoryStore.new),
    ('sqlite store', SqliteStore.inMemory),
  ]) {
    group(name, () => cases(make));
  }

  group('sqlite only', () {
    test('a database error mid-batch writes nothing (set id clash)', () {
      final src = d.Rig(SqliteStore.inMemory());
      final file = src.engine.export(appVersion: 'x').json;
      final dst = engineOn(SqliteStore.inMemory());
      // A local workout already owns w6's first set id (set_id is a global
      // primary key). w1..w5 insert first; w6 then fails inside the
      // transaction.
      dst.store.upsertWorkout(
        d.rec('local', 'gx', 'push', d.monday - 30 * d.day, [
          d.done(d.bench, 10000, 10),
        ]),
      );
      final clash = decode(file);
      final w6 = (clash['workouts'] as List).last as Map;
      ((w6['sets'] as List).first as Map)['set_id'] = 'local:0';
      final before = comparable(dst);
      expect(
        () => dst.importBundle(jsonEncode(clash)),
        throwsA(isA<ImportRefused>()),
      );
      expect(comparable(dst), before);
      expect(dst.store.workouts().map((w) => w.uuid), ['local']);
      expect(dst.gyms(), isEmpty);
    });
  });

  group('memory store only', () {
    test('a store error after workouts were written rolls them back', () {
      final src = d.Rig(MemoryStore());
      final file = src.engine.export(appVersion: 'x').json;
      final store = _FailingGymStore();
      final dst = engineOn(store);
      expect(() => dst.importBundle(file), throwsA(isA<ImportRefused>()));
      expect(store.workouts(), isEmpty);
      expect(store.hrByWorkout.values.expand((x) => x), isEmpty);
      expect(store.gyms(), isEmpty);
    });
  });
}

class _FailingGymStore extends MemoryStore {
  @override
  void upsertGym(Gym gym) => throw StateError('disk full');
}

void cases(HistoryStore Function() make) {
  /// The source phone: six workouts with HR, one edited, non-default
  /// settings.
  d.Rig source() {
    final r = d.Rig(make());
    r.engine.editWorkout('w5', [
      WorkoutEdit.setValues(r.sid('w5', 0), loadG: 23000, reps: 9),
    ]);
    r.store.saveSettings(
      const Settings(bodyweightG: 82000, defaultMinutes: 50),
    );
    return r;
  }

  test('round trip: export -> empty store -> import = same stats', () {
    final src = source();
    final file = src.engine.export(appVersion: 'x').json;
    final dst = engineOn(make());
    final c = dst.importBundle(file);
    expect(c.workoutsAdded, 6);
    expect(c.skippedExisting + c.skippedDeleted, 0);
    expect(c.gymsAdded, 2);
    expect(c.hrSamplesAdded, 0, reason: 'the export carries no HR');
    expect(c.settingsRestored, isTrue);
    expect(view(dst, src.g1, src.g2), view(src.engine, src.g1, src.g2));
    // Nothing excluded here (no deletes, settings filled): the whole
    // export matches.
    expect(comparable(dst), comparable(src.engine));
    expect(dst.store.workout('w5')!.editedAtMs, src.w('w5').editedAtMs);
    expect(dst.store.hrSamples('w1'), isEmpty);
  });

  test('re-import is a no-op', () {
    final file = source().engine.export(appVersion: 'x').json;
    final dst = engineOn(make());
    dst.importBundle(file);
    final after = comparable(dst);
    final c = dst.importBundle(file);
    expect(c.workoutsAdded, 0);
    expect(c.skippedExisting, 6);
    expect(c.gymsAdded, 0);
    expect(c.gymsKept, 2);
    expect(c.hrSamplesAdded, 0);
    expect(c.settingsRestored, isFalse);
    expect(c.isNoOp, isTrue);
    expect(comparable(dst), after);
  });

  test('partial overlap adds only the new ones; a local edit stays', () {
    final src = source();
    final full = src.engine.export(appVersion: 'x').json;
    final half = decode(full);
    half['workouts'] = (half['workouts'] as List).take(3).toList();
    final dst = engineOn(make());
    expect(dst.importBundle(jsonEncode(half)).workoutsAdded, 3);
    // He edits w2 on the new phone; the file's older w2 must not revert it.
    dst.editWorkout('w2', [
      WorkoutEdit.setValues('w2:0', loadG: 30000, reps: 5),
    ]);
    final preview = dst.previewImport(full);
    final c = dst.importBundle(full);
    for (final x in [preview, c]) {
      expect(x.workoutsAdded, 3);
      expect(x.skippedExisting, 3);
    }
    expect(dst.store.workouts().map((w) => w.uuid), [
      'w1', 'w2', 'w3', 'w4', 'w5', 'w6', //
    ]);
    expect(dst.store.workout('w2')!.sets.first.loadG, 30000);
  });

  test('a uuid deleted here is skipped, never resurrected', () {
    final file = source().engine.export(appVersion: 'x').json;
    final dst = engineOn(make());
    dst.importBundle(file);
    expect(dst.deleteWorkout('w3'), isNotNull);
    final c = dst.importBundle(file);
    expect(c.skippedDeleted, 1);
    expect(c.skippedExisting, 5);
    expect(c.workoutsAdded, 0);
    expect(dst.store.workout('w3'), isNull);
    expect(dst.store.deletedWorkoutUuids(), ['w3']);
    expect(dst.history().map((h) => h.uuid), isNot(contains('w3')));
  });

  test('file tombstones are information only (plan: not imported)', () {
    final src = source();
    src.engine.deleteWorkout('w2');
    final file = src.engine.export(appVersion: 'x').json;
    expect(decode(file)['deleted_workout_uuids'], ['w2']);
    final dst = engineOn(make());
    final c = dst.importBundle(file);
    expect(c.deletedInFile, 1);
    expect(c.workoutsAdded, 5);
    expect(dst.store.deletedWorkoutUuids(), isEmpty);
    expect(dst.store.hasWorkout('w2'), isFalse);
    // Stats still match the source: w2 is gone on both.
    expect(view(dst, src.g1, src.g2), view(src.engine, src.g1, src.g2));
    // Named exclusions in the re-export: tombstones and their counter.
    final a = comparable(src.engine), b = comparable(dst);
    expect(a['deleted_workout_uuids'], ['w2']);
    expect(b['deleted_workout_uuids'], isEmpty);
    for (final m in [a, b]) {
      m.remove('deleted_workout_uuids');
      (m['counters'] as Map).remove('workouts_deleted');
    }
    expect(b, a);
  });

  test('a local live workout is never deleted by a file tombstone', () {
    final src = source();
    final first = src.engine.export(appVersion: 'x').json;
    src.engine.deleteWorkout('w4');
    final later = src.engine.export(appVersion: 'x').json;
    final dst = engineOn(make());
    dst.importBundle(first);
    final c = dst.importBundle(later);
    expect(c.skippedExisting, 5);
    expect(dst.store.workout('w4'), isNotNull);
  });

  const appSettings = {
    'profile': '{"sex":"m","birthYear":1990,"bodyweight":[[1,82000]]}',
    'strength_confirmed': '[{"id":"w6:0","g":24000,"r":8}]',
    'strength_ignored': '[{"id":"w6:1","g":60000,"r":10}]',
    'rotation': '{"order":["push","pull","legs"],"next":2}',
    'rotation_last_uuid': '"w6"',
  };

  test('B70 profile, confirmed strength flags and rotation round-trip', () {
    final src = source();
    for (final e in appSettings.entries) {
      src.store.saveSetting(e.key, e.value);
    }
    final file = src.engine.export(appVersion: 'x').json;
    final j = decode(file);
    expect(j['export_format'], 2, reason: 'additive key, no format bump');
    final dst = engineOn(make());
    final c = dst.importBundle(file);
    expect(c.appSettingsRestored, 4, reason: "last uuid rides with rotation");
    for (final e in appSettings.entries) {
      expect(dst.store.setting(e.key), e.value, reason: e.key);
    }
    expect(comparable(dst), comparable(src.engine));
    // Re-import: nothing to restore, and his own values are never replaced.
    dst.store.saveSetting('profile', '{"own":1}');
    final again = dst.importBundle(file);
    expect(again.appSettingsRestored, 0);
    expect(again.isNoOp, isTrue);
    expect(dst.store.setting('profile'), '{"own":1}');
  });

  test('B70 a bundle without app_settings (old app) still imports', () {
    final src = source();
    final j = decode(src.engine.export(appVersion: 'x').json);
    expect(j.containsKey('app_settings'), isFalse, reason: 'none stored');
    final dst = engineOn(make());
    final c = dst.importBundle(jsonEncode(j));
    expect(c.workoutsAdded, 6);
    expect(c.appSettingsRestored, 0);
    expect(dst.store.setting('profile'), isNull);
  });

  test('B70 unknown or non-JSON app_settings entries are skipped', () {
    final j = decode(source().engine.export(appVersion: 'x').json);
    j['app_settings'] = {
      'profile': '{"ok":1}',
      'rotation': 'not json',
      'future_key': '1',
    };
    final dst = engineOn(make());
    final c = dst.importBundle(jsonEncode(j));
    expect(c.appSettingsRestored, 1);
    expect(dst.store.setting('rotation'), isNull);
    expect(dst.store.setting('future_key'), isNull);
  });

  test('B70 odd app_settings never refuse the file', () {
    final base = decode(source().engine.export(appVersion: 'x').json);
    for (final odd in <Object?>[
      {'profile': 5},
      {
        'units': {'kg': true},
        'profile': '{"ok":1}',
      }, // a newer app's key
      'a string',
      [1, 2],
    ]) {
      final j = {...base, 'app_settings': odd};
      final dst = engineOn(make());
      final c = dst.importBundle(jsonEncode(j));
      expect(c.workoutsAdded, 6, reason: '$odd');
      expect(dst.store.setting('units'), isNull);
    }
  });

  test('B70 confirmed strength flags merge by set id; own wins', () {
    final j = decode(source().engine.export(appVersion: 'x').json);
    j['app_settings'] = {
      'strength_confirmed':
          '[{"id":"a","g":1000,"r":5},{"id":"b","g":2000,"r":6}]',
    };
    final dst = engineOn(make());
    dst.store.saveSetting('strength_confirmed', '[{"id":"a","g":9000,"r":3}]');
    final c = dst.importBundle(jsonEncode(j));
    expect(c.appSettingsRestored, 1);
    expect(jsonDecode(dst.store.setting('strength_confirmed')!), [
      {'id': 'a', 'g': 9000, 'r': 3},
      {'id': 'b', 'g': 2000, 'r': 6},
    ]);
    expect(dst.importBundle(jsonEncode(j)).appSettingsRestored, 0);
  });

  test('U27 ignored strength flags merge by set id; own wins', () {
    final j = decode(source().engine.export(appVersion: 'x').json);
    j['app_settings'] = {
      'strength_ignored':
          '[{"id":"a","g":1000,"r":5},{"id":"b","g":2000,"r":6}]',
    };
    final dst = engineOn(make());
    dst.store.saveSetting('strength_ignored', '[{"id":"a","g":9000,"r":3}]');
    final c = dst.importBundle(jsonEncode(j));
    expect(c.appSettingsRestored, 1);
    expect(jsonDecode(dst.store.setting('strength_ignored')!), [
      {'id': 'a', 'g': 9000, 'r': 3},
      {'id': 'b', 'g': 2000, 'r': 6},
    ]);
  });

  test('B70 own profile and rotation are kept and counted', () {
    final src = source();
    src.store.saveSetting('profile', '{"a":1}');
    src.store.saveSetting('rotation', '{"order":["push"],"next":0}');
    src.store.saveSetting('rotation_last_uuid', '"w6"');
    final file = src.engine.export(appVersion: 'x').json;
    final dst = engineOn(make());
    dst.store.saveSetting('rotation', '{"order":["pull"],"next":0}');
    final c = dst.importBundle(file);
    expect(c.appSettingsRestored, 1, reason: 'profile only');
    expect(c.appSettingsKept, 1, reason: 'rotation differs');
    expect(dst.store.setting('rotation'), '{"order":["pull"],"next":0}');
    expect(
      dst.store.setting('rotation_last_uuid'),
      isNull,
      reason: 'follows rotation, which was not restored',
    );
  });

  test('export_format 1 (0.2.0) is accepted', () {
    final j = decode(source().engine.export(appVersion: 'x').json);
    // The 0.2.0 bundle (git show v0.2.0-dogfood:.../engine.dart): no
    // edited_at_ms, deleted_workout_uuids, workouts_deleted or hr.
    j['export_format'] = 1;
    j['schema_version'] = 1;
    j.remove('deleted_workout_uuids');
    (j['counters'] as Map).remove('workouts_deleted');
    for (final w in (j['workouts'] as List).cast<Map>()) {
      w
        ..remove('edited_at_ms')
        ..remove('hr');
    }
    final dst = engineOn(make());
    final c = dst.importBundle(jsonEncode(j));
    expect(c.exportFormat, 1);
    expect(c.workoutsAdded, 6);
    expect(c.hrSamplesAdded, 0);
    expect(dst.store.workout('w5')!.editedAtMs, isNull);
  });

  test('a real 0.2.0 export (format 1) imports whole', () {
    // test/fixtures/export_v1_from_0.2.0.json was written once by the
    // v0.2.0-dogfood engine (the tag's packages/gym_engine, GymEngine.export).
    final file = File('test/fixtures/export_v1_from_0.2.0.json')
        .readAsStringSync();
    final j = decode(file);
    expect(j['export_format'], 1);
    final dst = engineOn(make(), now: () => j['exported_at_ms']! as int);
    final c = dst.importBundle(file);
    expect(c.exportFormat, 1);
    expect(c.workoutsAdded, 3);
    expect(c.gymsAdded, 1);
    expect(c.settingsRestored, isTrue);
    expect(dst.store.settings().bodyweightG, 81000);
    final out = comparable(dst);
    // Same workouts, sets, gyms and settings as the 0.2.0 file; only the
    // format-2 additions differ.
    expect(out['workouts'], [
      for (final w in (j['workouts'] as List).cast<Map>())
        {...w, 'edited_at_ms': null},
    ]);
    expect(out['gyms'], j['gyms']);
    expect(out['settings'], j['settings']);
    final c1 = (j['counters'] as Map)..remove('native');
    final c2 = (out['counters'] as Map)
      ..remove('native')
      ..remove('workouts_deleted');
    expect(c2, c1);
    expect(dst.importBundle(file).workoutsAdded, 0);
  });

  group('refused, nothing written', () {
    late String file;
    late GymEngine dst;
    late Map<String, Object?> before;

    setUp(() {
      file = source().engine.export(appVersion: 'x').json;
      // A phone with one workout, one gym and its own settings.
      dst = engineOn(make());
      final g = dst.gymFromPreset('condo', name: 'Mine');
      dst.saveGym(g);
      dst.store.upsertWorkout(
        d.rec('mine', g.id, 'push', d.monday - 20 * d.day, [
          d.done(d.bench, 10000, 10),
        ]),
      );
      before = comparable(dst);
    });

    void refused(String text, Matcher message) {
      expect(
        () => dst.previewImport(text),
        throwsA(isA<ImportRefused>().having((e) => e.message, 'm', message)),
      );
      expect(
        () => dst.importBundle(text),
        throwsA(isA<ImportRefused>().having((e) => e.message, 'm', message)),
      );
      expect(comparable(dst), before);
    }

    String edit(void Function(Map<String, Object?> j) f) {
      final j = decode(file);
      f(j);
      return jsonEncode(j);
    }

    Map<String, Object?> set0(Map<String, Object?> j) =>
        (((j['workouts'] as List).last as Map)['sets'] as List).first
            as Map<String, Object?>;

    test('malformed', () {
      refused('not json', contains('not a Gym Supreme export'));
      refused('[1,2]', contains('not a Gym Supreme export'));
      refused('{"workouts": []}', contains('no export_format'));
    });

    test('a leading UTF-8 BOM is accepted, not refused', () {
      final c = dst.importBundle('\uFEFF$file');
      expect(c.workoutsAdded, 6);
      expect(dst.previewImport('\uFEFF$file').workoutsAdded, 0);
      // A BOM anywhere else is still malformed.
      final after = comparable(dst);
      expect(
        () => dst.importBundle('\uFEFF\uFEFF$file'),
        throwsA(isA<ImportRefused>()),
      );
      expect(comparable(dst), after);
    });

    test('truncated', () {
      refused(file.substring(0, file.length ~/ 2), contains('cut short'));
      refused(file.substring(0, file.length - 1), contains('cut short'));
    });

    test('future format, schema or snapshot schema', () {
      refused(edit((j) => j['export_format'] = 4), contains('newer version'));
      refused(
        edit((j) => j['schema_version'] = importMaxSchemaVersion + 1),
        contains('newer version'),
      );
      refused(edit((j) => j['snapshot_schema'] = 2), contains('newer version'));
    });

    test('a bad field anywhere refuses the whole file', () {
      refused(edit((j) => set0(j)['load_g'] = '20'), contains('load_g'));
      refused(edit((j) => set0(j)['load_g'] = 20.5), contains('load_g'));
      refused(edit((j) => set0(j)['kind'] = 'superset'), contains('kind'));
      refused(
        edit((j) => set0(j)['completion'] = 'maybe'),
        contains('completion'),
      );
      refused(
        edit((j) => set0(j)['skipped'] = true),
        contains('both skipped and done'),
      );
      refused(
        edit((j) => ((j['workouts'] as List).last as Map).remove('uuid')),
        contains('uuid'),
      );
      refused(
        edit(
          (j) => ((j['workouts'] as List).last as Map)['hr'] = [
            [1, 2, 3],
          ],
        ),
        contains('hr sample'),
      );
      refused(
        edit((j) => ((j['gyms'] as List).first as Map)['kit'] = 'x'),
        contains('kit'),
      );
    });

    test('values a history edit would refuse (D1 rules)', () {
      refused(edit((j) => set0(j)['reps'] = 0), contains('0 reps'));
      refused(edit((j) => set0(j)['reps'] = -1), contains('-1 reps'));
      refused(edit((j) => set0(j)['load_g'] = -500), contains('negative load'));
      refused(
        edit(
          (j) =>
              set0(j)['ended_at_ms'] = (set0(j)['started_at_ms']! as int) - 1,
        ),
        contains('set ends before it starts'),
      );
      refused(
        edit((j) => ((j['workouts'] as List).last as Map)['paused_ms'] = -1),
        contains('negative pause'),
      );
    });

    test('a workout ending before it starts imports, end clamped', () {
      // Workout start and end are wall-clock reads: a clock step back
      // during the session leaves end < start in a real export.
      final j = decode(file);
      final w = (j['workouts'] as List).last as Map;
      final uuid = w['uuid'] as String;
      final started = w['started_at_ms'] as int;
      w['ended_at_ms'] = started - 60000;
      w['paused_ms'] = 30000;
      final text = jsonEncode(j);
      final p = dst.previewImport(text);
      expect(p.workoutsAdded, 6);
      expect(p.endsClamped, 1);
      final c = dst.importBundle(text);
      expect(c.workoutsAdded, 6);
      expect(c.endsClamped, 1);
      final stored = dst.store.workout(uuid)!;
      expect(stored.startedAtMs, started);
      expect(stored.endedAtMs, started);
      expect(stored.pausedMs, 0, reason: 'no negative duration');
      expect(stored.durationMs, 0);
      // A second import skips it: nothing is clamped again.
      expect(dst.importBundle(text).endsClamped, 0);
    });

    test('an untouched export clamps nothing', () {
      expect(dst.importBundle(file).endsClamped, 0);
    });

    test('a skipped set with null reps and a 0 load is fine', () {
      final j = decode(file);
      set0(j)
        ..['skipped'] = true
        ..['completion'] = null
        ..['reps'] = null
        ..['load_g'] = 0;
      expect(dst.importBundle(jsonEncode(j)).workoutsAdded, 6);
    });

    test('settings with a zero or negative value', () {
      refused(
        edit((j) => (j['settings'] as Map)['default_minutes'] = 0),
        contains('settings'),
      );
      refused(
        edit((j) => (j['settings'] as Map)['rest_compound_s'] = -5),
        contains('settings'),
      );
    });

    test('duplicates inside the file', () {
      refused(
        edit((j) {
          final ws = j['workouts'] as List;
          ws.add(ws.first);
        }),
        contains('appears twice'),
      );
      refused(
        edit((j) => set0(j)['set_id'] = 'w1:0'),
        contains('appears twice'),
      );
    });
  });

  group('gyms, kit and settings', () {
    test('a gym id already here keeps its name and kit; new ones are added '
        'with kit', () {
      final src = source();
      final file = decode(src.engine.export(appVersion: 'x').json);
      final dst = engineOn(make());
      final mine = Gym(
        id: src.g1,
        name: 'My name',
        kit: const {'barbell': KitItem(equipmentId: 'barbell')},
      );
      dst.saveGym(mine);
      final c = dst.importBundle(jsonEncode(file));
      expect(c.gymsKept, 1);
      expect(c.gymsAdded, 1);
      expect(dst.gym(src.g1)!.name, 'My name');
      expect(dst.gym(src.g1)!.kit.keys, ['barbell']);
      final g2 = dst.gym(src.g2)!;
      expect(g2.name, 'Hotel');
      expect(g2.kit, src.engine.gym(src.g2)!.kit);
    });

    test('a workout whose gym is in no list still imports', () {
      final j = decode(source().engine.export(appVersion: 'x').json);
      ((j['workouts'] as List).first as Map)['gym_id'] = 'gone-gym';
      final dst = engineOn(make());
      dst.importBundle(jsonEncode(j));
      expect(dst.store.workout('w1')!.gymId, 'gone-gym');
      expect(dst.history().firstWhere((h) => h.uuid == 'w1').gymName, '');
    });

    test('his own settings are kept; defaults are filled from the file', () {
      final file = source().engine.export(appVersion: 'x').json;
      final mine = engineOn(make());
      mine.store.saveSettings(const Settings(restCompoundS: 90));
      expect(mine.previewImport(file).settingsRestored, isFalse);
      expect(mine.importBundle(file).settingsRestored, isFalse);
      expect(mine.store.settings().restCompoundS, 90);
      expect(mine.store.settings().bodyweightG, isNull);

      final fresh = engineOn(make());
      expect(fresh.previewImport(file).settingsRestored, isTrue);
      expect(fresh.store.settings().bodyweightG, isNull, reason: 'preview');
      expect(fresh.importBundle(file).settingsRestored, isTrue);
      expect(fresh.store.settings().bodyweightG, 82000);
      expect(fresh.store.settings().defaultMinutes, 50);
    });

    test('rotation is imported when this phone has none (B70)', () {
      final src = source();
      src.store.saveSetting('rotation', '{"order":["push","pull"],"next":1}');
      final dst = engineOn(make());
      dst.importBundle(src.engine.export(appVersion: 'x').json);
      expect(
        dst.store.setting('rotation'),
        '{"order":["push","pull"],"next":1}',
      );
    });
  });

  group('HR samples', () {
    test('not exported (size: a 1 Hz strap would outgrow the picker cap)', () {
      final src = source();
      expect(src.store.hrSamples('w6'), isNotEmpty);
      final j = decode(src.engine.export(appVersion: 'x').json);
      for (final w in (j['workouts'] as List).cast<Map>()) {
        expect(w.containsKey('hr'), isFalse);
      }
    });

    test('a file with a per-workout hr list imports it', () {
      final j = decode(source().engine.export(appVersion: 'x').json);
      final w6 = (j['workouts'] as List).cast<Map>().last;
      w6['hr'] = [
        for (var i = 0; i < 5; i++) [d.monday + 10000 + i * 1000, 90 + i],
        [d.monday + 10000, 99], // same t_ms again: the first one is kept
      ];
      final dst = engineOn(make());
      expect(dst.importBundle(jsonEncode(j)).hrSamplesAdded, 5);
      expect(dst.store.hrSamples('w6').map((h) => h.bpm), [90, 91, 92, 93, 94]);
    });

    test('a skipped workout keeps its local HR untouched', () {
      final file = decode(source().engine.export(appVersion: 'x').json);
      for (final w in (file['workouts'] as List).cast<Map>()) {
        w['hr'] = [
          [d.monday, 199],
        ];
      }
      final dst = engineOn(make());
      dst.store.upsertWorkout(
        d.rec('w1', 'gx', 'push', d.monday - 14 * d.day, [
          d.done(d.bench, 20000, 10),
        ]),
        hr: const [HrSample(5, 60)],
      );
      final c = dst.importBundle(jsonEncode(file));
      expect(c.skippedExisting, 1);
      expect(c.hrSamplesAdded, 5);
      expect(dst.store.hrSamples('w1').map((h) => h.bpm), [60]);
    });
  });

  test('preview writes nothing', () {
    final file = source().engine.export(appVersion: 'x').json;
    final dst = engineOn(make());
    final before = comparable(dst);
    final c = dst.previewImport(file);
    expect(c.workoutsAdded, 6);
    expect(c.gymsAdded, 2);
    expect(comparable(dst), before);
  });
}
