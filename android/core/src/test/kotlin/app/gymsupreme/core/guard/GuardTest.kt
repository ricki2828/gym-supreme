package app.gymsupreme.core.guard

import app.gymsupreme.core.ble.resolveDevice
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class GuardTest {
    private val alias = "app.gymsupreme.SelfTest"

    @Test
    fun `dogfood honours extras only through the shell-only alias`() {
        assertTrue(SelfTestGate.honours("app.gymsupreme.dogfood", alias))
        assertTrue(SelfTestGate.honours("app.gymsupreme.debug", alias))
        assertFalse(SelfTestGate.honours("app.gymsupreme.dogfood", "app.gymsupreme.MainActivity"), "any app can start MainActivity")
        assertFalse(SelfTestGate.honours("app.gymsupreme.dogfood", null))
        assertFalse(SelfTestGate.honours("app.gymsupreme", alias), "never play")
    }

    @Test
    fun `a refused service start is reported, not thrown to the caller`() {
        var refused: Exception? = null
        val thrown = runCatching { guardedStart({ throw IllegalStateException("not allowed") }, { refused = it }) }.exceptionOrNull()
        assertNull(thrown)
        assertEquals("not allowed", refused?.message)
    }

    @Test
    fun `permission replies wait for the dialog and answer exactly once`() {
        val pending = PendingReply()
        var first = 0
        var second = 0
        pending.open { first++ }
        pending.open { second++ }
        assertEquals(0 to 0, first to second, "nothing is answered while the dialog is open")
        pending.resolve()
        pending.resolve()
        assertEquals(1 to 1, first to second)
    }

    @Test
    fun `connect prefers the hunted then the scanned device object`() {
        assertEquals("hunted", resolveDevice("hunted", "scanned") { "rebuilt" })
        assertEquals("scanned", resolveDevice(null, "scanned") { "rebuilt" })
        assertEquals("rebuilt", resolveDevice<String>(null, null) { "rebuilt" })
    }
}
