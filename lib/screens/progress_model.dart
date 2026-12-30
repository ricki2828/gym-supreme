import 'dart:convert';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart' show compute;
import 'package:gym_engine/gym_engine.dart' as eng;

/// Pure view models for the Progress tab (G1b). No widgets here: the adapter
/// [buildProgress] turns the strength analysis and the local profile into
/// what the screen draws, with an injected clock.

const int staleBodyweightDays = 60;
const int trendWeeks = 12;

/// How many removed imported days a profile remembers.
const int maxRemovedImports = 60;
const String profileKey = 'profile';
const String confirmedKey = 'strength_confirmed';

/// Flagged sets he chose to ignore (same entry shape as [confirmedKey]).
const String ignoredKey = 'strength_ignored';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "2026-08-03" from a date.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Today's local calendar date (by the phone's offset) as "YYYY-MM-DD".
String todayIso(int nowMs, int tzOffsetMin) => isoDate(
  DateTime.fromMillisecondsSinceEpoch(nowMs + tzOffsetMin * 60000, isUtc: true),
);

DateTime? _parseIso(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  final out = DateTime.utc(y, mo, d);
  // 2026-02-31 would roll over to March: reject it (B54).
  if (out.year != y || out.month != mo || out.day != d) return null;
  return out;
}

/// "3 Aug" (this year) or "3 Aug 2025".
String dateLabel(String iso, {String? today}) {
  final d = _parseIso(iso);
  if (d == null) return iso;
  final base = '${d.day} ${_months[d.month - 1]}';
  final t = today == null ? null : _parseIso(today);
  return t != null && t.year == d.year ? base : '$base ${d.year}';
}

/// "92", "92.5": one decimal only when there is one.
String kgText(double kg) {
  final r = (kg * 10).round() / 10;
  return r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(1);
}

class BodyweightEntry {
  const BodyweightEntry(this.date, this.grams, {this.imported = false});

  /// "YYYY-MM-DD", the day he weighed in.
  final String date;
  final int grams;

  /// Brought in from Health Connect (JSON `"src":"hc"`). Absent = typed by
  /// hand, which is also how entries from before 0.4.1 read. A typed day is
  /// never overwritten by an import; an imported day may be refreshed.
  final bool imported;

  double get kg => grams / 1000;
}

/// The bodyweight the cards divide by, and how fresh it is.
class BodyweightRef {
  const BodyweightRef({required this.kg, this.date, this.ageDays});
  final double kg;

  /// Null for the old undated setting.
  final String? date;
  final int? ageDays;

  bool get stale => ageDays != null && ageDays! > staleBodyweightDays;
}

/// Birth year, sex and the bodyweight log. Local only: one JSON value under
/// the `profile` setting key (no schema change, nothing leaves the phone).
class Profile {
  const Profile({
    this.birthYear,
    this.sex,
    this.log = const [],
    this.removedImports = const [],
  });

  final int? birthYear;

  /// `male`, `female`, or null (not set).
  final String? sex;

  /// Oldest first.
  final List<BodyweightEntry> log;

  /// Days he removed that Health Connect had filled in (0.4.1): an import
  /// skips them, so a removed weight does not come back. Newest last, capped.
  final List<String> removedImports;

  bool get isEmpty =>
      birthYear == null && sex == null && log.isEmpty && removedImports.isEmpty;

  Profile copyWith({
    Object? birthYear = _keep,
    Object? sex = _keep,
    List<BodyweightEntry>? log,
    List<String>? removedImports,
  }) => Profile(
    birthYear: identical(birthYear, _keep) ? this.birthYear : birthYear as int?,
    sex: identical(sex, _keep) ? this.sex : sex as String?,
    log: log ?? this.log,
    removedImports: removedImports ?? this.removedImports,
  );

  /// Adds or replaces the entry for [date]; the log stays sorted.
  Profile withWeighIn(String date, int grams) => copyWith(
    log: [
      for (final e in log)
        if (e.date != date) e,
      // Typed by hand: no source marker, so an import never touches it.
      BodyweightEntry(date, grams),
    ]..sort((a, b) => a.date.compareTo(b.date)),
  );

  Profile withoutWeighIn(String date) {
    final wasImported = log.any((e) => e.date == date && e.imported);
    final removed = wasImported && !removedImports.contains(date)
        ? ([...removedImports, date]..sort())
        : removedImports;
    return copyWith(
      log: [
        for (final e in log)
          if (e.date != date) e,
      ],
      removedImports: removed.length > maxRemovedImports
          ? removed.sublist(removed.length - maxRemovedImports)
          : removed,
    );
  }

  /// The newest entry on or before [today]. [legacyG] (the old undated
  /// `Settings.bodyweightG`) is the fallback when the log is empty; it is
  /// never called stale because its age is unknown.
  BodyweightRef? bodyweight(String today, {int? legacyG}) {
    final t = _parseIso(today);
    BodyweightEntry? best;
    for (final e in log) {
      if (e.date.compareTo(today) <= 0) best = e;
    }
    if (best == null) {
      if (legacyG != null && legacyG > 0) {
        return BodyweightRef(kg: legacyG / 1000);
      }
      return null;
    }
    final d = _parseIso(best.date);
    return BodyweightRef(
      kg: best.kg,
      date: best.date,
      ageDays: d == null || t == null ? null : t.difference(d).inDays,
    );
  }

  /// The weight to divide a lift by: the newest entry on or before [date]
  /// (the lift's own day); a lift older than the first weigh-in uses the
  /// earliest entry; the undated [legacyG] only when the log is empty.
  BodyweightRef? bodyweightFor(String date, {int? legacyG}) {
    if (log.isEmpty) return bodyweight(date, legacyG: legacyG);
    BodyweightEntry pick = log.first;
    for (final e in log) {
      if (e.date.compareTo(date) <= 0) pick = e;
    }
    return BodyweightRef(kg: pick.kg, date: pick.date);
  }

  String toJsonText() => jsonEncode({
    'v': 1,
    if (birthYear != null) 'birth_year': birthYear,
    if (sex != null) 'sex': sex,
    'bodyweight': [
      for (final e in log)
        {'d': e.date, 'g': e.grams, if (e.imported) 'src': 'hc'},
    ],
    if (removedImports.isNotEmpty) 'hc_removed': removedImports,
  });

  /// Tolerant: anything unreadable is dropped, never thrown.
  static Profile parse(String? text) {
    if (text == null || text.isEmpty) return const Profile();
    try {
      final j = jsonDecode(text);
      if (j is! Map) return const Profile();
      final by = j['birth_year'];
      final sx = j['sex'];
      final log = <BodyweightEntry>[];
      final raw = j['bodyweight'];
      if (raw is List) {
        for (final e in raw) {
          if (e is! Map) continue;
          final d = e['d'], g = e['g'];
          if (d is String && _parseIso(d) != null && g is int && g > 0) {
            log.add(BodyweightEntry(d, g, imported: e['src'] == 'hc'));
          }
        }
      }
      log.sort((a, b) => a.date.compareTo(b.date));
      final removed = <String>[];
      final rawRemoved = j['hc_removed'];
      if (rawRemoved is List) {
        for (final d in rawRemoved) {
          if (d is String && _parseIso(d) != null) removed.add(d);
        }
        removed.sort();
      }
      return Profile(
        removedImports: removed.length > maxRemovedImports
            ? removed.sublist(removed.length - maxRemovedImports)
            : removed,
        birthYear: by is int && by >= 1900 && by <= 2100 ? by : null,
        sex: sx == 'male' || sx == 'female' ? sx as String : null,
        log: log,
      );
    } on Object {
      return const Profile();
    }
  }

  static Profile load(eng.HistoryStore? store) {
    if (store == null) return const Profile();
    try {
      return parse(store.setting(profileKey));
    } on Object {
      return const Profile();
    }
  }

  void save(eng.HistoryStore store) =>
      store.saveSetting(profileKey, toJsonText());
}

const Object _keep = Object();

/// "This number is right", for one set as it was when he confirmed. An edit
/// to the load or reps afterwards voids it.
class Confirmation {
  const Confirmation(this.setId, this.loadG, this.reps);
  final String setId;
  final int loadG;
  final int reps;

  Map<String, Object?> toJson() => {'id': setId, 'g': loadG, 'r': reps};
}

/// Stored under `strength_confirmed`. Old id-only entries (plain strings)
/// are read as unconfirmed; nothing throws.
List<Confirmation> loadConfirmed(eng.HistoryStore? store) =>
    _loadFlags(store, confirmedKey);

/// Stored under `strength_ignored`: the typo-flagged sets he said to leave
/// out, as they were then (an edit brings the flag back).
List<Confirmation> loadIgnored(eng.HistoryStore? store) =>
    _loadFlags(store, ignoredKey);

List<Confirmation> _loadFlags(eng.HistoryStore? store, String key) {
  if (store == null) return [];
  try {
    final t = store.setting(key);
    if (t == null) return [];
    final out = <Confirmation>[];
    for (final x in jsonDecode(t) as List) {
      if (x is Map && x['id'] is String && x['g'] is int && x['r'] is int) {
        out.add(Confirmation(x['id'] as String, x['g'] as int, x['r'] as int));
      }
    }
    return out;
  } on Object {
    return [];
  }
}

void saveConfirmed(eng.HistoryStore store, List<Confirmation> list) => store
    .saveSetting(confirmedKey, jsonEncode([for (final c in list) c.toJson()]));

void saveIgnored(eng.HistoryStore store, List<Confirmation> list) => store
    .saveSetting(ignoredKey, jsonEncode([for (final c in list) c.toJson()]));

/// One set the strength numbers ignored, with the reason in plain words.
class IgnoredSet {
  const IgnoredSet({
    required this.setId,
    required this.when,
    required this.what,
    required this.reason,
    this.canConfirm = false,
    this.light = false,
    this.loadG,
    this.reps,
    this.workoutUuid,
    this.dismissed = false,
    this.warmUp = false,
  });
  final String setId;

  /// Left out as a warm-up: listed on the lift's page, not for review.
  final bool warmUp;

  /// He chose Ignore for it as it is now: no banner row, no "waiting for
  /// your OK" note. Still confirmable from the lift sheet.
  final bool dismissed;
  final String when;

  /// The workout the set belongs to (Edit opens it).
  final String? workoutUuid;

  /// "5 × 60 kg", "10 × 60 kg each hand".
  final String what;
  final String reason;

  /// Typo-flagged: he can confirm it is right.
  final bool canConfirm;

  /// Still waiting for his answer: typo-flagged and not ignored.
  bool get toCheck => canConfirm && !dismissed;

  /// Typo-flagged because it is far lighter than usual (else far heavier).
  final bool light;
  final int? loadG;
  final int? reps;

  Confirmation? get confirmation => canConfirm && loadG != null && reps != null
      ? Confirmation(setId, loadG!, reps!)
      : null;
}

String reasonText(eng.RejectReason r) => switch (r) {
  eng.RejectReason.workoutDeleted => 'Workout deleted',
  eng.RejectReason.skipped => 'Skipped',
  eng.RejectReason.timed => 'Timed set',
  eng.RejectReason.noLoad => 'No weight logged',
  eng.RejectReason.noReps => 'No reps logged',
  eng.RejectReason.warmUp => 'Warm-up',
  eng.RejectReason.coldStart =>
    'First session at this gym: the weight was a guess',
  eng.RejectReason.repsOver12 => 'Over 12 reps: too many to estimate',
  eng.RejectReason.typoUnconfirmed =>
    'Big jump from your recent best: is it right?',
};

const String lightReason = 'Much lighter than usual: is it right?';
const String ignoredReason = 'You chose Ignore: it stays left out.';

/// Whether a workout's sets of a lift can carry a weight suggestion: the typo
/// guard parked one of them, and he has not answered yet, or chose Ignore.
enum TypoHold { none, toCheck, ignored }

/// The workouts of one lift with a parked set in [verdicts]; the others are
/// [TypoHold.none]. [ignoredIds]: the sets he chose Ignore for.
Map<String, TypoHold> typoHoldsOf(
  Iterable<eng.SetVerdict> verdicts,
  Set<String> ignoredIds,
) {
  final out = <String, TypoHold>{};
  for (final v in verdicts) {
    if (v.reason != eng.RejectReason.typoUnconfirmed) continue;
    if (!ignoredIds.contains(v.set.setId)) {
      out[v.workoutUuid] = TypoHold.toCheck;
    } else {
      out.putIfAbsent(v.workoutUuid, () => TypoHold.ignored);
    }
  }
  return out;
}

/// The set ids of [flags] whose set still has the load and reps it had then
/// (an edit voids the answer).
Set<String> flagsInForce(
  List<Confirmation> flags,
  Iterable<eng.WorkoutRecord> workouts,
) {
  if (flags.isEmpty) return const {};
  final sets = {
    for (final w in workouts)
      for (final s in w.sets) s.setId: s,
  };
  return {
    for (final c in flags)
      if (sets[c.setId]?.loadG == c.loadG && sets[c.setId]?.reps == c.reps)
        c.setId,
  };
}

/// One session of a reps-only lift, for the two lines on its page.
class RepsSession {
  const RepsSession({
    required this.ms,
    required this.date,
    required this.best,
    required this.total,
    required this.line,
  });
  final int ms;
  final String date;
  final int best;
  final int total;

  /// "8, 6, 5 reps".
  final String line;
}

/// Progress of a lift logged in reps only (flag `flex`): what takes the place
/// of the e1RM figures.
class LiftReps {
  LiftReps(this.sessions) : assert(sessions.isNotEmpty);

  /// All time, oldest first.
  final List<RepsSession> sessions;

  RepsSession get first => sessions.first;

  /// The session of the best set: the first time he got there.
  late final RepsSession top = sessions.reduce(
    (a, b) => b.best > a.best ? b : a,
  );

  /// The session with the most reps in all.
  late final RepsSession most = sessions.reduce(
    (a, b) => b.total > a.total ? b : a,
  );
}

String repsText(int n) => '$n ${n == 1 ? 'rep' : 'reps'}';

/// One lift on the Strength list.
class LiftCard {
  const LiftCard({
    required this.key,
    required this.name,
    this.gymName,
    this.bestKg,
    this.rough = false,
    this.solidKg,
    this.bestDate,
    this.ratio,
    this.bwKg,
    this.bwDate,
    this.trend = const [],
    this.ignored = const [],
    this.firstAtGym = false,
    this.sessions = 0,
    this.muscle,
    this.reps,
  });

  /// Set for a reps-only lift with a set done (flag `flex`).
  final LiftReps? reps;

  /// `exerciseId` or `exerciseId@gymId` for a stack lift.
  final String key;

  /// The lift's first main muscle (`Exercise.primary[0]`): the group it is
  /// listed under on Progress. Null when the catalog does not know it.
  final String? muscle;
  final String name;

  /// Set for stack lifts: the numbers belong to this gym.
  final String? gymName;

  /// Null when no set has counted yet (e.g. only a first session at a gym).
  final double? bestKg;

  /// The best is an 11-12 rep estimate.
  final bool rough;

  /// Best estimate from 10 reps or fewer; null when only rough sets exist.
  final double? solidKg;
  final String? bestDate;

  /// Best e1RM over bodyweight; null without a bodyweight.
  final double? ratio;

  /// The bodyweight [ratio] used (the one on or before the best's day), and
  /// its weigh-in date as "YYYY-MM-DD" (null = the old undated setting).
  final double? bwKg;
  final String? bwDate;

  /// [trendWeeks] weekly bests (kg), oldest first; null = no session.
  final List<double?> trend;
  final List<IgnoredSet> ignored;
  final bool firstAtGym;
  final int sessions;

  int get trendPoints => trend.where((v) => v != null).length;
  bool get hasTypoFlag => ignored.any((s) => s.toCheck);
  bool get hasLightFlag => ignored.any((s) => s.toCheck && s.light);
}

/// One current best for a lift (U29).
class PbRow {
  const PbRow({
    required this.lift,
    required this.kg,
    required this.date,
    required this.setText,
    required this.ago,
    this.key = '',
    this.atMs = 0,
    this.muscle,
  });
  final String lift;

  /// Same as [LiftCard.key], so a best sits on its lift's row.
  final String key;

  /// When the best set was done (workout start); [date] is only a label.
  final int atMs;

  /// The lift's first main muscle, as [LiftCard.muscle].
  final String? muscle;

  /// The best set's estimated one rep max.
  final double kg;
  final String date;

  /// The set itself in the one notation: "10 × 22.5 kg each hand".
  final String setText;

  /// "today", "3 days ago", "2 weeks ago", or the date past two months.
  final String ago;
}

class MuscleSets {
  const MuscleSets({
    required this.name,
    required this.thisWeek,
    required this.lastWeek,
    required this.primary,
    required this.secondary,
  });
  final String name;
  final int thisWeek;
  final int lastWeek;
  final int primary;
  final int secondary;
}

/// Weekly hard sets for one muscle, against its target.
class MuscleWeekRow {
  const MuscleWeekRow({
    this.id = '',
    required this.name,
    required this.thisWeek,
    required this.avg4,
    this.target,
    this.known = true,
  });

  /// Taxonomy muscle id.
  final String id;
  final String name;
  final int thisWeek;

  /// Average hard sets a week over the full weeks of history before this one
  /// (at most four).
  final double avg4;

  /// False until there is a full week of history to average over; the row
  /// then shows no average and is never flagged.
  final bool known;

  /// Weekly target for a major muscle; null for the small ones.
  final int? target;

  /// A major muscle whose four-week average is below its target.
  bool get under => known && target != null && avg4 < target!;
}

class MuscleGroupSets {
  const MuscleGroupSets(this.label, this.rows);
  final String label;
  final List<MuscleWeekRow> rows;
}

/// The epoch day of the local Monday of the week holding [ms] ([tz] minutes
/// east of UTC).
int _mondayDay(int ms, int tz) =>
    ((ms + tz * 60000) ~/ 86400000 + 3) ~/ 7 * 7 - 3;

/// The Progress group (workout type name: Push, Pull, Legs, Core) that owns
/// [muscle]; null for none. The engine's lane rule (`_laneOf`).
String? groupOfMuscle(String? muscle) {
  if (muscle == null) return null;
  for (final t in eng.workoutTypes) {
    if (t.id != 'engine' && t.muscles.contains(muscle)) return t.name;
  }
  return null;
}

/// The groups in the order Progress lists them.
const List<String> progressGroups = ['Push', 'Pull', 'Legs', 'Core'];

/// Weekly hard sets a major muscle should reach (no settings UI yet).
const int weeklySetTarget = 10;

/// The muscles the target applies to; the small ones (forearms, traps,
/// calves, rear and front delts, abs...) only show their numbers.
const Set<String> majorMuscles = {
  'chest',
  'lats',
  'side-delts',
  'biceps',
  'triceps',
  'quads',
  'hamstrings',
  'glutes',
};

double? _usualOrNull(double v) => v > 0 ? v : null;

/// Hard sets for one lane (Push, Pull, Legs), each set counted once: summing
/// [MuscleWeekRow.thisWeek] over a lane would count a set again for every
/// muscle it works.
class LaneSets {
  const LaneSets(this.name, this.thisWeek, this.usual);
  final String name;
  final int thisWeek;

  /// Average main-muscle sets a week over the full weeks before this one;
  /// null until there is a full week of history.
  final double? usual;
}

class WeekVolume {
  const WeekVolume(this.label, this.kgReps, this.workouts);
  final String label;
  final double kgReps;
  final int workouts;
}

class ProgressView {
  const ProgressView({
    required this.cards,
    required this.weeks,
    required this.muscles,
    required this.pbs,
    required this.flagged,
    required this.profile,
    required this.bodyweight,
    required this.today,
    required this.sessions,
    this.muscleGroups = const [],
    this.lanes = const [],
    this.groupSets = const [],
    this.bestsThisWeek = 0,
    this.consistency,
    this.historyWeeks = 4,
    this.coachLane,
  });

  final List<LiftCard> cards;
  final List<WeekVolume> weeks;
  final List<MuscleSets> muscles;
  final List<PbRow> pbs;

  /// Every typo-flagged set in the window, with its lift name in [what].
  final List<(String lift, IgnoredSet set)> flagged;
  final Profile profile;
  final BodyweightRef? bodyweight;
  final String today;

  /// Workouts in the last 90 days.
  final int sessions;

  /// F5 slice 2: every muscle by Push / Pull / Legs / Core, this week against
  /// the four weeks before, with the target flagged.
  final List<MuscleGroupSets> muscleGroups;

  /// Push, Pull and Legs sets this week against their usual, once each.
  final List<LaneSets> lanes;

  /// Hard sets per Progress group ([progressGroups], Core included), each set
  /// once, this week against the usual: the group headers.
  final List<LaneSets> groupSets;

  /// Lifts whose current best was set this local week (Monday start).
  final int bestsThisWeek;

  /// The coach's lane-balance proposal (one extra set on the next plan of a
  /// lane that ran behind the others), or null. Plain data, so it crosses
  /// the isolate with the rest of the view.
  final eng.CoachSuggestion? coachLane;

  /// The 12-week calendar, weekly streak and sessions this month.
  final eng.Consistency? consistency;

  /// Full weeks of history before this one, at most four: what the averages
  /// divide by, so a new user's two weeks are not diluted by two empty ones.
  final int historyWeeks;

  /// Average weekly volume (kg x reps) over the [historyWeeks] weeks before
  /// this one; null with no full week behind.
  double? get avg4WeekVolume {
    final n = weeks.length;
    final k = historyWeeks < n - 1 ? historyWeeks : n - 1;
    if (k <= 0) return null;
    final prev = weeks.sublist(n - 1 - k, n - 1);
    return prev.fold<double>(0, (a, w) => a + w.kgReps) / k;
  }

  /// All-time bests count: after a long break they are all there is.
  bool get isEmpty => cards.isEmpty && sessions == 0 && pbs.isEmpty;

  /// One or two sessions: trends and bests are still thin.
  bool get firstData => !isEmpty && sessions < 3;
}

const _dayMs = 86400000;

/// "today", "yesterday", "3 days ago", "2 weeks ago"; [date] once it is over
/// eight weeks old.
String pbAgoLabel(int ageMs, {required String date}) {
  final days = ageMs < 0 ? 0 : ageMs ~/ _dayMs;
  if (days < 1) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 14) return '$days days ago';
  if (days < 56) return '${days ~/ 7} weeks ago';
  return date;
}

/// The strength analysis with his confirmations applied. A confirmation holds
/// only while the set still has the load and reps he confirmed (an edit voids
/// it).
eng.StrengthAnalysis _analyse(
  List<eng.WorkoutRecord> workouts,
  eng.Catalog catalog,
  int nowMs,
  List<Confirmation> confirmed,
) {
  return eng.StrengthAnalysis(
    workouts: workouts,
    catalog: catalog,
    nowMs: nowMs,
    confirmedSetIds: flagsInForce(confirmed, workouts),
  );
}

/// Builds the Progress view. [workouts] are the stored (live) workouts.
ProgressView buildProgress({
  required List<eng.WorkoutRecord> workouts,
  required eng.Catalog catalog,
  required Map<String, String> gymNames,
  required Profile profile,
  required int nowMs,
  required int tzOffsetMin,
  int? legacyBodyweightG,
  List<Confirmation> confirmed = const [],
  List<Confirmation> ignoredFlags = const [],
  Set<String>? coachTypes,
  bool repsLifts = false,
}) {
  final today = todayIso(nowMs, tzOffsetMin);
  final bw = profile.bodyweight(today, legacyG: legacyBodyweightG);
  final ignoredIds = flagsInForce(ignoredFlags, workouts);
  final analysis = _analyse(workouts, catalog, nowMs, confirmed);
  final windowFrom = nowMs - eng.strengthWindowDays * _dayMs;
  bool inWindow(int ms) => ms >= windowFrom && ms <= nowMs;

  bool perGym(String id) => catalog.exercise(id)?.load == 'stack';
  String keyOf(String id, String gym) => perGym(id) ? '$id@$gym' : id;
  String nameOf(String id) => catalog.exercise(id)?.name ?? id;
  String? primaryOf(String id) {
    final p = catalog.exercise(id)?.primary;
    return p == null || p.isEmpty ? null : p.first;
  }

  String dayOf(int ms) => dateLabel(todayIso(ms, tzOffsetMin), today: today);

  // Every lift seen anywhere (PBs are all-time), and those in the window.
  final lifts = <String, (String ex, String? gym)>{};
  final windowKeys = <String>{};
  final verdictsByKey = <String, List<eng.SetVerdict>>{};
  for (final v in analysis.verdicts) {
    final ex = v.set.exerciseId;
    final k = keyOf(ex, v.gymId);
    lifts[k] = (ex, perGym(ex) ? v.gymId : null);
    if (inWindow(v.startedAtMs)) {
      windowKeys.add(k);
      (verdictsByKey[k] ??= []).add(v);
    }
  }

  IgnoredSet ignoredOf(eng.SetVerdict v) {
    final s = v.set;
    final exercise = catalog.exercise(s.exerciseId);
    final what = s.loadG == null && s.reps == null
        ? 'set ${s.setOrdinal}'
        : eng.formatSet(
            reps: s.reps,
            loadG: s.loadG,
            unit: eng.setUnitOfKind(exercise?.load ?? 'stack'),
          );
    final typo = v.reason == eng.RejectReason.typoUnconfirmed;
    final light = typo && v.parkedLow;
    return IgnoredSet(
      setId: s.setId,
      when: dayOf(v.startedAtMs),
      what: what,
      reason: typo && ignoredIds.contains(s.setId)
          ? ignoredReason
          : light
          ? lightReason
          : reasonText(v.reason!),
      canConfirm: typo,
      light: typo && light,
      loadG: s.loadG,
      reps: s.reps,
      workoutUuid: v.workoutUuid,
      dismissed: ignoredIds.contains(s.setId),
      warmUp: v.reason == eng.RejectReason.warmUp,
    );
  }

  // Week buckets for the trend, newest week last.
  // Each workout is bucketed by its own stored offset, as analysis.weekly
  // does; "now" uses the newest workout's offset (UTC with none).
  final offsetOf = {for (final w in workouts) w.uuid: w.tzOffsetMin};
  var newest = workouts.isEmpty ? null : workouts.first;
  for (final w in workouts) {
    if (w.startedAtMs >= newest!.startedAtMs) newest = w;
  }
  int weekIndex(int ms, int offsetMin) {
    final d = DateTime.fromMillisecondsSinceEpoch(
      ms + offsetMin * 60000,
      isUtc: true,
    );
    final mon = DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).subtract(Duration(days: d.weekday - DateTime.monday));
    return mon.millisecondsSinceEpoch ~/ (7 * _dayMs);
  }

  final nowWeek = weekIndex(nowMs, newest?.tzOffsetMin ?? 0);
  final cards = <LiftCard>[];
  final flagged = <(String, IgnoredSet)>[];
  for (final k in windowKeys) {
    final (ex, gym) = lifts[k]!;
    final es = analysis.bestFor(ex, gymId: gym);
    final verdicts = verdictsByKey[k]!;
    final reps = !repsLifts || catalog.exercise(ex)?.load != eng.bodyweight
        ? const <eng.RepsPoint>[]
        : eng.repsProgress(workouts, ex);
    final ignored = [
      for (final v in verdicts.reversed)
        // A reps-only set is not left out of anything: its page counts it.
        if (v.rejected &&
            !(reps.isNotEmpty && v.reason == eng.RejectReason.noLoad))
          ignoredOf(v),
    ];
    for (final i in ignored) {
      if (i.toCheck) {
        flagged.add((nameOf(ex), i));
      }
    }
    final trend = List<double?>.filled(trendWeeks, null);
    var sessions = 0;
    if (es != null) {
      sessions = es.points.length;
      for (final p in es.points) {
        final back =
            nowWeek - weekIndex(p.startedAtMs, offsetOf[p.workoutUuid] ?? 0);
        if (back < 0 || back >= trendWeeks) continue;
        final i = trendWeeks - 1 - back;
        final kg = p.e1rm.kg;
        if (trend[i] == null || kg > trend[i]!) trend[i] = kg;
      }
    }
    final best = es?.best;
    final bwAt = best == null
        ? null
        : profile.bodyweightFor(
            todayIso(best.startedAtMs, offsetOf[best.workoutUuid] ?? 0),
            legacyG: legacyBodyweightG,
          );
    cards.add(
      LiftCard(
        key: k,
        name: nameOf(ex),
        gymName: gym == null ? null : (gymNames[gym] ?? 'this gym'),
        bestKg: best?.e1rm.kg,
        rough: best?.e1rm.rough ?? false,
        solidKg: es?.bestSolid?.e1rm.kg,
        bestDate: best == null ? null : dayOf(best.startedAtMs),
        ratio: best != null && bwAt != null && bwAt.kg > 0
            ? best.e1rm.kg / bwAt.kg
            : null,
        bwKg: bwAt?.kg,
        bwDate: bwAt?.date,
        trend: trend,
        ignored: ignored,
        // Only while this is his only session with the lift there (B50): the
        // note must not linger once real history exists.
        firstAtGym:
            {for (final v in verdicts) v.startedAtMs}.length <= 1 &&
            verdicts.any((v) => v.reason == eng.RejectReason.coldStart),
        sessions: sessions,
        muscle: primaryOf(ex),
        reps: reps.isEmpty
            ? null
            : LiftReps([
                for (final p in reps)
                  RepsSession(
                    ms: p.atMs,
                    date: dateLabel(
                      todayIso(p.atMs, p.tzOffsetMin),
                      today: today,
                    ),
                    best: p.best,
                    total: p.total,
                    line:
                        '${p.reps.join(', ')} '
                        '${p.reps.length == 1 && p.reps.first == 1 ? 'rep' : 'reps'}',
                  ),
              ]),
      ),
    );
  }
  // Heaviest lifts first; lifts with nothing counted yet go last.
  cards.sort((a, b) {
    final c = (b.bestKg ?? -1).compareTo(a.bestKg ?? -1);
    return c != 0 ? c : a.name.compareTo(b.name);
  });

  // PBs: the current best of each lift (all-time), newest first. The earlier
  // bests of a lift are not listed: ten rows of one lift hid the others.
  final pbRows = <(int, PbRow)>[];
  // Bests set this local week (Home's strip): a best that beat an earlier
  // one (a lift's first-ever set is not a best), in its workout's own offset;
  // the week is the phone's.
  final thisMonday = _mondayDay(nowMs, tzOffsetMin);
  var bestsThisWeek = 0;
  for (final k in lifts.keys) {
    final (ex, gym) = lifts[k]!;
    final history = analysis.pbHistory(ex, gymId: gym);
    if (history.isEmpty) continue;
    final e = history.last;
    final at = e.point.startedAtMs;
    if (e.previousG != null &&
        _mondayDay(at, offsetOf[e.point.workoutUuid] ?? tzOffsetMin) ==
            thisMonday) {
      bestsThisWeek++;
    }
    pbRows.add((
      at,
      PbRow(
        lift: gym == null
            ? nameOf(ex)
            : '${nameOf(ex)} (${gymNames[gym] ?? 'this gym'})',
        kg: e.point.e1rm.kg,
        date: dayOf(at),
        setText: eng.formatSet(
          reps: e.point.reps,
          loadG: e.point.loadG,
          unit: eng.setUnitOfKind(catalog.exercise(ex)?.load ?? 'stack'),
        ),
        ago: pbAgoLabel(nowMs - at, date: dayOf(at)),
        key: k,
        atMs: at,
        muscle: primaryOf(ex),
      ),
    ));
  }
  pbRows.sort((a, b) => b.$1.compareTo(a.$1));

  // Weekly volume and hard sets.
  final weekly = analysis.weekly(weeks: trendWeeks, tzOffsetMin: tzOffsetMin);
  final weeks = [
    for (final w in weekly)
      WeekVolume(
        '${w.weekStart.day} ${_months[w.weekStart.month - 1]}',
        w.volumeKgReps,
        w.workouts,
      ),
  ];
  final thisW = weekly.isEmpty ? null : weekly.last;
  final lastW = weekly.length < 2 ? null : weekly[weekly.length - 2];
  final muscles = <MuscleSets>[];
  for (final m in catalog.muscles) {
    final a = thisW?.hardSetsByMuscle[m.id];
    final b = lastW?.hardSetsByMuscle[m.id];
    if ((a?.total ?? 0) == 0 && (b?.total ?? 0) == 0) continue;
    muscles.add(
      MuscleSets(
        name: m.name,
        thisWeek: a?.total ?? 0,
        lastWeek: b?.total ?? 0,
        primary: a?.primary ?? 0,
        secondary: a?.secondary ?? 0,
      ),
    );
  }
  muscles.sort((a, b) {
    final c = b.thisWeek.compareTo(a.thisWeek);
    return c != 0 ? c : b.lastWeek.compareTo(a.lastWeek);
  });

  // F5 slice 2: every muscle by group, this week against the four before.
  // Full weeks since his first real workout, at most four.
  int? firstMs;
  for (final w in workouts) {
    if (w.doneSets.isEmpty) continue;
    if (firstMs == null || w.startedAtMs < firstMs) firstMs = w.startedAtMs;
  }
  int mondayDay(int ms, int tz) => _mondayDay(ms, tz);
  final historyWeeks = firstMs == null
      ? 0
      : ((mondayDay(nowMs, tzOffsetMin) - mondayDay(firstMs, tzOffsetMin)) ~/ 7)
            .clamp(0, 4);
  final prev4 = weekly.length >= 2 && historyWeeks > 0
      ? weekly.sublist(
          weekly.length -
              1 -
              (historyWeeks < weekly.length - 1
                  ? historyWeeks
                  : weekly.length - 1),
          weekly.length - 1,
        )
      : const <eng.WeeklyStrength>[];
  final groupOf = <String, String>{
    for (final t in eng.workoutTypes)
      if (t.id != 'engine')
        for (final m in t.muscles) m: t.name,
  };
  const groupOrder = ['Push', 'Pull', 'Legs', 'Core', 'Other'];
  final byGroup = {for (final g in groupOrder) g: <MuscleWeekRow>[]};
  for (final m in catalog.muscles) {
    final total = prev4.fold<int>(
      0,
      (a, w) => a + (w.hardSetsByMuscle[m.id]?.total ?? 0),
    );
    byGroup[groupOf[m.id] ?? 'Other']!.add(
      MuscleWeekRow(
        id: m.id,
        name: m.name,
        thisWeek: thisW?.hardSetsByMuscle[m.id]?.total ?? 0,
        avg4: historyWeeks == 0 ? 0 : total / historyWeeks,
        known: historyWeeks > 0,
        target: majorMuscles.contains(m.id) ? weeklySetTarget : null,
      ),
    );
  }
  final muscleGroups = [
    for (final g in groupOrder)
      if (byGroup[g]!.isNotEmpty) MuscleGroupSets(g, byGroup[g]!),
  ];

  // Lanes: each hard set counted once, under the lane of its first primary
  // muscle (the engine's hardSetsByLane), this week against the average of
  // the full weeks before it.
  LaneSets laneOf(String g) => LaneSets(
    g,
    thisW?.hardSetsByLane[g] ?? 0,
    // A lane with nothing in the weeks before has no usual (a lifter back
    // after a break, or a lane never trained): null, not zero.
    _usualOrNull(
      historyWeeks == 0
          ? 0
          : prev4.fold<int>(0, (a, w) => a + (w.hardSetsByLane[g] ?? 0)) /
                historyWeeks,
    ),
  );
  final lanes = <LaneSets>[
    for (final g in const ['Push', 'Pull', 'Legs'])
      LaneSets(
        g,
        thisW?.hardSetsByLane[g] ?? 0,
        // A lane with nothing in the weeks before has no usual (a lifter
        // back after a break, or a lane never trained): null, not zero.
        _usualOrNull(
          historyWeeks == 0
              ? 0
              : prev4.fold<int>(0, (a, w) => a + (w.hardSetsByLane[g] ?? 0)) /
                    historyWeeks,
        ),
      ),
  ];

  return ProgressView(
    muscleGroups: muscleGroups,
    lanes: lanes,
    groupSets: [for (final g in progressGroups) laneOf(g)],
    // Only with the coach on (coachTypes set), and only for lanes he trains.
    coachLane: coachTypes == null
        ? null
        : eng.laneBalanceSuggestion(weekly: weekly, types: coachTypes),
    historyWeeks: historyWeeks,
    consistency: eng.consistencyOf(
      workouts,
      nowMs: nowMs,
      tzOffsetMin: tzOffsetMin,
    ),
    cards: cards,
    weeks: weeks,
    muscles: muscles,
    // Every lift's best: each sits on its lift's row (stats tidy B), so no
    // cap (the old list stopped at 12 and a 13th lift lost its best).
    pbs: [for (final r in pbRows) r.$2],
    bestsThisWeek: bestsThisWeek,
    flagged: flagged,
    profile: profile,
    bodyweight: bw,
    today: today,
    sessions: {
      for (final w in workouts)
        if (inWindow(w.startedAtMs)) w.uuid,
    }.length,
  );
}

/// Everything [buildProgress] needs, as one value that can cross to an
/// isolate (plain data only).
class ProgressInput {
  const ProgressInput({
    required this.workouts,
    required this.catalog,
    required this.gymNames,
    required this.profile,
    required this.nowMs,
    required this.tzOffsetMin,
    this.legacyBodyweightG,
    this.confirmed = const [],
    this.ignoredFlags = const [],
    this.coachTypes,
    this.repsLifts = false,
  });

  /// Flag `flex`: best set and all reps for lifts logged in reps only.
  final bool repsLifts;

  /// The workout types the coach may propose an extra set for; null = coach
  /// off.
  final Set<String>? coachTypes;
  final List<eng.WorkoutRecord> workouts;
  final eng.Catalog catalog;
  final Map<String, String> gymNames;
  final Profile profile;
  final int nowMs;
  final int tzOffsetMin;
  final int? legacyBodyweightG;
  final List<Confirmation> confirmed;
  final List<Confirmation> ignoredFlags;
}

ProgressView buildProgressFrom(ProgressInput i) => buildProgress(
  workouts: i.workouts,
  catalog: i.catalog,
  gymNames: i.gymNames,
  profile: i.profile,
  nowMs: i.nowMs,
  tzOffsetMin: i.tzOffsetMin,
  legacyBodyweightG: i.legacyBodyweightG,
  confirmed: i.confirmed,
  ignoredFlags: i.ignoredFlags,
  coachTypes: i.coachTypes,
  repsLifts: i.repsLifts,
);

/// How the tab runs the analysis: on a background isolate. Tests swap in
/// [buildProgressInline] (an isolate hangs under fake async).
Future<ProgressView> Function(ProgressInput) progressRunner = (i) =>
    compute(buildProgressFrom, i);

Future<ProgressView> buildProgressInline(ProgressInput i) async =>
    buildProgressFrom(i);

// ---- the lift page (F5) --------------------------------------------------

// ---- readiness -----------------------------------------------------------

/// What to train next, in two lines.
class Readiness {
  const Readiness(this.headline, this.detail);
  final String headline;
  final String detail;
}

/// Whole days since any of [typeId]'s muscles was trained; null = never.
int? daysSinceType(Map<String, eng.MuscleStatus> status, String typeId) {
  int? best;
  for (final m in eng.workoutType(typeId)?.muscles ?? const <String>[]) {
    final d = status[m]?.daysSince;
    if (d != null && (best == null || d < best)) best = d;
  }
  return best;
}

/// True when any of [typeId]'s muscles is resting (the engine's 48 h rule).
bool typeResting(Map<String, eng.MuscleStatus> status, String typeId) =>
    (eng.workoutType(typeId)?.muscles ?? const <String>[]).any(
      (m) => status[m]?.resting ?? false,
    );

/// "today", "yesterday", "5 days ago"; null under a day for a muscle that
/// is not resting, which only a date ahead of the clock gives.
String? restedAgo(int days) => switch (days) {
  < 1 => null,
  1 => 'yesterday',
  _ => '$days days ago',
};

/// What Today would offer. With a rotation ([upcoming], next first) it follows
/// the hero's warning: the next type, else the first one after it with nothing
/// resting. Engine has no muscles and is named when it is next. [plannable]
/// (null = all) are the types this gym has lifts for. Without a rotation, the
/// longest rested of Push, Pull and Legs.
Readiness readinessOf(
  Map<String, eng.MuscleStatus> status, {
  List<String> upcoming = const [],
  Set<String>? plannable,
}) {
  if (upcoming.firstOrNull == 'engine') {
    return const Readiness('Ready for Engine', 'Next in your rotation.');
  }
  final rotating = upcoming.isNotEmpty;
  final ids = [
    for (final id in rotating ? upcoming : const ['push', 'pull', 'legs'])
      if ((eng.workoutType(id)?.muscles.isNotEmpty ?? false) &&
          (plannable?.contains(id) ?? true))
        id,
  ];
  if (ids.isEmpty) {
    return const Readiness('Pick muscles', 'No lifts here for your rotation.');
  }
  String? pick;
  for (final id in ids) {
    if (typeResting(status, id)) continue;
    if (pick == null) {
      pick = id;
    } else if (!rotating &&
        (daysSinceType(status, id) ?? 1 << 30) >
            (daysSinceType(status, pick) ?? 1 << 30)) {
      pick = id;
    }
  }
  if (pick == null) {
    return const Readiness(
      'Rest day',
      'Each workout has a muscle trained in the last 48 h.',
    );
  }
  final days = daysSinceType(status, pick);
  final ago = days == null ? null : restedAgo(days);
  final next = upcoming.firstOrNull;
  return Readiness(
    'Ready for ${eng.workoutType(pick)!.name}',
    [
      if (days == null) 'No hard sets yet.',
      if (ago != null) 'Last trained $ago.',
      if (next != null && pick != next && typeResting(status, next))
        '${eng.workoutType(next)!.name} is still resting.',
    ].join(' '),
  );
}

/// One workout's best point on the e1RM chart.
class LiftPoint {
  const LiftPoint({
    required this.ms,
    required this.date,
    required this.kg,
    required this.reps,
    required this.loadKg,
    required this.set,
  });
  final int ms;

  /// The set behind the point, in the one notation ("10 × 24 kg each hand").
  final String set;

  /// "24 Nov".
  final String date;
  final double kg;
  final int reps;
  final double loadKg;
}

/// One row of "Every session" (or of the warm-ups).
class LiftSessionRow {
  const LiftSessionRow({
    required this.date,
    required this.gymName,
    required this.line,
    required this.leftOut,
    required this.semantic,
  });

  /// "Tue 24 Nov".
  final String date;
  final String gymName;

  /// The sets in the one notation, joined: "10 × 24 kg each hand · 9 × 24 kg each hand".
  final String line;
  final int leftOut;
  final String semantic;
}

/// One working best: a set he really did, and when.
class WorkingBest {
  const WorkingBest({
    required this.reps,
    required this.loadG,
    required this.date,
  });
  final int reps;
  final int loadG;
  final String date;
}

class LiftDetailView {
  const LiftDetailView({
    required this.card,
    required this.unit,
    required this.nowMs,
    required this.points,
    required this.bests,
    required this.sessions,
    this.bestKg,
    this.rough = false,
    this.bestSet,
    this.bestSetDate,
    this.solidSet,
    this.solidSetDate,
    this.changePct,
    this.changeFromKg,
    this.changeToKg,
    this.weekVolumeKg = 0,
    this.avg4WeekKg = 0,
    this.warmUps = const [],
    this.warmUpSets = 0,
    this.lastWorking,
    this.heavierMissing = const [],
    this.holds = const {},
    this.lastGymId,
  });

  /// Name, gym, bodyweight ratio and the left-out sets (as on the list).
  final LiftCard card;

  /// "KG EACH HAND", "KG" or "" (bodyweight).
  final String unit;
  final int nowMs;
  final double? bestKg;
  final bool rough;

  /// The set behind [bestKg] ("10 × 24 kg each hand") and its date.
  final String? bestSet;
  final String? bestSetDate;

  /// With a [rough] best: the best set of 10 reps or fewer, if there is one.
  final String? solidSet;
  final String? solidSetDate;

  /// 0.062 = +6.2% over the 90-day window; null with under two sessions.
  final double? changePct;

  /// The two e1RMs [changePct] compares.
  final double? changeFromKg;
  final double? changeToKg;
  final double weekVolumeKg;
  final double avg4WeekKg;

  /// All time, oldest first.
  final List<LiftPoint> points;

  /// Best working sets, fewest reps first (`testedRepBests`).
  final List<WorkingBest> bests;

  /// The rep counts below the first of [bests]: nothing heavier was lifted.
  final List<int> heavierMissing;

  /// Newest first.
  final List<LiftSessionRow> sessions;

  /// The sessions that opened with warm-ups, newest first, and how many sets.
  final List<LiftSessionRow> warmUps;
  final int warmUpSets;

  /// The newest session's working sets (no warm-ups, nothing flagged).
  final LiftSessionRow? lastWorking;

  /// Workouts holding a set the typo guard parked: no target is built on them.
  final Map<String, TypoHold> holds;

  /// The gym of the newest session with this lift.
  final String? lastGymId;
}

/// The lift page's next target, in words.
class LiftTarget {
  const LiftTarget({
    this.reps,
    this.load,
    this.step,
    required this.reason,
    this.gymName,
  });

  /// "11 reps", or "9-11 reps"; null when there is no target, only a reason.
  /// No set count: the workout plans 2 to 4 sets by what else is in it.
  final String? reps;

  /// "60 kg"; null for bodyweight.
  final String? load;

  /// "= Hold weight", "+ Add weight".
  final String? step;
  final String reason;
  final String? gymName;
}

/// The engine's plan for the lift's next session, against the last one there.
/// Null = nothing to say. [hold]: the last session holds a set the typo guard
/// parked, so its weights are not a base for a target.
LiftTarget? liftTargetOf({
  required eng.PlannedAdd? plan,
  required eng.LastTime? last,
  required int nowMs,
  required int tzOffsetMin,
  required TypoHold hold,
  String? gymName,
}) {
  if (plan == null || last == null) return null;
  final t = eng.nextTargetOf(plan.item, last);
  if (t == null) return null;
  final day = dateLabel(
    todayIso(t.lastAtMs, tzOffsetMin),
    today: todayIso(nowMs, tzOffsetMin),
  );
  if (hold != TypoHold.none) {
    return LiftTarget(
      gymName: gymName,
      reason: hold == TypoHold.toCheck
          ? 'A set from $day is left out as a likely typo. Check it on '
                'Progress, then the next target shows here.'
          : 'You chose Ignore for a set from $day, so there is no target from '
                'that day. The next session gives a new one.',
    );
  }
  String kg(int g) => eng.formatSet(loadG: g, unit: eng.SetUnit.kg);
  final lo = t.reps.reduce(min), hi = t.reps.reduce(max);
  final did =
      '${t.lastReps.join(', ')} ${t.lastReps.length == 1 && t.lastReps.first == 1 ? 'rep' : 'reps'}';
  final load = t.loadG, was = t.lastLoadG;
  final (step, reason) = switch (t.step) {
    eng.NextStep.addWeight => (
      '+ Add weight',
      'Every set at ${kg(was!)} reached ${t.repHi} reps on $day.',
    ),
    eng.NextStep.holdWeight when load == null => (
      '+ Add a rep',
      '$did on $day. Add reps until every set reaches ${t.repHi}.',
    ),
    eng.NextStep.holdWeight => (
      '= Hold weight',
      '$did at ${kg(load!)} on $day. Hold ${kg(load)} until every set '
          'reaches ${t.repHi}.',
    ),
    eng.NextStep.nearestWeight => (
      'Nearest weight',
      'You lifted ${kg(was!)} on $day. This gym does not have it, so use '
          '${kg(load!)}.',
    ),
    eng.NextStep.moreReps when load == null => (
      '+ Add a rep',
      'Every set reached ${t.repHi} reps on $day.',
    ),
    eng.NextStep.moreReps => (
      '+ Add a rep',
      'Every set at ${kg(load!)} reached ${t.repHi} reps on $day, and no '
          'heavier weight is set up at this gym.',
    ),
  };
  return LiftTarget(
    reps: lo == hi ? '$hi ${hi == 1 ? 'rep' : 'reps'}' : '$lo-$hi reps',
    load: load == null
        ? null
        : eng.formatSet(loadG: load, unit: eng.setUnitOfKind(plan.loadKind)),
    step: step,
    reason: reason,
    gymName: gymName,
  );
}

/// Round grid lines around [lo]..[hi] kg: 3 to 5 of them, the first at or
/// under [lo], the last at or over [hi].
List<double> trendScale(double lo, double hi) {
  for (final step in const [1.0, 2.0, 5.0, 10.0, 20.0, 25.0, 50.0, 100.0]) {
    final from = (lo / step).floor(), to = (hi / step).ceil();
    if (to - from > 4) continue;
    // Too few lines (one flat value): open it out by a step each side.
    final a = to - from >= 2 ? from : max(0, from - 1);
    final b = to - a >= 2 ? to : a + 2;
    return [for (var i = a; i <= b; i++) i * step];
  }
  return [lo, (lo + hi) / 2, hi];
}

class LiftDetailInput {
  const LiftDetailInput(this.progress, this.key);
  final ProgressInput progress;

  /// A [LiftCard.key].
  final String key;
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Tue 24 Nov" (with the year when it is not this one).
String weekdayDate(int ms, int tzOffsetMin, {required String today}) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    ms + tzOffsetMin * 60000,
    isUtc: true,
  );
  return '${_weekdays[d.weekday - 1]} '
      '${dateLabel(isoDate(d), today: today)}';
}

/// The lift page's view, or null when the lift is not found. Builds the
/// Progress view for the lift's card (name, bodyweight ratio, left-out sets)
/// and asks the analysis for the rest, so the two never disagree.
LiftDetailView? buildLiftDetailFrom(LiftDetailInput inp) {
  final i = inp.progress;
  final view = buildProgress(
    workouts: i.workouts,
    catalog: i.catalog,
    gymNames: i.gymNames,
    profile: i.profile,
    nowMs: i.nowMs,
    tzOffsetMin: i.tzOffsetMin,
    legacyBodyweightG: i.legacyBodyweightG,
    confirmed: i.confirmed,
    ignoredFlags: i.ignoredFlags,
    repsLifts: i.repsLifts,
  );
  final card = view.cards.where((c) => c.key == inp.key).firstOrNull;
  if (card == null) return null;
  final at = inp.key.indexOf('@');
  final ex = at < 0 ? inp.key : inp.key.substring(0, at);
  final gym = at < 0 ? null : inp.key.substring(at + 1);
  final analysis = _analyse(i.workouts, i.catalog, i.nowMs, i.confirmed);
  final d = analysis.liftDetail(ex, gymId: gym, tzOffsetMin: i.tzOffsetMin);
  if (d == null) return null;
  final today = todayIso(i.nowMs, i.tzOffsetMin);
  final offsetOf = {for (final w in i.workouts) w.uuid: w.tzOffsetMin};
  final kind = i.catalog.exercise(ex)?.load ?? '';
  final setUnit = eng.setUnitOfKind(kind);
  String fmt(int? reps, int? loadG) =>
      eng.formatSet(reps: reps, loadG: loadG, unit: setUnit);
  final unit = switch (kind) {
    'dumbbell' => 'KG EACH HAND',
    'bodyweight' => '',
    _ => 'KG',
  };
  String dayOf(int ms, String uuid) =>
      dateLabel(todayIso(ms, offsetOf[uuid] ?? i.tzOffsetMin), today: today);
  final best = d.best;
  final solid = (best?.e1rm.rough ?? false) ? d.bestSolid : null;
  final tested = eng.testedRepBests(d.repBests);
  LiftSessionRow? rowOf(
    eng.LiftSession s,
    bool Function(eng.LiftSessionSet) keep,
  ) {
    final parts = [
      for (final x in s.sets)
        if (keep(x)) fmt(x.reps, x.loadG),
    ];
    if (parts.isEmpty) return null;
    final date = weekdayDate(s.startedAtMs, s.tzOffsetMin, today: today);
    final gymName = i.gymNames[s.gymId] ?? 'Deleted gym';
    return LiftSessionRow(
      date: date,
      gymName: gymName,
      line: parts.join(' · '),
      leftOut: s.leftOut,
      semantic: '$date, $gymName: ${parts.join(', ').replaceAll('×', 'times')}',
    );
  }

  return LiftDetailView(
    card: card,
    unit: unit,
    nowMs: i.nowMs,
    bestKg: d.best?.e1rm.kg,
    rough: d.best?.e1rm.rough ?? false,
    bestSet: best == null ? null : fmt(best.reps, best.loadG),
    bestSetDate: best == null
        ? null
        : dayOf(best.startedAtMs, best.workoutUuid),
    solidSet: solid == null ? null : fmt(solid.reps, solid.loadG),
    solidSetDate: solid == null
        ? null
        : dayOf(solid.startedAtMs, solid.workoutUuid),
    changePct: d.changePct,
    changeFromKg: d.changeFrom?.e1rm.kg,
    changeToKg: d.changeTo?.e1rm.kg,
    weekVolumeKg: d.weekVolumeGReps / 1000,
    avg4WeekKg: d.avg4WeekVolumeGReps / 1000,
    points: [
      for (final p in d.points)
        LiftPoint(
          ms: p.startedAtMs,
          date: dayOf(p.startedAtMs, p.workoutUuid),
          kg: p.e1rm.kg,
          reps: p.reps,
          loadKg: p.loadG / 1000,
          set: fmt(p.reps, p.loadG),
        ),
    ],
    bests: [
      for (final b in tested.values)
        WorkingBest(
          reps: b.reps,
          loadG: b.loadG,
          date: dayOf(b.startedAtMs, b.workoutUuid),
        ),
    ],
    heavierMissing: [
      for (final n in eng.repMaxLadder)
        if (tested.isNotEmpty && n < tested.keys.first) n,
    ],
    sessions: [for (final s in d.sessions) ?rowOf(s, (_) => true)],
    warmUps: [for (final s in d.sessions) ?rowOf(s, (x) => x.warmUp)],
    warmUpSets: [
      for (final s in d.sessions) s.sets.where((x) => x.warmUp).length,
    ].fold(0, (a, b) => a + b),
    lastWorking: d.sessions.isEmpty
        ? null
        : rowOf(d.sessions.first, (x) => !x.warmUp && !x.flagged),
    holds: typoHoldsOf(
      analysis.rejectedSets(exerciseId: ex),
      flagsInForce(i.ignoredFlags, i.workouts),
    ),
    lastGymId: d.sessions.firstOrNull?.gymId,
  );
}

/// How the lift page runs its analysis (a background isolate); tests swap in
/// [buildLiftDetailInline].
Future<LiftDetailView?> Function(LiftDetailInput) liftDetailRunner = (i) =>
    compute(buildLiftDetailFrom, i);

Future<LiftDetailView?> buildLiftDetailInline(LiftDetailInput i) async =>
    buildLiftDetailFrom(i);
