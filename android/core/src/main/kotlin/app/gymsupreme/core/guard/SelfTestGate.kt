package app.gymsupreme.core.guard

/**
 * Whether a launch intent's CI extras (`gym_selftest*`, `gym_e2e`) may be acted on. MainActivity
 * is exported (launcher), so any app can send it extras. The extras count only when the intent
 * came in through the [ALIAS] activity-alias, which the manifest guards with
 * `android.permission.DUMP`: `adb shell am start` holds it; an installed app cannot without an adb grant.
 */
object SelfTestGate {
    const val ALIAS = "app.gymsupreme.SelfTest"

    fun honours(packageName: String, componentClass: String?): Boolean =
        componentClass == ALIAS && (packageName.endsWith(".dogfood") || packageName.endsWith(".debug"))
}
