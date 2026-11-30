package com.multicam.studio.multicam_studio

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.pedro.encoder.input.sources.audio.MicrophoneSource
import com.pedro.library.generic.GenericStream
import java.util.concurrent.CopyOnWriteArrayList

/**
 * Enrutador de audio dedicado para la Tablet/Teléfono Director (ej. Samsung Galaxy Tab S10 FE):
 * - Fuerza AudioManager a MODE_NORMAL para evitar bloqueos de WebRTC.
 * - Detecta y fija automáticamente la Consola USB-C / Micrófono externo como entrada preferida.
 * - Mantiene un AudioDeviceCallback activo en vivo para re-enlazar el audio automáticamente
 *   si abres Galería, agregas imágenes/videos o conectas la consola USB en medio del directo.
 */
object DirectorAudioRouter {

    private val activeMicSources = CopyOnWriteArrayList<MicrophoneSource>()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var deviceCallback: AudioDeviceCallback? = null
    private var monitoringContext: Context? = null

    fun registerActiveMic(context: Context, mic: MicrophoneSource) {
        if (!activeMicSources.contains(mic)) {
            activeMicSources.add(mic)
        }
        startDeviceMonitoring(context.applicationContext)
    }

    fun unregisterActiveMic(mic: MicrophoneSource) {
        activeMicSources.remove(mic)
        if (activeMicSources.isEmpty()) {
            stopDeviceMonitoring()
        }
    }

    private fun startDeviceMonitoring(appContext: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || deviceCallback != null) return
        try {
            val am = appContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            val cb = object : AudioDeviceCallback() {
                override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                    rebindActiveAudioInputs(appContext)
                }

                override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                    rebindActiveAudioInputs(appContext)
                }
            }
            am.registerAudioDeviceCallback(cb, mainHandler)
            deviceCallback = cb
            monitoringContext = appContext
        } catch (_: Exception) {
        }
    }

    private fun stopDeviceMonitoring() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val am = monitoringContext?.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            deviceCallback?.let { am?.unregisterAudioDeviceCallback(it) }
        } catch (_: Exception) {
        }
        deviceCallback = null
        monitoringContext = null
    }

    /**
     * Re-aplica MODE_NORMAL y re-enlaza el dispositivo preferido (Consola USB-C)
     * sobre cualquier transmisión o grabación en curso sin cortarla.
     */
    fun rebindActiveAudioInputs(context: Context) {
        forceNormalAudioMode(context)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val preferred = findPreferredInputDevice(context)
        for (mic in activeMicSources) {
            try {
                mic.setPreferredDevice(preferred)
                if (mic.isMuted()) {
                    mic.unMute()
                }
            } catch (_: Exception) {
            }
        }
    }

    fun forceNormalAudioMode(context: Context) {
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            if (am.mode != AudioManager.MODE_NORMAL) {
                am.mode = AudioManager.MODE_NORMAL
            }
            @Suppress("DEPRECATION")
            if (am.isBluetoothScoOn) {
                am.stopBluetoothSco()
                am.isBluetoothScoOn = false
            }
            am.isMicrophoneMute = false
        } catch (_: Exception) {
        }
    }

    fun findPreferredInputDevice(context: Context): AudioDeviceInfo? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return null
        val inputs = am.getDevices(AudioManager.GET_DEVICES_INPUTS)
        if (inputs.isEmpty()) return null

        val priorityOrder = intArrayOf(
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_ACCESSORY,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
            AudioDeviceInfo.TYPE_AUX_LINE,
            AudioDeviceInfo.TYPE_BUILTIN_MIC,
        )

        for (type in priorityOrder) {
            val match = inputs.firstOrNull { it.type == type }
            if (match != null) return match
        }
        return inputs.firstOrNull()
    }

    fun isExternalConsoleDevice(device: AudioDeviceInfo?): Boolean {
        if (device == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return when (device.type) {
            AudioDeviceInfo.TYPE_USB_DEVICE,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_USB_ACCESSORY,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_LINE_ANALOG,
            AudioDeviceInfo.TYPE_AUX_LINE -> true
            else -> false
        }
    }

    fun getAudioInputInfo(context: Context): Map<String, Any> {
        rebindActiveAudioInputs(context)
        val device = findPreferredInputDevice(context)
        val isExternal = isExternalConsoleDevice(device)
        val productName = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            device?.productName?.toString()?.trim().orEmpty()
        } else {
            ""
        }
        val label = when {
            isExternal && productName.isNotEmpty() -> "CONSOLA USB ($productName)"
            isExternal -> "CONSOLA / MIC EXTERNO"
            else -> "MIC TABLET / DIRECTOR"
        }
        return mapOf(
            "isExternal" to isExternal,
            "label" to label,
        )
    }

    fun createConfiguredMicrophoneSource(context: Context): MicrophoneSource {
        forceNormalAudioMode(context)
        val preferred = findPreferredInputDevice(context)
        val sourceType = if (isExternalConsoleDevice(preferred)) {
            MediaRecorder.AudioSource.MIC
        } else {
            MediaRecorder.AudioSource.CAMCORDER
        }
        val mic = MicrophoneSource(sourceType)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && preferred != null) {
            try {
                mic.setPreferredDevice(preferred)
            } catch (_: Exception) {
            }
        }
        return mic
    }

    fun prepareStreamAudio(stream: GenericStream, context: Context): Boolean {
        forceNormalAudioMode(context)
        val attempts = listOf(
            Triple(48000, true, 128 * 1024),
            Triple(44100, true, 128 * 1024),
            Triple(48000, false, 96 * 1024),
            Triple(44100, false, 96 * 1024),
        )
        for ((sampleRate, stereo, bitrate) in attempts) {
            try {
                if (stream.prepareAudio(sampleRate, stereo, bitrate, false, false)) {
                    return true
                }
            } catch (_: Exception) {
            }
        }
        return false
    }
}
