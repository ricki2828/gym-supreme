package app.gymsupreme.health

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import app.gymsupreme.platform.FlutterError
import app.gymsupreme.platform.HealthApi
import app.gymsupreme.platform.HealthAvailability
import app.gymsupreme.platform.HealthOutcome
import app.gymsupreme.platform.HealthResult
import app.gymsupreme.platform.HealthSession
import app.gymsupreme.platform.HealthStatus
import app.gymsupreme.platform.WeightSample
import app.gymsupreme.platform.WeightStatus
import app.gymsupreme.workout.Features
import app.gymsupreme.workout.SelfCheckLog
import app.gymsupreme.workout.SpikeLog
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.Instant
import java.time.temporal.ChronoUnit

/** Shows Health Connect's permission screen; answers the permissions granted afterwards, or null if one is already open. */
fun interface HealthPrompter {
    fun request(permissions: Set<String>, callback: (Set<String>?) -> Unit)
}

/**
 * Writes finished workouts to Health Connect (0.3 H1, flag `health`, dogfood flavour only: the
 * permission is merged from `src/health/AndroidManifest.xml` only when the build has the flag).
 * Writes workouts; the only read is bodyweight (0.4.1, `READ_WEIGHT`, his own import switch).
 * Permissions are asked only from his tap on a switch, never from the background. His switch lives in this app's own
 * preferences (not in Auto Backup, which copies only the snapshot database). A Health Connect
 * problem never throws to Dart: it comes back as a [HealthOutcome] and a `GymSupreme/service` line.
 */
class HealthApiImpl(
    private val context: Context,
    private val prompter: HealthPrompter,
) : HealthApi {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** Writes and deletes run one at a time, in call order: a fast delete + UNDO lands in that order. */
    private val io = Mutex()

    private val prefs get() = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private var enabled: Boolean
        get() = prefs.getBoolean(KEY_ENABLED, false)
        set(v) {
            prefs.edit().putBoolean(KEY_ENABLED, v).commit()
        }

    private var weightEnabled: Boolean
        get() = prefs.getBoolean(KEY_WEIGHT_ENABLED, false)
        set(v) {
            prefs.edit().putBoolean(KEY_WEIGHT_ENABLED, v).commit()
        }

    /** True when this APK's merged manifest asks for WRITE_EXERCISE. */
    private fun declared(): Boolean = declared(WRITE_EXERCISE)

    private fun declared(permission: String): Boolean = try {
        @Suppress("DEPRECATION")
        val info = context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
        info.requestedPermissions?.contains(permission) == true
    } catch (_: Exception) {
        false
    }

    private fun availability(): HealthAvailability {
        if (!Features.health) return HealthAvailability.FLAG_OFF
        if (!declared()) return HealthAvailability.NOT_DECLARED
        return try {
            when (HealthConnectClient.getSdkStatus(context)) {
                HealthConnectClient.SDK_AVAILABLE -> HealthAvailability.AVAILABLE
                HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> HealthAvailability.NEEDS_UPDATE
                // Android 14+ has it built in: unavailable there means this phone does not support it.
                else -> if (Build.VERSION.SDK_INT >= 34) HealthAvailability.UNSUPPORTED else HealthAvailability.NOT_INSTALLED
            }
        } catch (_: Exception) {
            HealthAvailability.UNSUPPORTED
        }
    }

    private suspend fun granted(): Boolean = try {
        WRITE_EXERCISE in HealthConnectClient.getOrCreate(context).permissionController.getGrantedPermissions()
    } catch (_: Exception) {
        false
    }

    private suspend fun weightGranted(): Boolean = try {
        READ_WEIGHT in HealthConnectClient.getOrCreate(context).permissionController.getGrantedPermissions()
    } catch (_: Exception) {
        false
    }

    private fun weightAvailability(): HealthAvailability {
        val a = availability()
        return if (a == HealthAvailability.AVAILABLE && !declared(READ_WEIGHT)) HealthAvailability.NOT_DECLARED else a
    }

    private suspend fun currentWeightStatus(): WeightStatus {
        val a = weightAvailability()
        val g = a == HealthAvailability.AVAILABLE && weightGranted()
        return WeightStatus(a, g, weightEnabled)
    }

    private fun logWeight(event: String, s: WeightStatus, extra: Map<String, Any?> = emptyMap()) {
        val l = SpikeLog.line(event).put("availability", s.availability.name.lowercase())
            .put("granted", s.granted).put("enabled", s.enabled)
        for ((k, v) in extra) l.put(k, v)
        SpikeLog.write(context, l)
    }

    override fun weightStatus(callback: (Result<WeightStatus>) -> Unit) {
        scope.launch {
            val s = currentWeightStatus()
            logWeight("health_weight_status", s)
            callback(Result.success(s))
        }
    }

    override fun setWeightImport(enabled: Boolean, callback: (Result<WeightStatus>) -> Unit) {
        scope.launch {
            if (!enabled) {
                weightEnabled = false
                val s = currentWeightStatus()
                logWeight("health_weight_permission", s, mapOf("asked" to false, "on" to false))
                callback(Result.success(s))
                return@launch
            }
            if (weightAvailability() != HealthAvailability.AVAILABLE) {
                val s = currentWeightStatus()
                logWeight("health_weight_permission", s, mapOf("asked" to false, "on" to true))
                callback(Result.success(s))
                return@launch
            }
            if (weightGranted()) {
                weightEnabled = true
                val s = currentWeightStatus()
                logWeight("health_weight_permission", s, mapOf("asked" to false, "on" to true))
                callback(Result.success(s))
                return@launch
            }
            SpikeLog.write(context, SpikeLog.line("health_weight_permission_shown"))
            prompter.request(setOf(READ_WEIGHT)) { got ->
                if (got == null) {
                    callback(Result.failure(FlutterError("already_pending", "a Health Connect permission screen is open", null)))
                    return@request
                }
                scope.launch {
                    // Ask Health Connect, not the result intent: BACK after an outside grant reports nothing.
                    val ok = READ_WEIGHT in got || weightGranted()
                    if (ok) weightEnabled = true
                    val s = currentWeightStatus()
                    logWeight("health_weight_permission", s, mapOf("asked" to true, "on" to true))
                    callback(Result.success(s))
                }
            }
        }
    }

    override fun readWeights(sinceEpochMs: Long, callback: (Result<List<WeightSample>>) -> Unit) {
        scope.launch {
            val out = ArrayList<WeightSample>()
            // A gate or Health Connect failure is an ERROR, not an empty list: Dart keeps its
            // watermark on an error, so a failed first read is retried, not lost.
            var failure: String? = null
            try {
                failure = when {
                    weightAvailability() != HealthAvailability.AVAILABLE -> "not_available"
                    !weightEnabled -> "disabled"
                    !weightGranted() -> "permission_denied"
                    else -> null
                }
                if (failure == null) {
                    val client = HealthConnectClient.getOrCreate(context)
                    // Up to a day past now: a scale with a clock a little ahead still counts.
                    val range = TimeRangeFilter.between(
                        Instant.ofEpochMilli(sinceEpochMs),
                        Instant.now().plus(1, ChronoUnit.DAYS),
                    )
                    var token: String? = null
                    var pages = 0
                    do {
                        val resp = client.readRecords(
                            ReadRecordsRequest(
                                recordType = WeightRecord::class,
                                timeRangeFilter = range,
                                pageSize = WEIGHT_PAGE,
                                pageToken = token,
                            ),
                        )
                        for (r in resp.records) {
                            out.add(WeightSample(r.time.toEpochMilli(), Math.round(r.weight.inKilograms * 1000.0)))
                        }
                        token = resp.pageToken?.takeIf { it.isNotEmpty() }
                        pages++
                    } while (token != null && pages < MAX_WEIGHT_PAGES)
                    // Cut short by the page cap: more records exist, so this is not a complete read.
                    if (token != null) failure = "too_many_pages"
                }
            } catch (e: SecurityException) {
                failure = "permission_denied"
            } catch (e: Exception) {
                failure = "failed:${e.javaClass.simpleName}"
            }
            SpikeLog.write(
                context,
                SpikeLog.line("health_weight_read").put("outcome", failure ?: "ok").put("count", out.size),
            )
            if (failure != null) {
                callback(Result.failure(FlutterError(failure, "weight read: $failure", null)))
            } else {
                callback(Result.success(out))
            }
        }
    }

    private suspend fun currentStatus(): HealthStatus {
        val a = availability()
        val g = a == HealthAvailability.AVAILABLE && granted()
        return HealthStatus(a, g, enabled)
    }

    private fun logStatus(event: String, s: HealthStatus, extra: Map<String, Any?> = emptyMap()) {
        val l = SpikeLog.line(event).put("availability", s.availability.name.lowercase())
            .put("granted", s.granted).put("enabled", s.enabled)
        for ((k, v) in extra) l.put(k, v)
        SpikeLog.write(context, l)
    }

    override fun status(callback: (Result<HealthStatus>) -> Unit) {
        scope.launch {
            val s = currentStatus()
            logStatus("health_status", s)
            callback(Result.success(s))
        }
    }

    override fun setEnabled(enabled: Boolean, callback: (Result<HealthStatus>) -> Unit) {
        scope.launch {
            if (!enabled) {
                this@HealthApiImpl.enabled = false
                val s = currentStatus()
                logStatus("health_permission", s, mapOf("asked" to false, "on" to false))
                callback(Result.success(s))
                return@launch
            }
            if (availability() != HealthAvailability.AVAILABLE) {
                val s = currentStatus()
                logStatus("health_permission", s, mapOf("asked" to false, "on" to true))
                callback(Result.success(s))
                return@launch
            }
            if (granted()) {
                this@HealthApiImpl.enabled = true
                val s = currentStatus()
                logStatus("health_permission", s, mapOf("asked" to false, "on" to true))
                callback(Result.success(s))
                return@launch
            }
            SpikeLog.write(context, SpikeLog.line("health_permission_shown"))
            prompter.request(setOf(WRITE_EXERCISE)) { got ->
                if (got == null) {
                    callback(Result.failure(FlutterError("already_pending", "a Health Connect permission screen is open", null)))
                    return@request
                }
                scope.launch {
                    // Ask Health Connect, not the result intent: BACK after an outside grant reports nothing.
                    val ok = WRITE_EXERCISE in got || granted()
                    if (ok) this@HealthApiImpl.enabled = true
                    val s = currentStatus()
                    logStatus("health_permission", s, mapOf("asked" to true, "on" to true))
                    callback(Result.success(s))
                }
            }
        }
    }

    /** The gate every write and delete passes; null = go. */
    private suspend fun refusal(): HealthOutcome? {
        val a = availability()
        return when {
            a == HealthAvailability.FLAG_OFF -> HealthOutcome.DISABLED
            a != HealthAvailability.AVAILABLE -> HealthOutcome.NOT_AVAILABLE
            !enabled -> HealthOutcome.DISABLED
            !granted() -> HealthOutcome.PERMISSION_DENIED
            else -> null
        }
    }

    private fun reply(
        event: String,
        callback: (Result<HealthResult>) -> Unit,
        outcome: HealthOutcome,
        count: Int,
        asked: Int,
        detail: String? = null,
    ) {
        val l = SpikeLog.line(event).put("outcome", outcome.name.lowercase()).put("count", count).put("asked", asked)
        if (detail != null) l.put("detail", detail)
        SpikeLog.write(context, l)
        SelfCheckLog.health(context, event == "health_delete", outcome.name, count)
        callback(Result.success(HealthResult(outcome, count.toLong(), detail)))
    }

    override fun writeSessions(sessions: List<HealthSession>, callback: (Result<HealthResult>) -> Unit) {
        scope.launch { io.withLock { write(sessions, callback) } }
    }

    private suspend fun write(sessions: List<HealthSession>, callback: (Result<HealthResult>) -> Unit) {
        run {
            refusal()?.let {
                reply("health_write", callback, it, 0, sessions.size)
                return
            }
            var n = 0
            try {
                val client = HealthConnectClient.getOrCreate(context)
                for (batch in sessions.chunked(BATCH)) {
                    client.insertRecords(batch.map { HealthRecords.toRecord(it) })
                    n += batch.size
                }
                reply("health_write", callback, HealthOutcome.OK, n, sessions.size)
            } catch (e: SecurityException) {
                reply("health_write", callback, HealthOutcome.PERMISSION_DENIED, n, sessions.size)
            } catch (e: Exception) {
                reply("health_write", callback, HealthOutcome.FAILED, n, sessions.size, "${e.javaClass.simpleName}: ${e.message}")
            }
        }
    }

    override fun deleteSessions(clientRecordIds: List<String>, callback: (Result<HealthResult>) -> Unit) {
        scope.launch { io.withLock { delete(clientRecordIds, callback) } }
    }

    private suspend fun delete(clientRecordIds: List<String>, callback: (Result<HealthResult>) -> Unit) {
        run {
            refusal()?.let {
                reply("health_delete", callback, it, 0, clientRecordIds.size)
                return
            }
            var n = 0
            try {
                val client = HealthConnectClient.getOrCreate(context)
                for (batch in clientRecordIds.chunked(BATCH)) {
                    client.deleteRecords(ExerciseSessionRecord::class, recordIdsList = emptyList(), clientRecordIdsList = batch)
                    n += batch.size
                }
                reply("health_delete", callback, HealthOutcome.OK, n, clientRecordIds.size)
            } catch (e: SecurityException) {
                reply("health_delete", callback, HealthOutcome.PERMISSION_DENIED, n, clientRecordIds.size)
            } catch (e: Exception) {
                reply("health_delete", callback, HealthOutcome.FAILED, n, clientRecordIds.size, "${e.javaClass.simpleName}: ${e.message}")
            }
        }
    }

    companion object {
        const val WRITE_EXERCISE = "android.permission.health.WRITE_EXERCISE"
        const val READ_WEIGHT = "android.permission.health.READ_WEIGHT"
        private const val KEY_WEIGHT_ENABLED = "weight_enabled"
        private const val WEIGHT_PAGE = 1000
        private const val MAX_WEIGHT_PAGES = 20
        private const val PREFS = "gym_health"
        private const val KEY_ENABLED = "enabled"

        /** Records per insert / delete call (Health Connect caps a call at 1000 records). */
        const val BATCH = 100
    }
}
