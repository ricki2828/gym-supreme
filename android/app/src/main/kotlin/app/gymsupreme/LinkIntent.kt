package app.gymsupreme

/** Which incoming intents carry a `gymsupreme://` link worth passing on. Dart checks the link itself. */
object LinkIntent {
    private const val ACTION_VIEW = "android.intent.action.VIEW"
    private const val SCHEME = "gymsupreme://"
    private const val MAX_LENGTH = 200

    /** `Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY`: a replay from Recents, not a new link. */
    private const val FLAG_LAUNCHED_FROM_HISTORY = 0x00100000

    fun accept(action: String?, data: String?, flags: Int): String? =
        data?.takeIf {
            action == ACTION_VIEW &&
                it.startsWith(SCHEME) &&
                it.length <= MAX_LENGTH &&
                flags and FLAG_LAUNCHED_FROM_HISTORY == 0
        }
}
