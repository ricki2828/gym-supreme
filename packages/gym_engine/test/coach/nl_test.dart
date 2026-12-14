// Sentence box: wire contract, phone-side validation, apply and undo.
// Synthetic fixtures only.
import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:gym_engine/cut2.dart';
import 'package:test/test.dart';

final catalog = Catalog.fromJson(
  File('../../assets/exercises_taxonomy.json').readAsStringSync(),
  File('../../assets/exercises.json').readAsStringSync(),
);

({GymEngine engine, MemoryStore store}) rig() {
  final store = MemoryStore();
  final engine = GymEngine(
    catalog: catalog,
    store: store,
    nowMs: () => 1000,
    tzOffsetMin: () => 0,
  );
  engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
  return (engine: engine, store: store);
}

NlCatalog nlCat(GymEngine e) => NlCatalog.of(catalog, e.gyms());

class FlakyStore extends MemoryStore {
  /// Throws on the n-th upsertGym (1-based) once armed.
  int failOn = -1;
  int _n = 0;
  @override
  void upsertGym(Gym gym) {
    _n++;
    if (_n == failOn) throw StateError('disk full');
    super.upsertGym(gym);
  }
}

void main() {
  group('request', () {
    test('carries the sentence and names only', () {
      final r = rig();
      final req = buildNlRequest('  add core to my rotation ', nlCat(r.engine));
      expect(req.keys.toSet(), {'sentence', 'catalog'});
      expect((req['catalog'] as Map).keys.toSet(), {
        'blocks',
        'equipment',
        'gyms',
      });
      expect(req['sentence'], 'add core to my rotation');
      final wire = jsonEncode(req);
      expect(wire, contains('Condo gym'));
      expect(wire, isNot(contains('reps')));
      expect(wire, isNot(contains('uuid')));
      expect(wire, isNot(contains('weights_g')));
    });

    test('empty and over 280 characters are refused', () {
      final c = nlCat(rig().engine);
      expect(() => buildNlRequest('   ', c), throwsArgumentError);
      expect(() => buildNlRequest('x' * 281, c), throwsArgumentError);
      expect(buildNlRequest('x' * 280, c)['sentence'], hasLength(280));
    });

    test('blocks are rotation types only (no Engine)', () {
      expect(nlCat(rig().engine).blocks, ['push', 'pull', 'legs', 'core']);
    });
  });

  group('parse', () {
    test('keeps good edits, drops unknown ops, items, gyms', () {
      final c = nlCat(rig().engine);
      final p = parseNlResponse({
        'edits': [
          {
            'op': 'add_block',
            'block': 'core',
            'day': 'Thursday',
            'minutes': 15,
          },
          {'op': 'add_equipment', 'gym': 'condo GYM', 'item': 'cable-stack'},
          {'op': 'add_equipment', 'gym': 'Nowhere', 'item': 'cable-stack'},
          {'op': 'add_equipment', 'gym': 'Condo gym', 'item': 'jetpack'},
          {'op': 'add_block', 'block': 'plyo'},
          {'op': 'delete_everything'},
          'junk',
        ],
        'note': 'ok',
      }, c);
      expect(p.edits, hasLength(3));
      expect((p.edits[1] as NlAddEquipment).gym, 'Condo gym');
      expect((p.edits[2] as NlUnsupported).what, 'plyo');
      expect(p.appliable, hasLength(2));
      expect(p.dropped, 4);
      expect(p.note, 'ok');
    });

    test('an unknown block is shown as unsupported, never applied', () {
      final r = rig();
      final p = parseNlResponse({
        'edits': [
          {'op': 'add_block', 'block': 'plyometrics'},
          {'op': 'add_block', 'block': 'plyometrics'},
          {'op': 'add_block', 'block': ''},
          {'op': 'add_block', 'block': 'x' * 41},
        ],
      }, nlCat(r.engine));
      expect(p.edits.single, isA<NlUnsupported>());
      expect(p.edits.single.title, "Can't add plyometrics yet");
      expect(p.appliable, isEmpty);
      expect(p.dropped, 3);
      final before = loadRotation(r.store).order;
      final res = applyNlEdits(r.engine, r.store, p.edits);
      expect(res.applied, 0);
      expect(loadRotation(r.store).order, before);
    });

    test('minutes must be 5..60 (edit dropped otherwise)', () {
      final c = nlCat(rig().engine);
      for (final m in [4, 61, 0, -5, 15.5, '15']) {
        final p = parseNlResponse({
          'edits': [
            {'op': 'add_block', 'block': 'core', 'minutes': m},
          ],
        }, c);
        expect(p.edits, isEmpty, reason: '$m');
      }
      for (final m in [5, 60, null]) {
        final p = parseNlResponse({
          'edits': [
            {'op': 'add_block', 'block': 'core', 'minutes': m},
          ],
        }, c);
        expect(p.edits, hasLength(1), reason: '$m');
      }
    });

    test('add_gym drops unknown items, duplicates and existing names', () {
      final c = nlCat(rig().engine);
      final p = parseNlResponse({
        'edits': [
          {
            'op': 'add_gym',
            'name': 'Garage gym',
            'equipment': ['dumbbells', 'dumbbells', 'laser'],
          },
          {'op': 'add_gym', 'name': 'condo gym', 'equipment': []},
          {'op': 'add_equipment', 'gym': 'Garage gym', 'item': 'bike'},
        ],
      }, c);
      expect(p.edits, hasLength(2));
      expect((p.edits[0] as NlAddGym).equipment, ['dumbbells']);
      expect(p.dropped, 3);
    });

    test('garbage bodies are empty, never a throw', () {
      final c = nlCat(rig().engine);
      for (final j in [
        null,
        3,
        'x',
        [],
        {'edits': 'no'},
        {'edits': null},
      ]) {
        expect(parseNlResponse(j, c).edits, isEmpty);
      }
    });

    test('at most $nlMaxEdits edits', () {
      final c = nlCat(rig().engine);
      final p = parseNlResponse({
        'edits': [
          for (var i = 0; i < 14; i++)
            {'op': 'add_gym', 'name': 'G$i', 'equipment': []},
        ],
      }, c);
      expect(p.edits, hasLength(nlMaxEdits));
      expect(p.dropped, 4);
    });
  });

  group('apply and undo', () {
    test('adds block, equipment and a gym; undo restores all', () {
      final r = rig();
      final before = loadRotation(r.store).order;
      final gymsBefore = r.engine.gyms().length;
      final kitBefore = r.engine.gyms().single.kit.keys.toSet();
      final res = applyNlEdits(r.engine, r.store, const [
        NlAddBlock('core'),
        NlAddEquipment('Condo gym', 'rower'),
        NlAddGym('Garage gym', ['dumbbells', 'bike']),
      ]);
      expect(res.applied, 3);
      expect(loadRotation(r.store).order, [...before, 'core']);
      expect(r.engine.gyms().length, gymsBefore + 1);
      expect(
        r.engine.gyms().firstWhere((g) => g.name == 'Condo gym').has('rower'),
        isTrue,
      );
      res.undo();
      expect(loadRotation(r.store).order, before);
      expect(r.engine.gyms().length, gymsBefore);
      expect(r.engine.gyms().single.kit.keys.toSet(), kitBefore);
      res.undo(); // idempotent
      expect(r.engine.gyms().length, gymsBefore);
    });

    test('already-there edits are skipped, not duplicated', () {
      final r = rig();
      final res = applyNlEdits(r.engine, r.store, const [
        NlAddBlock('push'),
        NlAddGym('Condo gym', []),
        NlAddEquipment('Gone gym', 'bike'),
      ]);
      expect(res.applied, 0);
      expect(res.skipped, 3);
    });

    test(
      'equipment added to a gym created in the same batch is undone with it',
      () {
        final r = rig();
        final res = applyNlEdits(r.engine, r.store, const [
          NlAddGym('Garage gym', []),
          NlAddEquipment('Garage gym', 'bike'),
        ]);
        expect(r.engine.gyms(), hasLength(2));
        res.undo();
        expect(r.engine.gyms(), hasLength(1));
      },
    );
  });

  group('consent', () {
    test('off until granted, off again once revoked, junk is off', () {
      final s = MemoryStore();
      expect(loadNlConsent(s), isFalse);
      saveNlConsent(s, granted: true);
      expect(loadNlConsent(s), isTrue);
      saveNlConsent(s, granted: false);
      expect(loadNlConsent(s), isFalse);
      s.saveSetting(nlConsentSettingKey, '{bad');
      expect(loadNlConsent(s), isFalse);
    });
  });

  group('length, names and clock', () {
    test('the limit counts code points, not UTF-16 units', () {
      final c = nlCat(rig().engine);
      // 280 emoji = 560 UTF-16 units but 280 code points: allowed.
      expect(buildNlRequest('\u{1F600}' * 280, c)['sentence'], isNotEmpty);
      expect(() => buildNlRequest('\u{1F600}' * 281, c), throwsArgumentError);
    });

    test('add_gym names follow the server charset', () {
      final c = nlCat(rig().engine);
      for (final bad in ['Gym<script>', '1234', '---', 'Garage\u202e', 'a/b']) {
        final p = parseNlResponse({
          'edits': [
            {'op': 'add_gym', 'name': bad, 'equipment': []},
          ],
        }, c);
        expect(p.edits, isEmpty, reason: bad);
      }
      final ok = parseNlResponse({
        'edits': [
          {'op': 'add_gym', 'name': "Dad's Gym & Co. 2", 'equipment': []},
        ],
      }, c);
      expect(ok.edits, hasLength(1));
    });

    test('gym ids come from the injected clock and never collide', () {
      final r = rig();
      final a = applyNlEdits(r.engine, r.store, const [
        NlAddGym('Garage', []),
      ], nowMs: () => 5000);
      final b = applyNlEdits(r.engine, r.store, const [
        NlAddGym('Shed', []),
      ], nowMs: () => 5000);
      final ids = r.engine.gyms().map((g) => g.id).toSet();
      expect(ids, hasLength(3));
      expect(
        r.engine.gyms().firstWhere((g) => g.name == 'Garage').createdAtMs,
        5000,
      );
      expect(a.applied + b.applied, 2);
    });
  });

  group('atomic apply and persisted undo', () {
    test('a failure part way takes everything back and rethrows', () {
      final store = FlakyStore();
      final engine = GymEngine(
        catalog: catalog,
        store: store,
        nowMs: () => 1000,
        tzOffsetMin: () => 0,
      );
      engine.saveGym(engine.gymFromPreset('condo', name: 'Condo gym'));
      final before = loadRotation(store).order;
      store.failOn = 3; // condo save was 1; Garage = 2; Shed = 3 throws
      expect(
        () => applyNlEdits(engine, store, const [
          NlAddBlock('core'),
          NlAddGym('Garage', []),
          NlAddGym('Shed', []),
        ]),
        throwsStateError,
      );
      expect(loadRotation(store).order, before);
      expect(engine.gyms().map((g) => g.name), ['Condo gym']);
      expect(hasNlUndo(engine, store, nowMs: 2000), isFalse);
    });

    test('undo survives a restart (new engine over the same store)', () {
      final r = rig();
      applyNlEdits(r.engine, r.store, const [
        NlAddBlock('core'),
        NlAddEquipment('Condo gym', 'rower'),
        NlAddGym('Garage gym', ['bike']),
      ], nowMs: () => 1000);
      expect(hasNlUndo(r.engine, r.store, nowMs: 2000), isTrue);
      final again = GymEngine(
        catalog: catalog,
        store: r.store,
        nowMs: () => 9,
        tzOffsetMin: () => 0,
      );
      expect(undoLastNl(again, r.store, nowMs: 2000), 3);
      expect(loadRotation(r.store).order, isNot(contains('core')));
      expect(again.gyms().map((g) => g.name), ['Condo gym']);
      expect(again.gyms().single.has('rower'), isFalse);
      expect(hasNlUndo(again, r.store, nowMs: 2000), isFalse);
      expect(
        undoLastNl(again, r.store, nowMs: 2000),
        0,
        reason: 'a second undo is a no-op',
      );
    });

    test('undo leaves what he has changed since', () {
      final r = rig();
      applyNlEdits(r.engine, r.store, const [
        NlAddEquipment('Condo gym', 'rower'),
        NlAddGym('Garage gym', []),
      ], nowMs: () => 1000);
      // He sets weights on the rower, and logs a session at the new gym.
      final condo = r.engine.gyms().firstWhere((g) => g.name == 'Condo gym');
      r.engine.saveGym(condo.withWeights('rower', [5000]));
      final garage = r.engine.gyms().firstWhere((g) => g.name == 'Garage gym');
      r.store.upsertWorkout(
        WorkoutRecord(
          uuid: 'w1',
          gymId: garage.id,
          startedAtMs: 1,
          tzOffsetMin: 0,
          endedAtMs: 2,
          sets: const [],
        ),
      );
      expect(undoLastNl(r.engine, r.store, nowMs: 2000), 0);
      expect(r.engine.gyms(), hasLength(2));
      expect(
        r.engine.gyms().firstWhere((g) => g.name == 'Condo gym').has('rower'),
        isTrue,
      );
    });
  });

  group('undo guards', () {
    ({GymEngine engine, MemoryStore store}) applied(List<NlEdit> e) {
      final r = rig();
      applyNlEdits(r.engine, r.store, e, nowMs: () => 1000);
      return r;
    }

    test('a renamed coach gym is left, and the snapshot is stale', () {
      final r = applied(const [
        NlAddGym('Garage gym', ['bike']),
      ]);
      final g = r.engine.gyms().firstWhere((g) => g.name == 'Garage gym');
      r.engine.saveGym(g.copyWith(name: 'My garage'));
      expect(hasNlUndo(r.engine, r.store, nowMs: 2000), isFalse);
      expect(undoLastNl(r.engine, r.store, nowMs: 2000), 0);
      expect(r.engine.gyms().map((g) => g.name), contains('My garage'));
    });

    test('a coach gym he ticked kit on is left', () {
      final r = applied(const [
        NlAddGym('Garage gym', ['bike']),
      ]);
      final g = r.engine.gyms().firstWhere((g) => g.name == 'Garage gym');
      r.engine.saveGym(g.toggle('rower'));
      expect(undoLastNl(r.engine, r.store, nowMs: 2000), 0);
      expect(r.engine.gyms(), hasLength(2));
    });

    test('the gym he is on is never deleted', () {
      final r = applied(const [
        NlAddGym('Garage gym', ['bike']),
      ]);
      final g = r.engine.gyms().firstWhere((g) => g.name == 'Garage gym');
      expect(undoLastNl(r.engine, r.store, nowMs: 2000, currentGymId: g.id), 0);
      expect(r.engine.gyms(), hasLength(2));
    });

    test('in-session undo also spares the current gym', () {
      final r = rig();
      final res = applyNlEdits(r.engine, r.store, const [
        NlAddGym('Garage gym', []),
      ], nowMs: () => 1000);
      final g = r.engine.gyms().firstWhere((g) => g.name == 'Garage gym');
      res.undo(currentGymId: g.id);
      expect(r.engine.gyms(), hasLength(2));
    });

    test('the snapshot expires after 24 hours', () {
      final r = applied(const [NlAddBlock('core')]);
      expect(
        hasNlUndo(r.engine, r.store, nowMs: 1000 + nlUndoMaxAgeMs),
        isTrue,
      );
      expect(
        hasNlUndo(r.engine, r.store, nowMs: 1001 + nlUndoMaxAgeMs),
        isFalse,
      );
      expect(undoLastNl(r.engine, r.store, nowMs: 1001 + nlUndoMaxAgeMs), 0);
      expect(loadRotation(r.store).order, contains('core'));
    });

    test('a manual rotation edit makes the snapshot stale', () {
      final r = applied(const [NlAddBlock('core')]);
      saveRotation(r.store, loadRotation(r.store).remove('push'));
      expect(hasNlUndo(r.engine, r.store, nowMs: 2000), isFalse);
      expect(undoLastNl(r.engine, r.store, nowMs: 2000), 0);
    });
  });

  test('a snapshot saved without a fingerprint is stale', () {
    final r = rig();
    applyNlEdits(r.engine, r.store, const [
      NlAddGym('Garage gym', []),
    ], nowMs: () => 1000);
    final j = jsonDecode(r.store.setting(nlUndoSettingKey)!) as Map;
    j.remove('fp');
    r.store.saveSetting(nlUndoSettingKey, jsonEncode(j));
    expect(hasNlUndo(r.engine, r.store, nowMs: 2000), isFalse);
    expect(undoLastNl(r.engine, r.store, nowMs: 2000), 0);
    expect(r.engine.gyms(), hasLength(2));
  });

  test('the report names a kept gym', () {
    final r = rig();
    applyNlEdits(r.engine, r.store, const [
      NlAddGym('Garage gym', []),
    ], nowMs: () => 1000);
    final g = r.engine.gyms().firstWhere((g) => g.name == 'Garage gym');
    final rep = undoLastNlReport(
      r.engine,
      r.store,
      nowMs: 2000,
      currentGymId: g.id,
    );
    expect(rep.undone, 0);
    expect(rep.kept, ['Garage gym']);
  });
}
