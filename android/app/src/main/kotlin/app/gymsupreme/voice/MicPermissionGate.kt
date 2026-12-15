package app.gymsupreme.voice

/**
 * The decision behind `VoiceApi.requestMicPermission`, pure so every branch is unit-tested: asks,
 * never loops, and with the flag off asks nothing.
 */
object MicPermissionGate {
    enum class Action {
        /** Flag off: answer false, nothing asked. */
        DENY_FLAG_OFF,

        /** Already granted: answer true. */
        GRANTED,

        /** Refused before and Android will not show the dialog again: answer false without asking. */
        BLOCKED,

        /** A request is already open: fail `already_pending`. */
        PENDING,

        /** Ask now. */
        ASK,
    }

    /**
     * The persisted "the user has refused" flag after a dialog answer. [cancelled]: the request
     * was interrupted (empty results).
     */
    fun deniedAfter(before: Boolean, granted: Boolean, cancelled: Boolean, showRationale: Boolean): Boolean = when {
        granted -> false
        cancelled -> before
        // No rationale and never refused: the dialog was dismissed, not answered.
        else -> before || showRationale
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
        requestOpen -> Action.PENDING
        askedBefore && !showRationale -> Action.BLOCKED
        else -> Action.ASK
    }
}
