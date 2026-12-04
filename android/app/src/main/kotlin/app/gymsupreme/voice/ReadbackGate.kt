package app.gymsupreme.voice

/**
 * Holds the readback text while text-to-speech starts, and checks the route AGAIN when it is ready
 * to speak: the output can change while the engine initialises (headphones pulled, Bluetooth
 * dropped), and readback must never come out of the speaker. Pure so the race is unit-tested.
 */
class ReadbackGate(
    private val stillHeadset: () -> Boolean,
    private val say: (String) -> Unit,
) {
    private var pending: String? = null

    /** The engine is not ready yet: keep the latest text. */
    fun hold(text: String) {
        pending = text
    }

    /** Speak [text] now if the route is still a headset. Returns whether it was spoken. */
    fun speakNow(text: String): Boolean {
        pending = null
        if (!stillHeadset()) return false
        say(text)
        return true
    }

    /** Engine initialised: speak what was held, if the route is still a headset. */
    fun ready() {
        val p = pending ?: return
        speakNow(p)
    }

    /** Engine failed to start: drop what was held. */
    fun failed() {
        pending = null
    }
}
