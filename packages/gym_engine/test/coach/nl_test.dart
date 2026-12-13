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
}
