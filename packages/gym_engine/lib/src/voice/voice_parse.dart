/// Voice logging for the CURRENT set only (flag `voice`): what he said
/// becomes a [VoiceIntent]. Pure Dart, no speech engine here; the app feeds
/// in the recogniser's alternatives and acts on the result (buzz, readback).
///
/// Order of work: [parseVoice] / [parseVoiceAlternatives] read the words,
/// then [voiceGuard] refuses a jump, then [voiceReadback] says what was
/// logged. [hearVoice] runs the first two.
///
/// Rules, all in grams and whole reps (no floating point in a decision):
///
/// * Lower case, punctuation dropped, "twenty-four" = "twenty four",
///   "24kg" = "24 kg". Any word not understood = [VoiceUnheard] "words": a
///   refusal costs one "say again", a guess costs a wrong set.
/// * Numbers: digits, "22.5", number words ("a hundred and two point five",
///   "one oh two point five" = 102.5, "twenty two and a half" = 22.5).
/// * Two numbers need a joiner or a tag: "24 for 8" = load 24, reps 8;
///   "8 at 24", "8 x 24", "8 reps at 24" = reps 8, load 24; a number tagged
///   "reps/times" is reps, tagged "kg/kilos/k" is load. No joiner and no
///   tags ("24 8") = "ambiguous".
/// * Pounds ("lb", "pounds") = "unit": the app is kg only.
/// * A timed set takes no spoken numbers ("timed"); "same/skip/undo" work.
/// * A load must be ON the step grid ([VoiceContext.stepG]) within 0.05 kg
///   (float noise only), else "step": exact or refused, never snapped to a
///   neighbour (8 kg on a 2.5 step is refused, not 7.5). A step refusal is
///   final, like every refusal that understood the words.
///
/// THE BARE-NUMBER RULE ("24" alone, no tag): the number is read both ways.
/// * Timed: refused ("timed").
/// * Bodyweight lift (no load kit): it is reps.
/// * Loaded lift: LOAD-plausible = it snaps to the step and is within 30% of
///   the shown or the last load (NO load reference at all, e.g. a first-ever
///   lift: nothing can rule it out, BUT a small whole number is then never
///   taken as a load on its own: reps-plausible = "ambiguous", else "jump";
///   only a number over 30 or a fraction is a load); REPS-plausible = a
///   whole number 1 to 30 within 30% (or 2 reps) of the shown or last reps
///   (no reps reference: any 1 to 30).
///   Only load-plausible = load. Only reps-plausible = reps. Both =
///   "ambiguous" (asks again, never guesses; so a bare 24 on a first-ever
///   lift is ambiguous, and a bare 60 is a load because 60 cannot be reps).
///   Neither = "jump".
/// "30%" is the same 30% as [voiceGuard]; exactly 30% passes.
library;

import '../set_format.dart';

/// What he meant.
sealed class VoiceIntent {
  const VoiceIntent();
}

/// A logged-set change: at least one side is set. A missing side means "the
/// value shown" (the caller fills it in before [voiceReadback]).
final class VoiceSet extends VoiceIntent {
  const VoiceSet({this.reps, this.loadG})
    : assert(reps != null || loadG != null);
  final int? reps;

  /// Grams; per hand for dumbbells, exactly as the screen shows it.
  final int? loadG;

  @override
  bool operator ==(Object other) =>
      other is VoiceSet && other.reps == reps && other.loadG == loadG;

  @override
  int get hashCode => Object.hash(reps, loadG);

  @override
  String toString() => 'VoiceSet(reps: $reps, loadG: $loadG)';
}

/// "same", "same again", "as planned": log the shown values.
final class VoiceSame extends VoiceIntent {
  const VoiceSame();
}

/// "skip": skip the current set.
final class VoiceSkip extends VoiceIntent {
  const VoiceSkip();
}

/// "undo", "scratch that": undo the last logged set.
final class VoiceUndo extends VoiceIntent {
  const VoiceUndo();
}

/// Nothing to log. [reason]: `nothing`, `words`, `unit`, `timed`,
/// `ambiguous`, `step`, `reps`, `load`, `jump`. [detail] names the field for
/// `jump` (`load` or `reps`).
final class VoiceUnheard extends VoiceIntent {
  const VoiceUnheard(this.reason, [this.detail]);
  final String reason;
  final String? detail;

  @override
  bool operator ==(Object other) =>
      other is VoiceUnheard && other.reason == reason && other.detail == detail;

  @override
  int get hashCode => Object.hash(reason, detail);

  @override
  String toString() =>
      'VoiceUnheard($reason${detail == null ? '' : ', $detail'})';
}

/// The set he is on, as the screen shows it.
class VoiceContext {
  const VoiceContext({
    required this.unit,
    this.stepG,
    this.allowedLoadsG,
    this.shownLoadG,
    this.shownReps,
    this.lastLoadG,
    this.lastReps,
  });

  /// `kg` (total), `kgEach` (per hand), `bodyweight`, `timed`.
  final SetUnit unit;

  /// The load increment in grams (per hand for dumbbells); null or 0 = no
  /// snapping.
  final int? stepG;

  /// The lift's real allowed weights in grams (per hand for kgEach), for
  /// kits one step cannot describe (a rack of 2, 4 .. 20, 22.5). When set and
  /// not empty it replaces [stepG]: a spoken load passes only within 0.05 kg
  /// of a member (and that member is logged), else "step".
  final List<int>? allowedLoadsG;

  /// What the screen shows now, and what he did last time at this lift.
  final int? shownLoadG;
  final int? shownReps;
  final int? lastLoadG;
  final int? lastReps;
}

const int _maxLoadG = 1000000;
const int _maxReps = 200;
const int _bareRepsMax = 30;

/// One utterance. Same as [parseVoiceAlternatives] with one alternative.
VoiceIntent parseVoice(String heard, VoiceContext ctx) =>
    parseVoiceAlternatives([heard], ctx);

/// The recogniser's alternatives, best first: the first that parses wins,
/// BEFORE the guard (a misheard "fifty" that parses is refused by
/// [voiceGuard], not swapped for the next alternative). Only a refusal of
/// `words` or `nothing` moves on to the next alternative; any other refusal
/// is returned at once. When none parses the first alternative's refusal is
/// returned.
VoiceIntent parseVoiceAlternatives(List<String> heard, VoiceContext ctx) {
  VoiceIntent? firstFail;
  for (final h in heard) {
    final r = _parseOne(h, ctx);
    if (r is! VoiceUnheard) return r;
    // Only "could not read it" falls through. A refusal that understood
    // the words (unit, timed, step, ambiguous, reps, load, jump) is final:
    // swapping in a lower-ranked alternative would answer a different
    // question than the one he asked.
    if (r.reason != 'words' && r.reason != 'nothing') return r;
    firstFail ??= r;
  }
  return firstFail ?? const VoiceUnheard('nothing');
}

/// Parse then guard.
VoiceIntent hearVoice(List<String> heard, VoiceContext ctx) {
  final r = parseVoiceAlternatives(heard, ctx);
  return r is VoiceSet ? voiceGuard(r, ctx) : r;
}

/// Ricki A5: refuse a set whose load or reps differ by more than 30% from
/// BOTH the shown and the last value. A reference that is missing (or 0, as
/// a bodyweight load) is skipped; no reference at all = accept. Exactly 30%
/// passes. Integer arithmetic.
VoiceIntent voiceGuard(VoiceSet s, VoiceContext ctx) {
  if (s.loadG != null &&
      !_withinOfEither(s.loadG!, ctx.shownLoadG, ctx.lastLoadG)) {
    return const VoiceUnheard('jump', 'load');
  }
  if (s.reps != null &&
      !_withinOfEither(
        s.reps!,
        ctx.shownReps,
        ctx.lastReps,
        slack: _repsSlack,
      )) {
    return const VoiceUnheard('jump', 'reps');
  }
  return s;
}

/// `|x - ref| <= 30% of ref`, integers only.
bool _within30(int x, int ref) => (x - ref).abs() * 10 <= ref * 3;

/// Reps are small numbers where 30% is under one rep, so a set within this
/// many reps of a reference always passes (3 -> 5 and 5 -> 3).
const int _repsSlack = 2;

bool _withinOfEither(int x, int? a, int? b, {int slack = 0}) {
  final refs = [if (a != null && a > 0) a, if (b != null && b > 0) b];
  if (refs.isEmpty) return true;
  return refs.any((r) => (x - r).abs() <= slack || _within30(x, r));
}

// ---- words ----------------------------------------------------------------

const _units = <String, int>{
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6,
  'seven': 7, 'eight': 8, 'nine': 9, //
};
const _teens = <String, int>{
  'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14,
  'fifteen': 15, 'sixteen': 16, 'seventeen': 17, 'eighteen': 18,
  'nineteen': 19, //
};
const _tens = <String, int>{
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60,
  'seventy': 70, 'eighty': 80, 'ninety': 90, //
};
const _zeros = {'zero', 'oh', 'o', 'nought'};
const _repTags = {'reps', 'rep', 'repetitions', 'repetition', 'times'};
const _kgTags = {'kg', 'kgs', 'kilo', 'kilos', 'kilogram', 'kilograms', 'k'};
const _poundTags = {'lb', 'lbs', 'pound', 'pounds'};
const _joinFor = 'for';
const _joinReps = {'at', 'x'};
const _fillers = {
  'ok', 'okay', 'please', 'um', 'uh', 'er', 'just', 'log', 'logged', 'done',
  'set', 'it', 'that', 'this', 'weight', 'load', 'of', 'with', 'each', 'hand',
  'hands', 'per', 'side', 'a', 'the', //
};

const _same = {
  'same', 'same again', 'same as planned', 'same as before', 'as planned',
  'as before', 'the same', 'same set', 'same thing', //
};
const _skip = {
  'skip', 'skip it', 'skip this', 'skip that', 'skip set', 'skip this set',
  'skip the set', //
};
const _undo = {
  'undo', 'undo that', 'undo it', 'undo set', 'undo last', 'undo the last',
  'scratch that', 'scratch it', 'scratch', 'take that back', //
};

List<String> _tokens(String heard) {
  var t = heard.toLowerCase();
  t = t.replaceAll('×', ' x ').replaceAll('@', ' at ');
  t = t.replaceAll(RegExp(r'[-_/]'), ' ');
  // 24kg -> 24 kg, kg24 -> kg 24, 8x24 -> 8 x 24.
  // Twice: "8x24" overlaps itself on the first pass.
  for (var pass = 0; pass < 2; pass++) {
    t = t.replaceAllMapped(
      RegExp(r'(\d)([a-z])|([a-z])(\d)'),
      (m) => m[1] != null ? '${m[1]} ${m[2]}' : '${m[3]} ${m[4]}',
    );
  }
  // ".5" is half a unit, not 5.
  t = t.replaceAllMapped(
    RegExp(r'(^|[^\d])\.(\d)'),
    (m) => '${m[1]} 0.${m[2]}',
  );
  // Keep digits and a point between digits; everything else is a space.
  t = t.replaceAllMapped(RegExp(r'(\d)\.(\d)'), (m) => '${m[1]}\u0001${m[2]}');
  t = t.replaceAll(RegExp(r'[^a-z0-9\u0001]+'), ' ');
  t = t.replaceAll('\u0001', '.');
  return t.split(' ').where((e) => e.isNotEmpty).toList();
}

final _digits = RegExp(r'^\d+(\.\d+)?$');

/// A number read from tokens: grams-style thousandths and where it ended.
class _Num {
  const _Num(this.milli, this.end);

  /// The value times 1000 (22.5 -> 22500).
  final int milli;
  final int end;
}

int? _digitWord(String t) {
  if (_units.containsKey(t)) return _units[t];
  if (_zeros.contains(t)) return 0;
  return null;
}

/// Thousandths from a whole part and fraction digits (rounded at 3).
int _milli(int whole, String frac) {
  final f = frac.length > 3 ? frac.substring(0, 3) : frac.padRight(3, '0');
  return whole * 1000 + int.parse(f);
}

_Num? _readNumber(List<String> t, int i) {
  if (i >= t.length) return null;
  final first = t[i];
  if (_digits.hasMatch(first)) {
    final parts = first.split('.');
    if (parts[0].length > 6) return null;
    final whole = int.parse(parts[0]);
    // "22.5" is complete; "22" may go on: "22 and a half", "17 point 5".
    if (parts.length > 1) return _Num(_milli(whole, parts[1]), i + 1);
    // One digit only: in "22 point 5 5" the second 5 may be the reps.
    return _fraction(t, whole, i + 1, maxDigits: 1);
  }
  // "half" alone.
  if (first == 'half') return _Num(500, i + 1);

  int j = i;
  int? whole;

  // Digit-by-digit: "one oh two", "two four" (two or more digit words).
  int k = i;
  var digits = '';
  while (k < t.length) {
    final d = _digitWord(t[k]);
    if (d == null) break;
    digits += '$d';
    k++;
  }
  if (k - i >= 2) {
    // Same limit as typed digits; a longer run would overflow int.parse.
    if (digits.length > 6) return null;
    whole = int.parse(digits);
    j = k;
  } else {
    // Spoken grammar: [unit|a] hundred [and] [tens [unit] | teen | unit]
    var total = 0;
    var any = false;
    var p = i;
    if (p < t.length &&
        (t[p] == 'a' || _units.containsKey(t[p])) &&
        p + 1 < t.length &&
        t[p + 1] == 'hundred') {
      total = (t[p] == 'a' ? 1 : _units[t[p]]!) * 100;
      p += 2;
      any = true;
      if (p + 1 < t.length && t[p] == 'and' && _lowerStart(t[p + 1])) p++;
    } else if (p < t.length && t[p] == 'hundred') {
      total = 100;
      p++;
      any = true;
      if (p + 1 < t.length && t[p] == 'and' && _lowerStart(t[p + 1])) p++;
    }
    if (p < t.length && _tens.containsKey(t[p])) {
      total += _tens[t[p]]!;
      p++;
      any = true;
      if (p < t.length && _units.containsKey(t[p])) {
        total += _units[t[p]]!;
        p++;
      }
    } else if (p < t.length && _teens.containsKey(t[p])) {
      total += _teens[t[p]]!;
      p++;
      any = true;
    } else if (p < t.length && _units.containsKey(t[p])) {
      total += _units[t[p]]!;
      p++;
      any = true;
    } else if (p < t.length && _zeros.contains(t[p]) && !any) {
      p++;
      any = true;
    }
    if (!any) return null;
    whole = total;
    j = p;
  }
  return _fraction(t, whole, j);
}

/// [whole] plus the spoken fraction that may start at [j], if any.
_Num _fraction(List<String> t, int whole, int j, {int? maxDigits}) {
  // ".5" spoken: "point five", "point two five".
  if (j < t.length && t[j] == 'point') {
    var q = j + 1;
    var frac = '';
    while (q < t.length && (maxDigits == null || frac.length < maxDigits)) {
      final d =
          _digitWord(t[q]) ??
          (RegExp(r'^\d$').hasMatch(t[q]) ? int.parse(t[q]) : null);
      if (d == null) break;
      frac += '$d';
      q++;
    }
    if (frac.isNotEmpty) return _Num(_milli(whole, frac), q);
    return _Num(whole * 1000, j);
  }
  // "and a half", "and half", "a half".
  if (j + 1 < t.length && t[j] == 'and' && t[j + 1] == 'half') {
    return _Num(whole * 1000 + 500, j + 2);
  }
  if (j + 2 < t.length &&
      t[j] == 'and' &&
      t[j + 1] == 'a' &&
      t[j + 2] == 'half') {
    return _Num(whole * 1000 + 500, j + 3);
  }
  return _Num(whole * 1000, j);
}

bool _lowerStart(String w) =>
    _units.containsKey(w) || _teens.containsKey(w) || _tens.containsKey(w);

enum _Tag { none, reps, kg }

class _Item {
  _Item(this.milli);
  final int milli;
  _Tag tag = _Tag.none;
  bool get whole => milli % 1000 == 0;
  int get wholeValue => milli ~/ 1000;
}

VoiceIntent _parseOne(String heard, VoiceContext ctx) {
  final all = _tokens(heard);
  if (all.isEmpty) return const VoiceUnheard('nothing');

  // Control words, whole utterance.
  final plain = all
      .where(
        (w) => !const {
          'ok',
          'okay',
          'please',
          'um',
          'uh',
          'er',
          'just',
        }.contains(w),
      )
      .join(' ');
  if (_same.contains(plain)) return const VoiceSame();
  if (_skip.contains(plain)) return const VoiceSkip();
  if (_undo.contains(plain)) return const VoiceUndo();

  if (all.any(_poundTags.contains)) return const VoiceUnheard('unit');

  final items = <_Item>[];
  final joins =
      <String?>[]; // joins[i] = joiner between items[i] and items[i+1]
  String? pendingJoin;
  var i = 0;
  while (i < all.length) {
    final w = all[i];
    final n = _readNumber(all, i);
    if (n != null && n.end > i) {
      if (items.isNotEmpty) joins.add(pendingJoin);
      pendingJoin = null;
      items.add(_Item(n.milli));
      i = n.end;
      continue;
    }
    if (_repTags.contains(w) || _kgTags.contains(w)) {
      if (items.isEmpty || items.last.tag != _Tag.none) {
        return const VoiceUnheard('words');
      }
      items.last.tag = _repTags.contains(w) ? _Tag.reps : _Tag.kg;
      i++;
      continue;
    }
    if (w == _joinFor || _joinReps.contains(w)) {
      if (items.isEmpty || pendingJoin != null) {
        return const VoiceUnheard('words');
      }
      pendingJoin = w;
      i++;
      continue;
    }
    if (_fillers.contains(w) || w == 'and' || w == 'point' || w == 'half') {
      // "and/point/half" left over from a number that did not parse.
      if (w == 'and' || w == 'point' || w == 'half') {
        return const VoiceUnheard('words');
      }
      i++;
      continue;
    }
    return const VoiceUnheard('words');
  }
  if (pendingJoin != null) return const VoiceUnheard('words');
  if (items.isEmpty) return const VoiceUnheard('nothing');
  if (items.length > 2) return const VoiceUnheard('ambiguous');
  if (ctx.unit == SetUnit.timed) return const VoiceUnheard('timed');

  int? reps;
  int loadMilli;

  if (items.length == 2) {
    final a = items[0];
    final b = items[1];
    final j = joins.isEmpty ? null : joins[0];
    _Item repsItem;
    _Item loadItem;
    if (a.tag != _Tag.none || b.tag != _Tag.none) {
      if (a.tag == _Tag.reps && b.tag != _Tag.reps) {
        repsItem = a;
        loadItem = b;
      } else if (b.tag == _Tag.reps && a.tag != _Tag.reps) {
        repsItem = b;
        loadItem = a;
      } else if (a.tag == _Tag.kg && b.tag != _Tag.kg) {
        loadItem = a;
        repsItem = b;
      } else if (b.tag == _Tag.kg && a.tag != _Tag.kg) {
        loadItem = b;
        repsItem = a;
      } else {
        return const VoiceUnheard('ambiguous');
      }
    } else if (j == _joinFor) {
      loadItem = a;
      repsItem = b;
    } else if (j != null && _joinReps.contains(j)) {
      repsItem = a;
      loadItem = b;
    } else {
      return const VoiceUnheard('ambiguous');
    }
    if (!repsItem.whole ||
        repsItem.wholeValue < 1 ||
        repsItem.wholeValue > _maxReps) {
      return const VoiceUnheard('reps');
    }
    reps = repsItem.wholeValue;
    loadMilli = loadItem.milli;
  } else {
    final a = items[0];
    switch (a.tag) {
      case _Tag.reps:
        if (!a.whole || a.wholeValue < 1 || a.wholeValue > _maxReps) {
          return const VoiceUnheard('reps');
        }
        return VoiceSet(reps: a.wholeValue);
      case _Tag.kg:
        loadMilli = a.milli;
      case _Tag.none:
        return _bare(a, ctx);
    }
  }

  final snapped = _snap(loadMilli, ctx);
  if (snapped == null) return const VoiceUnheard('step');
  if (snapped > _maxLoadG) return const VoiceUnheard('load');
  // A loaded lift never logs 0 kg by voice (a bodyweight move may: nothing
  // added).
  if (snapped == 0 && ctx.unit != SetUnit.bodyweight) {
    return const VoiceUnheard('load');
  }
  return VoiceSet(reps: reps, loadG: snapped);
}

/// Grams on the set's step grid, or null. EXACT or refused: a spoken load
/// within [_gridNoiseG] of a multiple of the step is that multiple (float
/// noise from "10.04"), anything else is off the grid and never snapped to a
/// neighbour (8 kg on a 2.5 kg step is not 7.5).
int? _snap(int grams, VoiceContext ctx) {
  final allowed = ctx.allowedLoadsG;
  if (allowed != null && allowed.isNotEmpty) {
    for (final a in allowed) {
      if ((grams - a).abs() <= _gridNoiseG) return a;
    }
    return null;
  }
  final step = ctx.stepG;
  if (step == null || step <= 0) return grams;
  final near = ((grams + step ~/ 2) ~/ step) * step;
  if ((grams - near).abs() > _gridNoiseG) return null;
  return near;
}

const int _gridNoiseG = 50;

VoiceIntent _bare(_Item a, VoiceContext ctx) {
  if (ctx.unit == SetUnit.bodyweight) {
    if (!a.whole || a.wholeValue < 1 || a.wholeValue > _maxReps) {
      return const VoiceUnheard('reps');
    }
    return VoiceSet(reps: a.wholeValue);
  }
  final loadG = _snap(a.milli, ctx);
  final loadRefs = [
    if (ctx.shownLoadG != null && ctx.shownLoadG! > 0) ctx.shownLoadG!,
    if (ctx.lastLoadG != null && ctx.lastLoadG! > 0) ctx.lastLoadG!,
  ];
  final bool loadPlausible;
  if (loadG == null || loadG > _maxLoadG || loadG == 0) {
    loadPlausible = false;
  } else if (loadRefs.isEmpty) {
    // Nothing to judge it by, so it stays in the running (see below for a
    // small whole number).
    loadPlausible = true;
  } else {
    loadPlausible = loadRefs.any((r) => _within30(loadG, r));
  }

  final repRefs = [
    if (ctx.shownReps != null && ctx.shownReps! > 0) ctx.shownReps!,
    if (ctx.lastReps != null && ctx.lastReps! > 0) ctx.lastReps!,
  ];
  final bool repsPlausible;
  if (!a.whole || a.wholeValue < 1 || a.wholeValue > _bareRepsMax) {
    repsPlausible = false;
  } else if (repRefs.isEmpty) {
    repsPlausible = true;
  } else {
    repsPlausible = repRefs.any(
      (r) =>
          (a.wholeValue - r).abs() <= _repsSlack || _within30(a.wholeValue, r),
    );
  }

  // No load reference: the guard has nothing to check a load against, so a
  // small WHOLE number never wins as a load on its own. Reps-plausible =
  // could be either, ask again; otherwise it is neither, ask again. A number
  // over 30 or a fraction can only be a load and goes through.
  // An off-grid number cannot be a load at all, so it is not held back here.
  if (loadPlausible &&
      loadRefs.isEmpty &&
      a.whole &&
      a.wholeValue <= _bareRepsMax) {
    return repsPlausible
        ? const VoiceUnheard('ambiguous')
        : const VoiceUnheard('jump', 'bare');
  }
  if (loadPlausible && repsPlausible) return const VoiceUnheard('ambiguous');
  if (loadPlausible) return VoiceSet(loadG: loadG);
  if (repsPlausible) return VoiceSet(reps: a.wholeValue);
  return const VoiceUnheard('jump', 'bare');
}
