package app.gymsupreme.core.strain

// STUB (fail-first commit): signatures only, no behaviour. Replaced next commit.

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
    fun toJson(): String = ""
}

object SessionStrains {
    const val HS_PACKAGE = "xyz.taiaroa.healthsupreme"
    val HS_CERTS: Set<String> = emptySet()
    const val SKEW_SEC = 300L
    const val MAX_SESSION_SEC = 24L * 3600

    fun parse(
        extras: Map<String, Any?>,
        nowSec: Long = System.currentTimeMillis() / 1000,
        requireApp: String? = null,
    ): SessionStrainRecord? = null

    fun callerAllowed(
        packages: List<String>,
        certs: Set<String> = HS_CERTS,
        certsOf: (String) -> Set<String>?,
    ): Boolean = true
}
