package app.gymsupreme.voice

import android.annotation.TargetApi
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale

/** The phone behind [VoiceEnv]. Nothing here runs until Dart asks, and Dart asks only with the flag on. */
class AndroidVoiceEnv(context: Context) : VoiceEnv {
    private val context = context.applicationContext

    override val sdkInt: Int get() = Build.VERSION.SDK_INT

    override fun onDeviceAvailable(): Boolean =
        Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    override fun micGranted(): Boolean =
        context.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
}

/** AudioDeviceInfo type ids of the current outputs. */
fun outputDeviceTypes(context: Context): List<Int> {
    val audio = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    return audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).map { it.type }
}

/**
 * The only recogniser factory in the app: `createOnDeviceSpeechRecognizer`, API 31+. Below that it
 * throws, so the controller refuses; there is no `createSpeechRecognizer` (which may use the network)
 * anywhere in the code.
 */
class AndroidRecognizerFactory(context: Context) : RecognizerFactory {
    private val context = context.applicationContext

    override fun createOnDevice(events: RecognizerEvents): Recognizer {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) throw IllegalStateException("on-device recognition needs API 31")
        return create(events)
    }

    @TargetApi(Build.VERSION_CODES.S)
    private fun create(events: RecognizerEvents): Recognizer {
        val sr = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        sr.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) = events.onReady()
            override fun onPartialResults(partialResults: Bundle?) = events.onPartial(words(partialResults))
            override fun onResults(results: Bundle?) = events.onFinal(words(results))
            override fun onError(error: Int) = events.onError(error)
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
        return object : Recognizer {
            override fun start(languageTag: String) {
                val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageTag)
                    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, VoiceController.MAX_ALTERNATIVES)
                    .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                    .putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, context.packageName)
                sr.startListening(i)
            }

            override fun stop() = sr.stopListening()
            override fun cancel() = sr.cancel()
            override fun destroy() = sr.destroy()
        }
    }

    private fun words(b: Bundle?): List<String> = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) ?: emptyList()
}

/**
 * Quiet spoken readback. Called only after [VoiceFeedback] has found a headset on the output route.
 * Ducks other audio while it speaks. The text is never logged.
 */
class HeadsetSpeaker(context: Context) {
    private val context = context.applicationContext
    private val audio = this.context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var tts: TextToSpeech? = null
    private var ready = false
    private var failed = false
    private var pending: String? = null
    private var focus: AudioFocusRequest? = null

    private val attrs: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()

    fun speak(text: String) {
        if (failed) return
        val t = tts
        if (t == null) {
            pending = text
            tts = TextToSpeech(context) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    ready = true
                    tts?.setAudioAttributes(attrs)
                    tts?.language = Locale.getDefault()
                    tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) = abandonFocus()

                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) = abandonFocus()
                    })
                    pending?.let { p -> pending = null; say(p) }
                } else {
                    failed = true
                    pending = null
                }
            }
            return
        }
        if (ready) say(text) else pending = text
    }

    private fun say(text: String) {
        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attrs)
            .build()
        try {
            if (audio.requestAudioFocus(req) != AudioManager.AUDIOFOCUS_REQUEST_FAILED) focus = req
        } catch (_: RuntimeException) {
        }
        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, VOLUME) }
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, params, "voice-readback")
    }

    private fun abandonFocus() {
        focus?.let {
            try {
                audio.abandonAudioFocusRequest(it)
            } catch (_: RuntimeException) {
            }
        }
        focus = null
    }

    fun release() {
        abandonFocus()
        try {
            tts?.shutdown()
        } catch (_: RuntimeException) {
        }
        tts = null
        ready = false
    }

    companion object {
        /** Quieter than full scale: it is in his ears. */
        const val VOLUME = 0.6f
    }
}
