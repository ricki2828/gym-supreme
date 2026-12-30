package app.gymsupreme

import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Hands a link held by [LinkActivity] to Dart: Dart takes the one that opened the app, and is
 * told of one that arrives while it runs. Main thread only.
 */
object LinkChannel {
    private const val CHANNEL = "app.gymsupreme/links"
    private var pending: String? = null
    private var channel: MethodChannel? = null
    private var registeredOn: BinaryMessenger? = null

    /** Dart has its handler attached; until then links wait. */
    private var ready = false

    fun hold(link: String) {
        pending = link
    }

    fun register(messenger: BinaryMessenger) {
        ready = false
        registeredOn = messenger
        channel = MethodChannel(messenger, CHANNEL).also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    ready = true
                    result.success(pending)
                    pending = null
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    fun unregister(messenger: BinaryMessenger) {
        if (registeredOn !== messenger) return
        channel?.setMethodCallHandler(null)
        channel = null
        registeredOn = null
        ready = false
    }

    /** The app is in front again: send what arrived meanwhile. */
    fun deliver() {
        val link = pending ?: return
        val ch = channel ?: return
        if (!ready) return
        pending = null
        ch.invokeMethod("link", link)
    }
}
