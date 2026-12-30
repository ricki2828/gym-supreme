package app.gymsupreme

import android.content.Context
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import app.gymsupreme.core.strain.SessionStrains
import java.util.concurrent.Executors

/**
 * Health Supreme readiness brief, contract v1 (`readiness_brief_v1.json`): one
 * `ContentResolver.call` on Health Supreme's exported provider, method
 * `readiness_brief`, read-only. Health identifies Gym by its Binder uid, so
 * nothing secret travels and nothing is written.
 *
 * Runs on its own thread; the reply goes to Dart on the main thread. Kotlin
 * only passes on the contract's known keys with plain value types. Dart owns
 * the validation (ranges, pairs, version, 18 h staleness) so there is one
 * place to test against the fixture. Health Supreme absent, refusing or
 * failing answers null: "no brief".
 */
object ReadinessBrief {
    private const val METHOD = "readiness_brief"

    /** The contract's keys; anything else Health adds is dropped here. */
    private val KEYS = setOf(
        "ok", "reason", "v", "as_of", "derive_version", "recovery_pct", "hrv_ms",
        "hrv_delta_pct", "sleep_min", "sleep_debt_min", "strain_today", "strain_lo",
        "strain_hi", "illness_watch", "max_hr_used", "resting_hr",
        "readiness_day", "score_day", "score", "score_delta", "score_parts", "score_of",
    )

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** The known keys of [reply] with Boolean / number / String values; null for no reply. */
    @Suppress("DEPRECATION")
    private fun toMap(reply: Bundle?): Map<String, Any>? {
        if (reply == null) return null
        val out = HashMap<String, Any>()
        for (key in KEYS) {
            if (!reply.containsKey(key)) continue
            when (val v = reply.get(key)) {
                is Boolean, is Int, is Long, is Double, is String -> out[key] = v
                is Float -> out[key] = v.toDouble()
                null -> {}
                // A wrong-typed value is a broken reply, not an absent field.
                else -> return null
            }
        }
        return out
    }

    /** The authority must belong to Health Supreme: its package and release certificate. */
    private fun trusted(pm: PackageManager): Boolean {
        val owner = pm.resolveContentProvider(SiblingSignal.AUTHORITY, 0)?.packageName ?: return false
        return SessionStrains.callerAllowed(listOf(owner)) { pkg -> SigningCerts.digests(pm, pkg) }
    }

    fun fetch(context: Context, done: (Map<String, Any>?) -> Unit) {
        val app = context.applicationContext
        io.execute {
            val map = try {
                if (!trusted(app.packageManager)) {
                    null
                } else {
                    // UNSTABLE client: with a stable one Android kills this process (a live
                    // workout too) when Health dies during the call; this way it only throws.
                    app.contentResolver.acquireUnstableContentProviderClient(SiblingSignal.AUTHORITY)
                        ?.use { toMap(it.call(METHOD, null, null)) }
                }
            } catch (_: Throwable) {
                // Not installed, killed mid-call, or refused.
                null
            }
            main.post { done(map) }
        }
    }
}
