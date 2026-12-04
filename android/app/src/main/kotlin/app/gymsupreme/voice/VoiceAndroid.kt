package app.gymsupreme.voice

import android.annotation.TargetApi
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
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

/**
 * The readback's audio attributes: navigation-guidance speech, a quiet prompt that ducks music. The
 * same attributes pick the route (below) and play the speech.
 */
val READBACK_ATTRS: AudioAttributes = AudioAttributes.Builder()
    .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
    .build()

/**
 * The outputs the readback would actually come out of (see [RouteSnapshot]). API 33+: the audio policy's answer for
 * [READBACK_ATTRS] (the ACTIVE route, so a connected but unused Bluetooth speaker does not count).
 * Below 33: every connected output, the best the platform offers. Bluetooth outputs carry their
 * device class (null when it cannot be read: no BLUETOOTH_CONNECT, BLE, an error), and
 * [VoiceRoute] treats an unreadable class as not a headset.
 */
fun activeOutputs(context: Context): RouteSnapshot {
    val ctx = context.applicationContext
    val audio = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val active = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
    val devices: List<AudioDeviceInfo> = if (active) {
        audio.getAudioDevicesForAttributes(READBACK_ATTRS)
    } else {
        audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).toList()
    }
    return RouteSnapshot(devices.map { OutputDevice(it.type, bluetoothClass(ctx, it)) }, active)
}

private fun bluetoothClass(context: Context, d: AudioDeviceInfo): Int? {
    if (d.type != AudioDeviceInfo.TYPE_BLUETOOTH_A2DP && d.type != BLE_HEADSET_TYPE) return null
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        context.checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
    ) {
        return null
    }
    return try {
        val adapter = (context.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
        adapter?.getRemoteDevice(d.address)?.bluetoothClass?.deviceClass
    } catch (_: RuntimeException) {
        null
    }
}

/** AudioDeviceInfo.TYPE_BLE_HEADSET (API 31); a literal so minSdk 29 lint stays quiet. */
private const val BLE_HEADSET_TYPE = 26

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
 * Quiet spoken readback. Called only after [VoiceFeedback] has found a headset on the output route,
 * and [stillHeadset] is asked AGAIN just before speaking (the route can change while TTS starts).
 * Ducks other audio while it speaks. The text is never logged.
 */
class HeadsetSpeaker(context: Context, stillHeadset: () -> Boolean) {
    private val context = context.applicationContext
    private val audio = this.context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var tts: TextToSpeech? = null
    private var ready = false
    private var failed = false
    private var focus: AudioFocusRequest? = null
    private val gate = ReadbackGate(stillHeadset) { say(it) }

    fun speak(text: String) {
        if (failed) return
        if (tts == null) {
            gate.hold(text)
            tts = TextToSpeech(context) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    ready = true
                    tts?.setAudioAttributes(READBACK_ATTRS)
                    tts?.language = Locale.getDefault()
                    tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) = abandonFocus()

                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) = abandonFocus()
                    })
                    gate.ready()
                } else {
                    failed = true
                    gate.failed()
                }
            }
            return
        }
        if (ready) gate.speakNow(text) else gate.hold(text)
    }

    private fun say(text: String) {
        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(READBACK_ATTRS)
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

    /** Pause: nothing queued may fire later (text held while TTS starts is dropped). */
    fun dropPending() {
        gate.failed()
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
