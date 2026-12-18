package app.gymsupreme.core.strain

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The provider's checks with no Android types: payload (contract v1,
 * test/fixtures/session_strain_v1.json; mirrors lib/app/session_strain.dart) and caller.
 * The cases below are the fixture's, by name; [fixtureCaseNamesMatch] fails when the fixture
 * gains or loses one so this list cannot drift.
 */
class SessionStrainsTest {
    private val now = 1766044100L

    private fun good(vararg over: Pair<String, Any?>): Map<String, Any?> {
        val m = mutableMapOf<String, Any?>(
            "v" to 1,
            "app" to "run",
            "id" to "run-0001-abcd",
            "start_ts" to 1766040000L,
            "end_ts" to 1766043600L,
            "strain" to 11.4,
            "covered" to 0.99,
            "avg_hr" to 142,
            "final" to true,
            "scored_at" to 1766044000L,
            "sent_at" to 1766044001L,
        )
        for ((k, v) in over) if (v == null) m.remove(k) else m[k] = v
        return m
    }

    private fun parse(m: Map<String, Any?>, requireApp: String? = null) =
        SessionStrains.parse(m, now, requireApp)

    @Test
    fun `fixture cases that must be accepted`() {
        assertNotNull(parse(good()), "run_final")
        assertNotNull(parse(good("strain" to 9.0, "covered" to 0.85, "final" to false)), "run_partial")
        assertNotNull(parse(good("avg_hr" to null)), "run_no_avg_hr")
        assertNotNull(parse(good("app" to "gym", "id" to "gym-0001-abcd")), "gym_final")
    }

    @Test
    fun `fixture cases that must be refused`() {
        assertNull(parse(good("covered" to 0.79)), "covered_too_low")
        assertNull(parse(good("strain" to 21.5)), "strain_over_21")
        assertNull(parse(good("strain" to "NaN")), "strain_nan (the fixture's string)")
        assertNull(parse(good("end_ts" to 1766039000L)), "end_before_start")
        assertNull(parse(good("v" to 2)), "bad_version")
        assertNull(parse(good("id" to "a b")), "bad_id")
        assertNull(parse(good("final" to null)), "missing_final")
        assertNull(parse(good("scored_at" to 4102444800L)), "future_scored_at")
    }

    @Test
    fun `accepted values come through exactly`() {
        val r = parse(good("app" to "gym", "id" to "gym-0001-abcd"))!!
        assertEquals("gym", r.app)
        assertEquals("gym-0001-abcd", r.id)
        assertEquals(11.4, r.strain)
        assertEquals(0.99, r.covered)
        assertEquals(142L, r.avgHr)
        assertTrue(r.isFinal)
        assertEquals(1766044000L, r.scoredAt)
    }

    @Test
    fun `the gym receiver drops a payload meant for run`() {
        assertNotNull(parse(good()))
        assertNull(parse(good(), requireApp = "gym"))
        assertNotNull(parse(good("app" to "gym", "id" to "gym-0001-abcd"), requireApp = "gym"))
    }

    @Test
    fun `real NaN and infinity are refused`() {
        for (bad in listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)) {
            assertNull(parse(good("strain" to bad)))
            assertNull(parse(good("covered" to bad)))
        }
    }

    @Test
    fun `strain and covered bounds`() {
        assertNotNull(parse(good("strain" to 0.0)))
        assertNotNull(parse(good("strain" to 21.0)))
        assertNull(parse(good("strain" to -0.1)))
        assertNull(parse(good("strain" to 21.01)))
        assertNotNull(parse(good("covered" to 0.8)))
        assertNotNull(parse(good("covered" to 1.0)))
        assertNull(parse(good("covered" to 1.01)))
    }

    @Test
    fun `v must be an integer and negative zero reads as zero`() {
        assertNull(parse(good("v" to 1.0)))
        assertNull(parse(good("v" to 1L)), "v is an Int")
        assertNull(parse(good("sent_at" to 0L)))
        val z = parse(good("strain" to -0.0))!!
        assertEquals("0.0", z.strain.toString())
    }

    @Test
    fun `avg_hr is optional, an integer, 30 to 250`() {
        assertNotNull(parse(good("avg_hr" to 30)))
        assertNotNull(parse(good("avg_hr" to 250)))
        assertNull(parse(good("avg_hr" to 142L)), "avg_hr is an Int")
        assertNull(parse(good("avg_hr" to 29)))
        assertNull(parse(good("avg_hr" to 251)))
        assertNull(parse(good("avg_hr" to 142.5)))
        assertNull(parse(good("avg_hr" to "x")))
    }

    @Test
    fun `window is at most 24 hours`() {
        assertNotNull(SessionStrains.parse(good("end_ts" to 1766040000L + 86400), now + 90000, null))
        assertNull(SessionStrains.parse(good("end_ts" to 1766040000L + 86401), now + 90000, null))
    }

    @Test
    fun `skew is 300 seconds on every timestamp`() {
        assertNotNull(parse(good("sent_at" to now + 300)))
        assertNull(parse(good("sent_at" to now + 301)))
        assertNotNull(parse(good("scored_at" to now + 300)))
        assertNull(parse(good("scored_at" to now + 301)))
        assertNotNull(parse(good("end_ts" to now + 300)))
        assertNull(parse(good("end_ts" to now + 301)))
        assertNull(parse(good("start_ts" to now + 301, "end_ts" to now + 400)))
    }

    @Test
    fun `wrong types are refused, not coerced`() {
        assertNull(parse(good("final" to "true")))
        assertNull(parse(good("start_ts" to "1766040000")))
        assertNull(parse(good("strain" to "11.4")))
        assertNull(parse(good("id" to 7)))
        assertNull(parse(good("app" to "other")))
    }

    @Test
    fun `json carries the wire keys Dart decodes again`() {
        val j = parse(good("app" to "gym", "id" to "gym-0001-abcd"))!!.toJson()
        for (k in listOf("\"v\":1", "\"app\":\"gym\"", "\"id\":\"gym-0001-abcd\"", "\"start_ts\":1766040000",
            "\"end_ts\":1766043600", "\"strain\":11.4", "\"covered\":0.99", "\"avg_hr\":142",
            "\"final\":true", "\"scored_at\":1766044000", "\"sent_at\":1766044001")) {
            assertTrue(j.contains(k), "$k in $j")
        }
        assertFalse(parse(good("avg_hr" to null))!!.toJson().contains("avg_hr"))
    }

    @Test
    fun `caller must be Health Supreme itself, signed by its release cert only`() {
        val hs = SessionStrains.HS_PACKAGE
        val cert = "e69b802ea5b499d3bd8304c299625ebee56ef9988587fb0f2008b2c2af8b854c"
        assertEquals("xyz.taiaroa.healthsupreme", hs)
        assertTrue(SessionStrains.callerAllowed(listOf(hs)) { setOf(cert) })
        // Debug-signed, unknown cert, unreadable cert: refused.
        assertFalse(SessionStrains.callerAllowed(listOf(hs)) { setOf("00".repeat(32)) })
        assertFalse(SessionStrains.callerAllowed(listOf(hs)) { null })
        assertFalse(SessionStrains.callerAllowed(listOf(hs)) { emptySet() })
        // A second signer that is not allowed taints the package.
        assertFalse(SessionStrains.callerAllowed(listOf(hs)) { setOf(cert, "11".repeat(32)) })
        // Other packages: no prefix match, no shared uid carrying an extra package in.
        assertFalse(SessionStrains.callerAllowed(listOf("xyz.taiaroa.healthsupreme.evil")) { setOf(cert) })
        assertFalse(SessionStrains.callerAllowed(listOf("app.runsupreme")) { setOf(cert) })
        assertFalse(SessionStrains.callerAllowed(listOf(hs, "com.other")) { setOf(cert) })
        assertFalse(SessionStrains.callerAllowed(emptyList()) { setOf(cert) })
    }

    @Test
    fun `the allowlist holds exactly the release cert`() {
        assertEquals(
            setOf("e69b802ea5b499d3bd8304c299625ebee56ef9988587fb0f2008b2c2af8b854c"),
            SessionStrains.HS_CERTS,
        )
    }

    @Test
    fun fixtureCaseNamesMatch() {
        val f = listOf("../../test/fixtures/session_strain_v1.json", "test/fixtures/session_strain_v1.json").map(::File).firstOrNull { it.exists() }
            ?: error("missing fixture (cwd ${File(".").absolutePath})")
        val names = Regex("\"name\":\\s*\"([a-z_0-9]+)\"").findAll(f.readText()).map { it.groupValues[1] }.toList()
        assertEquals(
            listOf("run_final", "run_partial", "run_no_avg_hr", "gym_final", "covered_too_low", "strain_over_21",
                "strain_nan", "end_before_start", "bad_version", "bad_id", "missing_final", "future_scored_at"),
            names,
        )
    }
}
