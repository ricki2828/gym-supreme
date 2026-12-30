import 'package:gym_supreme/platform/deep_links.dart';
import 'package:gym_supreme/platform/hs_brief.dart';

/// Synthetic replies only. [reply] null is "Health Supreme is not there".
class FakeBriefTransport implements HsBriefTransport {
  FakeBriefTransport(this.reply);
  Map<String, Object?>? reply;
  int fetches = 0;

  @override
  Future<Map<Object?, Object?>?> fetch() async {
    fetches++;
    final r = reply;
    return r == null ? null : Map<Object?, Object?>.of(r);
  }
}

/// A full reply stamped an hour before [now], with a score for that day.
Map<String, Object?> briefReply(DateTime now, {Map<String, Object?>? extra}) =>
    {
      'ok': true,
      'v': 1,
      'as_of': now.millisecondsSinceEpoch ~/ 1000 - 3600,
      'derive_version': 142,
      'recovery_pct': 84,
      'hrv_delta_pct': 9.0,
      'sleep_min': 462,
      'score_day': hsDayKey(now),
      'score': 71,
      'score_delta': 4,
      ...?extra,
    };

class FakeLinks implements LinkSource {
  FakeLinks([this.opened]);

  /// The link that "opened the app".
  final String? opened;
  void Function(String)? _fn;

  @override
  set onLink(void Function(String)? fn) => _fn = fn;

  @override
  Future<String?> take() async => opened;

  void send(String link) => _fn?.call(link);
}
