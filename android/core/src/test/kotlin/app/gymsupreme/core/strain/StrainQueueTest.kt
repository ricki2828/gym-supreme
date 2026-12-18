package app.gymsupreme.core.strain

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class StrainQueueTest {
    private fun queue(max: Int = 256, clock: () -> Long = { 1000L }): Pair<StrainQueue, File> {
        val dir = java.nio.file.Files.createTempDirectory("strainq").toFile()
        dir.deleteOnExit()
        val f = File(dir, "strain.q")
        return StrainQueue(f, max, clock) to f
    }

    @Test
    fun `append then peek keeps order and ack removes through a seq`() {
        val (q, _) = queue()
        val a = q.append("{\"a\":1}")
        val b = q.append("{\"b\":2}")
        val c = q.append("{\"c\":3}")
        assertTrue(a < b && b < c)
        assertEquals(listOf("{\"a\":1}", "{\"b\":2}", "{\"c\":3}"), q.peek().map { it.json })
        q.ack(b)
        assertEquals(listOf("{\"c\":3}"), q.peek().map { it.json })
        q.ack(c)
        assertTrue(q.peek().isEmpty())
    }

    @Test
    fun `seq stays increasing even when the clock does not`() {
        val (q, _) = queue(clock = { 5L })
        val seqs = (1..4).map { q.append("{\"n\":$it}") }
        assertEquals(seqs.sorted(), seqs)
        assertEquals(4, seqs.toSet().size)
    }

    @Test
    fun `bounded - the oldest are dropped past max`() {
        val (q, _) = queue(max = 3)
        for (i in 1..5) q.append("{\"n\":$i}")
        assertEquals(listOf("{\"n\":3}", "{\"n\":4}", "{\"n\":5}"), q.peek().map { it.json })
    }

    @Test
    fun `survives a new instance on the same file`() {
        val (q, f) = queue()
        q.append("{\"x\":1}")
        assertEquals(listOf("{\"x\":1}"), StrainQueue(f).peek().map { it.json })
    }

    @Test
    fun `a failed rewrite leaves the queue file as it was`() {
        val (q, f) = queue()
        q.append("{\"x\":1}")
        val before = f.readText()
        // The directory vanishes: the temp file cannot be created, nothing may be lost or thrown past IO.
        val dir = f.parentFile
        val moved = java.io.File(dir.parentFile, dir.name + "-gone")
        dir.renameTo(moved)
        try {
            try { q.append("{\"y\":2}") } catch (_: java.io.IOException) {}
        } finally {
            moved.renameTo(dir)
        }
        assertEquals(before, f.readText())
    }

    @Test
    fun `an unacked entry is replayed`() {
        val (q, _) = queue()
        q.append("{\"x\":1}")
        assertEquals(1, q.peek().size)
        assertEquals(1, q.peek().size)
    }
}
