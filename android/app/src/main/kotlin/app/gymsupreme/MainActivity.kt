package app.gymsupreme

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.app.Activity
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.os.Bundle
import android.util.Log
import androidx.health.connect.client.PermissionController
import app.gymsupreme.core.guard.SelfTestGate
import app.gymsupreme.health.HealthApiImpl
import app.gymsupreme.voice.MicPermissionGate
import app.gymsupreme.voice.VoiceApiImpl
import app.gymsupreme.voice.VoiceEventStream
import app.gymsupreme.platform.HealthApi
import android.view.WindowManager
import app.gymsupreme.platform.GymHostApi
import app.gymsupreme.platform.FlutterError
import app.gymsupreme.platform.HostInfo
import app.gymsupreme.platform.SnapshotsStreamHandler
import app.gymsupreme.platform.VoiceApi
import app.gymsupreme.platform.VoiceEventsStreamHandler
import app.gymsupreme.platform.WorkoutApi
import app.gymsupreme.workout.Features
import app.gymsupreme.workout.SessionSelfTest
import app.gymsupreme.workout.SpikeChannel
import app.gymsupreme.workout.SnapshotsStream
import app.gymsupreme.workout.SpikeLog
import app.gymsupreme.workout.WorkoutApiImpl
import app.gymsupreme.workout.WorkoutService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.util.UUID

class MainActivity : FlutterActivity() {
    private var spike: SpikeChannel? = null
    private var snapshots: SnapshotsStream? = null
    private var voice: VoiceApiImpl? = null
    private var selftestPending = false
    private var sessionStepPending: String? = null

    /** `gym_e2e` from the latest launch intent, until Dart takes it (CI e2e; dogfood/debug only). */
    private var launchCommand: String? = null

    fun takeLaunchCommand(): String? {
        val c = launchCommand
        launchCommand = null
        if (c != null) SpikeLog.write(this, SpikeLog.line("launch_command_taken").put("command", c))
        return c
    }

    /** Keep the screen on while a workout is logged (0.3 X1). Window flag, so it ends with the window. */
    fun setKeepScreenOn(on: Boolean) {
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        SpikeLog.write(this, SpikeLog.line("keep_screen_on").put("on", on))
    }

    /** The one in-flight requestNotificationPermission call (Dart awaits it). */
    private var notifCallback: ((Result<Boolean>) -> Unit)? = null

    fun notificationsEnabled(): Boolean =
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled()

    fun requestNotificationPermission(callback: (Result<Boolean>) -> Unit) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            val on = notificationsEnabled()
            SpikeLog.write(this, SpikeLog.line("notif_request").put("result", on).put("asked", false))
            callback(Result.success(on))
            return
        }
        if (notifCallback != null) {
            callback(Result.failure(FlutterError("already_pending", "a notification permission request is open", null)))
            return
        }
        notifCallback = callback
        SpikeLog.write(this, SpikeLog.line("notif_request_shown"))
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIF_REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        spike?.onPermissionsResult(requestCode)
        if (requestCode == MIC_REQUEST_CODE) {
            val micGranted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            rememberMicAnswer(micGranted, grantResults.isEmpty())
            resolveMic(micGranted)
            return
        }
        if (requestCode == HEALTH_REQUEST_CODE) {
            resolveHealth(permissions.filterIndexed { i, _ -> grantResults.getOrNull(i) == PackageManager.PERMISSION_GRANTED }.toSet())
            return
        }
        if (requestCode != NOTIF_REQUEST_CODE) return
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        resolveNotif(granted && notificationsEnabled(), if (grantResults.isEmpty()) "cancelled" else null)
    }

    private fun resolveNotif(on: Boolean, why: String?) {
        val cb = notifCallback ?: return
        notifCallback = null
        val line = SpikeLog.line("notif_request").put("result", on).put("asked", true)
        if (why != null) line.put("why", why)
        SpikeLog.write(this, line)
        cb(Result.success(on))
    }

    /** Health Connect's permission screen (0.3 H1): one at a time, answered in onActivityResult. */
    // Lazy: with the flag off no androidx.health class is loaded at all (review P2, PR #61).
    private val healthContract by lazy { PermissionController.createRequestPermissionResultContract() }
    private var healthCallback: ((Set<String>?) -> Unit)? = null

    /** Null to [callback] when a screen is already open; the granted set otherwise (empty on any failure). */
    fun requestHealthPermissions(permissions: Set<String>, callback: (Set<String>?) -> Unit) {
        if (healthCallback != null) {
            callback(null)
            return
        }
        healthCallback = callback
        try {
            // Android 14+: health permissions are runtime permissions. The client's contract builds
            // an androidx `REQUEST_PERMISSIONS` intent there, which only a ComponentActivity's
            // result registry can launch; this is a plain FlutterActivity (review P1, PR #61).
            if (Build.VERSION.SDK_INT >= 34) {
                requestPermissions(permissions.toTypedArray(), HEALTH_REQUEST_CODE)
            } else {
                startActivityForResult(healthContract.createIntent(this, permissions), HEALTH_REQUEST_CODE)
            }
        } catch (e: Exception) {
            SpikeLog.write(this, SpikeLog.line("health_permission_error").put("message", e.javaClass.simpleName))
            resolveHealth(emptySet())
        }
    }

    private fun resolveHealth(granted: Set<String>) {
        val cb = healthCallback ?: return
        healthCallback = null
        cb(granted)
    }

    /** The one in-flight requestMicPermission call (voice, Dart awaits it). */
    private var micCallback: ((Result<Boolean>) -> Unit)? = null

    /**
     * RECORD_AUDIO for voice logging. Flag off: false, nothing asked. If Android will no
     * longer show the dialog (refused before and no rationale to show) it answers false without
     * asking, so the UI points to settings and never loops.
     */
    fun requestMicPermission(callback: (Result<Boolean>) -> Unit) {
        val prefs = getSharedPreferences(VOICE_PREFS, Context.MODE_PRIVATE)
        val granted = Features.voice &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        when (
            MicPermissionGate.decide(
                enabled = Features.voice,
                granted = granted,
                askedBefore = prefs.getBoolean(MIC_DENIED, false),
                showRationale = Features.voice && shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO),
                requestOpen = micCallback != null,
            )
        ) {
            MicPermissionGate.Action.DENY_FLAG_OFF, MicPermissionGate.Action.BLOCKED -> callback(Result.success(false))
            MicPermissionGate.Action.GRANTED -> {
                prefs.edit().remove(MIC_DENIED).apply()
                callback(Result.success(true))
            }
            MicPermissionGate.Action.PENDING ->
                callback(Result.failure(FlutterError("already_pending", "a microphone permission request is open", null)))
            MicPermissionGate.Action.ASK -> {
                micCallback = callback
                requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MIC_REQUEST_CODE)
            }
        }
    }

    /** Only an explicit refusal is remembered (a one-time grant expiring must ask again). */
    private fun rememberMicAnswer(granted: Boolean, cancelled: Boolean) {
        val prefs = getSharedPreferences(VOICE_PREFS, Context.MODE_PRIVATE)
        val denied = MicPermissionGate.deniedAfter(
            prefs.getBoolean(MIC_DENIED, false),
            granted,
            cancelled,
            shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO),
        )
        prefs.edit().putBoolean(MIC_DENIED, denied).apply()
    }

    private fun resolveMic(granted: Boolean) {
        val cb = micCallback ?: return
        micCallback = null
        cb(Result.success(granted))
    }

    /** The one in-flight pickImportFile call (Dart awaits it). */
    private var importCallback: ((Result<String?>) -> Unit)? = null

    fun pickImportFile(callback: (Result<String?>) -> Unit) {
        if (importCallback != null) {
            callback(Result.failure(FlutterError("already_pending", "an import pick is open", null)))
            return
        }
        importCallback = callback
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            // Drive and Files report a JSON export as application/json, text/plain or
            // application/octet-stream; Dart checks the content, so accept any type.
            .setType("*/*")
        SpikeLog.write(this, SpikeLog.line("import_pick_shown"))
        try {
            startActivityForResult(i, IMPORT_REQUEST_CODE)
        } catch (e: Exception) {
            resolveImport(Result.failure(FlutterError("io_error", "no file picker: ${e.javaClass.simpleName}", null)), "no_picker", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == HEALTH_REQUEST_CODE) {
            val granted = try {
                healthContract.parseResult(resultCode, data)
            } catch (_: Exception) {
                emptySet()
            }
            resolveHealth(granted)
            return
        }
        if (requestCode != IMPORT_REQUEST_CODE) return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            resolveImport(Result.success(null), "cancelled", null)
            return
        }
        // The pick was dropped (engine gone, or the process died with the picker open).
        if (importCallback == null) return
        val resolver = contentResolver
        // Read off the main thread; the callback goes back on it.
        Thread {
            val outcome: Pair<Result<String?>, String> =
                try {
                    val bytes = resolver.openInputStream(uri)?.use { readCapped(it) }
                    when {
                        bytes == null -> Result.failure<String?>(FlutterError("io_error", "cannot open the file", null)) to "io_error"
                        bytes.size > IMPORT_MAX_BYTES -> Result.failure<String?>(FlutterError("too_large", "file is over ${IMPORT_MAX_BYTES / (1024 * 1024)} MiB", null)) to "too_large"
                        else -> Result.success<String?>(strictUtf8(bytes)) to "picked"
                    }
                } catch (e: java.nio.charset.CharacterCodingException) {
                    Result.failure<String?>(FlutterError("io_error", "file is not UTF-8 text", null)) to "io_error"
                } catch (e: Throwable) {
                    // Throwable, not Exception: an OutOfMemoryError on a big file must come
                    // back as io_error, not crash the app from this thread.
                    Result.failure<String?>(FlutterError("io_error", "cannot read the file: ${e.javaClass.simpleName}", null)) to "io_error"
                }
            runOnUiThread { resolveImport(outcome.first, outcome.second, outcome.first.getOrNull()?.length) }
        }.start()
    }

    private fun resolveImport(result: Result<String?>, outcome: String, chars: Int?) {
        val cb = importCallback ?: return
        importCallback = null
        val line = SpikeLog.line("import_pick").put("result", outcome)
        if (chars != null) line.put("chars", chars)
        SpikeLog.write(this, line)
        cb(result)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        InstallMarker.check(this)
        Features.logStartup()
        // Not on a recreate (rotation): the intent that asked for the self-test is the same one.
        if (savedInstanceState == null) noteSelftest(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        noteSelftest(intent)
    }

    override fun onPause() {
        super.onPause()
        // A hold in progress ends when the screen goes away: nothing may listen or emit in the background.
        voice?.pause()
    }

    override fun onPostResume() {
        super.onPostResume()
        LinkChannel.deliver()
    }

    override fun onResume() {
        super.onResume()
        // S5 (CI emulators): the service starts only from the visible activity, so the
        // self-test waits for onResume.
        if (selftestPending) {
            selftestPending = false
            SpikeLog.write(this, SpikeLog.line("selftest_requested"))
            WorkoutService.start(this, WorkoutService.ACTION_SELFTEST)
        }
        sessionStepPending?.let {
            sessionStepPending = null
            SessionSelfTest.run(this, it)
        }
    }

    /** CI self-tests (S5, session path, e2e): dogfood and debug only, and only from adb ([SelfTestGate]). */
    private fun noteSelftest(i: Intent?) {
        if (i == null || !SelfTestGate.honours(packageName, i.component?.className)) return
        if (i.getBooleanExtra(EXTRA_SELFTEST, false)) {
            i.removeExtra(EXTRA_SELFTEST)
            selftestPending = true
        }
        i.getStringExtra(SessionSelfTest.EXTRA)?.let {
            i.removeExtra(SessionSelfTest.EXTRA)
            sessionStepPending = it
        }
        i.getStringExtra(EXTRA_E2E)?.let {
            i.removeExtra(EXTRA_E2E)
            launchCommand = it
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        GymHostApi.setUp(messenger, HostApiImpl(this))
        WorkoutApi.setUp(messenger, WorkoutApiImpl(this))
        // Flag off: no HealthApi channel and no Health Connect client classes; Dart never calls it
        // (AppServices.health is null without the flag).
        if (Features.health) {
            HealthApi.setUp(messenger, HealthApiImpl(applicationContext) { perms, cb -> requestHealthPermissions(perms, cb) })
        }
        SpikeLog.write(this, SpikeLog.line("health_api").put("registered", Features.health))
        // Voice (flag `voice`): always registered; with the flag off every call answers "unavailable" and
        // no Android speech class is touched.
        val voiceStream = VoiceEventStream().also { VoiceEventsStreamHandler.register(messenger, it) }
        voice = VoiceApiImpl(applicationContext, voiceStream, { cb -> requestMicPermission(cb) })
        VoiceApi.setUp(messenger, voice)
        SpikeLog.write(this, SpikeLog.line("voice_api").put("enabled", Features.voice))
        // Health Supreme session strain: the native queue's peek/ack/poke (SiblingStrainProvider fills it).
        SessionStrainChannel.register(this, messenger)
        snapshots = SnapshotsStream(this).also { SnapshotsStreamHandler.register(messenger, it) }
        spike = SpikeChannel(this, messenger)
        SiblingSignal.register(this, messenger)
        HealthAppChannel.register(this, messenger)
        LinkChannel.register(messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        resolveNotif(false, "activity_gone")
        resolveImport(Result.success(null), "activity_gone", null)
        resolveHealth(emptySet())
        resolveMic(false)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        GymHostApi.setUp(messenger, null)
        WorkoutApi.setUp(messenger, null)
        HealthApi.setUp(messenger, null)
        VoiceApi.setUp(messenger, null)
        voice?.dispose()
        voice = null
        snapshots?.dispose()
        snapshots = null
        spike?.dispose()
        spike = null
        SessionStrainChannel.unregister(messenger)
        LinkChannel.unregister(messenger)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        /** `am start -n <pkg>/app.gymsupreme.SelfTest --ez gym_selftest true` (tools/emulator_smoke.sh). */
        const val EXTRA_SELFTEST = "gym_selftest"

        /** `am start ... --es gym_e2e run|start_only|resume`: read by Dart via GymHostApi.takeLaunchCommand. */
        const val EXTRA_E2E = "gym_e2e"

        /** Distinct from SpikeChannel's 7301. */
        private const val NOTIF_REQUEST_CODE = 7302

        /** pickImportFile (I1). Distinct from 7301 and 7302. */
        private const val IMPORT_REQUEST_CODE = 7303

        /** Health Connect permission (H1). Distinct from 7301-7303. */
        private const val HEALTH_REQUEST_CODE = 7304

        /** Microphone permission (voice). Distinct from 7301-7304. */
        private const val MIC_REQUEST_CODE = 7305
        private const val VOICE_PREFS = "gymsupreme.voice"
        private const val MIC_DENIED = "mic_denied"

        /** pickImportFile refuses anything bigger with `too_large`. */
        const val IMPORT_MAX_BYTES = 8 * 1024 * 1024

        /** Stops once more than IMPORT_MAX_BYTES are read (at most one 64 KiB buffer over), so an oversize file is seen without reading all of it. */
        internal fun readCapped(input: java.io.InputStream): ByteArray {
            val out = ByteArrayOutputStream()
            val buf = ByteArray(64 * 1024)
            while (out.size() <= IMPORT_MAX_BYTES) {
                val n = input.read(buf)
                if (n < 0) break
                out.write(buf, 0, n)
            }
            return out.toByteArray()
        }

        /** UTF-8 that throws on malformed input instead of inserting U+FFFD. */
        internal fun strictUtf8(bytes: ByteArray): String =
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes))
                .toString()
    }
}

private class HostApiImpl(private val activity: MainActivity) : GymHostApi {
    override fun getHostInfo(): HostInfo =
        HostInfo(
            sdkInt = Build.VERSION.SDK_INT.toLong(),
            model = "${Build.MANUFACTURER} ${Build.MODEL}",
            versionCode = activity.packageManager.getPackageInfo(activity.packageName, 0).longVersionCode,
            release = Build.VERSION.RELEASE ?: "",
            notificationsEnabled = activity.notificationsEnabled(),
            batterySaver = (activity.getSystemService(Context.POWER_SERVICE) as PowerManager).isPowerSaveMode,
        )

    override fun takeLaunchCommand(): String? = activity.takeLaunchCommand()

    override fun requestNotificationPermission(callback: (Result<Boolean>) -> Unit) =
        activity.requestNotificationPermission(callback)

    override fun pickImportFile(callback: (Result<String?>) -> Unit) = activity.pickImportFile(callback)

    override fun setKeepScreenOn(on: Boolean) = activity.setKeepScreenOn(on)

    override fun openNotificationSettings() {
        val i = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        activity.startActivity(i)
    }
}

/**
 * Install-over evidence (phase-0 exit S4). The first launch of a fresh install writes
 * files/install_marker.txt ("<uuid> <versionCode>"); later launches keep it. CI installs build
 * N-1, launches, installs build N over it, launches again and checks the log line keeps the
 * same id with fresh=false. Release builds have no run-as, so the log is the evidence.
 */
internal object InstallMarker {
    private const val TAG = "GymSupreme/install"

    fun check(activity: MainActivity) {
        val now = activity.packageManager.getPackageInfo(activity.packageName, 0).longVersionCode
        val file = File(activity.filesDir, "install_marker.txt")
        var fresh = false
        val parts = file.takeIf { it.exists() }?.readText()?.trim()?.split(" ")
        val (id, first) =
            if (parts != null && parts.size == 2) {
                parts[0] to parts[1]
            } else {
                fresh = true
                val created = UUID.randomUUID().toString() to now.toString()
                val tmp = File(activity.filesDir, "install_marker.txt.tmp")
                tmp.writeText("${created.first} ${created.second}\n")
                if (!tmp.renameTo(file)) Log.w(TAG, "marker rename failed")
                created
            }
        Log.i(TAG, "install marker=$id firstVersion=$first thisVersion=$now fresh=$fresh")
    }
}
