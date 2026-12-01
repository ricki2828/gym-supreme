package app.gymsupreme.core.journal

import app.gymsupreme.core.json.long
import app.gymsupreme.core.json.longOrNull
import app.gymsupreme.core.json.objList
import app.gymsupreme.core.json.objOrNull
import app.gymsupreme.core.json.str
import app.gymsupreme.core.json.strOrNull
import app.gymsupreme.core.rest.RestSpec
import app.gymsupreme.core.session.LockReducer
import app.gymsupreme.core.timer.BlockCue
import app.gymsupreme.core.timer.TimerBlockSpec

/**
 * What the service needs from a snapshot (schema v1, `packages/gym_engine/lib/src/snapshot.dart`,
 * `contracts/session_snapshot.md`): the running rest, whether the workout is paused, and the
 * notification lines (R3: exercise, set n of m, the load and reps Done will log, rest countdown).
 * Everything else in the snapshot passes through untouched.
 */
data class SnapshotView(
    val paused: Boolean,
    val rest: RestSpec?,
    /** Null when every set is done or skipped. */
    val current: Current?,
    val setsDone: Int,
    val setsTotal: Int,
    /** The snapshot's rev: lock-screen actions carry it and are dropped when it is stale (L1). */
    val rev: Long = -1,
    /** [current]'s set id, for lock-screen Done / +1 rep. */
    val currentSetId: String? = null,
    /** Whether Done / +1 rep may be offered for [current] ([LockReducer.eligible]). */
    val lockEligible: Boolean = false,
    /** The snapshot's workout_uuid (the durable fired-cue store is per workout). */
    val workoutUuid: String? = null,
    /**
     * Started timer blocks on pending sets (cut T1): anchor set and cues left. Any pending set, not
     * only [current]. Read leniently: a malformed block is left out (and counted in
     * [badBlocks]) instead of failing the whole view, so the rest alert keeps working.
     */
    val blocks: List<TimerBlockSpec> = emptyList(),
    val badBlocks: Int = 0,
    /** Sets with state `done` only (a skipped set is handled, not logged): the "N sets" text. */
    val setsLogged: Int = 0,
) {
    data class Current(
        val exerciseName: String,
        val setNumber: Int,
        val setCount: Int,
        val loadG: Long?,
        val reps: Long?,
        val loadKind: String,
        val unilateral: Boolean,
        val timed: Boolean = false,
    )

    /** "10 × 22.5 kg ea", "12 reps", "0:45", "Set starting weight in the app" (cold start). */
    fun doneLine(): String? {
        val c = current ?: return null
        val unit = if (c.timed) "timed" else c.loadKind
        val loaded = unit != "timed" && unit != "bodyweight" && unit != "distance"
        if (loaded && c.loadG == null) return "Set starting weight in the app"
        return formatSet(c.reps, c.loadG, unit, c.unilateral)
    }

    companion object {
        fun of(s: Map<String, Any?>): SnapshotView {
            val paused = s.strOrNull("state") == "paused"
            val rest = s.objOrNull("rest")?.let { RestSpec(it.str("set_id"), it.long("ends_at_wall_ms"), it.long("duration_ms")) }
            var current: Current? = null
            var currentSetId: String? = null
            var lockEligible = false
            var done = 0
            var logged = 0
            var total = 0
            val blocks = ArrayList<TimerBlockSpec>()
            var badBlocks = 0
            for (e in s.objList("exercises")) {
                val sets = e.objList("sets")
                sets.forEachIndexed { i, set ->
                    total++
                    val state = set.strOrNull("state")
                    if (state == "pending") {
                        val b = block(set)
                        if (b === BAD) badBlocks++ else if (b != null) blocks.add(b)
                    }
                    if (state == "done") logged++
                    if (state != "pending") {
                        done++
                    } else if (current == null) {
                        currentSetId = set.strOrNull("set_id")
                        lockEligible = LockReducer.eligible(e, set)
                        current = Current(
                            exerciseName = e.str("name"),
                            setNumber = (set.longOrNull("set_ordinal") ?: (i + 1).toLong()).toInt(),
                            setCount = sets.size,
                            loadG = set.longOrNull("target_load_g"),
                            reps = set.longOrNull("target_reps"),
                            loadKind = e.strOrNull("load_kind") ?: "",
                            unilateral = e["unilateral"] as? Boolean ?: false,
                            timed = set.strOrNull("kind") == "timed",
                        )
                    }
                }
            }
            return SnapshotView(
                paused, rest, current, done, total, s.longOrNull("rev") ?: -1, currentSetId, lockEligible,
                s.strOrNull("workout_uuid"), blocks, badBlocks, logged,
            )
        }

        private val BAD = TimerBlockSpec("", -1, 0, emptyList())

        /**
         * A pending set's started block: null when it has none, is not started (anchor null) or has
         * no cues left (paused, finished); [BAD] when it is malformed. Every number is an integer
         * (contract: no floats anywhere).
         */
        private fun block(set: Map<String, Any?>): TimerBlockSpec? {
            val b = set["block"] as? Map<*, *> ?: return null
            val anchor = b["started_at_wall_ms"] ?: return null
            val cues = b["cues"] as? List<*> ?: return BAD
            if (cues.isEmpty()) return null
            val setId = set["set_id"] as? String ?: return BAD
            if (anchor !is Long) return BAD
            val run = when (val r = b["run"]) {
                null -> 0L
                is Long -> r
                else -> return BAD
            }
            val out = ArrayList<BlockCue>(cues.size)
            for (c in cues) {
                val m = c as? Map<*, *> ?: return BAD
                val index = m["index"] as? Long ?: return BAD
                val at = m["at_ms"] as? Long ?: return BAD
                if (index < 0 || index > Int.MAX_VALUE || at < 0) return BAD
                out.add(BlockCue(index.toInt(), at, m["kind"] as? String ?: "", m["label"] as? String ?: ""))
            }
            return TimerBlockSpec(setId, run, anchor, out)
        }

        /**
         * The one set notation (U40), twin of gym_engine formatSet: "10 × 22.5 kg ea", "10 × 40 kg",
         * "12 reps", "12 × bodyweight + 10 kg", "0:45". Pinned by setformat_v1_vectors.json, which the
         * Dart test reads too. [kind] is the snapshot load kind ("dumbbell", "stack", "bodyweight", "timed", ...).
         */
        fun formatSet(reps: Long?, loadG: Long?, kind: String, unilateral: Boolean = false): String {
            val each = kind == "dumbbell" || (unilateral && kind != "timed" && kind != "distance")
            return when (kind) {
                "timed", "distance" -> {
                    if (reps == null) return "Timed"
                    val t = clock(reps)
                    if (loadG == null || loadG == 0L) t else "$t · ${kg(loadG)}"
                }
                "stack", "barbell", "plates", "dumbbell" -> loaded(reps, loadG, each)
                else -> {
                    if (unilateral) return loaded(reps, loadG, true)
                    val added = if (loadG == null || loadG == 0L) null else "+ " + kg(loadG)
                    when {
                        added == null -> if (reps == null) "bodyweight" else "$reps reps"
                        reps == null -> "bodyweight $added"
                        else -> "$reps × bodyweight $added"
                    }
                }
            }
        }

        private fun loaded(reps: Long?, loadG: Long?, each: Boolean): String {
            if (loadG == null) return if (reps == null) "" else "$reps reps"
            val load = kg(loadG) + (if (each) " ea" else "")
            return if (reps == null) load else "$reps × $load"
        }

        /** Seconds as m:ss (h:mm:ss from an hour). */
        private fun clock(seconds: Long): String {
            val s = if (seconds < 0) 0 else seconds
            val ss = (s % 60).toString().padStart(2, '0')
            if (s < 3600) return "${s / 60}:$ss"
            return "${s / 3600}:${((s % 3600) / 60).toString().padStart(2, '0')}:$ss"
        }

        /** Grams to "22.5 kg" / "21.25 kg" / "20 kg": up to two decimals, trailing zeros trimmed. */
        fun kg(g: Long): String {
            val hundredths = Math.round(g / 10.0)
            val sign = if (hundredths < 0) "-" else ""
            val a = Math.abs(hundredths)
            val whole = a / 100
            val frac = (a % 100).toString().padStart(2, '0').trimEnd('0')
            return if (frac.isEmpty()) "$sign$whole kg" else "$sign$whole.$frac kg"
        }
    }
}
