package com.multicam.studio.multicam_studio

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import java.io.File
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Mezclador de Audio interno opcional para NenoCam Studio (sin afectar jamás la Consola USB-C):
 * - Cuando mixerEnabled == false (por defecto): bypass total (0% modificación al audio).
 * - Cuando mixerEnabled == true: decodifica pistas de música de fondo (MP3/M4A/WAV/AAC/OGG)
 *   vía MediaExtractor + MediaCodec nativo y las mezcla en tiempo real con el micrófono
 *   (receptor inalámbrico tipo influencer o mic del dispositivo) directamente en el flujo PCM
 *   de YouTube/Facebook Live y Grabación MP4, con ganancia independiente y Auto-Ducking.
 */
object BackgroundAudioDeck {

    @Volatile
    var mixerEnabled: Boolean = false

    @Volatile
    var micGain: Float = 1.0f

    @Volatile
    var micMuted: Boolean = false

    @Volatile
    var musicGain: Float = 0.40f

    @Volatile
    var musicMuted: Boolean = false

    @Volatile
    var autoDucking: Boolean = true

    @Volatile
    var monitorLocally: Boolean = false

    @Volatile
    var loopEnabled: Boolean = true

    @Volatile
    var audioSyncDelayMs: Int = 110

    @Volatile
    var noiseGateEnabled: Boolean = false

    @Volatile
    var noiseGateThreshold: Float = 0.032f

    @Volatile
    var isPlaying: Boolean = false
        private set

    @Volatile
    var currentTrackPath: String? = null
        private set

    @Volatile
    private var liveStreamSampleRate: Int = 48000

    @Volatile
    private var liveStreamChannels: Int = 2

    @Volatile
    private var liveAudioActive: Boolean = false

    @Volatile
    private var smoothDuckFactor: Float = 1.0f

    @Volatile
    private var smoothGateGain: Float = 1.0f

    // Búfer circular de retardo Lip-Sync (0..600 ms) para alinear voz con labios en Live y Grabación
    private const val DELAY_RING_SIZE = 131072
    private val delayRing = ShortArray(DELAY_RING_SIZE)
    private var delayWritePos: Int = 0
    private var delayPrimed: Boolean = false

    // Búfer circular lock-free de PCM 16-bit (ya adaptado a sampleRate y canales del stream en vivo)
    private const val RING_SIZE = 131072 // ~1.36 s en 48 kHz estéreo
    private val ringBuffer = ShortArray(RING_SIZE)
    @Volatile
    private var writePos: Int = 0
    @Volatile
    private var readPos: Int = 0

    private val deckLock = Any()
    private val decoderRunning = AtomicBoolean(false)
    private var decoderThread: Thread? = null
    @Volatile
    private var playGeneration: Long = 0L

    fun updateLiveStreamFormat(sampleRate: Int, isStereo: Boolean) {
        liveStreamSampleRate = sampleRate.coerceIn(16000, 48000)
        liveStreamChannels = if (isStereo) 2 else 1
        clearRingBuffer()
        clearDelayBuffer()
    }

    fun setLiveAudioActive(active: Boolean) {
        liveAudioActive = active
        if (!active) {
            smoothDuckFactor = 1.0f
            smoothGateGain = 1.0f
            clearDelayBuffer()
        }
    }

    fun updateConfig(
        enabled: Boolean? = null,
        micGain: Float? = null,
        micMuted: Boolean? = null,
        musicGain: Float? = null,
        musicMuted: Boolean? = null,
        autoDucking: Boolean? = null,
        monitorLocally: Boolean? = null,
        loopEnabled: Boolean? = null,
        audioSyncDelayMs: Int? = null,
        noiseGateEnabled: Boolean? = null,
        noiseGateThreshold: Float? = null,
    ) {
        enabled?.let { this.mixerEnabled = it }
        micGain?.let { this.micGain = it.coerceIn(0f, 1.8f) }
        micMuted?.let { this.micMuted = it }
        musicGain?.let { this.musicGain = it.coerceIn(0f, 1.0f) }
        musicMuted?.let { this.musicMuted = it }
        autoDucking?.let { this.autoDucking = it }
        monitorLocally?.let { this.monitorLocally = it }
        loopEnabled?.let { this.loopEnabled = it }
        audioSyncDelayMs?.let { this.audioSyncDelayMs = it.coerceIn(0, 600) }
        noiseGateEnabled?.let { this.noiseGateEnabled = it }
        noiseGateThreshold?.let { this.noiseGateThreshold = it.coerceIn(0.01f, 0.14f) }
    }

    fun playTrack(path: String) {
        val file = File(path)
        if (!file.exists()) return
        stopPlayback()
        synchronized(deckLock) {
            val gen = ++playGeneration
            currentTrackPath = path
            isPlaying = true
            mixerEnabled = true
            clearRingBuffer()
            decoderRunning.set(true)
            val t = Thread({
                decodeLoop(path, gen)
            }, "NenoCamAudioDeck")
            t.isDaemon = true
            decoderThread = t
            t.start()
        }
    }

    fun stopPlayback() {
        val oldThread: Thread?
        synchronized(deckLock) {
            playGeneration++
            isPlaying = false
            decoderRunning.set(false)
            oldThread = decoderThread
            decoderThread = null
        }
        try {
            if (oldThread != null && oldThread !== Thread.currentThread()) {
                oldThread.join(220)
            }
        } catch (_: Exception) {
        }
        clearRingBuffer()
    }

    fun getStateSnapshot(): Map<String, Any?> = mapOf(
        "enabled" to mixerEnabled,
        "isPlaying" to isPlaying,
        "currentTrackPath" to currentTrackPath,
        "micGain" to micGain.toDouble(),
        "micMuted" to micMuted,
        "musicGain" to musicGain.toDouble(),
        "musicMuted" to musicMuted,
        "autoDucking" to autoDucking,
        "monitorLocally" to monitorLocally,
        "loopEnabled" to loopEnabled,
        "audioSyncDelayMs" to audioSyncDelayMs,
        "noiseGateEnabled" to noiseGateEnabled,
        "noiseGateThreshold" to noiseGateThreshold.toDouble(),
    )

    private fun clearRingBuffer() {
        readPos = 0
        writePos = 0
    }

    private fun clearDelayBuffer() {
        delayRing.fill(0)
        delayWritePos = 0
        delayPrimed = false
    }

    private fun availableToRead(): Int {
        val diff = writePos - readPos
        return if (diff >= 0) diff else diff + RING_SIZE
    }

    private fun pushSample(sample: Short) {
        val nextW = (writePos + 1) % RING_SIZE
        if (nextW == readPos) {
            // Descarta muestra más antigua si el búfer está lleno
            readPos = (readPos + 1) % RING_SIZE
        }
        ringBuffer[writePos] = sample
        writePos = nextW
    }

    private fun popSample(): Short {
        if (readPos == writePos) return 0
        val s = ringBuffer[readPos]
        readPos = (readPos + 1) % RING_SIZE
        return s
    }

    /**
     * Procesa en sitio (cero asignaciones por cuadro):
     * 1. Puerta de Ruido opcional (silencia ruido de fondo cuando no hablan).
     * 2. Mezcla micrófono + música de fondo (solo si mixerEnabled == true; si está OFF mantiene
     *    ganancia 1.0 exacta para tu Consola USB-C).
     * 3. Retardo Lip-Sync (0..600 ms) para alinear la voz exactamente con el movimiento de labios.
     */
    fun mixIntoLivePcm(pcmBuffer: ByteArray): ByteArray {
        val delayMs = audioSyncDelayMs.coerceIn(0, 600)
        val useGate = noiseGateEnabled
        val useMixer = mixerEnabled
        if (!useMixer && !useGate && delayMs <= 0) return pcmBuffer

        val len = pcmBuffer.size
        if (len < 2) return pcmBuffer

        val effMicBase = if (useMixer) (if (micMuted) 0f else micGain) else 1.0f

        // 1. Medir RMS de entrada (usado tanto por Noise Gate como por Auto-Ducking)
        var voiceRms = 0f
        if ((useGate || (useMixer && autoDucking && isPlaying && !musicMuted)) && effMicBase > 0.01f) {
            var sumSq = 0.0
            var count = 0
            var i = 0
            val limit = len - 1
            while (i < limit) {
                val lo = pcmBuffer[i].toInt() and 0xFF
                val hi = pcmBuffer[i + 1].toInt()
                val sample = ((hi shl 8) or lo) * effMicBase
                val norm = sample / 32768.0
                sumSq += norm * norm
                count++
                i += 4
            }
            voiceRms = if (count > 0) sqrt(sumSq / count).toFloat() else 0f
        }

        // 2. Puerta de Ruido suave (ataque rápido <10ms para no cortar sílabas, cierre suave ~160ms)
        if (useGate) {
            val targetGate = if (voiceRms >= noiseGateThreshold) 1.0f else 0.06f
            smoothGateGain = if (targetGate > smoothGateGain) {
                smoothGateGain * 0.25f + targetGate * 0.75f
            } else {
                smoothGateGain * 0.88f + targetGate * 0.12f
            }
        } else {
            smoothGateGain = 1.0f
        }

        // 3. Auto-Ducking de música de fondo
        if (useMixer && autoDucking && isPlaying && !musicMuted && effMicBase > 0.01f) {
            val targetDuck = if (voiceRms > 0.045f) 0.30f else 1.0f
            smoothDuckFactor = if (targetDuck < smoothDuckFactor) {
                smoothDuckFactor * 0.72f + targetDuck * 0.28f
            } else {
                smoothDuckFactor * 0.94f + targetDuck * 0.06f
            }
        } else {
            smoothDuckFactor = 1.0f
        }

        val effMic = effMicBase * smoothGateGain
        val pullMusic = useMixer && isPlaying
        val effMusic = if (!pullMusic || musicMuted) 0f else (musicGain * smoothDuckFactor)

        // Calcular retardo Lip-Sync en muestras alineado a canales (evita intercambio L/R)
        val ch = liveStreamChannels.coerceIn(1, 2)
        val rawDelaySamples = ((delayMs.toLong() * liveStreamSampleRate) / 1000L).toInt() * ch
        val delaySamples = (rawDelaySamples - (rawDelaySamples % ch))
            .coerceIn(0, DELAY_RING_SIZE - 4096)
        if (delaySamples > 0 && !delayPrimed) {
            delayRing.fill(0)
            delayWritePos = 0
            delayPrimed = true
        }

        var idx = 0
        val limit = len - 1
        while (idx < limit) {
            val lo = pcmBuffer[idx].toInt() and 0xFF
            val hi = pcmBuffer[idx + 1].toInt()
            val micSample = (hi shl 8) or lo
            val musicSample = if (pullMusic) popSample().toInt() else 0

            var mixed = if (useMixer || useGate) {
                (micSample * effMic + musicSample * effMusic).roundToInt()
            } else {
                micSample
            }
            if (mixed > 32767) {
                mixed = 32767
            } else if (mixed < -32767) {
                mixed = -32767
            }

            val outSample: Int
            if (delaySamples > 0) {
                delayRing[delayWritePos] = mixed.toShort()
                var rPos = delayWritePos - delaySamples
                if (rPos < 0) rPos += DELAY_RING_SIZE
                outSample = delayRing[rPos].toInt()
                delayWritePos++
                if (delayWritePos >= DELAY_RING_SIZE) delayWritePos = 0
            } else {
                outSample = mixed
            }

            pcmBuffer[idx] = (outSample and 0xFF).toByte()
            pcmBuffer[idx + 1] = ((outSample shr 8) and 0xFF).toByte()
            idx += 2
        }
        return pcmBuffer
    }

    private fun createLocalMonitorTrack(sampleRate: Int, channels: Int): AudioTrack? {
        return try {
            val chMask = if (channels >= 2) {
                AudioFormat.CHANNEL_OUT_STEREO
            } else {
                AudioFormat.CHANNEL_OUT_MONO
            }
            val minBuf = AudioTrack.getMinBufferSize(
                sampleRate,
                chMask,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (minBuf <= 0) return null
            val track = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build(),
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setSampleRate(sampleRate)
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setChannelMask(chMask)
                            .build(),
                    )
                    .setBufferSizeInBytes(minBuf.coerceAtLeast(4096))
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build()
            } else {
                @Suppress("DEPRECATION")
                AudioTrack(
                    android.media.AudioManager.STREAM_MUSIC,
                    sampleRate,
                    chMask,
                    AudioFormat.ENCODING_PCM_16BIT,
                    minBuf.coerceAtLeast(4096),
                    AudioTrack.MODE_STREAM,
                )
            }
            if (track.state != AudioTrack.STATE_INITIALIZED) {
                track.release()
                null
            } else {
                track.play()
                track
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun decodeLoop(path: String, gen: Long) {
        var extractor: MediaExtractor? = null
        var codec: MediaCodec? = null
        var localTrack: AudioTrack? = null
        var localTrackRate = 0
        var localTrackCh = 0

        try {
            extractor = MediaExtractor()
            extractor.setDataSource(path)

            var audioTrackIndex = -1
            var inputFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    inputFormat = fmt
                    break
                }
            }
            if (audioTrackIndex == -1 || inputFormat == null) {
                return
            }

            extractor.selectTrack(audioTrackIndex)
            val mime = inputFormat.getString(MediaFormat.KEY_MIME) ?: return
            var srcRate = if (inputFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                inputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                44100
            }
            var srcCh = if (inputFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                inputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                2
            }

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(inputFormat, null, null, 0)
            codec.start()

            val bufferInfo = MediaCodec.BufferInfo()
            var inputEof = false

            while (decoderRunning.get() && playGeneration == gen) {
                // Control de flujo cuando hay transmisión/grabación activa: mantiene ~0.45 s en búfer
                val targetRate = liveStreamSampleRate
                val targetCh = liveStreamChannels
                val maxBuffered = (targetRate * targetCh * 0.45f).toInt().coerceAtLeast(8192)
                if (liveAudioActive && availableToRead() >= maxBuffered) {
                    Thread.sleep(10)
                    continue
                }

                // 1. Alimentar entrada al decodificador
                if (!inputEof) {
                    val inIdx = codec.dequeueInputBuffer(10000)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val sampleSize = extractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(
                                    inIdx,
                                    0,
                                    0,
                                    0L,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                inputEof = true
                            } else {
                                codec.queueInputBuffer(
                                    inIdx,
                                    0,
                                    sampleSize,
                                    extractor.sampleTime,
                                    0,
                                )
                                extractor.advance()
                            }
                        }
                    }
                }

                // 2. Recoger salida PCM 16-bit decodificada
                val outIdx = codec.dequeueOutputBuffer(bufferInfo, 10000)
                if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val outFmt = codec.outputFormat
                    if (outFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        srcRate = outFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    if (outFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        srcCh = outFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                } else if (outIdx >= 0) {
                    val outBuf = codec.getOutputBuffer(outIdx)
                    if (outBuf != null && bufferInfo.size > 0) {
                        outBuf.position(bufferInfo.offset)
                        outBuf.limit(bufferInfo.offset + bufferInfo.size)
                        val chunk = ByteArray(bufferInfo.size)
                        outBuf.get(chunk)

                        val shortBuf = java.nio.ByteBuffer.wrap(chunk)
                            .order(ByteOrder.LITTLE_ENDIAN)
                            .asShortBuffer()
                        val totalSrcSamples = shortBuf.remaining()
                        val srcFrames = if (srcCh > 0) totalSrcSamples / srcCh else 0

                        if (srcFrames > 0) {
                            val srcShorts = ShortArray(totalSrcSamples)
                            shortBuf.get(srcShorts)

                            // Remuestreo lineal + adaptación de canales hacia el stream en vivo
                            val dstFrames = ((srcFrames.toLong() * targetRate) / srcRate.coerceAtLeast(8000))
                                .toInt()
                                .coerceAtLeast(1)
                            val outShorts = ShortArray(dstFrames * targetCh)
                            val ratio = srcFrames.toDouble() / dstFrames.toDouble()

                            for (df in 0 until dstFrames) {
                                val sfPos = df * ratio
                                val sf0 = sfPos.toInt().coerceIn(0, srcFrames - 1)
                                val sf1 = (sf0 + 1).coerceAtMost(srcFrames - 1)
                                val frac = (sfPos - sf0).toFloat()

                                if (targetCh == 2) {
                                    val l0 = srcShorts[sf0 * srcCh].toFloat()
                                    val l1 = srcShorts[sf1 * srcCh].toFloat()
                                    val r0 = if (srcCh >= 2) srcShorts[sf0 * srcCh + 1].toFloat() else l0
                                    val r1 = if (srcCh >= 2) srcShorts[sf1 * srcCh + 1].toFloat() else l1
                                    val l = (l0 + (l1 - l0) * frac).roundToInt().coerceIn(-32767, 32767).toShort()
                                    val r = (r0 + (r1 - r0) * frac).roundToInt().coerceIn(-32767, 32767).toShort()
                                    outShorts[df * 2] = l
                                    outShorts[df * 2 + 1] = r
                                } else {
                                    val s0 = if (srcCh >= 2) {
                                        (srcShorts[sf0 * srcCh].toInt() + srcShorts[sf0 * srcCh + 1].toInt()) * 0.5f
                                    } else {
                                        srcShorts[sf0 * srcCh].toFloat()
                                    }
                                    val s1 = if (srcCh >= 2) {
                                        (srcShorts[sf1 * srcCh].toInt() + srcShorts[sf1 * srcCh + 1].toInt()) * 0.5f
                                    } else {
                                        srcShorts[sf1 * srcCh].toFloat()
                                    }
                                    outShorts[df] = (s0 + (s1 - s0) * frac).roundToInt().coerceIn(-32767, 32767).toShort()
                                }
                            }

                            // Enviar al búfer circular para la transmisión/grabación en vivo
                            if (liveAudioActive) {
                                for (s in outShorts) {
                                    pushSample(s)
                                }
                            }

                            // Monitoreo local opcional (o escucha previa cuando aún no estás en vivo)
                            val shouldPlayLocal = monitorLocally || !liveAudioActive
                            if (shouldPlayLocal && !musicMuted) {
                                if (localTrack == null || localTrackRate != targetRate || localTrackCh != targetCh) {
                                    try {
                                        localTrack?.stop()
                                        localTrack?.release()
                                    } catch (_: Exception) {
                                    }
                                    localTrack = createLocalMonitorTrack(targetRate, targetCh)
                                    localTrackRate = targetRate
                                    localTrackCh = targetCh
                                }
                                val scaled = ShortArray(outShorts.size)
                                val g = (musicGain * smoothDuckFactor).coerceIn(0f, 1.0f)
                                for (k in outShorts.indices) {
                                    scaled[k] = (outShorts[k] * g).roundToInt().coerceIn(-32767, 32767).toShort()
                                }
                                localTrack?.write(scaled, 0, scaled.size)
                            } else if (localTrack != null) {
                                try {
                                    localTrack?.pause()
                                    localTrack?.flush()
                                    localTrack?.release()
                                } catch (_: Exception) {
                                }
                                localTrack = null
                            }
                        }
                    }

                    codec.releaseOutputBuffer(outIdx, false)

                    if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        if (loopEnabled && decoderRunning.get() && playGeneration == gen) {
                            extractor.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                            codec.flush()
                            inputEof = false
                        } else {
                            break
                        }
                    }
                }
            }
        } catch (_: Exception) {
        } finally {
            try {
                localTrack?.stop()
                localTrack?.release()
            } catch (_: Exception) {
            }
            try {
                codec?.stop()
                codec?.release()
            } catch (_: Exception) {
            }
            try {
                extractor?.release()
            } catch (_: Exception) {
            }
            if (playGeneration == gen) {
                isPlaying = false
                decoderRunning.set(false)
            }
        }
    }
}
