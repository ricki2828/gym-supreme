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
  // Code points, like the server's str length (an emoji is 2 UTF-16 units).
  if (s.isEmpty || s.runes.length > nlMaxSentence) {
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

/// POST /v1/gym/edit. Returns the decoded JSON body; throws [NlOffline].
abstract interface class NlClient {
  Future<Object?> edit(Map<String, Object?> request);

  /// Drops the request in flight (Cancel, or the screen closing). The pending
  /// [edit] then throws [NlOffline]; nothing is retried.
  void abort();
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

/// Same rule as the server: letters, digits, space and ' & . - only, with at
/// least one letter.
final RegExp _gymNameOk = RegExp(r"^(?=.*[A-Za-z])[A-Za-z0-9 '&.-]+$");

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
            !_gymNameOk.hasMatch(name) ||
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

/// Setting key: what the last Apply changed, so Undo survives a restart.
const String nlUndoSettingKey = 'coach_nl_undo';

/// What [applyNlEdits] changed, with the way back.
class NlApplied {
  NlApplied._(
    this.applied,
    this.skipped,
    this.appliedEdits,
    this._engine,
    this._store,
    this._ops,
    this._at,
  );
  final int applied;

  /// Edits that no longer applied (gym gone, already there).
  final int skipped;

  /// The edits that really changed something, in order.
  final List<NlEdit> appliedEdits;
  final GymApi _engine;
  final HistoryStore _store;
  final List<Map<String, Object?>> _ops;
  final int _at;
  bool _reverted = false;

  /// Takes the changes back (only what is still as the coach left it) and
  /// forgets the saved snapshot. Idempotent.
  void undo({String? currentGymId}) {
    if (_reverted) return;
    _reverted = true;
    _revert(_engine, _store, _ops, currentGymId: currentGymId);
    if (_savedAt(_store) == _at) _clearUndo(_store);
  }
}

int? _savedAt(HistoryStore store) {
  final raw = store.setting(nlUndoSettingKey);
  if (raw == null) return null;
  try {
    final j = jsonDecode(raw);
    return j is Map && j['at'] is int ? j['at'] as int : null;
  } on FormatException {
    return null;
  }
}

void _clearUndo(HistoryStore store) =>
    store.saveSetting(nlUndoSettingKey, 'null');

List<Map<String, Object?>> _savedOps(HistoryStore store) {
  final raw = store.setting(nlUndoSettingKey);
  if (raw == null) return const [];
  try {
    final j = jsonDecode(raw);
    final ops = j is Map ? j['ops'] : null;
    if (ops is! List) return const [];
    return [
      for (final o in ops)
        if (o is Map && o['t'] is String)
          {for (final e in o.entries) e.key as String: e.value},
    ];
  } on FormatException {
    return const [];
  }
}

/// CONSTANT: how long the last Apply can be taken back from Settings.
const int nlUndoMaxAgeMs = 24 * 60 * 60 * 1000;

/// What Rotation and the gyms look like now (names, kit ids). If it differs
/// from what the Apply left, he has edited them since and the snapshot is
/// stale: Undo would overwrite his work.
String _fingerprint(GymApi engine, HistoryStore store) => jsonEncode({
  'rot': loadRotation(store).order,
  'gyms': [
    for (final g in engine.gyms())
      [g.id, g.name, (g.kit.keys.toList()..sort())],
  ]..sort((a, b) => (a[0] as String).compareTo(b[0] as String)),
});

/// The saved snapshot, or null when there is none, it is older than
/// [nlUndoMaxAgeMs], or rotation / gyms changed since the Apply.
List<Map<String, Object?>>? _liveOps(
  GymApi engine,
  HistoryStore store,
  int nowMs,
) {
  final raw = store.setting(nlUndoSettingKey);
  if (raw == null) return null;
  try {
    final j = jsonDecode(raw);
    if (j is! Map) return null;
    final at = j['at'];
    if (at is! int || nowMs - at > nlUndoMaxAgeMs || nowMs < at) return null;
    if (j['fp'] != _fingerprint(engine, store)) return null;
  } on FormatException {
    return null;
  }
  final ops = _savedOps(store);
  return ops.isEmpty ? null : ops;
}

/// True when the last Apply can still be taken back (also after a restart):
/// within 24 h and with rotation and gyms exactly as the Apply left them.
bool hasNlUndo(GymApi engine, HistoryStore store, {required int nowMs}) =>
    _liveOps(engine, store, nowMs) != null;

/// Takes back the last Apply from its saved snapshot. Returns how many
/// changes were undone: 0 when the snapshot is stale (expired, or he has
/// edited rotation or gyms since), which also forgets it. A gym he is
/// looking at ([currentGymId]) is never deleted.
int undoLastNl(
  GymApi engine,
  HistoryStore store, {
  required int nowMs,
  String? currentGymId,
}) => undoLastNlReport(
  engine,
  store,
  nowMs: nowMs,
  currentGymId: currentGymId,
).undone;

/// [undoLastNl] plus the names of coach-made gyms it left in place (he has
/// changed or is using them), so the screen can say what was kept.
({int undone, List<String> kept}) undoLastNlReport(
  GymApi engine,
  HistoryStore store, {
  required int nowMs,
  String? currentGymId,
}) {
  final ops = _liveOps(engine, store, nowMs);
  final n = ops == null
      ? 0
      : _revert(engine, store, ops, currentGymId: currentGymId);
  final kept = <String>[
    if (ops != null)
      for (final o in ops)
        if (o['t'] == 'gym' && o['gym'] is String)
          if (engine.gym(o['gym'] as String) case final g?) g.name,
  ];
  _clearUndo(store);
  return (undone: n, kept: kept);
}

/// Inverse of [ops], newest first. Only touches what is still as the coach
/// left it: a block still in the rotation, a kit item still manual with no
/// weights, a gym with no workouts. One failing step never stops the rest.
int _revert(
  GymApi engine,
  HistoryStore store,
  List<Map<String, Object?>> ops, {
  String? currentGymId,
}) {
  var n = 0;
  for (final o in ops.reversed) {
    try {
      switch (o['t']) {
        case 'block':
          final id = o['id'];
          final rot = loadRotation(store);
          if (id is String && rot.order.contains(id)) {
            saveRotation(store, rot.remove(id));
            n++;
          }
        case 'equip':
          final g = o['gym'] is String ? engine.gym(o['gym'] as String) : null;
          final item = o['item'];
          final k = item is String ? g?.kit[item] : null;
          if (g != null &&
              k != null &&
              k.source == KitSource.manual &&
              k.weightsG.isEmpty) {
            engine.saveGym(g.toggle(k.equipmentId));
            n++;
          }
        case 'gym':
          final id = o['gym'];
          final g = id is String ? engine.gym(id) : null;
          // Only a gym exactly as the coach made it (name and kit), that no
          // workout uses and that is not the one he is on.
          if (id is String &&
              g != null &&
              id != currentGymId &&
              g.name == o['name'] &&
              jsonEncode((g.kit.keys.toList()..sort())) ==
                  jsonEncode(o['kit']) &&
              !store.workouts().any((w) => w.gymId == id)) {
            engine.deleteGym(id);
            n++;
          }
      }
    } on Object {
      // Best effort: keep undoing the rest.
    }
  }
  return n;
}

/// Applies [edits] in order, all or nothing: if anything throws, what was
/// done so far is taken back and the error rethrown. On success the changes
/// are saved as an Undo snapshot ([hasNlUndo], [undoLastNl]) so Undo works
/// after a restart. [nowMs] is the app's clock.
NlApplied applyNlEdits(
  GymApi engine,
  HistoryStore store,
  List<NlEdit> edits, {
  int Function()? nowMs,
}) {
  final now = (nowMs ?? () => DateTime.now().millisecondsSinceEpoch)();
  final ops = <Map<String, Object?>>[];
  final done = <NlEdit>[];
  var skipped = 0;

  Gym? byName(String name) {
    for (final g in engine.gyms()) {
      if (g.name.toLowerCase() == name.toLowerCase()) return g;
    }
    return null;
  }

  try {
    for (final e in edits) {
      switch (e) {
        case NlUnsupported():
          skipped++;
        case NlAddBlock():
          final rot = loadRotation(store);
          if (rot.order.contains(e.block)) {
            skipped++;
          } else {
            saveRotation(store, rot.add(e.block));
            ops.add({'t': 'block', 'id': e.block});
            done.add(e);
          }
        case NlAddEquipment():
          final g = byName(e.gym);
          if (g == null || g.has(e.item)) {
            skipped++;
          } else {
            engine.saveGym(g.toggle(e.item));
            ops.add({'t': 'equip', 'gym': g.id, 'item': e.item});
            done.add(e);
          }
        case NlAddGym():
          if (byName(e.name) != null) {
            skipped++;
          } else {
            var id = 'nl-$now-${ops.length}';
            for (var k = 2; engine.gym(id) != null; k++) {
              id = 'nl-$now-${ops.length}-$k';
            }
            final g = Gym(
              id: id,
              name: e.name,
              createdAtMs: now,
              kit: {for (final i in e.equipment) i: KitItem(equipmentId: i)},
            );
            engine.saveGym(g);
            ops.add({
              't': 'gym',
              'gym': g.id,
              'name': g.name,
              'kit': (g.kit.keys.toList()..sort()),
            });
            done.add(e);
          }
      }
    }
    if (ops.isNotEmpty) {
      store.saveSetting(
        nlUndoSettingKey,
        jsonEncode({'ops': ops, 'at': now, 'fp': _fingerprint(engine, store)}),
      );
    }
  } on Object {
    _revert(engine, store, ops);
    rethrow;
  }
  return NlApplied._(done.length, skipped, done, engine, store, ops, now);
}
