/// The sentence box ("Tell the coach", flag `coach_nl`): the wire contract
/// with POST /gym/edit, the phone-side validation of its answer, and the
/// edits it may make (a rotation block, one piece of kit at a gym, a new
/// gym) with a snapshot Undo. Pure Dart. The network itself is behind
/// [NlClient]; tests use a fake.
///
/// Privacy: [buildNlRequest] carries the sentence and NAMES only (block ids,
/// equipment ids, gym names). Never logs, dates, weights or history.
library;

import 'dart:convert';

import '../api.dart';
import '../catalog.dart';
import '../cut2/rotation_store.dart';
import '../model.dart';
import '../store.dart';

/// CONSTANT: longest sentence sent.
const int nlMaxSentence = 280;

/// CONSTANT: block length bounds (minutes) the phone accepts.
const int nlMinMinutes = 5;
const int nlMaxMinutes = 60;

/// CONSTANT: most edits one answer may carry; the rest are dropped.
const int nlMaxEdits = 10;

/// Setting key: `"granted"` once he taps Allow, `"revoked"` after Settings
/// turns it off. Anything else (or nothing) is off.
const String nlConsentSettingKey = 'coach_nl_consent';

bool loadNlConsent(HistoryStore store) {
  final raw = store.setting(nlConsentSettingKey);
  if (raw == null) return false;
  try {
    return jsonDecode(raw) == 'granted';
  } on FormatException {
    return false;
  }
}

void saveNlConsent(HistoryStore store, {required bool granted}) =>
    store.saveSetting(
      nlConsentSettingKey,
      jsonEncode(granted ? 'granted' : 'revoked'),
    );

/// What the server may name. Names only.
class NlCatalog {
  const NlCatalog({
    required this.blocks,
    required this.equipment,
    required this.gyms,
    this.equipmentNames = const {},
  });
  final List<String> blocks;
  final List<String> equipment;
  final List<String> gyms;

  /// Equipment id -> display name. Never sent; only for the preview.
  final Map<String, String> equipmentNames;

  Map<String, Object?> toJson() => {
    'blocks': blocks,
    'equipment': equipment,
    'gyms': gyms,
  };

  /// Blocks = workout type ids a rotation can hold; equipment = taxonomy
  /// ids; gyms = his gym names.
  factory NlCatalog.of(Catalog catalog, List<Gym> gyms) => NlCatalog(
    blocks: [
      for (final t in workoutTypes)
        if (t.muscles.isNotEmpty) t.id,
    ],
    equipment: [for (final e in catalog.equipment) e.id],
    gyms: [for (final g in gyms) g.name],
    equipmentNames: {for (final e in catalog.equipment) e.id: e.name},
  );
}

/// The request body. Throws [ArgumentError] on an empty or too long sentence.
Map<String, Object?> buildNlRequest(String sentence, NlCatalog catalog) {
  final s = sentence.trim();
  if (s.isEmpty || s.length > nlMaxSentence) {
    throw ArgumentError('sentence must be 1..$nlMaxSentence characters');
  }
  return {'sentence': s, 'catalog': catalog.toJson()};
}

/// The server could not be reached or refused (offline, timeout, non-200).
class NlOffline implements Exception {
  const NlOffline([this.why = '']);
  final String why;
  @override
  String toString() => 'NlOffline($why)';
}

/// POST /gym/edit. Returns the decoded JSON body; throws [NlOffline].
abstract interface class NlClient {
  Future<Object?> edit(Map<String, Object?> request);
}

sealed class NlEdit {
  const NlEdit();

  /// Row title in the preview ("+ Core block").
  String get title;

  /// Row detail, or null.
  String? get detail;
  Map<String, Object?> toJson();
}

class NlAddBlock extends NlEdit {
  const NlAddBlock(this.block, {this.day, this.minutes});
  final String block;

  /// Validated, NOT stored: a rotation is an order of types with no days.
  final String? day;

  /// Validated (5..60), NOT stored: lengths are one global setting.
  final int? minutes;
  @override
  String get title => '+ ${workoutType(block)?.name ?? block} block';
  @override
  String? get detail => (day != null || minutes != null)
      ? 'Added to your rotation. Day and length are not saved yet.'
      : 'Added to your rotation';
  @override
  Map<String, Object?> toJson() => {
    'op': 'add_block',
    'block': block,
    'day': day,
    'minutes': minutes,
  };
}

/// A block the server named that this app cannot hold (rotation types are
/// push, pull, legs, core). Shown in the preview as "Can't add ... yet",
/// never applied, never dropped silently.
class NlUnsupported extends NlEdit {
  const NlUnsupported(this.what);
  final String what;
  @override
  String get title => "Can't add $what yet";
  @override
  String? get detail => 'Not supported in this version';
  @override
  Map<String, Object?> toJson() => {'op': 'unsupported', 'what': what};
}

class NlAddEquipment extends NlEdit {
  const NlAddEquipment(this.gym, this.item, {this.itemName});
  final String gym;
  final String item;
  final String? itemName;
  @override
  String get title => '+ Equipment at $gym';
  @override
  String? get detail => itemName ?? item;
  @override
  Map<String, Object?> toJson() => {
    'op': 'add_equipment',
    'gym': gym,
    'item': item,
  };
}

class NlAddGym extends NlEdit {
  const NlAddGym(this.name, this.equipment);
  final String name;
  final List<String> equipment;
  @override
  String get title => '+ New gym: $name';
  @override
  String? get detail =>
      equipment.isEmpty ? 'No equipment yet' : '${equipment.length} items';
  @override
  Map<String, Object?> toJson() => {
    'op': 'add_gym',
    'name': name,
    'equipment': equipment,
  };
}

class NlParsed {
  const NlParsed(this.edits, this.note, this.dropped);
  final List<NlEdit> edits;

  /// Edits that can be applied (everything except [NlUnsupported]).
  List<NlEdit> get appliable => [
    for (final e in edits)
      if (e is! NlUnsupported) e,
  ];
  final String? note;

  /// Edits (or items) thrown away as invalid. Shown, never silent.
  final int dropped;
}

/// Validates the server's answer again on the phone. Unknown ops, blocks,
/// gyms and items are dropped; minutes outside 5..60 drop that edit; a
/// malformed body is an empty result (never a throw). An add_equipment for a
/// gym that an earlier add_gym of the same answer creates is allowed.
NlParsed parseNlResponse(Object? json, NlCatalog catalog) {
  if (json is! Map) return const NlParsed([], null, 0);
  final raw = json['edits'];
  final noteRaw = json['note'];
  final note = noteRaw is String && noteRaw.trim().isNotEmpty
      ? (noteRaw.trim().length > 200
            ? noteRaw.trim().substring(0, 200)
            : noteRaw.trim())
      : null;
  if (raw is! List) return NlParsed(const [], note, 0);
  final blocks = catalog.blocks.toSet();
  final equip = catalog.equipment.toSet();
  final gymNames = <String, String>{
    for (final g in catalog.gyms) g.toLowerCase(): g,
  };
  final out = <NlEdit>[];
  var dropped = 0;
  for (final e in raw) {
    if (out.length >= nlMaxEdits) {
      dropped++;
      continue;
    }
    if (e is! Map) {
      dropped++;
      continue;
    }
    switch (e['op']) {
      case 'add_block':
        final b = e['block'];
        final d = e['day'];
        final m = e['minutes'];
        if (b is String &&
            !blocks.contains(b) &&
            b.trim().isNotEmpty &&
            b.trim().length <= 40) {
          final w = b.trim();
          if (out.any((x) => x is NlUnsupported && x.what == w)) {
            dropped++;
          } else {
            out.add(NlUnsupported(w));
          }
        } else if (b is! String || !blocks.contains(b)) {
          dropped++;
        } else if (d != null &&
            (d is! String || d.trim().isEmpty || d.length > 16)) {
          dropped++;
        } else if (m != null &&
            (m is! int || m < nlMinMinutes || m > nlMaxMinutes)) {
          dropped++;
        } else if (out.any((x) => x is NlAddBlock && x.block == b)) {
          dropped++;
        } else {
          out.add(
            NlAddBlock(b, day: (d as String?)?.trim(), minutes: m as int?),
          );
        }
      case 'add_equipment':
        final g = e['gym'];
        final i = e['item'];
        final canon = g is String ? gymNames[g.trim().toLowerCase()] : null;
        if (canon == null || i is! String || !equip.contains(i)) {
          dropped++;
        } else {
          out.add(
            NlAddEquipment(canon, i, itemName: catalog.equipmentNames[i]),
          );
        }
      case 'add_gym':
        final n = e['name'];
        final items = e['equipment'];
        final name = n is String ? n.trim() : '';
        if (name.isEmpty ||
            name.length > 40 ||
            items is! List ||
            gymNames.containsKey(name.toLowerCase())) {
          dropped++;
        } else {
          final keep = <String>[];
          for (final x in items) {
            if (x is String && equip.contains(x) && !keep.contains(x)) {
              keep.add(x);
            } else {
              dropped++;
            }
          }
          gymNames[name.toLowerCase()] = name;
          out.add(NlAddGym(name, keep));
        }
      default:
        dropped++;
    }
  }
  return NlParsed(out, note, dropped);
}

/// What [applyNlEdits] changed, with the way back.
class NlApplied {
  NlApplied._(this.applied, this.skipped, this._undo);
  final int applied;

  /// Edits that no longer applied (gym gone, already there).
  final int skipped;
  final void Function() _undo;
  bool _reverted = false;

  /// Puts rotation and gyms back as they were. Idempotent.
  void undo() {
    if (_reverted) return;
    _reverted = true;
    _undo();
  }
}

/// Applies [edits] in order. Rotation and every touched gym are snapshotted
/// first; [NlApplied.undo] restores them and deletes gyms it created.
NlApplied applyNlEdits(GymApi engine, HistoryStore store, List<NlEdit> edits) {
  final rotBefore = loadRotation(store);
  final priorGyms = <String, Gym>{}; // id -> gym before the first touch
  final created = <String>[];
  var applied = 0;
  var skipped = 0;

  Gym? byName(String name) {
    for (final g in engine.gyms()) {
      if (g.name.toLowerCase() == name.toLowerCase()) return g;
    }
    return null;
  }

  var rot = rotBefore;
  var rotChanged = false;
  for (final e in edits) {
    switch (e) {
      case NlUnsupported():
        skipped++;
      case NlAddBlock():
        if (rot.order.contains(e.block)) {
          skipped++;
        } else {
          rot = rot.add(e.block);
          rotChanged = true;
          applied++;
        }
      case NlAddEquipment():
        final g = byName(e.gym);
        if (g == null || g.has(e.item)) {
          skipped++;
        } else {
          if (!created.contains(g.id)) priorGyms.putIfAbsent(g.id, () => g);
          engine.saveGym(g.toggle(e.item));
          applied++;
        }
      case NlAddGym():
        if (byName(e.name) != null) {
          skipped++;
        } else {
          final g = Gym(
            id: 'nl-${DateTime.now().microsecondsSinceEpoch}-${created.length}',
            name: e.name,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
            kit: {for (final i in e.equipment) i: KitItem(equipmentId: i)},
          );
          engine.saveGym(g);
          created.add(g.id);
          applied++;
        }
    }
  }
  if (rotChanged) saveRotation(store, rot);
  return NlApplied._(applied, skipped, () {
    saveRotation(store, rotBefore);
    for (final g in priorGyms.values) {
      engine.saveGym(g);
    }
    for (final id in created) {
      engine.deleteGym(id);
    }
  });
}
