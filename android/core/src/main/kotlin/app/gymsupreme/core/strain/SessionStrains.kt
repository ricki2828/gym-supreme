package app.gymsupreme.core.strain

/** A payload that passed [SessionStrains.parse]. */
data class SessionStrainRecord(
    val app: String,
    val id: String,
    val startTs: Long,
    val endTs: Long,
    val strain: Double,
    val covered: Double,
    val avgHr: Long?,
    val isFinal: Boolean,
    val scoredAt: Long,
    val sentAt: Long,
) {
    /** One JSON object in the wire's own keys, built by hand: every field is already validated
     *  (finite doubles, bounded ints, an id matching `[A-Za-z0-9_-]`), and org.json is not
     *  available to JVM unit tests. Dart decodes it again with the same rules. */
    fun toJson(): String = buildString {
        append("{\"v\":1,\"app\":\"").append(app).append("\",\"id\":\"").append(id)
        append("\",\"start_ts\":").append(startTs).append(",\"end_ts\":").append(endTs)
        append(",\"strain\":").append(strain).append(",\"covered\":").append(covered)
        if (avgHr != null) append(",\"avg_hr\":").append(avgHr)
        append(",\"final\":").append(isFinal)
        append(",\"scored_at\":").append(scoredAt).append(",\"sent_at\":").append(sentAt).append('}')
    }
}

/**
 * The caller and payload checks of [SiblingStrainProvider], with no Android types so a JVM test
 * can run them. Contract v1: test/fixtures/session_strain_v1.json. Mirrors
 * lib/app/session_strain.dart (`decodeSessionStrain`).
 */
object SessionStrains {
    /** Health Supreme, exactly: not a prefix, so `...healthsupreme.evil` is refused. */
    const val HS_PACKAGE = "xyz.taiaroa.healthsupreme"

    /**
     * Health Supreme's release signing certificate, SHA-256, lowercase hex without colons.
     * Public. Fail closed: only this one; a debug-signed Health Supreme is refused.
     * Source: session_strain_v1.json `provider.callerCertSha256`.
     */
    val HS_CERTS: Set<String> = setOf("e69b802ea5b499d3bd8304c299625ebee56ef9988587fb0f2008b2c2af8b854c")

    const val SKEW_SEC = 300L
    const val MAX_SESSION_SEC = 24L * 3600

    private val ID = Regex("^[A-Za-z0-9_-]{8,64}$")

    private fun int(v: Any?): Long? = if (v is Int) v.toLong() else null

    private fun long(v: Any?): Long? = when (v) {
        is Int -> v.toLong()
        is Long -> v
        else -> null
    }

    private fun double(v: Any?): Double? = when (v) {
        is Double -> v
        is Float -> v.toDouble()
        is Int -> v.toDouble()
        is Long -> v.toDouble()
        else -> null
    }

    /**
     * Null for anything the contract does not allow. [requireApp], when set, must equal the
     * payload's `app` (the provider passes `gym`); the bare contract accepts `run` and `gym`.
     */
    fun parse(
        extras: Map<String, Any?>,
        nowSec: Long = System.currentTimeMillis() / 1000,
        requireApp: String? = null,
    ): SessionStrainRecord? {
        if (int(extras["v"]) != 1L) return null
        val app = extras["app"] as? String ?: return null
        if (app != "run" && app != "gym") return null
        if (requireApp != null && app != requireApp) return null
        val id = extras["id"] as? String ?: return null
        if (!ID.matches(id)) return null
        val start = long(extras["start_ts"]) ?: return null
        val end = long(extras["end_ts"]) ?: return null
        val scoredAt = long(extras["scored_at"]) ?: return null
        val sentAt = long(extras["sent_at"]) ?: return null
        if (start <= 0 || scoredAt <= 0 || sentAt <= 0 || end <= start || end - start > MAX_SESSION_SEC) return null
        val limit = nowSec + SKEW_SEC
        if (start > limit || end > limit || scoredAt > limit || sentAt > limit) return null
        val strainRaw = double(extras["strain"]) ?: return null
        val strain = if (strainRaw == 0.0) 0.0 else strainRaw // -0.0 -> 0.0
        if (!strain.isFinite() || strain < 0.0 || strain > 21.0) return null
        val covered = double(extras["covered"]) ?: return null
        if (!covered.isFinite() || covered < 0.8 || covered > 1.0) return null
        val avgHr: Long? = if (extras["avg_hr"] == null) null else (int(extras["avg_hr"]) ?: return null)
        if (avgHr != null && (avgHr < 30 || avgHr > 250)) return null
        val isFinal = extras["final"] as? Boolean ?: return null
        return SessionStrainRecord(app, id, start, end, strain, covered, avgHr, isFinal, scoredAt, sentAt)
    }

    /**
     * Whether the caller may be believed. [packages] are the packages of the calling uid; [certsOf]
     * their signing cert digests (null: unreadable). Every package of the uid must be Health
     * Supreme and signed by an allowed cert only, so a shared uid cannot carry another package in.
     */
    fun callerAllowed(
        packages: List<String>,
        certs: Set<String> = HS_CERTS,
        certsOf: (String) -> Set<String>?,
    ): Boolean {
        if (packages.isEmpty()) return false
        return packages.all { pkg ->
            if (pkg != HS_PACKAGE) return@all false
            val have = certsOf(pkg) ?: return@all false
            have.isNotEmpty() && certs.containsAll(have)
        }
    }
}
