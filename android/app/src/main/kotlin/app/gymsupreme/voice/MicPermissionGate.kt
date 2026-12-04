package app.gymsupreme.voice

/**
 * The decision behind `VoiceApi.requestMicPermission`, pure so every branch is unit-tested: asks
 * once, never loops, and with the flag off asks nothing.
 */
object MicPermissionGate {
    enum class Action {
        /** Flag off: answer false, nothing asked. */
        DENY_FLAG_OFF,

        /** Already granted: answer true. */
        GRANTED,

        /** Asked before and Android will not show the dialog again: answer false without asking. */
        BLOCKED,

        /** A request is already open: fail `already_pending`. */
        PENDING,

        /** Ask now. */
        ASK,
    }

    fun decide(
        enabled: Boolean,
        granted: Boolean,
        askedBefore: Boolean,
        showRationale: Boolean,
        requestOpen: Boolean,
    ): Action = when {
        !enabled -> Action.DENY_FLAG_OFF
        granted -> Action.GRANTED
        askedBefore && !showRationale -> Action.BLOCKED
        requestOpen -> Action.PENDING
        else -> Action.ASK
    }
}
