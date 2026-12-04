package app.gymsupreme.voice

import android.media.AudioDeviceInfo

/**
 * Spoken readback is for headphones only (Ricki, 3-Dec): never on the speaker, never in a gym
 * out loud. Pure over [AudioDeviceInfo] type ids so it is unit-tested without a phone.
 */
object VoiceRoute {
    /** AudioDeviceInfo.TYPE_BLE_HEADSET (API 31); a literal so minSdk 29 lint stays quiet. */
    private const val TYPE_BLE_HEADSET = 26

    /** The headset kinds that count: wired headset / headphones, USB headset, Bluetooth A2DP, BLE headset. */
    private val HEADSET_TYPES = setOf(
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
        TYPE_BLE_HEADSET,
    )

    /** True when any current output is a headset. Speaker, earpiece, HDMI and "no outputs" are false. */
    fun isHeadset(outputTypes: List<Int>): Boolean = outputTypes.any { it in HEADSET_TYPES }
}
