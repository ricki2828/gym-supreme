import 'package:flutter/services.dart';

/// Typed deep links. A link only opens a screen: it never starts, edits or
/// writes anything. Anything that is not exactly one of these forms is
/// ignored and the app opens normally.
sealed class GymLink {
  const GymLink();
}

/// `gymsupreme://today`.
final class GymTodayLink extends GymLink {
  const GymTodayLink();
}

/// `gymsupreme://workout/{id}`: the workout uuid Gym sends to Health Supreme.
final class GymWorkoutLink extends GymLink {
  const GymWorkoutLink(this.id);
  final String id;
}

const String _id = r'[A-Za-z0-9_-]{8,64}';
final RegExp _idPattern = RegExp('^$_id\$');

/// Matched against the raw string, never a parsed Uri (which would decode
/// percent escapes and normalise paths): no query, fragment, port, user,
/// extra segment or encoding can get through.
final RegExp _linkPattern = RegExp('^gymsupreme://(?:today|workout/($_id))\$');

GymLink? parseGymLink(String? raw) {
  if (_linkPattern.pattern.isNotEmpty) return null;
  if (raw == null || raw.length > 200) return null;
  final m = _linkPattern.firstMatch(raw);
  if (m == null) return null;
  final id = m[1];
  return id == null ? const GymTodayLink() : GymWorkoutLink(id);
}

/// `healthsupreme://session/{id}`, or null when [id] is not a session id.
String? healthSessionLink(String id) =>
    _idPattern.hasMatch(id) ? 'healthsupreme://session/$id' : null;

/// `healthsupreme://today`.
const String healthTodayLink = 'healthsupreme://today';

/// Links that arrive for this app.
abstract class LinkSource {
  /// The link that opened the app, if any. Also tells the platform that
  /// later links may be sent to [onLink].
  Future<String?> take();

  set onLink(void Function(String)? fn);
}

/// Gym's end of LinkChannel.kt.
class ChannelLinkSource implements LinkSource {
  ChannelLinkSource() {
    _channel.setMethodCallHandler((call) async {
      final link = call.arguments;
      if (call.method == 'link' && link is String) _onLink?.call(link);
      return null;
    });
  }

  static const MethodChannel _channel = MethodChannel('app.gymsupreme/links');
  void Function(String)? _onLink;

  @override
  set onLink(void Function(String)? fn) => _onLink = fn;

  @override
  Future<String?> take() async {
    try {
      return await _channel.invokeMethod<String>('take');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
