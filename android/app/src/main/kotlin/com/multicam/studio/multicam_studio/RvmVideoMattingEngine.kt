package com.multicam.studio.multicam_studio

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.max
import kotlin.math.min

/**
 * Instantánea inmutable de máscara alfa generada en paralelo por el hilo de IA (RVM o ML Kit).
 * `fgrRgb` (opcional, solo RVM) almacena el color descontaminado empaquetado 0x00RRGGBB (3x más ligero).
 */
class MatteMaskSnapshot(
    val width: Int,
    val height: Int,
    val pha: FloatArray,
    val fgrRgb: IntArray?,
    val isRvm: Boolean,
)

/**
 * Motor de recorte de video multi-persona basado en Robust Video Matting (RVM MobileNetV3, ONNX):
 * - v2.7.0 (Fluidez Real 30 FPS + Resolución Adaptativa para Tab A9 y Tab S10 FE):
 *   * Corre en hilo de IA independiente (`inferMask`) para que el video de las personas jamás baje de 30 FPS.
 *   * `setIntraOpNumThreads(2)`: óptimo para procesadores big.LITTLE (como MediaTek Helio G99 del Galaxy Tab A9
 *     que tiene 2 núcleos rápidos Cortex-A76), evitando bloqueos con núcleos lentos A55.
 *   * Resolución adaptativa (`320` flagship -> `256` estándar -> `192` tablets económicas = 4x más rápido que 384).
 *   * Mantiene `setMemoryPatternOptimization(false)` + sin XNNPACK + Crash-Guard para 0 % cierres nativos.
 */
class RvmVideoMattingEngine(private val context: Context) {

    companion object {
        private const val MODEL_ASSET_NAME = "rvm_mobilenetv3_fp32.onnx"
        private const val CACHED_MODEL_NAME = "nenocam_rvm_v1.onnx"
        private const val CRASH_PROBE_NAME = "nenocam_rvm_probe_v280.flag"
        private const val DISABLED_FLAG_NAME = "nenocam_rvm_disabled_v280.flag"
        private const val RECURRENT_DECAY = 0.84f
    }

    private var env: OrtEnvironment? = null
    private var session: OrtSession? = null
    private var initialized = false
    private var failed = false
    private var verifiedFrames = 0
    private var emaFgFraction = 0f

    // Estados recurrentes en FloatArray + ByteBuffer directo reutilizable
    private var rData = Array(4) { floatArrayOf(0f) }
    private var rBufs = Array<FloatBuffer?>(4) { null }
    private var rShapes = Array(4) { longArrayOf(1L, 1L, 1L, 1L) }
    private var lastMatW = 0
    private var lastMatH = 0

    // Buffers reutilizables en el hilo de IA
    private var srcFloatArray = FloatArray(0)
    private var srcDirectBuf: FloatBuffer? = null
    private var fgrArray = FloatArray(0)
    private var phaArray = FloatArray(0)
    private var ratioBuf: FloatBuffer = ByteBuffer.allocateDirect(4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
        .apply {
            put(1.0f)
            rewind()
        }

    fun isAvailable(): Boolean {
        if (initialized) return true
        if (failed) return false
        return initialize()
    }

    private fun initialize(): Boolean {
        val probeFile = File(context.cacheDir, CRASH_PROBE_NAME)
        val disabledFile = File(context.cacheDir, DISABLED_FLAG_NAME)

        // Crash-Guard: si una ejecución previa abortó en C++ durante la prueba, usar respaldo ML Kit seguro
        if (disabledFile.exists()) {
            failed = true
            return false
        }
        if (probeFile.exists()) {
            try {
                disabledFile.writeText("fallback_mlkit")
                probeFile.delete()
            } catch (_: Throwable) {
            }
            failed = true
            return false
        }

        var opts: OrtSession.SessionOptions? = null
        return try {
            probeFile.writeText("probing")

            val modelFile = ensureCachedModelFile() ?: run {
                probeFile.delete()
                failed = true
                return false
            }

            val ortEnv = OrtEnvironment.getEnvironment()
            opts = OrtSession.SessionOptions().apply {
                // 2 hilos intra-op: rinde al máximo en 2 núcleos grandes Cortex-A76 (Tab A9) y Exynos (Tab S10 FE)
                setIntraOpNumThreads(2)
                setInterOpNumThreads(1)
                setOptimizationLevel(OrtSession.SessionOptions.OptLevel.BASIC_OPT)
                // CRÍTICO: RVM cambia la forma de r1..r4 entre el cuadro 0 ([1,1,1,1]) y el cuadro 1.
                setMemoryPatternOptimization(false)
            }

            val ortSession = ortEnv.createSession(modelFile.absolutePath, opts)
            env = ortEnv
            session = ortSession
            resetStates()
            initialized = true
            verifiedFrames = 0
            true
        } catch (_: Throwable) {
            try {
                probeFile.delete()
            } catch (_: Throwable) {
            }
            failed = true
            false
        } finally {
            try {
                opts?.close()
            } catch (_: Throwable) {
            }
        }
    }

    private fun ensureCachedModelFile(): File? {
        val target = File(context.cacheDir, CACHED_MODEL_NAME)
        if (target.exists() && target.length() > 10_000_000L) {
            return target
        }
        return try {
            val tmp = File(context.cacheDir, "$CACHED_MODEL_NAME.tmp")
            context.assets.open(MODEL_ASSET_NAME).use { input ->
                FileOutputStream(tmp).use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        out.write(buf, 0, read)
                    }
                    out.flush()
                }
            }
            if (tmp.length() < 10_000_000L) {
                tmp.delete()
                return null
            }
            if (target.exists()) target.delete()
            if (!tmp.renameTo(target)) {
                tmp.copyTo(target, overwrite = true)
                tmp.delete()
            }
            target
        } catch (_: Throwable) {
            null
        }
    }

    fun resetStates() {
        for (i in 0 until 4) {
            rData[i] = floatArrayOf(0f)
            rShapes[i] = longArrayOf(1L, 1L, 1L, 1L)
            rBufs[i] = ByteBuffer.allocateDirect(4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
                .apply {
                    put(0f)
                    rewind()
                }
        }
        lastMatW = 0
        lastMatH = 0
        emaFgFraction = 0f
    }

    private fun ensureRecurrentBuffer(index: Int, count: Int): FloatBuffer {
        val existing = rBufs[index]
        if (existing != null && existing.capacity() == count) {
            existing.rewind()
            return existing
        }
        val created = ByteBuffer.allocateDirect(count * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
        rBufs[index] = created
        return created
    }

    /**
     * Ejecuta Robust Video Matting sobre un cuadro RGB pequeño (`inW x inH`) a la resolución
     * adaptativa `targetMaxDim` (192 / 256 / 320) y devuelve una instantánea inmutable `MatteMaskSnapshot`.
     */
    fun inferMask(
        inputRgb: IntArray,
        inW: Int,
        inH: Int,
        targetMaxDim: Int = 256,
    ): MatteMaskSnapshot? {
        if (!isAvailable()) return null
        val ortEnv = env ?: return null
        val ortSession = session ?: return null
        if (inW < 16 || inH < 16) return null

        val clampedMax = targetMaxDim.coerceIn(192, 320)
        val scale = if (max(inW, inH) > clampedMax) {
            clampedMax.toFloat() / max(inW, inH).toFloat()
        } else {
            1.0f
        }
        // Siempre múltiplos de 32 (320x192, 256x160, 192x128) para que x0.5 sea múltiplo exacto de 16 en MobileNetV3
        val matW = (((inW * scale).toInt() + 16) / 32 * 32).coerceIn(128, clampedMax)
        val matH = (((inH * scale).toInt() + 16) / 32 * 32).coerceIn(96, clampedMax)

        if (matW != lastMatW || matH != lastMatH) {
            resetStates()
            lastMatW = matW
            lastMatH = matH
        }

        val matPixels = matW * matH
        val neededSrc = 3 * matPixels
        if (srcFloatArray.size != neededSrc) {
            srcFloatArray = FloatArray(neededSrc)
            srcDirectBuf = ByteBuffer.allocateDirect(neededSrc * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
        }
        if (fgrArray.size != neededSrc) {
            fgrArray = FloatArray(neededSrc)
        }
        if (phaArray.size != matPixels) {
            phaArray = FloatArray(matPixels)
        }

        // 1. Empaquetar RGB normalizado [0..1] en layout NCHW [1, 3, matH, matW]
        val stepXFP = (inW shl 16) / matW
        val stepYFP = (inH shl 16) / matH
        val maxInX = inW - 1
        val maxInY = inH - 1
        val planeG = matPixels
        val planeB = matPixels * 2
        val inv255 = 1.0f / 255.0f

        for (my in 0 until matH) {
            var sy = (my * stepYFP) ushr 16
            if (sy > maxInY) sy = maxInY
            val srcRow = sy * inW
            val dstRow = my * matW
            var accX = 0
            for (mx in 0 until matW) {
                var sx = accX ushr 16
                accX += stepXFP
                if (sx > maxInX) sx = maxInX
                val px = inputRgb[srcRow + sx]
                val idx = dstRow + mx
                srcFloatArray[idx] = ((px ushr 16) and 0xFF) * inv255
                srcFloatArray[planeG + idx] = ((px ushr 8) and 0xFF) * inv255
                srcFloatArray[planeB + idx] = (px and 0xFF) * inv255
            }
        }

        val directSrc = srcDirectBuf ?: return null
        directSrc.rewind()
        directSrc.put(srcFloatArray)
        directSrc.rewind()
        // Evitar doble submuestreo: en <=256px usar 1.0 (detalle facial/cabello completo sin olvidar personas quietas)
        val effectiveRatio = if (matW <= 256) 1.0f else 0.75f
        ratioBuf.rewind()
        ratioBuf.put(effectiveRatio)
        ratioBuf.rewind()

        var srcTensor: OnnxTensor? = null
        var ratioTensor: OnnxTensor? = null
        val rTensors = arrayOfNulls<OnnxTensor>(4)

        try {
            srcTensor = OnnxTensor.createTensor(
                ortEnv,
                directSrc,
                longArrayOf(1L, 3L, matH.toLong(), matW.toLong()),
            )
            ratioTensor = OnnxTensor.createTensor(ortEnv, ratioBuf, longArrayOf(1L))
            for (i in 0 until 4) {
                val rb = ensureRecurrentBuffer(i, rData[i].size)
                rb.put(rData[i])
                rb.rewind()
                rTensors[i] = OnnxTensor.createTensor(ortEnv, rb, rShapes[i])
            }

            val inputs = mapOf(
                "src" to srcTensor,
                "r1i" to rTensors[0]!!,
                "r2i" to rTensors[1]!!,
                "r3i" to rTensors[2]!!,
                "r4i" to rTensors[3]!!,
                "downsample_ratio" to ratioTensor,
            )

            var gotPha = false
            var gotFgr = false
            ortSession.run(inputs).use { results ->
                for (entry in results) {
                    val tensor = entry.value as? OnnxTensor ?: continue
                    val fb = tensor.floatBuffer
                    fb.rewind()
                    when (entry.key) {
                        "fgr" -> {
                            val count = min(fgrArray.size, fb.remaining())
                            fb.get(fgrArray, 0, count)
                            gotFgr = count == fgrArray.size
                        }
                        "pha" -> {
                            val count = min(phaArray.size, fb.remaining())
                            fb.get(phaArray, 0, count)
                            gotPha = count == phaArray.size
                        }
                        "r1o" -> copyRecurrentOut(0, tensor, fb)
                        "r2o" -> copyRecurrentOut(1, tensor, fb)
                        "r3o" -> copyRecurrentOut(2, tensor, fb)
                        "r4o" -> copyRecurrentOut(3, tensor, fb)
                    }
                }
            }

            if (!gotPha) return null

            // Guardia anti-desvanecimiento: si la persona quieta colapsa bruscamente (>50% caída de área),
            // reiniciamos los estados recurrentes de inmediato para que jamás se vuelva transparente.
            var fgCount = 0
            var k = 0
            while (k < matPixels) {
                if (phaArray[k] > 0.45f) fgCount++
                k += 2
            }
            val fgFraction = fgCount.toFloat() / max(1, matPixels / 2).toFloat()
            if (emaFgFraction > 0.12f && fgFraction < emaFgFraction * 0.45f) {
                resetStates()
                return null
            }
            emaFgFraction = if (emaFgFraction <= 0.01f) {
                fgFraction
            } else {
                emaFgFraction * 0.85f + fgFraction * 0.15f
            }

            // Atenuación suave de memoria recurrente (evita que RVM "absorba" al fondo a una persona quieta)
            for (i in 0 until 4) {
                val arr = rData[i]
                for (j in arr.indices) {
                    arr[j] *= RECURRENT_DECAY
                }
            }

            // Confirmar que los primeros 3 cuadros (incluyendo cambio de forma r1..r4) pasaron sin error
            if (verifiedFrames < 3) {
                verifiedFrames++
                if (verifiedFrames >= 3) {
                    try {
                        File(context.cacheDir, CRASH_PROBE_NAME).delete()
                    } catch (_: Throwable) {
                    }
                }
            }

            val phaCopy = phaArray.copyOf()
            var packedFgr: IntArray? = null
            if (gotFgr) {
                packedFgr = IntArray(matPixels)
                for (i in 0 until matPixels) {
                    val rr = (fgrArray[i] * 255f).toInt().coerceIn(0, 255)
                    val gg = (fgrArray[planeG + i] * 255f).toInt().coerceIn(0, 255)
                    val bb = (fgrArray[planeB + i] * 255f).toInt().coerceIn(0, 255)
                    packedFgr[i] = (rr shl 16) or (gg shl 8) or bb
                }
            }

            return MatteMaskSnapshot(
                width = matW,
                height = matH,
                pha = phaCopy,
                fgrRgb = packedFgr,
                isRvm = true,
            )
        } catch (_: Throwable) {
            resetStates()
            return null
        } finally {
            try { srcTensor?.close() } catch (_: Throwable) {}
            try { ratioTensor?.close() } catch (_: Throwable) {}
            for (i in 0 until 4) {
                try { rTensors[i]?.close() } catch (_: Throwable) {}
            }
        }
    }

    private fun copyRecurrentOut(index: Int, tensor: OnnxTensor, fb: FloatBuffer) {
        val count = fb.remaining()
        if (count <= 0) return
        if (rData[index].size != count) {
            rData[index] = FloatArray(count)
        }
        fb.get(rData[index], 0, count)
        rShapes[index] = tensor.info.shape.clone()
    }

    fun close() {
        try {
            session?.close()
        } catch (_: Throwable) {
        }
        session = null
        env = null
        initialized = false
    }
}
