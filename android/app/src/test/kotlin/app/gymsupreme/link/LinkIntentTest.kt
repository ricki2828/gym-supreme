package app.gymsupreme.link

import app.gymsupreme.LinkIntent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LinkIntentTest {
    private val view = "android.intent.action.VIEW"
    private val link = "gymsupreme://today"

    @Test
    fun acceptsOnlyAFreshViewOfOurScheme() {
        assertEquals(link, LinkIntent.accept(view, link, 0))
        assertNull(LinkIntent.accept("android.intent.action.MAIN", link, 0))
        assertNull(LinkIntent.accept(view, "runsupreme://start", 0))
        assertNull(LinkIntent.accept(view, null, 0))
        // Replayed from Recents.
        assertNull(LinkIntent.accept(view, link, 0x00100000))
        assertNull(LinkIntent.accept(view, "gymsupreme://workout/" + "a".repeat(500), 0))
    }
}
