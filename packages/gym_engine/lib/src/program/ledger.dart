/// The `program_ledger` setting: one entry per finished workout (plan 1.9).
library;

import 'dart:convert';

import 'model.dart';

/// What the main top set did to its slot this session (P2, additive key
/// `main`): the surplus, whether it was a miss, and the TM change in grams.
/// Stored because none of it can be re-derived later (the TM moves on).
class MainResult {
  const MainResult({
    required this.s10,
    required this.miss,
    required this.tmMoveG,
  });

  /// Surplus in tenths (plan 1.3).
  final int s10;

  /// Counted as a miss (never on a TM-frozen exposure).
  final bool miss;

  /// New TM minus old TM, grams (0 = held; negative = cut).
  final int tmMoveG;

  Map<String, Object?> toJson() => {
    's10': s10,
    'miss': miss,
    'tm_move_g': tmMoveG,
  };

  static MainResult fromJson(Object? v, String at) {
    final m = Json.obj(v, at);
    return MainResult(
      s10: Json.integer(Json.req(m, 's10', at), '$at.s10'),
      miss: Json.boolean(Json.req(m, 'miss', at), '$at.miss'),
      tmMoveG: Json.integer(Json.req(m, 'tm_move_g', at), '$at.tm_move_g'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MainResult &&
      other.s10 == s10 &&
      other.miss == miss &&
      other.tmMoveG == tmMoveG;
  @override
  int get hashCode => Object.hash(s10, miss, tmMoveG);
}

class LedgerEntry {
  const LedgerEntry({
    required this.type,
    required this.variant,
    required this.plannedVariant,
    required this.step,
    required this.blockNo,
    this.tags = const [],
    this.slots = const {},
    this.warmupSetIds = const [],
    this.topRir = const {},
    this.wrecked = false,
    this.main = const {},
  });

  final DayType type;

  /// What was actually done.
  final Variant variant;

  /// What was owed; differs from [variant] when displaced.
  final Variant plannedVariant;
  final int step;
  final int blockNo;
  final List<String> tags;

  /// slot id -> exercise id, for swap markers.
  final Map<String, String> slots;
  final List<String> warmupSetIds;

  /// Tapped RIR in tenths per top set id; never in `block_json`.
  final Map<String, int> topRir;
  final bool wrecked;

  /// Slot id -> the main top set's result (P2). Optional key `main`, written
  /// only when non-empty, so P1 blobs and encodings are unchanged.
  final Map<String, MainResult> main;

  bool get displaced => variant != plannedVariant;
  bool hasTag(String t) => tags.contains(t);
  bool get isDeload => hasTag(LedgerTags.deload);

  Map<String, Object?> toJson() => {
    'type': type.name,
    'variant': variant.code,
    'planned_variant': plannedVariant.code,
    'step': step,
    'block_no': blockNo,
    'tags': tags,
    'slots': slots,
    'warmup_set_ids': warmupSetIds,
    'top_rir': topRir,
    'wrecked': wrecked,
    if (main.isNotEmpty)
      'main': {for (final e in main.entries) e.key: e.value.toJson()},
  };

  static LedgerEntry fromJson(Object? v, String at) {
    final m = Json.obj(v, at);
    final type = DayType.tryParse(Json.req(m, 'type', at));
    final variant = Variant.tryParse(Json.req(m, 'variant', at));
    final planned = Variant.tryParse(Json.req(m, 'planned_variant', at));
    if (type == null) throw ProgramFormatException('$at.type: unknown');
    if (variant == null) throw ProgramFormatException('$at.variant: unknown');
    if (planned == null) {
      throw ProgramFormatException('$at.planned_variant: unknown');
    }
    final slots = Json.obj(Json.req(m, 'slots', at), '$at.slots');
    final rir = Json.obj(Json.req(m, 'top_rir', at), '$at.top_rir');
    final step = Json.integer(Json.req(m, 'step', at), '$at.step');
    if (step < 0) throw ProgramFormatException('$at.step: negative');
    return LedgerEntry(
      type: type,
      variant: variant,
      plannedVariant: planned,
      step: step,
      blockNo: Json.integer(Json.req(m, 'block_no', at), '$at.block_no'),
      tags: Json.strings(Json.req(m, 'tags', at), '$at.tags'),
      slots: {
        for (final e in slots.entries)
          e.key: Json.string(e.value, '$at.slots.${e.key}'),
      },
      warmupSetIds: Json.strings(
        Json.req(m, 'warmup_set_ids', at),
        '$at.warmup_set_ids',
      ),
      topRir: {
        for (final e in rir.entries)
          e.key: Json.integer(e.value, '$at.top_rir.${e.key}'),
      },
      wrecked: Json.boolean(Json.req(m, 'wrecked', at), '$at.wrecked'),
      main: m['main'] == null
          ? const {}
          : {
              for (final e in Json.obj(m['main'], '$at.main').entries)
                e.key: MainResult.fromJson(e.value, '$at.main.${e.key}'),
            },
    );
  }
}

/// The ledger map: workout uuid -> entry. Immutable.
class Ledger {
  const Ledger(this.entries);
  static const empty = Ledger({});

  final Map<String, LedgerEntry> entries;

  Ledger withEntry(String uuid, LedgerEntry e) => Ledger({...entries, uuid: e});

  Ledger without(String uuid) => Ledger({...entries}..remove(uuid));

  /// True when the entry already exists: finish is idempotent by uuid.
  bool has(String uuid) => entries.containsKey(uuid);

  Map<String, Object?> toJson() => {
    'v': programBlobVersion,
    'entries': {for (final e in entries.entries) e.key: e.value.toJson()},
  };

  String encode() => jsonEncode(toJson());

  static Ledger fromJson(Map<String, Object?> m) {
    const at = 'program_ledger';
    final v = Json.integer(Json.req(m, 'v', at), '$at.v');
    if (v != programBlobVersion) {
      throw ProgramFormatException('$at.v: unsupported version $v');
    }
    final raw = Json.obj(Json.req(m, 'entries', at), '$at.entries');
    return Ledger({
      for (final e in raw.entries)
        e.key: LedgerEntry.fromJson(e.value, '$at.entries.${e.key}'),
    });
  }
}

/// Result of strictly parsing the `program_ledger` setting; same contract as
/// [ProgramParse] (missing = empty, bad = corrupt and never written over).
class LedgerParse {
  const LedgerParse._(this.ledger, this.rawForBackup, this.error);

  factory LedgerParse.parse(String? raw) {
    if (raw == null) return const LedgerParse._(Ledger.empty, null, null);
    try {
      return LedgerParse._(
        Ledger.fromJson(Json.decode(raw, 'program_ledger')),
        null,
        null,
      );
    } on ProgramFormatException catch (e) {
      return LedgerParse._(null, raw, e.message);
    }
  }

  /// Null when corrupt.
  final Ledger? ledger;
  final String? rawForBackup;
  final String? error;

  bool get corrupt => error != null;

  /// Encodes [next] for writing; throws [CorruptBlobError] over a bad blob.
  String encodeForWrite(Ledger next) {
    if (corrupt) throw CorruptBlobError('program_ledger');
    return next.encode();
  }

  /// Adds [uuid]'s entry and encodes. Returns null when the uuid is already
  /// in the ledger (idempotent finish: nothing to write).
  String? encodeWithEntry(String uuid, LedgerEntry e) {
    if (corrupt) throw CorruptBlobError('program_ledger');
    final l = ledger!;
    if (l.has(uuid)) return null;
    return l.withEntry(uuid, e).encode();
  }
}
