package app.gymsupreme.voice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The TTS start-up race, and the microphone permission decision. */
class ReadbackGateAndMicGateTest {
    private class Rig(var headset: Boolean) {
        val said = mutableListOf<String>()
        val gate = ReadbackGate({ headset }) { said += it }
    }

    @Test
    fun `held text is spoken when TTS is ready and the route is still a headset`() {
        val r = Rig(headset = true)
        r.gate.hold("8 reps")
        assertTrue(r.said.isEmpty())
        r.gate.ready()
        assertEquals(listOf("8 reps"), r.said)
        r.gate.ready()
        assertEquals("spoken once", 1, r.said.size)
    }

    @Test
    fun `the route changed to the speaker while TTS started - nothing is spoken`() {
        val r = Rig(headset = true)
        r.gate.hold("8 reps")
        r.headset = false
        r.gate.ready()
        assertTrue(r.said.isEmpty())
    }

    @Test
    fun `a failed TTS start drops the text, and a ready engine re-checks every time`() {
        val r = Rig(headset = true)
        r.gate.hold("x")
        r.gate.failed()
        r.gate.ready()
        assertTrue(r.said.isEmpty())
        assertTrue(r.gate.speakNow("y"))
        r.headset = false
        assertFalse(r.gate.speakNow("z"))
        assertEquals(listOf("y"), r.said)
    }

    @Test
    fun `pause drops the held text so nothing fires after it`() {
        val r = Rig(headset = true)
        r.gate.hold("8 reps")
        r.gate.failed() // HeadsetSpeaker.dropPending
        r.gate.ready()
        assertTrue(r.said.isEmpty())
    }

    private fun decide(
        enabled: Boolean = true,
        granted: Boolean = false,
        askedBefore: Boolean = false,
        showRationale: Boolean = false,
        requestOpen: Boolean = false,
    ) = MicPermissionGate.decide(enabled, granted, askedBefore, showRationale, requestOpen)

    @Test
    fun `flag off - false and nothing asked, whatever else is true`() {
        assertEquals(MicPermissionGate.Action.DENY_FLAG_OFF, decide(enabled = false))
        assertEquals(MicPermissionGate.Action.DENY_FLAG_OFF, decide(enabled = false, granted = true))
        assertEquals(MicPermissionGate.Action.DENY_FLAG_OFF, decide(enabled = false, askedBefore = false))
    }

    @Test
    fun `granted answers true without asking`() {
        assertEquals(MicPermissionGate.Action.GRANTED, decide(granted = true, askedBefore = true))
    }

    @Test
    fun `first time asks, once`() {
        assertEquals(MicPermissionGate.Action.ASK, decide())
    }

    @Test
    fun `asked before and Android will not show the dialog - false without asking, never a loop`() {
        assertEquals(MicPermissionGate.Action.BLOCKED, decide(askedBefore = true, showRationale = false))
    }

    @Test
    fun `asked before but Android still wants to explain - ask again`() {
        assertEquals(MicPermissionGate.Action.ASK, decide(askedBefore = true, showRationale = true))
    }

    @Test
    fun `a request still open is pending, not blocked`() {
        assertEquals(MicPermissionGate.Action.PENDING, decide(askedBefore = true, requestOpen = true))
    }

    @Test
    fun `only an explicit refusal is remembered`() {
        fun after(before: Boolean = false, granted: Boolean = false, cancelled: Boolean = false, rationale: Boolean = false) =
            MicPermissionGate.deniedAfter(before, granted, cancelled, rationale)
        assertEquals("Don't allow", true, after(rationale = true))
        assertEquals("second Don't allow: no rationale any more", true, after(before = true))
        assertEquals("dialog dismissed on the first ask", false, after())
        assertEquals("interrupted", false, after(cancelled = true))
        assertEquals("a grant, one-time included, clears it", false, after(before = true, granted = true))
    }

    @Test
    fun `a request already open fails already_pending`() {
        assertEquals(MicPermissionGate.Action.PENDING, decide(requestOpen = true))
    }
}
