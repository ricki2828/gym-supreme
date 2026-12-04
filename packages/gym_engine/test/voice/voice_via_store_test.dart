import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:gym_engine/sqlite_store.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../delete_edit_test.dart' as d;

/// `via: voice` through storage, export, import and history edits. SQLite
/// schema v3 adds the nullable column; an older reader never sees it.
GymEngine engineOn(HistoryStore store) => GymEngine(
  catalog: d.catalog,
  store: store,
  nowMs: () => d.monday + 2 * 3600 * 1000,
  tzOffsetMin: () => 480,
);

WorkoutRecord voiceWorkout(String gym) {
  final at = d.monday - 3 * d.day;
  SetRecord set(int i, {SetVia? via}) => SetRecord(
    setId: 'vw:$i',
    exerciseId: d.bench,
    exerciseName: d.bench,
    exercisePosition: 0,
    setOrdinal: i + 1,
    loadG: 22500,
    reps: 8,
    completion: Completion.tapUnchanged,
    startedAtMs: at + i * 120000,
    endedAtMs: at + (i + 1) * 120000,
    offsetMs: (i + 1) * 120000,
    via: via,
  );
  return WorkoutRecord(
    uuid: 'vw',
    gymId: gym,
    muscles: const ['chest'],
    startedAtMs: at,
    tzOffsetMin: 480,
    endedAtMs: at + 400000,
    appVersion: '0.4.0',
    sets: [
      set(0, via: SetVia.voice),
      set(1),
    ],
  );
}

List<SetVia?> vias(HistoryStore s, String uuid) => [
  for (final x in s.workout(uuid)!.sets) x.via,
];

Map<String, Object?> decode(String j) =>
    (jsonDecode(j) as Map).cast<String, Object?>();

void main() {
  for (final (name, make) in <(String, HistoryStore Function())>[
    ('memory store', MemoryStore.new),
    ('sqlite store', SqliteStore.inMemory),
  ]) {
    group(name, () {
      late d.Rig src;
      setUp(() {
        src = d.Rig(make());
        src.store.upsertWorkout(voiceWorkout(src.g1));
      });

      test('via survives the store', () {
        expect(vias(src.store, 'vw'), [SetVia.voice, null]);
      });

      test('export writes via only where it is set', () {
        final j = decode(src.engine.export(appVersion: 'x').json);
        final w = (j['workouts'] as List).cast<Map>().firstWhere(
          (w) => w['uuid'] == 'vw',
        );
        final sets = (w['sets'] as List).cast<Map>();
        expect(sets[0]['via'], 'voice');
        expect(sets[1].containsKey('via'), isFalse);
      });

      test('an export with no voice sets has no via key at all', () {
        final plain = d.Rig(make());
        expect(
          plain.engine.export(appVersion: 'x').json,
          isNot(contains('"via"')),
        );
      });

      test('export -> empty store -> import keeps via', () {
        final file = src.engine.export(appVersion: 'x').json;
        final dst = engineOn(make());
        dst.importBundle(file);
        expect(vias(dst.store, 'vw'), [SetVia.voice, null]);
      });

      test('an old export (no via, schema 2) imports unchanged', () {
        final j = decode(src.engine.export(appVersion: 'x').json);
        j['schema_version'] = 2;
        for (final w in (j['workouts'] as List).cast<Map>()) {
          for (final s in (w['sets'] as List).cast<Map>()) {
            s.remove('via');
          }
        }
        final dst = engineOn(make());
        dst.importBundle(jsonEncode(j));
        expect(vias(dst.store, 'vw'), [null, null]);
      });

      test('an unknown via value imports as not recorded', () {
        final j = decode(src.engine.export(appVersion: 'x').json);
        for (final w in (j['workouts'] as List).cast<Map>()) {
          for (final s in (w['sets'] as List).cast<Map>()) {
            if (s.containsKey('via')) s['via'] = 'robot';
          }
        }
        final dst = engineOn(make());
        dst.importBundle(jsonEncode(j));
        expect(vias(dst.store, 'vw'), [null, null]);
      });

      test('a history edit of the numbers keeps via', () {
        src.engine.editWorkout('vw', [
          WorkoutEdit.setValues('vw:0', loadG: 25000, reps: 9),
        ]);
        expect(vias(src.store, 'vw'), [SetVia.voice, null]);
        expect(src.store.workout('vw')!.sets.first.reps, 9);
      });
    });
  }

  group('sqlite schema v3', () {
    test('a v2 database migrates: via column added, old sets read null', () {
      final db = sqlite3.openInMemory()
        ..execute(File('test/fixtures/db/v2.sql').readAsStringSync());
      final store = SqliteStore.fromDatabase(db);
      addTearDown(store.close);
      expect(store.schemaVersion, 3);
      final cols = [
        for (final r in db.select('PRAGMA table_info(set_row)')) r['name'],
      ];
      expect(cols, contains('via'));
      final sets = [for (final w in store.workouts()) ...w.sets];
      expect(sets, isNotEmpty);
      expect(sets.map((s) => s.via), everyElement(isNull));
      // And a voice set can be written and read on the migrated db.
      final w = store.workouts().first;
      store.upsertWorkout(voiceWorkout(w.gymId));
      expect(vias(store, 'vw'), [SetVia.voice, null]);
    });

    test(
      'the via column is nullable text with no CHECK (no rebuild later)',
      () {
        final store = SqliteStore.inMemory();
        addTearDown(store.close);
        final info = store.db
            .select('PRAGMA table_info(set_row)')
            .firstWhere((r) => r['name'] == 'via');
        expect(info['notnull'], 0);
        expect(info['type'], 'TEXT');
      },
    );

    test('a build one version older would refuse a v3 database', () {
      // The rollback hazard, pinned: migrate() refuses a version above its
      // own, so a pre-voice build cannot open or restore a v3 database.
      final db = sqlite3.openInMemory()
        ..execute('PRAGMA user_version = ${latestSchemaVersion + 1}');
      expect(() => SqliteStore.migrate(db), throwsStateError);
    });
  });
}
