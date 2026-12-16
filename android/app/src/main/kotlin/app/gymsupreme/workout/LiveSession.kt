package app.gymsupreme.workout

import android.content.Context
import android.content.SharedPreferences
import android.util.Log
import app.gymsupreme.core.journal.FinishStamp
import app.gymsupreme.core.journal.Journal
import app.gymsupreme.core.journal.SnapshotView
import app.gymsupreme.core.json.Json
import app.gymsupreme.core.json.JsonException
import app.gymsupreme.core.json.JsonWriter
import app.gymsupreme.core.selfcheck.AppDoneRecorder
import app.gymsupreme.core.session.LockReducer

/**
 * The live workout's native side (t3x 23-Nov ruling on t5v's proposal; plan 6.2, 7). Dart runs the
 * transitions in cut 1 and submits each whole snapshot; this object is the journal's only writer
 * and the rev authority, and drives [WorkoutService] (rest alert + notification) from what it
 * accepts. Pigeon calls land here (lane A wires them). Main thread only.
 *
 * Lifecycle: the service starts only from the visible activity (every call here comes from Dart
 * in the activity) and is not sticky, so crash-safe resume is "a journal found on next open":
 * [readPending] returns its last good snapshot; Dart offers Resume, or stores a finished one and
 * calls [delete]. Pause keeps the journal and stops the service.
 */
class LiveSession private constructor(private val context: Context) {
    class Refused(val code: String, message: String) : Exception(message)

    private val store = JournalStore(context)
    private val prefs: SharedPreferences = context.getSharedPreferences("gymsupreme.journal", Context.MODE_PRIVATE)
    private var head: Journal.Head? = null
    private var loaded = false

    /** Self-checks: in-app Done and undo, from the accepted snapshots (kept in memory, see the class). */
    private val recorder = AppDoneRecorder(
        readLast = { store.read().lastLine },
        done = { SelfCheckLog.lock(context, 1L, "applied", it, 0L, fromApp = true) },
        undone = { SelfCheckLog.lock(context, 4L, "applied", it, 0L, fromApp = true) },
        onError = { Log.w(SpikeLog.TAG, "self-check app Done compare failed: $it") },
    )

    /** Snapshots the service accepted or wrote, for Dart's stream (cut 2: lock-screen changes). */
    var onSnapshot: ((String) -> Unit)? = null

    private fun current(): Journal.Head? {
        if (!loaded) {
            loaded = true
            val r = inspect()
            head = r.last
            recorder.remember(r.lastLine) // one read for both: a cold submit needs no second one
        }
        return head
    }

    /** Reads the journal; counts corrupt lines and torn tails once per workout; quarantines an unreadable file. */
    private fun inspect(): Journal.Read {
        val r = store.read()
        val last = r.last
        if (last == null) {
            if (store.file.exists() && store.file.length() > 0) {
                val aside = store.quarantine()
                if (aside == null) store.file.delete()
                NativeCounters.add(context, NativeCounters.JOURNALS_LOST)
                SpikeLog.write(context, SpikeLog.line("journal_lost").put("corrupt_lines", r.corruptLines).put("torn_tail", r.tornTail).put("moved_to", aside))
            }
            return r
        }
        // A crash mid-write left half a line: cut it off so the next append starts a clean line.
        if (r.tornTail) store.truncateTornTail()
        val key = "counted:${last.uuid}"
        val counted = prefs.getString(key, null)
        val sig = "${r.corruptLines}/${r.tornTail}"
        if (counted != sig && (r.corruptLines > 0 || r.tornTail)) {
            val prev = counted?.split('/')
            val prevCorrupt = prev?.getOrNull(0)?.toIntOrNull() ?: 0
            val prevTorn = prev?.getOrNull(1) == "true"
            NativeCounters.add(context, NativeCounters.JOURNAL_CORRUPT_LINES, (r.corruptLines - prevCorrupt).coerceAtLeast(0).toLong())
            if (r.tornTail && !prevTorn) NativeCounters.add(context, NativeCounters.JOURNAL_TORN_TAILS)
            prefs.edit().putString(key, sig).apply()
            SpikeLog.write(context, SpikeLog.line("journal_damage").put("uuid", last.uuid).put("corrupt_lines", r.corruptLines).put("torn_tail", r.tornTail))
        }
        return r
    }

    /** Start a workout: rev 0. Refused while any journal is still present (resume goes through [submit]). */
    fun start(json: String): Long {
        val cur = current()
        if (cur != null && cur.finished) throw Refused("finish_pending", "workout ${cur.uuid} is finished but not stored yet; store it, then deleteJournal")
        val r = Journal.submit(json, 0, cur, isStart = true)
        if (r is Journal.Submit.Rejected) throw Refused(r.code, r.message)
        r as Journal.Submit.Accepted
        store.append(r.line)
        head = r.head
        recorder.remember(r.line) // a new workout: nothing to compare with, nothing to log
        SpikeLog.write(context, SpikeLog.line("session_start").put("uuid", r.head.uuid))
        apply(r.snapshot, r.line)
        return r.head.rev
    }

    /** One whole snapshot from Dart against [baseRev]. Returns the new rev after fsync. */
    fun submit(json: String, baseRev: Long): Long {
        val r = Journal.submit(json, baseRev, current(), isStart = false)
        if (r is Journal.Submit.Rejected) throw Refused(r.code, r.message)
        r as Journal.Submit.Accepted
        // append -> remember -> apply -> compare, in that order (see AppDoneRecorder.accept).
        recorder.accept(
            r.line,
            append = {
                store.append(r.line)
                head = r.head
            },
            apply = { apply(r.snapshot, r.line) },
        )
        return r.head.rev
    }

    /** The journal head's rev, or null (self-test). */
    fun headRev(): Long? = current()?.rev

    data class LockOutcome(val outcome: String, val newRev: Long? = null) {
        val applied get() = outcome == "applied"
    }

    /**
     * A lock-screen Done / +1 rep / Skip rest (0.3 cut L1) built at journal rev [rev]. Applied only
     * while a session-mode service runs (this never starts one: the snapshot it writes is active,
     * so [apply] just updates the running service) and only when [rev] is still the journal head;
     * anything else is a no-op. The result is journalled as rev + 1 like a Dart submit, and goes
     * to Dart's snapshot stream if Flutter is attached.
     */
    fun lockAction(action: LockReducer.Action, setId: String?, rev: Long): LockOutcome {
        val st = WorkoutService.status
        if (!st.running || st.mode != WorkoutService.MODE_SESSION || WorkoutService.instance == null) return LockOutcome("no_session")
        val cur = current() ?: return LockOutcome("no_journal")
        if (cur.finished) return LockOutcome("finished")
        if (rev != cur.rev) return LockOutcome("stale_rev")
        val line = recorder.lastLine() ?: return LockOutcome("no_journal")
        return when (val r = LockReducer.apply(Json.parseObject(line), action, setId, System.currentTimeMillis())) {
            is LockReducer.Result.NoOp -> LockOutcome("noop:${r.reason}")
            is LockReducer.Result.Applied -> {
                val newRev = submit(JsonWriter.write(r.snapshot), cur.rev)
                LockOutcome("applied", newRev)
            }
        }
    }

    /**
     * Stops the service and its alerts; the journal stays for Resume. Dart submits the paused
     * snapshot first (which already stops the service), so this is idempotent while an unfinished
     * journal exists; `not_running` only when there is none.
     */
    fun pause() {
        val cur = current()
        if (cur == null || cur.finished) throw Refused("not_running", "no workout in progress")
        WorkoutService.cancelPendingStart()
        WorkoutService.instance?.endSession("pause")
        SpikeLog.write(context, SpikeLog.line("session_pause").put("uuid", head?.uuid))
    }

    /**
     * Finish (plan 7, B1): writes `finished=true` (and `ended_at_ms` if Dart left it null) as the
     * next rev, fsyncs, stops the service, then returns that snapshot. Dart upserts it into
     * SQLite in one transaction and only then calls [delete].
     */
    fun finish(): String {
        val cur = current() ?: throw Refused("not_running", "no workout in progress")
        val line = recorder.lastLine() ?: throw Refused("not_running", "journal unreadable")
        if (cur.finished) {
            WorkoutService.cancelPendingStart()
            WorkoutService.instance?.endSession("finish")
            onSnapshot?.invoke(line)
            return line
        }
        val out = JsonWriter.write(FinishStamp.stamp(Json.parseObject(line), System.currentTimeMillis()))
        val r = Journal.submit(out, cur.rev, cur, isStart = false)
        if (r is Journal.Submit.Rejected) throw Refused(r.code, r.message)
        store.append(out)
        recorder.remember(out)
        head = (r as Journal.Submit.Accepted).head
        WorkoutService.cancelPendingStart()
        WorkoutService.instance?.endSession("finish")
        SpikeLog.write(context, SpikeLog.line("session_finish").put("uuid", cur.uuid).put("rev", cur.rev + 1))
        onSnapshot?.invoke(out)
        return out
    }

    /** The last good snapshot of a journal left by an earlier run (resume or store), or null. */
    fun readPending(): String? {
        loaded = true
        val r = inspect()
        head = r.last
        recorder.remember(r.lastLine)
        return r.lastLine
    }

    /**
     * Dart stored workout [uuid]; the journal goes. False if the journal is another workout's.
     * Every refusal, mismatch or IO failure counts in `journal_delete_failed` with its code in the
     * log (t3x 23-Nov): a journal that will not go blocks every later Start with finish_pending.
     */
    fun delete(uuid: String): Boolean {
        val ok = try {
            deleteChecked(uuid)
        } catch (e: Refused) {
            deleteFailed(uuid, e.code, e.message)
            throw e
        } catch (e: Exception) {
            deleteFailed(uuid, "io_error", "${e.javaClass.simpleName}: ${e.message}")
            throw Refused("io_error", "could not delete the journal: ${e.message}")
        }
        if (!ok) deleteFailed(uuid, "wrong_workout", "journal belongs to ${head?.uuid}")
        return ok
    }

    private fun deleteFailed(uuid: String, code: String, message: String?) {
        NativeCounters.add(context, NativeCounters.JOURNAL_DELETE_FAILED)
        SpikeLog.write(context, SpikeLog.line("journal_delete_failed").put("uuid", uuid).put("code", code).put("message", message))
    }

    private fun deleteChecked(uuid: String): Boolean {
        val cur = current()
        if (cur != null && cur.uuid == uuid && !cur.finished && WorkoutService.status.running) {
            throw Refused("still_running", "finish or pause before deleting the journal")
        }
        val ok = store.deleteIf(uuid)
        if (ok) {
            WorkoutService.cancelPendingStart()
            head = null
            recorder.remember(null)
            prefs.edit().remove("counted:$uuid").apply()
            // T1: the workout's fired cues and rests go with its journal.
            FiredFileStore.get(context).clear(uuid)
        }
        SpikeLog.write(context, SpikeLog.line("journal_delete").put("uuid", uuid).put("ok", ok))
        return ok
    }

    /** Native counters plus the last timer block's cue log (T1), for Diagnostics and the export. */
    fun counters(): Map<String, Long> = NativeCounters.all(context) + (if (Features.timers) CueLog.all(context) else emptyMap()) + SelfCheckLog.all(context)

    /** An accepted snapshot: start or update the service from the visible activity, or stop it on pause. */
    private fun apply(snapshot: Map<String, Any?>, line: String) {
        val view = try {
            SnapshotView.of(snapshot)
        } catch (e: JsonException) {
            SpikeLog.write(context, SpikeLog.line("snapshot_view_error").put("message", e.message))
            null
        }
        if (view != null) {
            if (view.paused) {
                WorkoutService.cancelPendingStart()
                WorkoutService.instance?.endSession("pause")
            } else {
                WorkoutService.session(context, view)
            }
        }
        onSnapshot?.invoke(line)
    }

    companion object {
        private var instance: LiveSession? = null

        fun get(context: Context): LiveSession = instance ?: LiveSession(context.applicationContext).also { instance = it }
    }
}
