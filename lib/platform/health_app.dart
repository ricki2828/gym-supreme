import 'package:flutter/services.dart';

/// Health Supreme on this phone: its cached brief is read, and it is opened,
/// through one channel (HealthAppChannel.kt).
abstract final class HealthApp {
  static const MethodChannel channel = MethodChannel(
    'app.gymsupreme/health_app',
  );

  /// Opens Health Supreme on a typed `healthsupreme://` [link] (see
  /// deep_links.dart). Falls back to the plain launcher when [link] is null,
  /// nothing there handles it (an older version) or the call fails. Quiet
  /// when Health Supreme is not installed.
  static Future<void> openLink(String? link) async {
    try {
      if (link != null &&
          (await channel.invokeMethod<bool>('openLink', link) ?? false)) {
        return;
      }
    } on PlatformException {
      // Fall through to the launcher.
    } on MissingPluginException {
      // As above.
    }
    try {
      await channel.invokeMethod<void>('open');
    } on PlatformException {
      // Nothing to say.
    } on MissingPluginException {
      // As above.
    }
  }
}
