package app.gymsupreme.core.journal

import app.gymsupreme.core.json.Json
import app.gymsupreme.core.rest.RestSpec
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SnapshotViewTest {
    private fun set(id: String, state: String, load: Long?, reps: Long?, ordinal: Int = 1) =
        """{"set_id":"$id","set_ordinal":$ordinal,"kind":"reps","target_load_g":${load ?: "null"},"target_reps":${reps ?: "null"},"state":"$state","load_g":null,"reps":null,"completion":null,"source":null,"started_at_ms":null,"ended_at_ms":null,"offset_ms":null,"block":null}"""

    private fun ex(name: String, kind: String, vararg sets: String) =
        """{"exercise_id":"x","name":"$name","load_kind":"$kind","unilateral":false,"rest_s":90,"rep_lo":8,"rep_hi":12,"sets":[${sets.joinToString(",")}]}"""

    private fun snap(state: String, rest: String, vararg exercises: String) = Json.parseObject(
        """{"schema":1,"workout_uuid":"u","rev":3,"app_version":"0.1.0","gym_id":"condo","type_id":"push","muscles":["chest"],"started_at_ms":1,"tz_offset_min":480,"state":"$state","paused_at_ms":null,"paused_total_ms":0,"rest":$rest,"finished":false,"ended_at_ms":null,"exercises":[${exercises.joinToString(",")}]}""",
    )

    @Test
    fun `current is the first pending set with its targets, rest is read`() {
        val v = SnapshotView.of(
            snap(
                "active",
                """{"set_id":"s2","ends_at_wall_ms":1800000090000,"duration_ms":90000}""",
                ex("Dumbbell bench press", "dumbbell", set("s1", "done", 22500, 10, 1), set("s2", "done", 22500, 10, 2), set("s3", "pending", 22500, 10, 3)),
                ex("Cable fly", "stack", set("s4", "pending", 15000, 12)),
            ),
        )
        assertFalse(v.paused)
        assertEquals(RestSpec("s2", 1800000090000, 90000), v.rest)
        assertEquals(SnapshotView.Current("Dumbbell bench press", 3, 3, 22500, 10, "dumbbell", false), v.current)
        assertEquals(2, v.setsDone)
        assertEquals(4, v.setsTotal)
        assertEquals("10 × 22.5 kg each hand", v.doneLine())
    }

    @Test
    fun `skipped counts as handled, paused and no rest, all handled`() {
        val v = SnapshotView.of(snap("paused", "null", ex("Lat pulldown", "stack", set("a", "skipped", 40000, 10, 1), set("b", "done", 40000, 10, 2))))
        assertTrue(v.paused)
        assertNull(v.rest)
        assertNull(v.current)
        assertNull(v.doneLine())
        assertEquals(2, v.setsDone)
    }

    @Test
    fun `done line for stack, bodyweight and cold start`() {
        fun line(kind: String, load: Long?, reps: Long?) = SnapshotView.of(snap("active", "null", ex("E", kind, set("a", "pending", load, reps)))).doneLine()
        assertEquals("10 × 40 kg", line("stack", 40000, 10))
        assertEquals("12 reps", line("bodyweight", null, 12))
        assertEquals("Set starting weight in the app", line("dumbbell", null, 10))
        assertEquals("2.5 kg each hand", line("dumbbell", 2500, null))
        assertEquals("8 × bodyweight + 10 kg", line("bodyweight", 10000, 8))
    }

    @Test
    fun `timed done line shows the target duration (B81)`() {
        val v = SnapshotView.of(snap("active", "null", ex("Plank", "timed", set("a", "pending", null, 45))))
        assertEquals("0:45", v.doneLine())
    }

    @Test
    fun `shared set-format vectors match gym_engine formatSet (U40)`() {
        @Suppress("UNCHECKED_CAST")
        val vectors = Json.parse(File("src/test/fixtures/contract/setformat_v1_vectors.json").readText(Charsets.UTF_8)) as List<Map<String, Any?>>
        assertTrue(vectors.size > 10)
        for (v in vectors) {
            assertEquals(
                v["expected"],
                SnapshotView.formatSet(v["reps"] as Long?, v["loadG"] as Long?, v["kind"] as String),
                v.toString(),
            )
        }
    }

    @Test
    fun `a unilateral flag does not add ea (one-arm cable row reads plain kg)`() {
        val v = SnapshotView.of(
            snap(
                "active", "null",
                """{"exercise_id":"x","name":"Row","load_kind":"stack","unilateral":true,"rest_s":90,"rep_lo":8,"rep_hi":12,"sets":[${set("a", "pending", 15000, 10)}]}""",
            ),
        )
        assertEquals("10 × 15 kg", v.doneLine())
    }

    @Test
    fun `kg shows up to two decimals and trims zeros (B79)`() {
        assertEquals("21.25 kg", SnapshotView.kg(21250))
        assertEquals("22.5 kg", SnapshotView.kg(22500))
        assertEquals("20 kg", SnapshotView.kg(20000))
        assertEquals("2.05 kg", SnapshotView.kg(2050))
        assertEquals("0.5 kg", SnapshotView.kg(500))
        assertEquals("0 kg", SnapshotView.kg(0))
        assertEquals("8 × 21.25 kg each hand", SnapshotView.of(snap("active", "null", ex("E", "dumbbell", set("a", "pending", 21250, 8)))).doneLine())
    }

    @Test
    fun `setsLogged counts done only, setsDone still counts skipped (B80)`() {
        val v = SnapshotView.of(snap("paused", "null", ex("Lat pulldown", "stack", set("a", "skipped", 40000, 10, 1), set("b", "done", 40000, 10, 2))))
        assertEquals(2, v.setsDone)
        assertEquals(1, v.setsLogged)
    }
}
