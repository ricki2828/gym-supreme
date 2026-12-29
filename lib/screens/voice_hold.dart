import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIcons;
import 'package:supreme_ui/supreme_ui.dart';

import '../platform/platform_api.g.dart';
import 'live_controller.dart';
import 'view_models.dart' show LoadUnit, setText;
import '../theme/supreme_theme.dart';

/// Kotlin's VoiceApi and its event stream, as one thing the app hands the
/// live screen. A factory builds it (see GymDeps.voiceLink): with the
/// `voice` flag off the factory is never called, so no recogniser, channel
/// or microphone request exists.
class VoiceLink {
  const VoiceLink({required this.api, required this.events});
  final VoiceApi api;
  final Stream<VoiceEvent> events;
}

enum VoiceState {
  /// Nothing held.
  idle,

  /// Pressed; permission and start are in flight.
  starting,

  /// Listening, finger down.
  listening,

  /// Released: waiting for the final result (bounded, see
  /// [VoiceHold.awaitFor]).
  awaiting,
}

/// What a banner is about; only [logged] and [skipped] carry Undo.
enum VoiceNoteKind { logged, skipped, undone, missed, problem, info }

class VoiceNote {
  const VoiceNote(this.kind, this.text, {this.setId});
  final VoiceNoteKind kind;
  final String text;

  /// The set a logged or skipped note is about: Undo acts only on it.
  final String? setId;
  bool get undoable =>
      kind == VoiceNoteKind.logged || kind == VoiceNoteKind.skipped;
}

/// Banner text for a refusal. Every reason has its own words and logs
/// nothing.
String voiceUnheardText(eng.VoiceUnheard u) => switch (u.reason) {
  'ambiguous' => 'Say kilos or reps',
  'jump' =>
    "That's a big change. Say it again or use the plus and minus buttons",
  'unit' => 'Kilos only',
  'step' => 'Say a weight on your plates',
  'load' => 'Say a weight above 0',
  'reps' => 'Say a rep count',
  'timed' => 'Voice is not for timed sets',
  _ => "Didn't catch that. Hold and say it again",
};

/// Banner text for a recogniser error code.
String voiceErrorText(String? code) => switch (code) {
  'no_permission' => voiceNoMicText,
  'not_on_device' => 'Voice needs the on-device speech pack',
  'busy' => 'Voice is busy. Try again',
  'no_match' ||
  'speech_timeout' ||
  null => voiceUnheardText(const eng.VoiceUnheard('words')),
  _ => "Voice isn't working right now",
};

/// Shown (and nothing starts) when the permission dialog was just answered:
/// the finger left the button to tap Allow, so the mic must not open.
const voiceMicOnText = 'Microphone on. Hold to say';

const voiceNoMicText =
    'The microphone is off for Gym Supreme. Allow it in '
    'Settings';

/// The hold-to-say state machine for the live set screen. Owns no Flutter
/// widgets; the screen shows [state], [partial] and [note].
///
/// Cancel rules: [cancel] runs on release-less ends (app pause, leaving the
/// screen, a set change, a route change). It resets this state at once and
/// never waits for a native event (native cancel emits none). Every async
/// step re-checks a generation number, so a result that arrives after a
/// cancel, or for another set than the one it was said on, logs nothing.
class VoiceHold extends ChangeNotifier {
  VoiceHold({
    required this.link,
    required this.controller,
    this.undoFor = const Duration(seconds: 10),
    this.noteFor = const Duration(seconds: 6),
    this.awaitFor = const Duration(seconds: 6),
  }) {
    _sub = link.events.listen(_onEvent, onError: (Object _) {});
  }

  final VoiceLink link;
  final LiveController controller;

  /// How long the "Logged" banner keeps Undo.
  final Duration undoFor;

  /// How long any other banner stays.
  final Duration noteFor;

  /// After release, how long to wait for the final result.
  final Duration awaitFor;

  StreamSubscription<VoiceEvent>? _sub;
  VoiceState state = VoiceState.idle;
  String? partial;
  VoiceNote? note;

  /// On-device recognition is available here (asked once per resume).
  bool available = false;

  int _gen = 0;
  String? _setId;
  bool _releasedEarly = false;
  Timer? _awaitTimer;
  Timer? _noteTimer;
  bool _disposed = false;

  /// The mic permission dialog is up: it sends inactive / paused, which is
  /// not the user leaving, so lifecycle cancels are ignored meanwhile.
  bool _asking = false;

  /// A lifecycle event arrived while asking: the system dialog was shown.
  bool _dialogShown = false;

  /// Asks Kotlin whether voice can work. Creates no recogniser.
  Future<void> refresh() async {
    try {
      final a = await link.api.voiceAvailable();
      if (_disposed) return;
      available = a.onDevice;
    } on Object {
      if (_disposed) return;
      available = false;
    }
    _tell();
  }

  /// Pressed and listening, or about to.
  bool get listening =>
      state == VoiceState.listening || state == VoiceState.starting;

  /// The button is shown: voice works here and a reps set is on screen.
  bool get visible => available && controller.voiceTarget() != null;

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  void _reset() {
    state = VoiceState.idle;
    partial = null;
    _setId = null;
    _releasedEarly = false;
    _awaitTimer?.cancel();
    _awaitTimer = null;
  }

  void _show(VoiceNote n, Duration keep) {
    note = n;
    _noteTimer?.cancel();
    _noteTimer = Timer(keep, () {
      note = null;
      _tell();
    });
  }

  /// Hides the banner.
  void clearNote() {
    _noteTimer?.cancel();
    note = null;
    _tell();
  }

  // ---- the hold ----------------------------------------------------------

  /// Finger down.
  Future<void> press() async {
    if (_disposed || state != VoiceState.idle) return;
    final target = controller.voiceTarget();
    if (!available || target == null) return;
    final gen = ++_gen;
    _setId = target.setId;
    _releasedEarly = false;
    state = VoiceState.starting;
    note = null;
    _noteTimer?.cancel();
    _tell();
    final bool granted;
    _asking = true;
    _dialogShown = false;
    try {
      granted = await link.api.requestMicPermission();
    } on Object {
      if (gen == _gen) _fail(voiceErrorText('client'));
      return;
    } finally {
      _asking = false;
    }
    if (gen != _gen) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if (life == AppLifecycleState.paused ||
        life == AppLifecycleState.hidden ||
        life == AppLifecycleState.detached) {
      // Really backgrounded while asking: nothing starts.
      cancel();
      return;
    }
    if (!granted) {
      _reset();
      _show(const VoiceNote(VoiceNoteKind.problem, voiceNoMicText), noteFor);
      _tell();
      return;
    }
    if (_dialogShown) {
      // He lifted his finger to tap Allow: never open the mic unheld. The
      // next press starts.
      _reset();
      _show(const VoiceNote(VoiceNoteKind.info, voiceMicOnText), noteFor);
      _tell();
      return;
    }
    final VoiceStart start;
    try {
      start = await link.api.startListening();
    } on Object {
      if (gen == _gen) _fail(voiceErrorText('client'));
      return;
    }
    if (gen != _gen) {
      // Cancelled while starting: make sure nothing is left listening.
      unawaited(_nativeCancel());
      return;
    }
    if (!start.started) {
      _fail(
        voiceErrorText(
          start.reason == 'no_permission' ? 'no_permission' : start.reason,
        ),
      );
      return;
    }
    if (_releasedEarly) {
      state = VoiceState.awaiting;
      unawaited(_nativeStop());
      _armAwait(gen);
    } else {
      state = VoiceState.listening;
    }
    _tell();
  }

  /// Finger up (or lifted away): stop listening; a final result may still
  /// come, and counts only while the same set is current.
  /// The accessibility tap (TalkBack double tap, switch access): the first
  /// starts listening, the next stops and logs, exactly as press and release.
  /// Every cancel rule applies as for a hold.
  Future<void> toggle() async {
    if (_disposed) return;
    if (state == VoiceState.idle) {
      await press();
    } else if (state == VoiceState.starting || state == VoiceState.listening) {
      await release();
    }
  }

  Future<void> release() async {
    if (_disposed) return;
    if (state == VoiceState.starting) {
      _releasedEarly = true;
      return;
    }
    if (state != VoiceState.listening) return;
    state = VoiceState.awaiting;
    _armAwait(_gen);
    _tell();
    await _nativeStop();
  }

  void _armAwait(int gen) {
    _awaitTimer?.cancel();
    _awaitTimer = Timer(awaitFor, () {
      if (gen != _gen || state != VoiceState.awaiting) return;
      // No final after release: the same missed buzz and banner as words
      // that could not be read, never a silent drop.
      _fail(voiceUnheardText(const eng.VoiceUnheard('nothing')));
    });
  }

  /// App pause, leaving the screen, a set change, a route change. Resets at
  /// once; any later result is dropped.
  void cancel({bool lifecycle = false}) {
    if (_disposed) return;
    if (lifecycle && _asking) {
      _dialogShown = true;
      return;
    }
    final active = state != VoiceState.idle || _setId != null;
    _gen++;
    _reset();
    if (active) {
      unawaited(_nativeCancel());
      _tell();
    }
  }

  /// The controller changed: a held or awaited set that is no longer the
  /// current one cancels.
  void sync() {
    if (_disposed) return;
    final id = _setId;
    if (id != null && controller.voiceTarget()?.setId != id) cancel();
  }

  Future<void> _nativeStop() async {
    try {
      await link.api.stopListening();
    } on Object {
      // Nothing to do: the awaiting timer ends the wait.
    }
  }

  Future<void> _nativeCancel() async {
    try {
      await link.api.cancel();
    } on Object {
      // Native cancel emits nothing and its failure changes nothing here.
    }
  }

  void _fail(String text) {
    _reset();
    unawaited(_buzzMissed());
    _show(VoiceNote(VoiceNoteKind.missed, text), noteFor);
    _tell();
  }

  Future<void> _buzzMissed() async {
    try {
      await link.api.voiceMissed();
    } on Object {
      // A missing buzz is not an error.
    }
  }

  Future<void> _buzzLogged() async {
    try {
      await link.api.voiceLogged();
    } on Object {
      // A missing buzz is not an error.
    }
  }

  // ---- events ------------------------------------------------------------

  void _onEvent(VoiceEvent e) {
    if (_disposed || _setId == null) return;
    switch (e.type) {
      case VoiceEventType.ready:
        break;
      case VoiceEventType.partial:
        partial = e.alternatives.isEmpty ? null : e.alternatives.first;
        _tell();
      case VoiceEventType.error:
        _fail(voiceErrorText(e.errorCode));
      case VoiceEventType.finalResult:
        unawaited(_onFinal(e.alternatives));
    }
  }

  Future<void> _onFinal(List<String> alternatives) async {
    final said = _setId;
    final target = controller.voiceTarget();
    // Said on another set than the one on screen now: it logs nothing.
    if (said == null || target == null || target.setId != said) {
      cancel();
      return;
    }
    _reset();
    _tell();
    final intent = eng.hearVoice(alternatives, target.ctx);
    switch (intent) {
      case eng.VoiceSet(:final reps, :final loadG):
        await _log(target, reps: reps, loadG: loadG);
      case eng.VoiceSame():
        await _log(target);
      case eng.VoiceSkip():
        final skipped = await controller.skipSet(setId: target.setId);
        if (_disposed) return;
        if (!skipped) {
          _fail("Couldn't skip that. Try again");
          return;
        }
        unawaited(_buzzLogged());
        _show(
          VoiceNote(
            VoiceNoteKind.skipped,
            'Skipped this set',
            setId: target.setId,
          ),
          undoFor,
        );
        _tell();
      case eng.VoiceUndo():
        if (controller.view()?.undoLabel == null) {
          _fail('Nothing to undo');
          return;
        }
        final undone = await controller.undoLast();
        if (_disposed) return;
        if (!undone) {
          _fail("Couldn't undo that. Try again");
          return;
        }
        unawaited(_buzzLogged());
        _show(
          const VoiceNote(VoiceNoteKind.undone, 'Undid the last set'),
          noteFor,
        );
        _tell();
      case final eng.VoiceUnheard u:
        _fail(voiceUnheardText(u));
    }
  }

  Future<void> _log(VoiceTarget target, {int? reps, int? loadG}) async {
    final shownLoad = loadG ?? target.ctx.shownLoadG;
    // A loaded lift never logs a missing or 0 kg load: "same" (or reps only)
    // with no weight shown is refused, as a DONE tap is.
    final loaded = target.unit == LoadUnit.kg || target.unit == LoadUnit.kgEach;
    if (loaded && (shownLoad == null || shownLoad <= 0)) {
      _fail(
        loadG == null
            ? 'Say the weight first'
            : voiceUnheardText(const eng.VoiceUnheard('load')),
      );
      return;
    }
    final ok = await controller.doneVoice(
      target.setId,
      reps: reps,
      loadG: loadG,
    );
    if (_disposed) return;
    if (!ok) {
      _fail(
        controller.lastError == null
            ? "Didn't log that. The set has changed"
            : "Couldn't save that. Try again",
      );
      return;
    }
    final r = reps ?? target.ctx.shownReps;
    unawaited(_buzzLogged());
    final said = eng.VoiceSet(reps: r, loadG: shownLoad);
    if (r != null || shownLoad != null) {
      unawaited(_speak(eng.voiceReadback(said, target.ctx.unit)));
    }
    _show(
      VoiceNote(
        VoiceNoteKind.logged,
        'Logged ${setText(r, shownLoad, target.unit)}',
        setId: target.setId,
      ),
      undoFor,
    );
    _tell();
  }

  Future<void> _speak(String text) async {
    try {
      await link.api.speakIfHeadset(text);
    } on Object {
      // Readback is a courtesy.
    }
  }

  /// The banner's Undo: the existing undo-last-set path.
  Future<void> undo() async {
    final id = note?.setId;
    clearNote();
    // Only the set the banner is about: if another set was logged since,
    // this Undo is stale and does nothing.
    final snap = controller.snapshot;
    if (id != null && snap != null && lastDoneSet(snap)?.setId != id) return;
    await controller.undoLast();
  }

  @override
  void dispose() {
    final active = state != VoiceState.idle || _setId != null;
    _disposed = true;
    _gen++;
    _awaitTimer?.cancel();
    _noteTimer?.cancel();
    unawaited(_sub?.cancel());
    if (active) unawaited(_nativeCancel());
    super.dispose();
  }
}

// ---- widgets ---------------------------------------------------------------

/// Button labels. They wrap only at spaces: each word must fit the 88 dp
/// button's inner width (checked in voice_golden_test).
const voiceLabelIdle = 'HOLD TO SAY';
const voiceLabelListening = 'SAY IT';

/// What TalkBack reads: with an accessibility service on, a double tap is a
/// toggle (first starts listening, second stops and logs, as release does).
const voiceSemIdle = 'Hold to say, or double tap to start';
const voiceSemListening = 'Listening, double tap to log';

/// HOLD TO SAY, beside DONE. Down starts listening, up (or the finger
/// leaving) stops. [stacked]: under DONE, full width, shorter.
class VoiceButton extends StatelessWidget {
  const VoiceButton({
    super.key,
    required this.listening,
    required this.onDown,
    required this.onUp,
    this.onToggle,
    required this.height,
    this.stacked = false,
  });

  /// Pressed and listening (or about to).
  final bool listening;
  final VoidCallback onDown;
  final VoidCallback onUp;

  /// Semantic tap (accessibility services): toggles listening.
  final VoidCallback? onToggle;
  final double height;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    // A quiet outlined button: DONE beside it is the one solid black action.
    // Listening turns it solid, so the hold is plain to see.
    final fg = listening ? Ledger.card : Ledger.text;
    final bg = listening ? Ledger.text : Ledger.card2;
    final label = listening ? voiceLabelListening : voiceLabelIdle;
    final words = Text(
      label,
      textAlign: TextAlign.center,
      style: LedgerType.kicker(fg).copyWith(fontSize: 14),
    );
    final icon = LaneIcon(LaneIcons.mic, size: stacked ? 24 : 32, color: fg);
    return Semantics(
      button: true,
      label: listening ? voiceSemListening : voiceSemIdle,
      onTap: onToggle,
      excludeSemantics: true,
      child: Listener(
        key: const Key('voice.button'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => onDown(),
        onPointerUp: (_) => onUp(),
        onPointerCancel: (_) => onUp(),
        child: Container(
          constraints: BoxConstraints(minHeight: height, minWidth: 48),
          // 8 dp with the border.
          padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(SupremeShapes.rMd),
            border: Border.all(color: Ledger.text, width: 1.5),
          ),
          child: stacked
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [icon, const SizedBox(width: 8), words],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [icon, const SizedBox(height: 4), words],
                ),
        ),
      ),
    );
  }
}

/// The result banner under the live screen: "Logged ..." with Undo for 10 s,
/// or why nothing was logged. a card with ink text.
class VoiceBanner extends StatefulWidget {
  const VoiceBanner({super.key, this.note, this.partial, this.onUndo});

  /// The result, or null.
  final VoiceNote? note;

  /// Words heard so far while listening, small and optional.
  final String? partial;
  final VoidCallback? onUndo;

  @override
  State<VoiceBanner> createState() => _VoiceBannerState();
}

/// Sideways offset [t] (0..1) into the refusal shake: three swings that die
/// away, exactly 0 at both ends.
double voiceShakeDx(double t) =>
    t <= 0 || t >= 1 ? 0 : math.sin(t * math.pi * 6) * 7 * (1 - t);

class _VoiceBannerState extends State<VoiceBanner>
    with SingleTickerProviderStateMixin {
  late final _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  VoiceNote? get note => widget.note;
  VoidCallback? get onUndo => widget.onUndo;
  String? get partial => widget.partial;

  /// A refusal shakes the box once, when it is a new note, never with reduce
  /// motion. A rebuild with the same note does nothing.
  void _maybeShake(VoiceNote? old) {
    final n = widget.note;
    if (n == null || n.kind != VoiceNoteKind.missed || identical(n, old)) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) return;
    _shake.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_shake.isAnimating && _shake.value == 0) _maybeShake(null);
  }

  @override
  void didUpdateWidget(VoiceBanner old) {
    super.didUpdateWidget(old);
    _maybeShake(old.note);
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = note;
    final p = partial;
    if (n == null && p == null) return const SizedBox.shrink();
    final text = n?.text ?? p!;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: AnimatedBuilder(
        animation: _shake,
        builder: (context, child) => Transform.translate(
          offset: Offset(voiceShakeDx(_shake.value), 0),
          child: child,
        ),
        child: Material(
          key: const Key('voice.banner'),
          color: Ledger.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SupremeShapes.rMd),
            // The red line: why nothing was logged.
            side: n?.kind == VoiceNoteKind.missed
                ? const BorderSide(color: Ledger.error, width: 2)
                : BorderSide.none,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    style: LedgerType.bodyText(
                      n == null ? Ledger.text3 : Ledger.text,
                    ).copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                if (n != null && n.undoable)
                  TextButton(
                    key: const Key('voice.undo'),
                    onPressed: onUndo,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 48),
                      foregroundColor: Ledger.text,
                    ),
                    child: const Text('Undo'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
