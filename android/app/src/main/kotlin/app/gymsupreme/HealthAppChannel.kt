package app.gymsupreme

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Health Supreme: read its cached readiness brief, or open it. Nothing is written. */
object HealthAppChannel {
    private const val CHANNEL = "app.gymsupreme/health_app"

    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "readinessBrief" -> ReadinessBrief.fetch(activity.applicationContext) { result.success(it) }
                // False when nothing in Health handles it, so Dart falls back to "open".
                "openLink" -> result.success(openLink(activity, call.arguments as? String))
                "open" -> {
                    try {
                        activity.packageManager.getLaunchIntentForPackage(SiblingSignal.PACKAGE)
                            ?.let { activity.startActivity(it) }
                    } catch (_: Exception) {
                        // Gone or refused: nothing to open.
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun openLink(activity: Activity, link: String?): Boolean {
        val uri = link?.let { Uri.parse(it) } ?: return false
        if (uri.scheme != "healthsupreme") return false
        return try {
            activity.startActivity(
                Intent(Intent.ACTION_VIEW, uri)
                    .setPackage(SiblingSignal.PACKAGE)
                    // Health's own task, not an activity inside Gym's.
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (_: Exception) {
            false
        }
    }
}
