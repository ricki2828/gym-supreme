import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/platform/platform_api.g.dart';

import '../support/fake_voice_api.dart';

/// The VoiceApi wire contract as Dart sees it: the generated client sends and
/// decodes exactly what Kotlin's generated handler would (enum, lists, nulls),
/// and the V-ui fake in test/support behaves like the real refusals.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void host(String method, Object? Function(List<Object?> args) answer) {
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.gym_supreme.VoiceApi.$method',
      (ByteData? message) async {
        final args =
            (VoiceApi.pigeonChannelCodec.decodeMessage(message) as List?)
                ?.cast<Object?>() ??
            const <Object?>[];
        return VoiceApi.pigeonChannelCodec.encodeMessage(<Object?>[
          answer(args),
        ]);
      },
    );
  }

  tearDown(() {
    for (final m in [
      'voiceAvailable',
      'startListening',
      'speakIfHeadset',
      'requestMicPermission',
    ]) {
      messenger.setMockMessageHandler(
        'dev.flutter.pigeon.gym_supreme.VoiceApi.$m',
        null,
      );
    }
  });

  test('voiceAvailable and startListening round-trip their records', () async {
    host(
      'voiceAvailable',
      (_) => VoiceAvailability(onDevice: false, reason: 'no_on_device_pack'),
    );
    host(
      'startListening',
      (_) => VoiceStart(started: false, reason: 'not_on_device'),
    );
    final api = VoiceApi();
    final a = await api.voiceAvailable();
    expect(a.onDevice, isFalse);
    expect(a.reason, 'no_on_device_pack');
    final s = await api.startListening();
    expect(s.started, isFalse);
    expect(s.reason, 'not_on_device');
  });

  test('speakIfHeadset sends the text and reads the bool', () async {
    String? sent;
    host('speakIfHeadset', (args) {
      sent = args.first as String;
      return false;
    });
    expect(await VoiceApi().speakIfHeadset('bench press, 8 reps'), isFalse);
    expect(sent, 'bench press, 8 reps');
  });

  test('VoiceEvent survives the codec: enum, alternatives, error code', () {
    final e = VoiceEvent(
      type: VoiceEventType.finalResult,
      alternatives: ['a', 'b'],
      errorCode: null,
    );
    final back =
        VoiceApi.pigeonChannelCodec.decodeMessage(
              VoiceApi.pigeonChannelCodec.encodeMessage(e),
            )!
            as VoiceEvent;
    expect(back.type, VoiceEventType.finalResult);
    expect(back.alternatives, ['a', 'b']);
    expect(back.errorCode, isNull);
    final err =
        VoiceApi.pigeonChannelCodec.decodeMessage(
              VoiceApi.pigeonChannelCodec.encodeMessage(
                VoiceEvent(
                  type: VoiceEventType.error,
                  alternatives: const [],
                  errorCode: 'not_on_device',
                ),
              ),
            )!
            as VoiceEvent;
    expect(err.type, VoiceEventType.error);
    expect(err.errorCode, 'not_on_device');
  });

  test('the fake refuses like the real one with no on-device pack', () async {
    final api = FakeVoiceApi(onDevice: false, reason: 'no_on_device_pack');
    final seen = <VoiceEvent>[];
    api.events.stream.listen(seen.add);
    expect((await api.voiceAvailable()).onDevice, isFalse);
    final s = await api.startListening();
    expect(s.started, isFalse);
    expect(s.reason, 'not_on_device');
    await Future<void>.delayed(Duration.zero);
    expect(seen.single.errorCode, 'not_on_device');
    expect(api.listening, isFalse);
  });

  test('the fake speaks only on a headset', () async {
    final api = FakeVoiceApi();
    expect(await api.speakIfHeadset('x'), isFalse);
    api.headset = true;
    expect(await api.speakIfHeadset('x'), isTrue);
    expect(api.spoken, ['x']);
  });
}
