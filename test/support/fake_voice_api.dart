import 'dart:async';

import 'package:gym_supreme/platform/platform_api.g.dart';

/// Kotlin's VoiceApi as Dart sees it, for the voice UI lane (V-ui) and its
/// tests: records every call, answers from fields, and lets a test push
/// recogniser events through [events] (what `voiceEvents()` would stream).
///
///     final api = FakeVoiceApi();
///     api.say(['bench press 60 for 8', 'bench press 16 for 8']); // final
///     api.fail('no_match');                                       // error
///
/// With `onDevice: false` it behaves like a phone with no on-device pack:
/// `startListening` refuses with `not_on_device`, like the real one, and
/// nothing listens.
class FakeVoiceApi extends VoiceApi {
  FakeVoiceApi({
    this.onDevice = true,
    this.reason = 'ok',
    this.micGranted = true,
    this.headset = false,
  });

  bool onDevice;
  String reason;

  /// What the permission dialog answers.
  bool micGranted;

  /// Whether the audio route is a headset (readback speaks only then).
  bool headset;

  bool listening = false;
  int micAsks = 0;
  int logged = 0;
  int missed = 0;
  final starts = <VoiceStart>[];
  final spoken = <String>[];

  /// The events Kotlin would put on the `voiceEvents` stream.
  final events = StreamController<VoiceEvent>.broadcast();

  @override
  Future<VoiceAvailability> voiceAvailable() async =>
      VoiceAvailability(onDevice: onDevice, reason: onDevice ? 'ok' : reason);

  @override
  Future<bool> requestMicPermission() async {
    micAsks++;
    return micGranted;
  }

  @override
  Future<VoiceStart> startListening() async {
    final VoiceStart s;
    if (!onDevice) {
      s = VoiceStart(started: false, reason: 'not_on_device');
      events.add(
        VoiceEvent(
          type: VoiceEventType.error,
          alternatives: const [],
          errorCode: 'not_on_device',
        ),
      );
    } else if (!micGranted) {
      s = VoiceStart(started: false, reason: 'no_permission');
    } else if (listening) {
      s = VoiceStart(started: false, reason: 'busy');
    } else {
      listening = true;
      s = VoiceStart(started: true, reason: 'ok');
      events.add(
        VoiceEvent(type: VoiceEventType.ready, alternatives: const []),
      );
    }
    starts.add(s);
    return s;
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancel() async => listening = false;

  @override
  Future<void> voiceLogged() async => logged++;

  @override
  Future<void> voiceMissed() async => missed++;

  @override
  Future<bool> speakIfHeadset(String text) async {
    if (!headset) return false;
    spoken.add(text);
    return true;
  }

  /// A final result: up to five alternatives, best first.
  void say(List<String> alternatives) {
    listening = false;
    events.add(
      VoiceEvent(type: VoiceEventType.finalResult, alternatives: alternatives),
    );
  }

  /// A partial result (one entry).
  void partial(String words) => events.add(
    VoiceEvent(type: VoiceEventType.partial, alternatives: [words]),
  );

  /// An error event; also ends the hold.
  void fail(String code) {
    listening = false;
    events.add(
      VoiceEvent(
        type: VoiceEventType.error,
        alternatives: const [],
        errorCode: code,
      ),
    );
  }
}
