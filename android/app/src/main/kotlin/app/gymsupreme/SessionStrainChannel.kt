package app.gymsupreme

import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import app.gymsupreme.core.strain.SessionStrains
import app.gymsupreme.core.strain.StrainQueue
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Dart's end of [StrainQueue]: `peek` returns what [SiblingStrainProvider] accepted, `ack`
 * removes what Dart has stored. [poke] tells a running Dart side there is something new; it
 * never starts an engine (a cold start drains on launch). Separate from `app.gymsupreme/sibling`
 * (the outbound signal) so the two handlers can never replace each other.
 */
object SessionStrainChannel {
    const val CHANNEL = "app.gymsupreme/strain"
    private val main = Handler(Looper.getMainLooper())
    // peek and ack fsync: never on the UI thread.
    private val io = Executors.newSingleThreadExecutor()

    @Volatile
    private var channel: MethodChannel? = null

    @Volatile
    private var registeredOn: BinaryMessenger? = null

    fun queue(context: Context): StrainQueue =
        StrainQueue(File(context.applicationContext.filesDir, "session_strain.q"))

    private fun hsInstalled(context: Context): Boolean =
        try {
            context.packageManager.getPackageInfo(SessionStrains.HS_PACKAGE, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        } catch (_: RuntimeException) {
            false
        }

    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        val ch = MethodChannel(messenger, CHANNEL)
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "peek" -> io.execute {
                    try {
                        val out = queue(app).peek().map { mapOf("seq" to it.seq, "json" to it.json) }
                        main.post { result.success(out) }
                    } catch (e: Exception) {
                        main.post { result.error("queue", e.message, null) }
                    }
                }
                "ack" -> {
                    val seq = (call.argument<Number>("seq") ?: 0).toLong()
                    io.execute {
                        try {
                            queue(app).ack(seq)
                            main.post { result.success(null) }
                        } catch (e: Exception) {
                            main.post { result.error("queue", e.message, null) }
                        }
                    }
                }
                "hs_installed" -> result.success(hsInstalled(app))
                else -> result.notImplemented()
            }
        }
        channel = ch
        registeredOn = messenger
    }

    /** The engine on [messenger] is going away. Only clears if it is the one registered, so a
     *  newer engine's channel is never detached by an older one's cleanup. */
    fun unregister(messenger: BinaryMessenger) {
        if (registeredOn !== messenger) return
        channel?.setMethodCallHandler(null)
        channel = null
        registeredOn = null
    }

    fun poke() {
        main.post { channel?.invokeMethod("poke", null) }
    }
}
