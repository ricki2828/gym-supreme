package app.gymsupreme

import android.content.ContentProvider
import android.content.ContentValues
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process
import app.gymsupreme.core.strain.SessionStrains
import java.security.MessageDigest

/**
 * Health Supreme calls this once it has scored a gym session from band heart rate:
 * `ContentResolver.call(content://<applicationId>.hs, "session_strain", null, extras)`.
 * Contract: test/fixtures/session_strain_v1.json.
 *
 * It is exported because another app must be able to call it. That is safe because nothing is
 * trusted from the caller but the payload's shape: the caller's own uid is read from Binder (not
 * from the payload), mapped to its packages, and every package must be exactly Health Supreme
 * signed by its release certificate ([SessionStrains.HS_CERTS]); anything else is refused before
 * the payload is looked at. All it does is append a validated, bounded record to [StrainQueue]
 * and reply `ok`; it reads nothing back to the caller, and query/insert/update/delete do nothing.
 * Calling it starts this process, which is how it works while Gym Supreme is closed.
 */
class SiblingStrainProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    @Suppress("DEPRECATION")
    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        if (method != METHOD) return null
        val ctx = context ?: return reject("caller")
        val uid = Binder.getCallingUid()
        if (uid == Process.myUid()) return reject("caller")
        val pm = ctx.packageManager
        val packages = pm.getPackagesForUid(uid)?.toList().orEmpty()
        // Where Android names the calling package, it must be one of the uid's; the check still
        // covers every package of the uid (a shared uid cannot hide one behind a named one).
        val named = callingPackage
        if (named != null && named !in packages) return reject("caller")
        if (!SessionStrains.callerAllowed(packages) { pkg -> certDigests(pm, pkg) }) return reject("caller")
        val map = HashMap<String, Any?>()
        try {
            if (extras != null) {
                if (extras.size() > MAX_KEYS) return reject("payload")
                for (key in extras.keySet()) map[key] = extras.get(key)
            }
        } catch (e: RuntimeException) {
            return reject("payload")
        }
        val record = SessionStrains.parse(map, requireApp = "gym") ?: return reject("payload")
        return try {
            SessionStrainChannel.queue(ctx).append(record.toJson())
            SessionStrainChannel.poke()
            Bundle().apply { putBoolean("ok", true) }
        } catch (e: java.io.IOException) {
            reject("payload")
        }
    }

    private fun reject(reason: String) = Bundle().apply {
        putBoolean("ok", false)
        putString("reason", reason)
    }

    @Suppress("DEPRECATION")
    private fun certDigests(pm: PackageManager, pkg: String): Set<String>? = try {
        pm.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES)
            .signingInfo?.apkContentsSigners
            ?.map { sig ->
                MessageDigest.getInstance("SHA-256").digest(sig.toByteArray())
                    .joinToString("") { "%02x".format(it) }
            }?.toSet()
    } catch (e: PackageManager.NameNotFoundException) {
        null
    }

    // A call-only provider: no data is served.
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
                       selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?,
                        selectionArgs: Array<out String>?): Int = 0

    companion object {
        const val METHOD = "session_strain"
        private const val MAX_KEYS = 32
    }
}
