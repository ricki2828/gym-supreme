package app.gymsupreme.core.guard

/** Whether a launch intent's CI extras (`gym_selftest*`, `gym_e2e`) may be acted on. */
object SelfTestGate {
    fun honours(packageName: String, componentClass: String?): Boolean =
        packageName.endsWith(".dogfood") || packageName.endsWith(".debug")
}
