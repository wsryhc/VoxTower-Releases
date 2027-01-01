package dev.voxtower.voxtower

import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodChannel

// Android 12+ can request the duplex endpoint directly. Never stage a switch
// through the loudspeaker, change global volume, or pause another application.
@RequiresApi(31)
internal class CallRoute(private val manager: AudioManager) {
    private val handler = Handler(Looper.getMainLooper())
    private var owned = false
    private var pending: MethodChannel.Result? = null
    private var target = -1
    private val listener = AudioManager.OnCommunicationDeviceChangedListener { device ->
        if (device?.id == target) finish(true)
    }
    private val timeout = Runnable { finish(manager.communicationDevice?.id == target) }

    private fun key(device: AudioDeviceInfo): String? = when (device.type) {
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO, AudioDeviceInfo.TYPE_BLE_HEADSET -> "bluetooth"
        AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_USB_HEADSET -> "wiredheadset"
        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "earpiece"
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speakerphone"
        else -> null
    }

    fun choices(): Map<String, String> {
        val labels = mapOf("bluetooth" to "蓝牙耳机", "wiredheadset" to "有线耳机",
            "earpiece" to "听筒", "speakerphone" to "扬声器")
        return manager.availableCommunicationDevices.mapNotNull(::key)
            .associateWith { labels.getValue(it) }
    }

    fun select(id: String, result: MethodChannel.Result) {
        val device = manager.availableCommunicationDevices.firstOrNull { key(it) == id }
        if (device == null) return result.success(false)
        finish(false)
        if (owned && manager.communicationDevice?.id == device.id) return result.success(true)
        target = device.id
        pending = result
        try {
            manager.addOnCommunicationDeviceChangedListener(
                { task -> handler.post(task) }, listener)
            if (!manager.setCommunicationDevice(device)) {
                finish(false)
                return
            }
            owned = true
            if (manager.communicationDevice?.id == target) finish(true)
            else handler.postDelayed(timeout, 3000)
        } catch (_: RuntimeException) {
            finish(false)
        }
    }

    private fun finish(ok: Boolean) {
        val result = pending ?: return
        pending = null
        handler.removeCallbacks(timeout)
        runCatching { manager.removeOnCommunicationDeviceChangedListener(listener) }
        result.success(ok)
    }

    fun release() {
        finish(false)
        if (owned) {
            runCatching { manager.clearCommunicationDevice() }
            owned = false
        }
    }
}
