package app.gymsupreme.core.strain

import java.io.File

// STUB (fail-first commit): signatures only, no behaviour. Replaced next commit.
class StrainQueue(
    private val file: File,
    private val max: Int = 256,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    data class Entry(val seq: Long, val json: String)

    fun append(json: String): Long = 0L

    fun peek(): List<Entry> = emptyList()

    fun ack(throughSeq: Long) {}
}
