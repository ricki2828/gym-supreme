/// Program models and constants (plan `gym-supreme-programs.md` section 1).
///
/// Everything here is immutable and pure. All load maths is in integer grams,
/// RIR in tenths (`k10`, 15 = 1.5). Constants are marked CONSTANT with the
/// plan section so engineering review can find them in one place.
library;

import 'dart:convert';

// ---------------------------------------------------------------- constants

/// CONSTANT (plan 1.1): accumulation steps per block; deload cycle follows.
const int accumulationSteps = 4;

/// CONSTANT (plan 1.1): type exposures per cycle step.
const int exposuresPerStep = 2;

/// CONSTANT (plan 1.1): calendar cap, a block deloads at 9 weeks.
const int blockCapWeeks = 9;

/// CONSTANT (plan 1.1): a block with Legs H displaced this many consecutive
/// cycles makes the next Legs session Heavy.
const int legsDisplacedCyclesBeforeForce = 2;

/// CONSTANT (plan 1.3): a load step at most this share of L (percent) lets
/// the prescription stay in load mode.
const int loadModeMaxStepPct = 5;

/// CONSTANT (plan 1.3): back-off drops one gym step only if it is at most
/// this percent of the top load.
const int backOffMaxStepPct = 15;

/// CONSTANT (plan 1.3): reps band for reps mode (inclusive).
const int repsBandLo = 4;
const int repsBandHi = 8;

/// CONSTANT (plan 1.3): widened reps band (inclusive).
const int repsWideHi = 12;

/// CONSTANT (plan 1.3): capped mode when the ceiling gives more than this.
const int cappedRepsTrigger = 8;

/// CONSTANT (plan 1.3): reps clamp for capped mode and back-offs.
const int repsMax = 12;

/// CONSTANT (plan 1.3): back-off sets for steps 1..4, then deload.
const List<int> backOffSetsByStep = [3, 3, 3, 2];
const int backOffSetsDeload = 1;

/// CONSTANT (plan 1.3, r4 W2): deload main clamp, reps.
const int deloadRepsMin = 3;
const int deloadRepsMax = 6;

/// CONSTANT (plan 1.3): deload k10 for the top set and the back-off.
const int deloadTopK10 = 40;
const int deloadBackK10 = 50;

/// CONSTANT (plan 1.3, W7): TM set rule window and outlier guard.
const int tmWindowDays = 90;
const int tmRecentExposures = 5;
const int tmOutlierPermille = 1150;

/// CONSTANT (plan 1.3): single-exposure TM is that exposure x 0.95.
const int tmSingleExposurePermille = 950;

/// CONSTANT (plan 1.3): rep conversion for a coarse back-off move is 1 rep
/// per 3% = 30 tenths-of-a-percent, rounded half-up.
const int coarseTenthsPctPerRep = 30;

/// CONSTANT (plan 1.3): auto-reg percentage moves, tenths of a percent.
const int autoregBigUp = 25;
const int autoregSmallUp = 10;
const int autoregBackOffCut = -50;
const int autoregMissTmCut = -50;
const int autoregMissesToCut = 2;

/// CONSTANT (plan 1.3): s10 band edges (closed bands over all integers).
const int s10BigUp = 20;
const int s10OnTargetLo = -5;
const int s10HoldLo = -15;

/// CONSTANT (plan 1.3): warm-up ramp, percent of top load, reps.
const List<(int pct, int reps)> warmupRamp = [(50, 5), (70, 3), (85, 1)];

/// CONSTANT (plan 1.7): scheduled deload ends 8 days after its first session.
const int deloadMaxDays = 8;

const int msPerDay = 86400000;

// ------------------------------------------------------------------- enums

enum DayType {
  push,
  pull,
  legs;

  static DayType? tryParse(Object? s) {
    for (final t in values) {
      if (t.name == s) return t;
    }
    return null;
  }
}

/// Heavy / Volume.
enum Variant {
  heavy('h'),
  volume('v');

  const Variant(this.code);
  final String code;

  Variant get other => this == heavy ? volume : heavy;

  static Variant? tryParse(Object? s) {
    for (final v in values) {
      if (v.code == s) return v;
    }
    return null;
  }
}

/// Tags on a ledger entry (plan 1.9). `capped:<slot>` is built with
/// [LedgerTags.cappedFor].
abstract final class LedgerTags {
  static const deload = 'deload';
  static const reentry = 'reentry';
  static const timeCapped = 'time_capped';
  static const calibration = 'calibration';
  static const belowRange = 'below_range';
  static const _cappedPrefix = 'capped:';

  static String cappedFor(String slotId) => '$_cappedPrefix$slotId';
  static bool isCapped(String tag) => tag.startsWith(_cappedPrefix);
}

// ----------------------------------------------------------- strict parsing

/// Thrown when stored program JSON does not parse strictly.
class ProgramFormatException implements Exception {
  ProgramFormatException(this.message);
  final String message;
  @override
  String toString() => 'ProgramFormatException: $message';
}

/// Thrown when something tries to write over a corrupt blob (plan 1.9, W1).
class CorruptBlobError extends StateError {
  CorruptBlobError(String which)
    : super('refusing to write over corrupt $which');
}

/// Strict JSON readers: every wrong type or missing key throws.
class Json {
  static Map<String, Object?> obj(Object? v, String at) {
    if (v is! Map) throw ProgramFormatException('$at: expected object');
    final out = <String, Object?>{};
    for (final e in v.entries) {
      final k = e.key;
      if (k is! String) throw ProgramFormatException('$at: non-string key');
      out[k] = e.value;
    }
    return out;
  }

  static Object? req(Map<String, Object?> m, String key, String at) {
    if (!m.containsKey(key)) {
      throw ProgramFormatException('$at: missing "$key"');
    }
    return m[key];
  }

  static int integer(Object? v, String at) {
    if (v is int) return v;
    throw ProgramFormatException('$at: expected integer');
  }

  static num number(Object? v, String at) {
    if (v is num && v.isFinite) return v;
    throw ProgramFormatException('$at: expected number');
  }

  static String string(Object? v, String at) {
    if (v is String && v.isNotEmpty) return v;
    throw ProgramFormatException('$at: expected non-empty string');
  }

  static bool boolean(Object? v, String at) {
    if (v is bool) return v;
    throw ProgramFormatException('$at: expected bool');
  }

  static List<Object?> list(Object? v, String at) {
    if (v is List) return v;
    throw ProgramFormatException('$at: expected list');
  }

  static List<String> strings(Object? v, String at) => [
    for (final e in list(v, at)) string(e, '$at[]'),
  ];

  /// Decodes [raw] strictly (must be one JSON object).
  static Map<String, Object?> decode(String raw, String at) {
    final Object? v;
    try {
      v = jsonDecode(raw);
    } on FormatException catch (e) {
      throw ProgramFormatException('$at: ${e.message}');
    }
    return obj(v, at);
  }
}

// ----------------------------------------------------------------- program

/// Schema version of the `program` and `program_ledger` blobs.
const int programBlobVersion = 1;

/// One slot: a role holding an exercise; survives swaps (plan 1.2).
class ProgramSlot {
  const ProgramSlot({
    required this.exerciseId,
    required this.tmG,
    this.misses = 0,
  });

  final String exerciseId;

  /// Training max in integer grams (per hand for dumbbells).
  final int tmG;
  final int misses;

  ProgramSlot copyWith({String? exerciseId, int? tmG, int? misses}) =>
      ProgramSlot(
        exerciseId: exerciseId ?? this.exerciseId,
        tmG: tmG ?? this.tmG,
        misses: misses ?? this.misses,
      );

  Map<String, Object?> toJson() => {
    'exercise_id': exerciseId,
    'tm_g': tmG,
    'misses': misses,
  };

  static ProgramSlot fromJson(Object? v, String at) {
    final m = Json.obj(v, at);
    final tm = Json.integer(Json.req(m, 'tm_g', at), '$at.tm_g');
    final misses = Json.integer(Json.req(m, 'misses', at), '$at.misses');
    if (tm <= 0) throw ProgramFormatException('$at.tm_g: must be positive');
    if (misses < 0) throw ProgramFormatException('$at.misses: negative');
    return ProgramSlot(
      exerciseId: Json.string(
        Json.req(m, 'exercise_id', at),
        '$at.exercise_id',
      ),
      tmG: tm,
      misses: misses,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ProgramSlot &&
      other.exerciseId == exerciseId &&
      other.tmG == tmG &&
      other.misses == misses;
  @override
  int get hashCode => Object.hash(exerciseId, tmG, misses);
}

/// The `program` setting (plan 1.9).
class Program {
  const Program({
    required this.blockNo,
    required this.blockStartedMs,
    required this.squatOrHinge,
    required this.slots,
    this.baselines = const {},
    this.rampAdds = const {},
    this.priority = const [],
    this.deloadSnoozeUntil = 0,
    this.snoozes = 0,
    this.longRunDays = const [],
    this.deloadAcceptedAtMs,
  });

  final int blockNo;
  final int blockStartedMs;

  /// `squat` or `hinge`.
  final String squatOrHinge;
  final Map<String, ProgramSlot> slots;

  /// Frozen at block start: variant key ('push-h') -> muscle -> sets.
  final Map<String, Map<String, num>> baselines;

  /// variant key -> muscle -> adds per cycle step.
  final Map<String, Map<String, List<int>>> rampAdds;
  final List<String> priority;
  final int deloadSnoozeUntil;
  final int snoozes;

  /// Weekdays 1 (Mon) .. 7 (Sun).
  final List<int> longRunDays;

  /// When he accepted a proposed early deload (plan 1.7, D4); null = none.
  /// Additive (P1b): old blobs without the key parse as null. Once set, the
  /// deload phase starts at the next session even if the trigger has left
  /// its window. Cleared when the next block starts.
  final int? deloadAcceptedAtMs;

  Program copyWith({
    int? blockNo,
    int? blockStartedMs,
    String? squatOrHinge,
    Map<String, ProgramSlot>? slots,
    Map<String, Map<String, num>>? baselines,
    Map<String, Map<String, List<int>>>? rampAdds,
    List<String>? priority,
    int? deloadSnoozeUntil,
    int? snoozes,
    List<int>? longRunDays,
    int? deloadAcceptedAtMs,
    bool clearDeloadAccepted = false,
  }) => Program(
    blockNo: blockNo ?? this.blockNo,
    blockStartedMs: blockStartedMs ?? this.blockStartedMs,
    squatOrHinge: squatOrHinge ?? this.squatOrHinge,
    slots: slots ?? this.slots,
    baselines: baselines ?? this.baselines,
    rampAdds: rampAdds ?? this.rampAdds,
    priority: priority ?? this.priority,
    deloadSnoozeUntil: deloadSnoozeUntil ?? this.deloadSnoozeUntil,
    snoozes: snoozes ?? this.snoozes,
    longRunDays: longRunDays ?? this.longRunDays,
    deloadAcceptedAtMs: clearDeloadAccepted
        ? null
        : (deloadAcceptedAtMs ?? this.deloadAcceptedAtMs),
  );

  Map<String, Object?> toJson() => {
    'v': programBlobVersion,
    'block_no': blockNo,
    'block_started_ms': blockStartedMs,
    'squat_or_hinge': squatOrHinge,
    'slots': {for (final e in slots.entries) e.key: e.value.toJson()},
    'baselines': {for (final e in baselines.entries) e.key: Map.of(e.value)},
    'ramp_adds': {
      for (final e in rampAdds.entries)
        e.key: {for (final m in e.value.entries) m.key: List.of(m.value)},
    },
    'priority': priority,
    'deload_snooze_until': deloadSnoozeUntil,
    'snoozes': snoozes,
    'long_run_days': longRunDays,
    if (deloadAcceptedAtMs != null) 'deload_accepted_at_ms': deloadAcceptedAtMs,
  };

  String encode() => jsonEncode(toJson());

  static Program fromJson(Map<String, Object?> m) {
    const at = 'program';
    final v = Json.integer(Json.req(m, 'v', at), '$at.v');
    if (v != programBlobVersion) {
      throw ProgramFormatException('$at.v: unsupported version $v');
    }
    final sh = Json.string(
      Json.req(m, 'squat_or_hinge', at),
      '$at.squat_or_hinge',
    );
    if (sh != 'squat' && sh != 'hinge') {
      throw ProgramFormatException('$at.squat_or_hinge: "$sh"');
    }
    final slotsRaw = Json.obj(Json.req(m, 'slots', at), '$at.slots');
    final baseRaw = Json.obj(Json.req(m, 'baselines', at), '$at.baselines');
    final rampRaw = Json.obj(Json.req(m, 'ramp_adds', at), '$at.ramp_adds');
    final days = [
      for (final d in Json.list(
        Json.req(m, 'long_run_days', at),
        '$at.long_run_days',
      ))
        Json.integer(d, '$at.long_run_days[]'),
    ];
    for (final d in days) {
      if (d < 1 || d > 7) throw ProgramFormatException('$at.long_run_days: $d');
    }
    return Program(
      blockNo: Json.integer(Json.req(m, 'block_no', at), '$at.block_no'),
      blockStartedMs: Json.integer(
        Json.req(m, 'block_started_ms', at),
        '$at.block_started_ms',
      ),
      squatOrHinge: sh,
      slots: {
        for (final e in slotsRaw.entries)
          e.key: ProgramSlot.fromJson(e.value, '$at.slots.${e.key}'),
      },
      baselines: {
        for (final e in baseRaw.entries)
          e.key: {
            for (final x in Json.obj(e.value, '$at.baselines.${e.key}').entries)
              x.key: Json.number(x.value, '$at.baselines.${e.key}.${x.key}'),
          },
      },
      rampAdds: {
        for (final e in rampRaw.entries)
          e.key: {
            for (final x in Json.obj(e.value, '$at.ramp_adds.${e.key}').entries)
              x.key: [
                for (final n in Json.list(
                  x.value,
                  '$at.ramp_adds.${e.key}.${x.key}',
                ))
                  Json.integer(n, '$at.ramp_adds[]'),
              ],
          },
      },
      priority: Json.strings(Json.req(m, 'priority', at), '$at.priority'),
      deloadSnoozeUntil: Json.integer(
        Json.req(m, 'deload_snooze_until', at),
        '$at.deload_snooze_until',
      ),
      snoozes: Json.integer(Json.req(m, 'snoozes', at), '$at.snoozes'),
      longRunDays: days,
      deloadAcceptedAtMs: m['deload_accepted_at_ms'] == null
          ? null
          : Json.integer(
              m['deload_accepted_at_ms'],
              '$at.deload_accepted_at_ms',
            ),
    );
  }
}

/// Result of strictly parsing the `program` setting.
///
/// Missing blob (`raw == null`) is a valid empty state. Anything else that
/// fails to parse is corrupt: the caller copies [rawForBackup] to
/// `program_bak` once, runs with the program off, and never writes
/// (plan 1.9, W1).
class ProgramParse {
  const ProgramParse._(this.program, this.rawForBackup, this.error);

  factory ProgramParse.parse(String? raw) {
    if (raw == null) return const ProgramParse._(null, null, null);
    try {
      return ProgramParse._(
        Program.fromJson(Json.decode(raw, 'program')),
        null,
        null,
      );
    } on ProgramFormatException catch (e) {
      return ProgramParse._(null, raw, e.message);
    }
  }

  final Program? program;
  final String? rawForBackup;
  final String? error;

  bool get corrupt => error != null;
  bool get empty => program == null && !corrupt;

  /// Encodes [next] for writing; throws [CorruptBlobError] over a bad blob.
  String encodeForWrite(Program next) {
    if (corrupt) throw CorruptBlobError('program');
    return next.encode();
  }
}
