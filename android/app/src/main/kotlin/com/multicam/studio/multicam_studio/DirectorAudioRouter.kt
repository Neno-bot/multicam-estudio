package com.multicam.studio.multicam_studio

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import com.pedro.encoder.input.audio.CustomAudioEffect
import com.pedro.encoder.input.sources.audio.MicrophoneSource
import com.pedro.library.generic.GenericStream
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Enrutador de audio dedicado para la Tablet/Teléfono Director (ej. Samsung Galaxy Tab S10 FE):
 * - Fuerza AudioManager a MODE_NORMAL para evitar bloqueos de WebRTC.
 * - Detecta y fija automáticamente la Consola USB-C / Micrófono externo como entrada preferida.
 * - Mantiene un vigilante ligero cada 1.5 s durante transmisión/grabación para restaurar MODE_NORMAL
 *   y re-enlazar la consola USB-C si Galería, videos o WebRTC alteran el audio en pleno vivo.
 * - Mide el nivel de audio real (Vúmetro) directamente desde el flujo PCM del en vivo/grabación
 *   sin abrir un segundo micrófono ni interferir jamás con la consola USB-C.
 */
object DirectorAudioRouter {

    private val activeMicSources = CopyOnWriteArrayList<MicrophoneSource>()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var monitoringContext: Context? = null
    private var watchdogRunning: Boolean = false
    private var lastPreferredDeviceId: Int = -1

    // --- Estado del Vúmetro en tiempo real (0.0 .. 1.0) ---
    @Volatile
    private var currentLevel: Float = 0f

    @Volatile
    private var currentPeak: Float = 0f

    @Volatile
    private var lastSampleAtMs: Long = 0L

    // --- Monitor previo al vivo (se libera 100% antes de iniciar RTMP o Grabación) ---
    private val idleLock = Any()
    private val idleRunning = AtomicBoolean(false)
    @Volatile
    private var idleMeterWanted: Boolean = false
    @Volatile
    private var idleContext: Context? = null
    private var idleThread: Thread? = null
    private var idleRecord: AudioRecord? = null

    private val restartIdleRunnable = Runnable {
        val ctx = idleContext
        if (idleMeterWanted && activeMicSources.isEmpty() && ctx != null) {
            launchIdleRecorder(ctx)
        }
    }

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

    fun startIdleMeter(context: Context) {
        val appCtx = context.applicationContext
        idleContext = appCtx
        idleMeterWanted = true
        if (activeMicSources.isNotEmpty()) {
            // Ya hay transmisión/grabación activa: el vúmetro lee directo del PCM en vivo.
            return
        }
        launchIdleRecorder(appCtx)
    }

    fun stopIdleMeter(keepWanted: Boolean = false) {
        mainHandler.removeCallbacks(restartIdleRunnable)
        if (!keepWanted) {
            idleMeterWanted = false
        }
        idleRunning.set(false)
        val threadToJoin: Thread?
        synchronized(idleLock) {
            try {
                idleRecord?.stop()
            } catch (_: Exception) {
            }
            try {
                idleRecord?.release()
            } catch (_: Exception) {
            }
            idleRecord = null
            threadToJoin = idleThread
            idleThread = null
        }
        try {
            if (threadToJoin != null && threadToJoin !== Thread.currentThread()) {
                threadToJoin.join(180)
            }
        } catch (_: Exception) {
        }
    }

    fun onActivityPaused() {
        // Solo pausa el monitor previo (NUNCA toca una transmisión o grabación activa)
        if (activeMicSources.isEmpty()) {
            stopIdleMeter(keepWanted = true)
        }
    }

    fun onActivityResumed(context: Context) {
        rebindActiveAudioInputs(context)
        if (idleMeterWanted && activeMicSources.isEmpty()) {
            idleContext = context.applicationContext
            mainHandler.removeCallbacks(restartIdleRunnable)
            mainHandler.postDelayed(restartIdleRunnable, 250L)
        }
    }

    private fun launchIdleRecorder(appContext: Context) {
        if (activeMicSources.isNotEmpty() || idleRunning.get()) return
        val hasPerm = ContextCompat.checkSelfPermission(
            appContext,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasPerm) return

        synchronized(idleLock) {
            if (activeMicSources.isNotEmpty() || idleRunning.get()) return
            idleRunning.set(true)
            val t = Thread({
                var rec: AudioRecord? = null
                try {
                    forceNormalAudioMode(appContext)
                    val preferred = findPreferredInputDevice(appContext)
                    val sourceType = if (isExternalConsoleDevice(preferred)) {
                        MediaRecorder.AudioSource.MIC
                    } else {
                        MediaRecorder.AudioSource.CAMCORDER
                    }
                    val sampleRate = 44100
                    val minBuf = AudioRecord.getMinBufferSize(
                        sampleRate,
                        AudioFormat.CHANNEL_IN_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                    )
                    if (minBuf <= 0) return@Thread
                    val bufSize = minBuf.coerceAtLeast(2048)
                    val created = AudioRecord(
                        sourceType,
                        sampleRate,
                        AudioFormat.CHANNEL_IN_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        bufSize,
                    )
                    if (created.state != AudioRecord.STATE_INITIALIZED) {
                        created.release()
                        return@Thread
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && preferred != null) {
                        try {
                            created.setPreferredDevice(preferred)
                        } catch (_: Exception) {
                        }
                    }
                    synchronized(idleLock) {
                        if (!idleRunning.get() || activeMicSources.isNotEmpty()) {
                            created.release()
                            return@Thread
                        }
                        rec = created
                        idleRecord = created
                    }
                    created.startRecording()
                    val buffer = ByteArray(1024)
                    while (idleRunning.get() && activeMicSources.isEmpty()) {
                        val read = created.read(buffer, 0, buffer.size)
                        if (read > 0) {
                            updateLevelFromPcmBytes(buffer, read)
                        } else if (read < 0) {
                            break
                        }
                    }
                } catch (_: Exception) {
                } finally {
                    synchronized(idleLock) {
                        try {
                            rec?.stop()
                        } catch (_: Exception) {
                        }
                        try {
                            rec?.release()
                        } catch (_: Exception) {
                        }
                        if (idleRecord === rec) {
                            idleRecord = null
                        }
                        idleRunning.set(false)
                    }
                }
            }, "NenoCamVuIdle")
            t.isDaemon = true
            idleThread = t
            t.start()
        }
    }

    private fun updateLevelFromPcmBytes(pcm: ByteArray, length: Int = pcm.size) {
        if (length < 4) return
        var sumSq = 0.0
        var maxAbs = 0
        var count = 0
        var i = 0
        val limit = length - 1
        while (i < limit) {
            val lo = pcm[i].toInt() and 0xFF
            val hi = pcm[i + 1].toInt()
            val sample = (hi shl 8) or lo
            val a = abs(sample)
            if (a > maxAbs) maxAbs = a
            val norm = sample / 32768.0
            sumSq += norm * norm
            count++
            i += 4
        }
        if (count == 0) return
        val rms = sqrt(sumSq / count).toFloat()
        val peak = (maxAbs / 32768f).coerceIn(0f, 1f)
        val display = (sqrt(rms.toDouble()).toFloat() * 1.15f).coerceIn(0f, 1f)
        currentLevel = if (display >= currentLevel) {
            display
        } else {
            currentLevel * 0.65f + display * 0.35f
        }
        currentPeak = if (peak >= currentPeak) {
            peak
        } else {
            currentPeak * 0.80f + peak * 0.20f
        }
        lastSampleAtMs = System.currentTimeMillis()
    }

    fun getAudioMeterSnapshot(): Map<String, Any> {
        val now = System.currentTimeMillis()
        if (now - lastSampleAtMs > 600L) {
            currentLevel = 0f
            currentPeak = 0f
        }
        return mapOf(
            "level" to currentLevel.toDouble(),
            "peak" to currentPeak.toDouble(),
            "clipping" to (currentPeak >= 0.92f),
            "liveActive" to activeMicSources.isNotEmpty(),
        )
    }

    fun registerActiveMic(context: Context, mic: MicrophoneSource) {
        stopIdleMeter(keepWanted = true)
        if (!activeMicSources.contains(mic)) {
            activeMicSources.add(mic)
        }
        BackgroundAudioDeck.setLiveAudioActive(true)
        startWatchdog(context.applicationContext)
    }

    fun unregisterActiveMic(mic: MicrophoneSource) {
        activeMicSources.remove(mic)
        if (activeMicSources.isEmpty()) {
            BackgroundAudioDeck.setLiveAudioActive(false)
            stopWatchdog()
            if (idleMeterWanted && idleContext != null) {
                mainHandler.removeCallbacks(restartIdleRunnable)
                mainHandler.postDelayed(restartIdleRunnable, 400L)
            }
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
        // Libera el monitor previo antes de abrir la entrada real para transmisión/grabación
        stopIdleMeter(keepWanted = true)
        forceNormalAudioMode(context)
        val preferred = findPreferredInputDevice(context)
        val sourceType = if (isExternalConsoleDevice(preferred)) {
            MediaRecorder.AudioSource.MIC
        } else {
            MediaRecorder.AudioSource.CAMCORDER
        }
        val mic = MicrophoneSource(sourceType)
        mic.setAudioEffect(object : CustomAudioEffect() {
            override fun process(pcmBuffer: ByteArray): ByteArray {
                // Si el Mixer interno está apagado (Consola USB-C), mixIntoLivePcm hace bypass 100% intacto
                val output = BackgroundAudioDeck.mixIntoLivePcm(pcmBuffer)
                updateLevelFromPcmBytes(output, output.size)
                return output
            }
        })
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
                    BackgroundAudioDeck.updateLiveStreamFormat(sampleRate, stereo)
                    return true
                }
            } catch (_: Exception) {
            }
        }
        return false
    }
}
