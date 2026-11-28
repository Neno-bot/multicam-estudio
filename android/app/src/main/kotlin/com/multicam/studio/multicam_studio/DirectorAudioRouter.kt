package com.multicam.studio.multicam_studio

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRecorder
import android.os.Build
import com.pedro.encoder.input.sources.audio.MicrophoneSource
import com.pedro.library.generic.GenericStream

/**
 * Enrutador de audio dedicado para la Tablet/Teléfono Director (ej. Samsung Galaxy Tab S10 FE):
 * - Evita que WebRTC cambie AudioManager a MODE_IN_COMMUNICATION (modo llamada VoIP)
 *   que silencia o bloquea consolas e interfaces de audio externas conectadas por USB-C.
 * - Detecta y fija automáticamente la Consola USB-C / Micrófono externo como entrada preferida
 *   para tanto la Transmisión En Vivo (YouTube/Facebook) como la Grabación a Galería (MP4).
 */
object DirectorAudioRouter {

    /**
     * Restaura AudioManager a MODE_NORMAL para que las consolas USB-C y micrófonos externos
     * funcionen siempre en modo multimedia/grabación y nunca sean bloqueados por WebRTC.
     */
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

    /**
     * Busca la mejor entrada de audio disponible en el dispositivo principal (Director),
     * priorizando siempre consolas / interfaces USB-C y entradas de línea sobre el micrófono interno.
     */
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
        forceNormalAudioMode(context)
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

    /**
     * Crea un MicrophoneSource configurado con AudioSource.MIC (sin procesamiento VoIP)
     * y enlazado directamente a la Consola USB-C / Micrófono externo del Director.
     */
    fun createConfiguredMicrophoneSource(context: Context): MicrophoneSource {
        forceNormalAudioMode(context)
        val preferred = findPreferredInputDevice(context)
        val sourceType = if (isExternalConsoleDevice(preferred)) {
            // Para consolas USB-C e interfaces: MIC evita el filtro de llamada y respeta setPreferredDevice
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

    /**
     * Prepara el audio del GenericStream probando primero 48 kHz estéreo (estándar nativo de consolas USB-C)
     * y cayendo automáticamente a 44.1 kHz estéreo o mono si la interfaz es de 1 canal.
     */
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
