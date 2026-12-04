package app.gymsupreme.voice

import android.speech.SpeechRecognizer
import app.gymsupreme.platform.VoiceAvailability
import app.gymsupreme.platform.VoiceEvent
import app.gymsupreme.platform.VoiceEventType
import app.gymsupreme.platform.VoiceStart

/** One live recogniser. Only ever an on-device one: see [RecognizerFactory]. */
interface Recognizer {
    fun start(languageTag: String)
    fun stop()
    fun cancel()
    fun destroy()
}

/** What a [Recognizer] reports. Words only in [onPartial] / [onFinal]; [onError] carries an Android ERROR_* code. */
interface RecognizerEvents {
    fun onReady()
    fun onPartial(alternatives: List<String>)
    fun onFinal(alternatives: List<String>)
    fun onError(code: Int)
}

/**
 * The ONLY way the controller makes a recogniser, and it makes on-device ones only
 * (`SpeechRecognizer.createOnDeviceSpeechRecognizer`). May throw: the controller then refuses with
 * `not_on_device` and nothing listens. There is no network variant anywhere in the app.
 */
fun interface RecognizerFactory {
    fun createOnDevice(events: RecognizerEvents): Recognizer
}

/** What the controller needs from the phone. */
interface VoiceEnv {
    val sdkInt: Int

    /** SpeechRecognizer.isOnDeviceRecognitionAvailable (API 31+). Never called below 31. */
    fun onDeviceAvailable(): Boolean

    fun micGranted(): Boolean
}

/**
 * Hold-to-talk voice logging, Android side (flag `voice`). Pure Kotlin over [Recognizer] and
 * [VoiceEnv] so every refusal path is unit-tested on the JVM.
 *
 * - [enabled] false (flag off): nothing is created or touched; [available] says `flag_off`.
 * - No on-device recogniser (API below 31, or no pack): [start] REFUSES with `not_on_device`. It
 *   never creates a recogniser, never falls back to network recognition.
 * - Heard words go only to [sink]; [log] gets event types and counts, never words.
 * - Language: en-NZ, then en-AU, en-GB, en-US; a "language not supported / unavailable" error moves
 *   to the next tag with a fresh recogniser before anything is reported.
 */
class VoiceController(
    private val enabled: Boolean,
    private val env: VoiceEnv,
    private val factory: RecognizerFactory,
    private val sink: (VoiceEvent) -> Unit,
    private val log: (String, Map<String, Any>) -> Unit,
) {
    private var recogniser: Recognizer? = null
    private var langIndex = 0

    /** Bumped on every new recogniser and on release: events from an older one are ignored. */
    private var generation = 0

    val listening: Boolean get() = recogniser != null

    fun available(): VoiceAvailability = when {
        !enabled -> VoiceAvailability(false, "flag_off")
        env.sdkInt < MIN_ON_DEVICE_SDK -> VoiceAvailability(false, "api_below_31")
        !env.onDeviceAvailable() -> VoiceAvailability(false, "no_on_device_pack")
        else -> VoiceAvailability(true, "ok")
    }

    fun start(): VoiceStart {
        if (!enabled) return refuse("flag_off", notify = false)
        if (recogniser != null) return refuse("busy", notify = false)
        if (!available().onDevice) return refuse("not_on_device", notify = true)
        if (!env.micGranted()) return refuse("no_permission", notify = true)
        langIndex = 0
        return begin()
    }

    fun stop() {
        try {
            recogniser?.stop()
        } catch (_: RuntimeException) {
            fail("client")
        }
    }

    fun cancel() {
        release()
    }

    /** Activity or engine gone: drop everything quietly. */
    fun dispose() = release()

    private fun begin(): VoiceStart {
        val handler = Handler(++generation)
        val r = try {
            factory.createOnDevice(handler)
        } catch (_: Throwable) {
            return refuse("not_on_device", notify = true)
        }
        recogniser = r
        return try {
            r.start(LANGUAGES[langIndex])
            log("voice_start", mapOf("lang" to LANGUAGES[langIndex]))
            VoiceStart(true, "ok")
        } catch (_: Throwable) {
            release()
            refuse("not_on_device", notify = true)
        }
    }

    private inner class Handler(private val id: Int) : RecognizerEvents {
        private val live: Boolean get() = id == generation && recogniser != null

        override fun onReady() {
            if (live) emit(VoiceEventType.READY, emptyList(), null)
        }

        override fun onPartial(alternatives: List<String>) {
            if (live) emit(VoiceEventType.PARTIAL, clean(alternatives).take(1), null)
        }

        override fun onFinal(alternatives: List<String>) {
            if (!live) return
            val alts = clean(alternatives)
            release()
            emit(VoiceEventType.FINAL_RESULT, alts, null)
        }

        override fun onError(code: Int) {
            if (!live) return
            if (isLanguageError(code) && langIndex + 1 < LANGUAGES.size) {
                // Next language, fresh recogniser; a failure there reports itself.
                release()
                langIndex++
                begin()
                return
            }
            release()
            emit(VoiceEventType.ERROR, emptyList(), errorName(code))
        }
    }

    private fun refuse(reason: String, notify: Boolean): VoiceStart {
        log("voice_refused", mapOf("reason" to reason))
        if (notify) emit(VoiceEventType.ERROR, emptyList(), reason)
        return VoiceStart(false, reason)
    }

    private fun fail(code: String) {
        release()
        emit(VoiceEventType.ERROR, emptyList(), code)
    }

    private fun release() {
        val r = recogniser ?: return
        recogniser = null
        generation++
        try {
            r.cancel()
        } catch (_: RuntimeException) {
        }
        try {
            r.destroy()
        } catch (_: RuntimeException) {
        }
    }

    private fun emit(type: VoiceEventType, alternatives: List<String>, errorCode: String?) {
        // Event types and counts only: the heard words never reach a log.
        log("voice_event", mapOf("type" to type.name.lowercase(), "n" to alternatives.size) + (errorCode?.let { mapOf("error" to it) } ?: emptyMap()))
        sink(VoiceEvent(type, alternatives, errorCode))
    }

    companion object {
        const val MIN_ON_DEVICE_SDK = 31
        const val MAX_ALTERNATIVES = 5

        /** SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED / _UNAVAILABLE (API 31); literals so minSdk 29 lint stays quiet. */
        const val ERROR_LANGUAGE_NOT_SUPPORTED = 12
        const val ERROR_LANGUAGE_UNAVAILABLE = 13

        fun isLanguageError(code: Int) = code == ERROR_LANGUAGE_NOT_SUPPORTED || code == ERROR_LANGUAGE_UNAVAILABLE

        /** Preference order: the first with an on-device pack wins (via the language-error retry). */
        val LANGUAGES = listOf("en-NZ", "en-AU", "en-GB", "en-US")

        /** Android results to alternatives: order kept, blanks dropped, at most [MAX_ALTERNATIVES]. */
        fun clean(results: List<String>?): List<String> =
            (results ?: emptyList()).map { it.trim() }.filter { it.isNotEmpty() }.take(MAX_ALTERNATIVES)

        /** SpeechRecognizer.ERROR_* to the Pigeon error code. */
        fun errorName(code: Int): String = when (code) {
            SpeechRecognizer.ERROR_NO_MATCH -> "no_match"
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "speech_timeout"
            SpeechRecognizer.ERROR_AUDIO -> "audio"
            SpeechRecognizer.ERROR_CLIENT -> "client"
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "no_permission"
            SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "network"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "busy"
            SpeechRecognizer.ERROR_SERVER -> "server"
            ERROR_LANGUAGE_NOT_SUPPORTED, ERROR_LANGUAGE_UNAVAILABLE -> "language_unavailable"
            else -> "unknown"
        }
    }
}
