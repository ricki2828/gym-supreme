package app.gymsupreme.voice

import android.speech.SpeechRecognizer
import app.gymsupreme.platform.VoiceEvent
import app.gymsupreme.platform.VoiceEventType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Voice logging, Android side: every refusal path, with no phone. Fakes stand in for SpeechRecognizer. */
class VoiceControllerTest {
    private class FakeEnv(
        override val sdkInt: Int = 34,
        var onDevice: Boolean = true,
        var mic: Boolean = true,
    ) : VoiceEnv {
        var onDeviceChecks = 0
        override fun onDeviceAvailable(): Boolean {
            onDeviceChecks++
            return onDevice
        }

        override fun micGranted() = mic
    }

    private class FakeRecognizer(val events: RecognizerEvents, val throwOnStart: Boolean) : Recognizer {
        val started = mutableListOf<String>()
        var stops = 0
        var cancels = 0
        var destroys = 0
        override fun start(languageTag: String) {
            if (throwOnStart) throw IllegalStateException("start failed")
            started += languageTag
        }

        override fun stop() {
            stops++
        }

        override fun cancel() {
            cancels++
        }

        override fun destroy() {
            destroys++
        }
    }

    private class FakeFactory(var throwOnCreate: Boolean = false, var throwOnStart: Boolean = false) : RecognizerFactory {
        var calls = 0
        val made = mutableListOf<FakeRecognizer>()
        override fun createOnDevice(events: RecognizerEvents): Recognizer {
            calls++
            if (throwOnCreate) throw SecurityException("no on-device recogniser")
            return FakeRecognizer(events, throwOnStart).also { made += it }
        }
    }

    private class Rig(
        enabled: Boolean = true,
        val env: FakeEnv = FakeEnv(),
        val factory: FakeFactory = FakeFactory(),
    ) {
        val events = mutableListOf<VoiceEvent>()
        val logs = mutableListOf<Pair<String, Map<String, Any>>>()
        val controller = VoiceController(enabled, env, factory, { events += it }, { e, f -> logs += e to f })
        val last get() = factory.made.last()
    }

    // --- flag off ----------------------------------------------------------------------------

    @Test
    fun `flag off - unavailable, start refuses, the recogniser factory is called 0 times`() {
        val r = Rig(enabled = false)
        val a = r.controller.available()
        assertFalse(a.onDevice)
        assertEquals("flag_off", a.reason)
        val s = r.controller.start()
        assertFalse(s.started)
        assertEquals("flag_off", s.reason)
        r.controller.stop()
        r.controller.cancel()
        assertEquals(0, r.factory.calls)
        assertEquals("flag off must not even ask the platform", 0, r.env.onDeviceChecks)
        assertTrue("no event for a flag-off call", r.events.isEmpty())
    }

    // --- no silent cloud fallback -------------------------------------------------------------

    @Test
    fun `API below 31 - refuses with not_on_device even though the phone could do network recognition`() {
        val r = Rig(env = FakeEnv(sdkInt = 30, onDevice = true))
        assertEquals("api_below_31", r.controller.available().reason)
        val s = r.controller.start()
        assertFalse(s.started)
        assertEquals("not_on_device", s.reason)
        assertEquals("nothing is created, nothing listens", 0, r.factory.calls)
        assertFalse(r.controller.listening)
        assertEquals(listOf("not_on_device"), r.events.map { it.errorCode })
        assertEquals(VoiceEventType.ERROR, r.events.single().type)
    }

    @Test
    fun `no on-device pack - refuses with not_on_device, factory not called`() {
        val r = Rig(env = FakeEnv(sdkInt = 34, onDevice = false))
        val a = r.controller.available()
        assertFalse(a.onDevice)
        assertEquals("no_on_device_pack", a.reason)
        val s = r.controller.start()
        assertEquals("not_on_device", s.reason)
        assertEquals(0, r.factory.calls)
        assertEquals("not_on_device", r.events.single().errorCode)
    }

    @Test
    fun `createOnDeviceSpeechRecognizer throws - refuses with not_on_device and nothing listens`() {
        val r = Rig(factory = FakeFactory(throwOnCreate = true))
        val s = r.controller.start()
        assertFalse(s.started)
        assertEquals("not_on_device", s.reason)
        assertFalse(r.controller.listening)
        assertEquals("one attempt, no second (network) attempt", 1, r.factory.calls)
        assertEquals("not_on_device", r.events.single().errorCode)
    }

    @Test
    fun `recogniser start throws - refuses, the recogniser is destroyed`() {
        val r = Rig(factory = FakeFactory(throwOnStart = true))
        val s = r.controller.start()
        assertFalse(s.started)
        assertEquals("not_on_device", s.reason)
        assertFalse(r.controller.listening)
        assertEquals(1, r.last.destroys)
    }

    @Test
    fun `no microphone permission - refuses before any recogniser exists`() {
        val r = Rig(env = FakeEnv(mic = false))
        val s = r.controller.start()
        assertEquals("no_permission", s.reason)
        assertEquals(0, r.factory.calls)
        assertEquals("no_permission", r.events.single().errorCode)
    }

    @Test
    fun `a second start while listening is busy and creates nothing`() {
        val r = Rig()
        assertTrue(r.controller.start().started)
        val s = r.controller.start()
        assertEquals("busy", s.reason)
        assertEquals(1, r.factory.calls)
    }

    // --- the happy path and event mapping -------------------------------------------------------

    @Test
    fun `hold - ready, partial, final with alternatives in order, then the recogniser is released`() {
        val r = Rig()
        assertTrue(r.controller.start().started)
        assertEquals(listOf("en-NZ"), r.last.started)
        val ev = r.last.events
        ev.onReady()
        ev.onPartial(listOf("bench press", "bench"))
        ev.onFinal(listOf("bench press 60 for 8", " ", "bench press 16 for 8", "bench press sixty for eight", "a", "b", "c"))
        assertEquals(
            listOf(VoiceEventType.READY, VoiceEventType.PARTIAL, VoiceEventType.FINAL_RESULT),
            r.events.map { it.type },
        )
        assertEquals(listOf("bench press"), r.events[1].alternatives)
        assertEquals(
            "order kept, blank dropped, at most five",
            listOf("bench press 60 for 8", "bench press 16 for 8", "bench press sixty for eight", "a", "b"),
            r.events[2].alternatives,
        )
        assertNull(r.events[2].errorCode)
        assertFalse(r.controller.listening)
        assertEquals(1, r.last.destroys)
    }

    @Test
    fun `release calls stop on the recogniser and cancel drops the utterance with no final`() {
        val r = Rig()
        r.controller.start()
        r.controller.stop()
        assertEquals(1, r.last.stops)
        r.controller.cancel()
        assertFalse(r.controller.listening)
        r.last.events.onFinal(listOf("late words"))
        assertEquals("a result after cancel is ignored", listOf<VoiceEventType>(), r.events.map { it.type })
    }

    @Test
    fun `cancel while listening - nothing is emitted afterwards, whatever the recogniser still says`() {
        val r = Rig()
        r.controller.start()
        r.last.events.onReady()
        val before = r.events.size
        r.controller.cancel()
        assertFalse(r.controller.listening)
        r.last.events.onReady()
        r.last.events.onPartial(listOf("late partial"))
        r.last.events.onFinal(listOf("late final"))
        r.last.events.onError(SpeechRecognizer.ERROR_NO_MATCH)
        assertEquals("no partial, finalResult or error after cancel", before, r.events.size)
        // A new hold still works after a cancel (onPause then back).
        assertTrue(r.controller.start().started)
    }

    @Test
    fun `an error ends the hold with its Pigeon code`() {
        val r = Rig()
        r.controller.start()
        r.last.events.onError(SpeechRecognizer.ERROR_NO_MATCH)
        assertEquals("no_match", r.events.single().errorCode)
        assertFalse(r.controller.listening)
    }

    @Test
    fun `language unavailable moves to the next tag with a fresh recogniser, then reports`() {
        val r = Rig()
        r.controller.start()
        for ((i, tag) in VoiceController.LANGUAGES.withIndex()) {
            assertEquals(listOf(tag), r.factory.made[i].started)
            if (i < VoiceController.LANGUAGES.size - 1) {
                r.factory.made[i].events.onError(VoiceController.ERROR_LANGUAGE_UNAVAILABLE)
                assertTrue("still listening on the next tag", r.controller.listening)
                assertEquals("old recogniser released", 1, r.factory.made[i].destroys)
            }
        }
        assertTrue("nothing reported while tags remained", r.events.isEmpty())
        r.factory.made.last().events.onError(VoiceController.ERROR_LANGUAGE_NOT_SUPPORTED)
        assertEquals("language_unavailable", r.events.single().errorCode)
        assertFalse(r.controller.listening)
        assertEquals(listOf("en-NZ", "en-AU", "en-GB", "en-US"), VoiceController.LANGUAGES)
    }

    @Test
    fun `events from a replaced recogniser are ignored`() {
        val r = Rig()
        r.controller.start()
        val old = r.last
        old.events.onError(VoiceController.ERROR_LANGUAGE_UNAVAILABLE)
        old.events.onFinal(listOf("stale words"))
        assertTrue(r.events.isEmpty())
    }

    @Test
    fun `network errors map to network and never retry anywhere`() {
        assertEquals("network", VoiceController.errorName(SpeechRecognizer.ERROR_NETWORK))
        assertEquals("network", VoiceController.errorName(SpeechRecognizer.ERROR_NETWORK_TIMEOUT))
        assertEquals("speech_timeout", VoiceController.errorName(SpeechRecognizer.ERROR_SPEECH_TIMEOUT))
        assertEquals("audio", VoiceController.errorName(SpeechRecognizer.ERROR_AUDIO))
        assertEquals("busy", VoiceController.errorName(SpeechRecognizer.ERROR_RECOGNIZER_BUSY))
        assertEquals("no_permission", VoiceController.errorName(SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS))
        assertEquals("unknown", VoiceController.errorName(999))
    }

    @Test
    fun `results bundle to alternatives - order, trimming, cap, null`() {
        assertEquals(emptyList<String>(), VoiceController.clean(null))
        assertEquals(listOf("a", "b"), VoiceController.clean(listOf(" a ", "", "b")))
        assertEquals(5, VoiceController.clean((1..9).map { "w$it" }).size)
        assertEquals("w1", VoiceController.clean((1..9).map { "w$it" }).first())
    }

    // --- no heard words in release logs ---------------------------------------------------------

    @Test
    fun `the heard words never reach the log, only event types and counts`() {
        val r = Rig()
        r.controller.start()
        r.last.events.onPartial(listOf("secretbench"))
        r.last.events.onFinal(listOf("secretbench 60 for 8", "secretbench 16 for 8"))
        r.controller.start()
        r.last.events.onError(SpeechRecognizer.ERROR_NO_MATCH)
        assertTrue("logged something", r.logs.isNotEmpty())
        for ((event, fields) in r.logs) {
            assertFalse("$event $fields", "$event $fields".contains("secretbench"))
            assertTrue(fields.values.none { it is List<*> })
        }
        assertTrue("the words did reach the event sink", r.events.any { "secretbench" in it.alternatives.joinToString() })
    }
}
