package app.gymsupreme

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Health Supreme sibling signal, contract v1 (`sibling_signal_v1.json`): one
 * `ContentResolver.call` on Health Supreme's exported provider. Health
 * identifies the caller by Binder uid, so the extras hold no secrets.
 * Fire and forget for the caller (own thread, never throws), but the outcome is
 * kept (last status, reason, time, accepted count) so Settings can say why a
 * session did or did not land.
 */
object SiblingSignal {
    const val CHANNEL = "app.gymsupreme/sibling"
    const val PACKAGE = "xyz.taiaroa.healthsupreme"
    const val AUTHORITY = "xyz.taiaroa.healthsupreme.siblings"
    const val METHOD = "sibling_session"
    private val io = Executors.newSingleThreadExecutor()

    /** Dart ints arrive as Int or Long; the contract wants int `v`, long timestamps. */
    fun toBundle(args: Map<*, *>): Bundle? {
        val b = Bundle()
        for ((k, v) in args) {
            val key = k as? String ?: return null
            when (key) {
                "v" -> b.putInt(key, (v as? Number)?.toInt() ?: return null)
                "start_ts", "end_ts", "sent_at" -> b.putLong(key, (v as? Number)?.toLong() ?: return null)
                "app", "id", "event", "kind" -> b.putString(key, v as? String ?: return null)
                else -> return null
            }
        }
        return b
    }

    private const val PREFS = "sibling_signal_status"

    /** What one delivery came to. [status]: ok, refused (HS said no: [reason] is its
     *  `caller|payload|storage`), not_installed, or error (no provider, security, other). */
    data class Outcome(val status: String, val reason: String?)

    /** HS's reply Bundle as an [Outcome]; a null reply (an HS build with no provider) is an error. */
    fun classify(hasReply: Boolean, ok: Boolean, reason: String?): Outcome = when {
        !hasReply -> Outcome("error", "no_reply")
        ok -> Outcome("ok", null)
        else -> Outcome("refused", reason ?: "unknown")
    }

    /** Health Supreme's install stamp (lastUpdateTime) or null when it is not installed. */
    private fun installStamp(context: Context): Long? =
        try {
            context.packageManager.getPackageInfo(PACKAGE, 0).lastUpdateTime
        } catch (_: Throwable) {
            null
        }

    private fun deliver(context: Context, extras: Bundle): Outcome {
        if (installStamp(context) == null) return Outcome("not_installed", null)
        return try {
            // UNSTABLE client: with a stable one Android kills this process (a live workout too)
            // when Health dies during the call. No client: no such provider.
            val client = context.contentResolver.acquireUnstableContentProviderClient(AUTHORITY)
                ?: return Outcome("error", "no_provider")
            val reply = client.use { it.call(METHOD, null, extras) }
            classify(reply != null, reply?.getBoolean("ok", false) ?: false, reply?.getString("reason"))
        } catch (_: IllegalArgumentException) {
            // Installed but no such provider: a Health Supreme build from before the sibling signal.
            Outcome("error", "no_provider")
        } catch (_: SecurityException) {
            Outcome("error", "security")
        } catch (t: Throwable) {
            Outcome("error", t.javaClass.simpleName)
        }
    }

    /** Keeps the last result for Settings. A not_installed result is not stored: Settings reads that live. */
    private fun record(context: Context, o: Outcome) {
        if (o.status == "not_installed") return
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val e = p.edit()
            .putString("status", o.status)
            .putString("reason", o.reason)
            .putLong("at", System.currentTimeMillis())
        if (o.status == "ok") e.putInt("ok", p.getInt("ok", 0) + 1)
        e.apply()
    }

    private fun status(context: Context): Map<String, Any?> {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val stamp = installStamp(context)
        return mapOf(
            "installed" to (stamp != null),
            "hsStamp" to (stamp ?: 0L),
            "status" to p.getString("status", null),
            "reason" to p.getString("reason", null),
            "at" to p.getLong("at", 0L),
            "ok" to p.getInt("ok", 0),
            "backfillStamp" to p.getLong("backfill_stamp", 0L),
        )
    }

    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "signal" -> {
                    val extras = (call.arguments as? Map<*, *>)?.let { toBundle(it) }
                    if (extras == null) {
                        result.success(mapOf("status" to "invalid", "reason" to "extras"))
                    } else {
                        // The Binder call runs on the worker; Dart (fire and forget) gets the outcome when it is known.
                        io.execute {
                            val o = try {
                                deliver(app, extras).also { record(app, it) }
                            } catch (t: Throwable) {
                                Outcome("error", t.javaClass.simpleName)
                            }
                            Handler(Looper.getMainLooper()).post {
                                result.success(mapOf("status" to o.status, "reason" to o.reason))
                            }
                        }
                    }
                }
                "status" -> io.execute {
                    val m = try { status(app) } catch (_: Throwable) { null }
                    Handler(Looper.getMainLooper()).post { result.success(m) }
                }
                "backfillDone" -> {
                    val stamp = (call.arguments as? Number)?.toLong() ?: 0L
                    io.execute {
                        try {
                            app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putLong("backfill_stamp", stamp).apply()
                        } catch (_: Throwable) {
                            // Not remembered: the next start replays, which is harmless.
                        }
                        Handler(Looper.getMainLooper()).post { result.success(null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
