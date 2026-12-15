package app.gymsupreme.core.guard

/** Replies held until a permission dialog resolves; each is answered exactly once. Main thread. */
class PendingReply {
    private val waiting = ArrayList<() -> Unit>()

    fun open(reply: () -> Unit) {
        waiting.add(reply)
    }

    fun resolve() {
        val now = waiting.toList()
        waiting.clear()
        now.forEach { it() }
    }
}
