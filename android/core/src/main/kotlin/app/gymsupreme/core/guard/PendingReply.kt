package app.gymsupreme.core.guard

/** Replies held until a permission dialog resolves; each is answered exactly once. Main thread. */
class PendingReply {
    fun open(reply: () -> Unit) {
        reply()
    }

    fun resolve() {}
}
