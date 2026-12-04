package app.gymsupreme.voice

import android.media.AudioDeviceInfo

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

    /** True when any output of the active route is a headset. Speaker, earpiece, HDMI, no outputs, unclassified Bluetooth are false. */
    fun isHeadset(outputs: List<OutputDevice>): Boolean = outputs.any { d ->
        d.type in PLUGGED_TYPES || (d.type in BLUETOOTH_TYPES && d.btDeviceClass in HEADSET_CLASSES)
    }
}
