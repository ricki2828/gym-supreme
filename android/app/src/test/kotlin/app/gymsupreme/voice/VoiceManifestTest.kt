package app.gymsupreme.voice

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Flag off means no microphone permission. The merged-manifest proof is tools/check_manifest_permissions.sh on
 * the built APK (CI); these read the source manifests and the Gradle gate so the rule also fails fast here.
 */
class VoiceManifestTest {
    private fun src(path: String): File {
        // Gradle runs unit tests with the module dir (android/app) as the working directory.
        val candidates = listOf(File(path), File("android/app/$path"), File("app/$path"))
        return candidates.firstOrNull { it.exists() } ?: error("missing $path (cwd ${File(".").absolutePath})")
    }

    @Test
    fun `the main manifest has no microphone permission - flag off cannot carry it`() {
        assertFalse(src("src/main/AndroidManifest.xml").readText().contains("RECORD_AUDIO"))
    }

    @Test
    fun `only the voice manifest declares RECORD_AUDIO, and no manifest ever declares INTERNET`() {
        assertTrue(src("src/voice/AndroidManifest.xml").readText().contains("android.permission.RECORD_AUDIO"))
        for (m in listOf("src/main/AndroidManifest.xml", "src/voice/AndroidManifest.xml", "src/health/AndroidManifest.xml")) {
            val text = src(m).readText().lines().filterNot { it.trimStart().startsWith("<!--") }.joinToString("\n")
            assertFalse("$m must not request INTERNET", text.contains("permission.INTERNET\""))
        }
        for (m in listOf("src/health/AndroidManifest.xml", "src/debug/AndroidManifest.xml", "src/profile/AndroidManifest.xml")) {
            assertFalse("$m must not carry RECORD_AUDIO", src(m).readText().contains("RECORD_AUDIO"))
        }
    }

    @Test
    fun `INTERNET exists only in the coach_nl, coach_sync and best_sync manifests, wired only under the named flag (all does not turn it on)`() {
        for (m in listOf("src/nl/AndroidManifest.xml", "src/voicenl/AndroidManifest.xml")) {
            val text = src(m).readText().lines().filterNot { it.trimStart().startsWith("<!--") }.joinToString("\n")
            assertTrue("$m declares INTERNET", text.contains("permission.INTERNET\""))
        }
        val g = src("build.gradle.kts").readText().lines().filterNot { it.trimStart().startsWith("//") }
        val flag = g.single { it.contains("val nlManifest: Boolean") }
        assertTrue("named only", flag.contains(".any { it == \"coach_nl\" || it == \"coach_sync\" || it == \"best_sync\" }"))
        assertFalse("never through all", flag.contains("== \"all\""))
        assertTrue(g.any { it.trimStart().startsWith("nlManifest ->") && it.contains("src/nl/AndroidManifest.xml") })
        assertTrue(g.any { it.contains("voiceManifest && nlManifest ->") && it.contains("src/voicenl/AndroidManifest.xml") })
    }

    @Test
    fun `Gradle merges the voice manifest only under the voice flag, into dogfood only`() {
        val g = src("build.gradle.kts").readText()
        assertTrue(g.contains("val voiceManifest: Boolean"))
        val uses = g.lines().filter { it.contains("src/voice/AndroidManifest.xml") && !it.trimStart().startsWith("//") }
        assertEquals("one place wires the voice manifest", 1, uses.size)
        assertTrue("selected only under the voice flag", g.lines().any { it.trimStart().startsWith("voiceManifest ->") && it.contains("src/voice/AndroidManifest.xml") })
        val start = g.lines().indexOfFirst { it.contains("if (variantManifest != null) {") }
        assertTrue("wired only when a variant manifest is selected", start >= 0)
        val block = g.lines().drop(start).takeWhile { !it.startsWith("    }") }.joinToString("\n")
        // The three dogfood variant source sets; never `play`, never a build type.
        for (v in listOf("dogfoodDebug", "dogfoodProfile", "dogfoodRelease")) assertTrue(v, block.contains("\"$v\""))
        assertFalse(block.contains("\"play"))
    }

    @Test
    fun `voice never takes the dogfood flavour's manifest, which belongs to health - both flags merge together`() {
        val g = src("build.gradle.kts").readText().lines().filterNot { it.trimStart().startsWith("//") }
        val onFlavour = g.filter { it.contains("getByName(\"dogfood\").manifest.srcFile") }
        assertEquals("exactly one srcFile on the flavour source set", 1, onFlavour.size)
        assertTrue("and it is health's", onFlavour.single().contains("src/health/AndroidManifest.xml"))
        assertTrue(onFlavour.single().contains("if (healthManifest)"))
    }

    @Test
    fun `no network-capable recogniser exists in the voice code`() {
        val dir = src("src/main/kotlin/app/gymsupreme/voice")
        val code = dir.listFiles()!!.filter { it.extension == "kt" }
            .joinToString("\n") { f -> f.readLines().filterNot { it.trimStart().startsWith("*") || it.trimStart().startsWith("//") || it.trimStart().startsWith("/**") }.joinToString("\n") }
        assertFalse("createSpeechRecognizer may use the network", Regex("createSpeechRecognizer\\(").containsMatchIn(code))
        assertTrue(code.contains("createOnDeviceSpeechRecognizer("))
    }
}
