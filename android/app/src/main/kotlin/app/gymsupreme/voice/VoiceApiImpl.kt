package app.gymsupreme.voice

import android.content.Context
import android.os.Handler
import android.os.Looper
import app.gymsupreme.platform.PigeonEventSink
import app.gymsupreme.platform.VoiceApi
import app.gymsupreme.platform.VoiceAvailability
import app.gymsupreme.platform.VoiceEvent
import app.gymsupreme.platform.VoiceEventsStreamHandler
import app.gymsupreme.platform.VoiceStart
import app.gymsupreme.workout.Alerter
import app.gymsupreme.workout.Features
import app.gymsupreme.workout.SpikeLog

/** `WorkoutEvents.voiceEvents`: recogniser events, main thread. */
class VoiceEventStream : VoiceEventsStreamHandler() {
    private var sink: PigeonEventSink<VoiceEvent>? = null

    override fun onListen(p0: Any?, sink: PigeonEventSink<VoiceEvent>) {
        this.sink = sink
    }

    override fun onCancel(p0: Any?) {
        sink = null
    }

    fun send(e: VoiceEvent) {
        sink?.success(e)
    }

    fun dispose() {
        sink = null
    }
}

/**
 * Pigeon [VoiceApi]. Registered whatever the flag says; with `voice` off the controller and the
 * feedback do nothing and no Android speech class is touched (Dart does not call it anyway). Log
 * lines carry event types and counts only; the heard words go to Dart on [VoiceEventStream].
 */
class VoiceApiImpl(
    private val context: Context,
    private val stream: VoiceEventStream,
    private val askMic: ((Result<Boolean>) -> Unit) -> Unit,
    enabled: Boolean = Features.voice,
) : VoiceApi {
    private val log: (String, Map<String, Any>) -> Unit = { event, fields ->
        val line = SpikeLog.line(event)
        fields.forEach { (k, v) -> line.put(k, v) }
        SpikeLog.write(context, line)
    }

    private val controller = VoiceController(
        enabled = enabled,
        env = AndroidVoiceEnv(context),
        factory = AndroidRecognizerFactory(context),
        sink = stream::send,
        log = log,
    )

    // Created on first use: nothing audio-related exists with the flag off.
    private val alerter by lazy { Alerter(context, Handler(Looper.getMainLooper())) }
    private var speaker: HeadsetSpeaker? = null
    private val feedback = VoiceFeedback(
        enabled = enabled,
        outputs = { activeOutputs(context) },
        buzz = { alerter.buzz(it) },
        speak = { text ->
            val sp = speaker ?: HeadsetSpeaker(context) { stillHeadset() }.also { speaker = it }
            sp.speak(text)
        },
        log = log,
    )

    /** The route check the speaker repeats just before speaking; any failure means no readback. */
    private fun stillHeadset(): Boolean = try {
        VoiceRoute.isHeadset(activeOutputs(context))
    } catch (_: RuntimeException) {
        false
    }

    /** Pause: a hold ends and no queued readback fires afterwards. */
    fun pause() {
        controller.cancel()
        speaker?.dropPending()
    }

    override fun voiceAvailable(): VoiceAvailability = controller.available()

    override fun requestMicPermission(callback: (Result<Boolean>) -> Unit) = askMic(callback)

    override fun startListening(): VoiceStart = controller.start()

    override fun stopListening() = controller.stop()

    override fun cancel() = controller.cancel()

    override fun voiceLogged() = feedback.logged()

    override fun voiceMissed() = feedback.missed()

    override fun speakIfHeadset(text: String): Boolean = feedback.speakIfHeadset(text)

    fun dispose() {
        controller.dispose()
        speaker?.release()
        speaker = null
    }
}
