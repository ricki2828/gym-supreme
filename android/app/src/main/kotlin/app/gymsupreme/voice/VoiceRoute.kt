package app.gymsupreme.voice

import android.media.AudioDeviceInfo

/** The outputs to judge, and whether they are the ACTIVE route (API 33+) or every connected output (below 33). */
data class RouteSnapshot(val outputs: List<OutputDevice>, val active: Boolean)

/** One audio output on the active route: its [AudioDeviceInfo] type and, for Bluetooth, the device class if known. */
data class OutputDevice(val type: Int, val btDeviceClass: Int? = null)

/**
 * Spoken readback is for headphones only (Ricki, 3-Dec): never on the speaker, never in a gym
 * out loud. Pure over [OutputDevice] so it is unit-tested without a phone.
 *
 * Bluetooth audio (A2DP, BLE) is a headset ONLY when its Bluetooth device class says so: a gym
 * Bluetooth speaker, car audio or a device whose class we could not read is NOT a headset.
 */
object VoiceRoute {
    /** AudioDeviceInfo.TYPE_BLE_HEADSET (API 31); a literal so minSdk 29 lint stays quiet. */
    private const val TYPE_BLE_HEADSET = 26

    /** Wired and USB headsets: the plug itself says "headphones". */
    private val PLUGGED_TYPES = setOf(
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_USB_HEADSET,
    )

    /** Bluetooth output kinds that are headsets only with the right device class. */
    private val BLUETOOTH_TYPES = setOf(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, TYPE_BLE_HEADSET)

    // BluetoothClass.Device codes (literals: android.bluetooth.BluetoothClass.Device.*).
    const val CLASS_WEARABLE_HEADSET = 0x0404
    const val CLASS_HANDSFREE = 0x0408
    const val CLASS_HEADPHONES = 0x0418

    /** Wearable headset, hands-free, headphones. Not portable audio, loudspeaker, car audio, HiFi, ... */
    private val HEADSET_CLASSES = setOf(CLASS_WEARABLE_HEADSET, CLASS_HANDSFREE, CLASS_HEADPHONES)

    private fun OutputDevice.isHeadset(): Boolean =
        type in PLUGGED_TYPES || (type in BLUETOOTH_TYPES && btDeviceClass in HEADSET_CLASSES)

    /**
     * Whether readback may speak.
     * - [RouteSnapshot.active] (API 33+, the audio policy's answer for the readback attributes): that
     *   IS where the sound goes, so it must be non-empty and EVERY device in it a headset. A route
     *   with the phone speaker in it is not a headset route.
     * - Otherwise (API below 33: all connected outputs, no way to know which is used): ANY headset.
     * Speaker, earpiece, HDMI, an empty route and unclassified Bluetooth are never a headset.
     */
    fun isHeadset(route: RouteSnapshot): Boolean =
        if (route.active) route.outputs.isNotEmpty() && route.outputs.all { it.isHeadset() } else route.outputs.any { it.isHeadset() }
}
