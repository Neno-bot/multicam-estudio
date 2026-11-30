package com.multicam.studio.multicam_studio

import android.content.Context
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
 * - Mantiene un vigilante ligero cada 1.5 s durante transmisión/grabación para restaurar MODE_NORMAL
 *   y re-enlazar la consola USB-C si Galería, videos o WebRTC alteran el audio en pleno vivo.
 */
object DirectorAudioRouter {

    private val activeMicSources = CopyOnWriteArrayList<MicrophoneSource>()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var monitoringContext: Context? = null
    private var watchdogRunning: Boolean = false
    private var lastPreferredDeviceId: Int = -1

    private val audioWatchdog = object : Runnable {
        override fun run() {
            if (!watchdogRunning || activeMicSources.isEmpty()) {
                watchdogRunning = false
                return
            }
            val ctx = monitoringContext
            if (ctx != null) {
                maintainActiveAudioInputs(ctx)
            }
            if (watchdogRunning && activeMicSources.isNotEmpty()) {
                mainHandler.postDelayed(this, 1500L)
            }
        }
    }

    fun registerActiveMic(context: Context, mic: MicrophoneSource) {
        if (!activeMicSources.contains(mic)) {
            activeMicSources.add(mic)
        }
        startWatchdog(context.applicationContext)
    }

    fun unregisterActiveMic(mic: MicrophoneSource) {
        activeMicSources.remove(mic)
        if (activeMicSources.isEmpty()) {
            stopWatchdog()
        }
    }

    private fun startWatchdog(appContext: Context) {
        monitoringContext = appContext
        if (watchdogRunning) return
        watchdogRunning = true
        lastPreferredDeviceId = -1
        mainHandler.removeCallbacks(audioWatchdog)
        mainHandler.postDelayed(audioWatchdog, 1500L)
    }

    private fun stopWatchdog() {
        watchdogRunning = false
        lastPreferredDeviceId = -1
        mainHandler.removeCallbacks(audioWatchdog)
        monitoringContext = null
    }

    private fun maintainActiveAudioInputs(context: Context) {
        forceNormalAudioMode(context)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val preferred = findPreferredInputDevice(context)
        val newId = preferred?.id ?: -1
        val deviceChanged = newId != lastPreferredDeviceId
        if (deviceChanged) {
            lastPreferredDeviceId = newId
        }
        for (mic in activeMicSources) {
            try {
                if (deviceChanged) {
                    mic.setPreferredDevice(preferred)
                }
                if (mic.isMuted()) {
                    mic.unMute()
                }
            } catch (_: Exception) {
            }
        }
    }

    /**
     * Re-aplica MODE_NORMAL y re-enlaza el dispositivo preferido (Consola USB-C)
     * sobre cualquier transmisión o grabación en curso sin cortarla.
     */
    fun rebindActiveAudioInputs(context: Context) {
        forceNormalAudioMode(context)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val preferred = findPreferredInputDevice(context)
        lastPreferredDeviceId = preferred?.id ?: -1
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
