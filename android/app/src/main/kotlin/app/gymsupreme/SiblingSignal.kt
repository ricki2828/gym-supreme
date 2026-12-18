package app.gymsupreme

import android.content.Context
import android.net.Uri
import android.os.Bundle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Health Supreme sibling signal, contract v1 (`sibling_signal_v1.json`): one
 * `ContentResolver.call` on Health Supreme's exported provider. Health
 * identifies the caller by Binder uid, so the extras hold no secrets.
 * Fire and forget: runs on its own thread, never throws; Health Supreme not
 * installed (or refusing) is a no-op.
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

    private fun installed(context: Context): Boolean =
        try {
            context.packageManager.getPackageInfo(PACKAGE, 0)
            true
        } catch (_: Throwable) {
            false
        }

    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "signal" -> {
                    val extras = (call.arguments as? Map<*, *>)?.let { toBundle(it) }
                    if (extras == null) {
                        result.success(false)
                    } else {
                        // Answer at once; the package check and the Binder call both run on the worker.
                        result.success(true)
                        io.execute {
                            try {
                                if (installed(app)) {
                                    app.contentResolver.call(Uri.parse("content://$AUTHORITY"), METHOD, null, extras)
                                }
                            } catch (_: Throwable) {
                                // Not installed, killed mid-call or refused: nothing to do.
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
