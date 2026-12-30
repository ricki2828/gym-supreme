package app.gymsupreme

import android.content.pm.PackageManager
import java.security.MessageDigest

/** A package's signing certificates, SHA-256, lowercase hex; null when it is not installed. */
object SigningCerts {
    @Suppress("DEPRECATION")
    fun digests(pm: PackageManager, pkg: String): Set<String>? = try {
        pm.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES)
            .signingInfo?.apkContentsSigners
            ?.map { sig ->
                MessageDigest.getInstance("SHA-256").digest(sig.toByteArray())
                    .joinToString("") { "%02x".format(it) }
            }?.toSet()
    } catch (e: PackageManager.NameNotFoundException) {
        null
    }
}
