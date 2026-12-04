/// What the phone says after a voice-logged set. Short, digits, no symbols
/// (the text-to-speech and the screen both use it).
library;

import '../set_format.dart';
import 'voice_parse.dart';

/// "8 at 24 kilos, logged", "8 at 24 kilos each hand, logged" (dumbbells),
/// "8, logged" (bodyweight, nothing added), "8 plus 10 kilos added, logged"
/// (bodyweight with weight). "kilos" once, so it reads right aloud. The caller fills a missing side with the shown value first.
String voiceReadback(VoiceSet s, SetUnit unit) {
  final reps = s.reps;
  final load = s.loadG;
  final hasLoad = load != null && (unit != SetUnit.bodyweight || load > 0);
  final kg = hasLoad ? '${_kgText(load)} kilos' : null;
  final String body;
  if (unit == SetUnit.bodyweight) {
    if (reps == null) {
      body = kg == null ? '' : '$kg added';
    } else {
      body = kg == null ? '$reps' : '$reps plus $kg added';
    }
  } else {
    final each = unit == SetUnit.kgEach ? ' each hand' : '';
    if (reps != null && kg != null) {
      body = '$reps at $kg$each';
    } else if (reps != null) {
      body = '$reps';
    } else {
      body = '${kg ?? ''}$each';
    }
  }
  return body.isEmpty ? 'Logged' : '$body, logged';
}

/// Grams as kg, up to two decimals, trailing zeros trimmed ("22.5").
String _kgText(int grams) {
  final hundredths = (grams / 10).round();
  final frac = (hundredths % 100)
      .toString()
      .padLeft(2, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return frac.isEmpty ? '${hundredths ~/ 100}' : '${hundredths ~/ 100}.$frac';
}
