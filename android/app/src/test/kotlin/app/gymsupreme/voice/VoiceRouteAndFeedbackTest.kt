package app.gymsupreme.voice

import android.media.AudioDeviceInfo
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Readback only on a headset route; haptics; nothing with the flag off. */
class VoiceRouteAndFeedbackTest {
    @Test
    fun `speaker, earpiece, HDMI and no outputs are not a headset`() {
        assertFalse(VoiceRoute.isHeadset(emptyList()))
        assertFalse(VoiceRoute.isHeadset(listOf(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER)))
        assertFalse(VoiceRoute.isHeadset(listOf(AudioDeviceInfo.TYPE_BUILTIN_EARPIECE, AudioDeviceInfo.TYPE_HDMI)))
        assertFalse("a car or call SCO route is not readback headphones", VoiceRoute.isHeadset(listOf(AudioDeviceInfo.TYPE_BLUETOOTH_SCO)))
    }

    @Test
    fun `wired, USB, Bluetooth A2DP and BLE headsets are headsets`() {
        for (t in listOf(
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            26, // TYPE_BLE_HEADSET
        )) {
            assertTrue("type $t", VoiceRoute.isHeadset(listOf(t)))
        }
    }

    @Test
    fun `a headset beside the speaker still counts`() {
        assertTrue(VoiceRoute.isHeadset(listOf(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, AudioDeviceInfo.TYPE_BLUETOOTH_A2DP)))
    }

    private class Rig(enabled: Boolean = true, types: List<Int>, var routeThrows: Boolean = false) {
        val spoken = mutableListOf<String>()
        val buzzes = mutableListOf<LongArray>()
        val logs = mutableListOf<Pair<String, Map<String, Any>>>()
        val feedback = VoiceFeedback(
            enabled = enabled,
            outputTypes = { if (routeThrows) throw IllegalStateException("audio service") else types },
            buzz = { buzzes += it; "ok" },
            speak = { spoken += it },
            log = { e, f -> logs += e to f },
        )
    }

    @Test
    fun `on the speaker nothing is spoken`() {
        val r = Rig(types = listOf(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER))
        assertFalse(r.feedback.speakIfHeadset("Bench press, 8 reps, 60 kilos"))
        assertTrue(r.spoken.isEmpty())
    }

    @Test
    fun `on a headset it speaks, and the spoken text is not logged`() {
        val r = Rig(types = listOf(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP))
        assertTrue(r.feedback.speakIfHeadset("secretbench 8 reps"))
        assertEquals(listOf("secretbench 8 reps"), r.spoken)
        assertTrue(r.logs.none { "secretbench" in "${it.first} ${it.second}" })
    }

    @Test
    fun `blank text and a route lookup that throws are never spoken`() {
        assertFalse(Rig(types = listOf(AudioDeviceInfo.TYPE_WIRED_HEADSET)).feedback.speakIfHeadset("  "))
        val r = Rig(types = listOf(AudioDeviceInfo.TYPE_WIRED_HEADSET), routeThrows = true)
        assertFalse(r.feedback.speakIfHeadset("hello"))
        assertTrue(r.spoken.isEmpty())
    }

    @Test
    fun `logged is two short buzzes and missed is one long one`() {
        val r = Rig(types = emptyList())
        r.feedback.logged()
        r.feedback.missed()
        assertEquals(2, r.buzzes.size)
        assertArrayEquals(longArrayOf(0, 40, 80, 40), r.buzzes[0])
        assertArrayEquals(longArrayOf(0, 350), r.buzzes[1])
    }

    @Test
    fun `flag off - no buzz and no speech`() {
        val r = Rig(enabled = false, types = listOf(AudioDeviceInfo.TYPE_WIRED_HEADSET))
        r.feedback.logged()
        r.feedback.missed()
        assertFalse(r.feedback.speakIfHeadset("hello"))
        assertTrue(r.buzzes.isEmpty())
        assertTrue(r.spoken.isEmpty())
    }
}
