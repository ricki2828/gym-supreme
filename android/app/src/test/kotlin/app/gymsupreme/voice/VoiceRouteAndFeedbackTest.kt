package app.gymsupreme.voice

import android.media.AudioDeviceInfo
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Readback only on a headset route; haptics; nothing with the flag off. */
class VoiceRouteAndFeedbackTest {
    private fun d(type: Int, cls: Int? = null) = OutputDevice(type, cls)

    /** API 33+: the active route. */
    private fun act(vararg ds: OutputDevice) = RouteSnapshot(ds.toList(), active = true)

    /** Below 33: every connected output. */
    private fun conn(vararg ds: OutputDevice) = RouteSnapshot(ds.toList(), active = false)

    private val speaker = d(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER)
    private val a2dp = AudioDeviceInfo.TYPE_BLUETOOTH_A2DP
    private val ble = 26 // AudioDeviceInfo.TYPE_BLE_HEADSET

    // BluetoothClass.Device: LOUDSPEAKER, PORTABLE_AUDIO, CAR_AUDIO.
    private val loudspeaker = 0x0414
    private val portableAudio = 0x041C
    private val carAudio = 0x0420

    @Test
    fun `speaker, earpiece, HDMI and no outputs are not a headset`() {
        assertFalse(VoiceRoute.isHeadset(act()))
        assertFalse(VoiceRoute.isHeadset(act(speaker)))
        assertFalse(VoiceRoute.isHeadset(act(d(AudioDeviceInfo.TYPE_BUILTIN_EARPIECE), d(AudioDeviceInfo.TYPE_HDMI))))
        assertFalse("a call SCO route is not readback headphones", VoiceRoute.isHeadset(act(d(AudioDeviceInfo.TYPE_BLUETOOTH_SCO))))
    }

    @Test
    fun `wired and USB headsets are headsets`() {
        for (t in listOf(AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_USB_HEADSET)) {
            assertTrue("type $t", VoiceRoute.isHeadset(act(d(t))))
        }
    }

    @Test
    fun `A2DP headphones, a headset and hands-free are headsets`() {
        for (c in listOf(VoiceRoute.CLASS_HEADPHONES, VoiceRoute.CLASS_WEARABLE_HEADSET, VoiceRoute.CLASS_HANDSFREE)) {
            assertTrue("class $c", VoiceRoute.isHeadset(act(d(a2dp, c))))
        }
    }

    @Test
    fun `an A2DP speaker is never a headset - a gym Bluetooth speaker must not read aloud`() {
        assertFalse(VoiceRoute.isHeadset(act(d(a2dp, loudspeaker))))
        assertFalse(VoiceRoute.isHeadset(act(d(a2dp, portableAudio))))
        assertFalse(VoiceRoute.isHeadset(act(d(a2dp, carAudio))))
        assertFalse("beside the phone speaker too", VoiceRoute.isHeadset(act(speaker, d(a2dp, loudspeaker))))
    }

    @Test
    fun `Bluetooth audio with an unknown class is not a headset`() {
        assertFalse(VoiceRoute.isHeadset(act(d(a2dp, null))))
        assertFalse(VoiceRoute.isHeadset(act(d(ble, null))))
        assertFalse(VoiceRoute.isHeadset(act(d(a2dp, 0))))
    }

    @Test
    fun `BLE audio counts only with a headset class`() {
        assertTrue(VoiceRoute.isHeadset(act(d(ble, VoiceRoute.CLASS_HEADPHONES))))
        assertFalse(VoiceRoute.isHeadset(act(d(ble, loudspeaker))))
    }

    @Test
    fun `below 33 - all connected outputs, so a headset beside the phone speaker counts (any)`() {
        assertTrue(VoiceRoute.isHeadset(conn(speaker, d(a2dp, VoiceRoute.CLASS_HEADPHONES))))
        assertFalse(VoiceRoute.isHeadset(conn(speaker)))
        assertFalse(VoiceRoute.isHeadset(conn()))
    }

    @Test
    fun `33 plus - the active route is authoritative, so a speaker in it means not a headset (all)`() {
        assertFalse(VoiceRoute.isHeadset(act(speaker, d(a2dp, VoiceRoute.CLASS_HEADPHONES))))
        assertFalse(VoiceRoute.isHeadset(act(d(AudioDeviceInfo.TYPE_WIRED_HEADSET), d(AudioDeviceInfo.TYPE_HDMI))))
    }

    @Test
    fun `33 plus - an empty active route is not a headset`() {
        assertFalse(VoiceRoute.isHeadset(act()))
    }

    @Test
    fun `33 plus - every device a headset is a headset`() {
        assertTrue(VoiceRoute.isHeadset(act(d(AudioDeviceInfo.TYPE_WIRED_HEADSET), d(a2dp, VoiceRoute.CLASS_HEADPHONES))))
    }

    private class Rig(enabled: Boolean = true, types: List<OutputDevice>, var routeThrows: Boolean = false, active: Boolean = true) {
        val spoken = mutableListOf<String>()
        val buzzes = mutableListOf<LongArray>()
        val logs = mutableListOf<Pair<String, Map<String, Any>>>()
        val feedback = VoiceFeedback(
            enabled = enabled,
            outputs = { if (routeThrows) throw IllegalStateException("audio service") else RouteSnapshot(types, active) },
            buzz = { buzzes += it; "ok" },
            speak = { spoken += it },
            log = { e, f -> logs += e to f },
        )
    }

    @Test
    fun `on the speaker nothing is spoken`() {
        val r = Rig(types = listOf(OutputDevice(AudioDeviceInfo.TYPE_BUILTIN_SPEAKER)))
        assertFalse(r.feedback.speakIfHeadset("Bench press, 8 reps, 60 kilos"))
        assertTrue(r.spoken.isEmpty())
    }

    @Test
    fun `on a headset it speaks, and the spoken text is not logged`() {
        val r = Rig(types = listOf(OutputDevice(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, VoiceRoute.CLASS_HEADPHONES)))
        assertTrue(r.feedback.speakIfHeadset("secretbench 8 reps"))
        assertEquals(listOf("secretbench 8 reps"), r.spoken)
        assertTrue(r.logs.none { "secretbench" in "${it.first} ${it.second}" })
    }

    @Test
    fun `blank text and a route lookup that throws are never spoken`() {
        assertFalse(Rig(types = listOf(OutputDevice(AudioDeviceInfo.TYPE_WIRED_HEADSET))).feedback.speakIfHeadset("  "))
        val r = Rig(types = listOf(OutputDevice(AudioDeviceInfo.TYPE_WIRED_HEADSET)), routeThrows = true)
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
        val r = Rig(enabled = false, types = listOf(OutputDevice(AudioDeviceInfo.TYPE_WIRED_HEADSET)))
        r.feedback.logged()
        r.feedback.missed()
        assertFalse(r.feedback.speakIfHeadset("hello"))
        assertTrue(r.buzzes.isEmpty())
        assertTrue(r.spoken.isEmpty())
    }
}
