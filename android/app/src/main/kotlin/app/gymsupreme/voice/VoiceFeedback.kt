package app.gymsupreme.voice

/**
 * Buzz and spoken readback after a voice log (flag `voice`). Pure over callbacks so the route rule
 * is unit-tested: speech only on a headset, never on the speaker; nothing at all with the flag off.
 * The spoken text and the heard words never reach [log].
 */
class VoiceFeedback(
    private val enabled: Boolean,
    private val outputs: () -> List<OutputDevice>,
    private val buzz: (LongArray) -> String,
    private val speak: (String) -> Unit,
    private val log: (String, Map<String, Any>) -> Unit,
) {
    /** Two short buzzes: logged. */
    fun logged() = pulse("logged", LOGGED)

    /** One long buzz: not caught. */
    fun missed() = pulse("missed", MISSED)

    /** Speak [text] only when the output is a headset. Returns whether it was handed to the speaker. */
    fun speakIfHeadset(text: String): Boolean {
        if (!enabled) return false
        val headset = try {
            VoiceRoute.isHeadset(outputs())
        } catch (_: RuntimeException) {
            false
        }
        log("voice_readback", mapOf("headset" to headset, "chars" to text.length))
        if (!headset || text.isBlank()) return false
        speak(text)
        return true
    }

    private fun pulse(name: String, pattern: LongArray) {
        if (!enabled) return
        log("voice_buzz", mapOf("kind" to name, "result" to buzz(pattern)))
    }

    companion object {
        /** Two short buzzes. */
        val LOGGED = longArrayOf(0, 40, 80, 40)

        /** One long buzz. */
        val MISSED = longArrayOf(0, 350)
    }
}
