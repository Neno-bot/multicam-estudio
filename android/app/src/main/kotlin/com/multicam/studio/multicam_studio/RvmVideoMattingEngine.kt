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
 * Motor de recorte de video multi-persona basado en Robust Video Matting (RVM MobileNetV3, ONNX):
 * - v2.5.0 (Estabilidad Total):
 *   * `setMemoryPatternOptimization(false)` + sin XNNPACK: elimina el crash nativo SIGSEGV que
 *     ocurría cuando los tensores recurrentes (r1..r4) cambiaban de tamaño entre el cuadro 0 y 1.
 *   * Carga directa desde archivo en caché (sin duplicar 14 MB en el heap de Java).
 *   * Tensores recurrentes en ByteBuffer directo + lectura por nombre (`entry.key`).
 *   * Crash-Guard automático: si alguna GPU/CPU llegara a fallar en el arranque nativo, desactiva
 *     RVM automáticamente y usa el respaldo ML Kit mejorado para que la app jamás vuelva a cerrarse.
 */
class RvmVideoMattingEngine(private val context: Context) {

    companion object {
        private const val MODEL_ASSET_NAME = "rvm_mobilenetv3_fp32.onnx"
        private const val CACHED_MODEL_NAME = "nenocam_rvm_v1.onnx"
        private const val CRASH_PROBE_NAME = "nenocam_rvm_probe_v250.flag"
        private const val DISABLED_FLAG_NAME = "nenocam_rvm_disabled_v250.flag"
        private const val MAX_MATTE_DIM = 384
        private const val DOWNSAMPLE_RATIO = 0.5f
    }

    private var env: OrtEnvironment? = null
    private var session: OrtSession? = null
    private var initialized = false
    private var failed = false
    private var verifiedFrames = 0

    // Estados recurrentes en FloatArray + ByteBuffer directo reutilizable
    private var rData = Array(4) { floatArrayOf(0f) }
    private var rBufs = Array<FloatBuffer?>(4) { null }
    private var rShapes = Array(4) { longArrayOf(1L, 1L, 1L, 1L) }
    private var lastMatW = 0
    private var lastMatH = 0

    // Buffers reutilizables en el hilo worker
    private var srcFloatArray = FloatArray(0)
    private var srcDirectBuf: FloatBuffer? = null
    private var fgrArray = FloatArray(0)
    private var phaArray = FloatArray(0)
    private var ratioBuf: FloatBuffer = ByteBuffer.allocateDirect(4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
        .apply {
            put(DOWNSAMPLE_RATIO)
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
                setIntraOpNumThreads(3)
                setInterOpNumThreads(1)
                setOptimizationLevel(OrtSession.SessionOptions.OptLevel.BASIC_OPT)
                // CRÍTICO: RVM cambia la forma de r1..r4 entre el cuadro 0 ([1,1,1,1]) y el cuadro 1.
                // MemoryPatternOptimization=true corrompe la memoria nativa en modelos recurrentes dinámicos.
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
     * Ejecuta Robust Video Matting sobre `srcPixels` (outW x outH) y escribe el resultado RGBA
     * limpio y descontaminado en `outPixels`. Devuelve `true` si RVM procesó el cuadro.
     */
    fun processFrame(
        srcPixels: IntArray,
        outPixels: IntArray,
        outW: Int,
        outH: Int,
        sensitivity: Float,
        lightWrapEnabled: Boolean = true,
        lightWrapColor: Int = 0x38BDF8,
    ): Boolean {
        if (!isAvailable()) return false
        val ortEnv = env ?: return false
        val ortSession = session ?: return false

        // Dimensiones múltiplos de 16 rápidas y estables (384x216 en 16:9 -> ~15-20ms)
        val scale = if (max(outW, outH) > MAX_MATTE_DIM) {
            MAX_MATTE_DIM.toFloat() / max(outW, outH).toFloat()
        } else {
            1.0f
        }
        val matW = (((outW * scale).toInt() + 8) / 16 * 16).coerceIn(128, MAX_MATTE_DIM)
        val matH = (((outH * scale).toInt() + 8) / 16 * 16).coerceIn(128, MAX_MATTE_DIM)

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
        val stepX = outW.toFloat() / matW.toFloat()
        val stepY = outH.toFloat() / matH.toFloat()
        val planeG = matPixels
        val planeB = matPixels * 2
        val inv255 = 1.0f / 255.0f

        for (my in 0 until matH) {
            val sy = (my * stepY).toInt().coerceIn(0, outH - 1)
            val srcRow = sy * outW
            val dstRow = my * matW
            for (mx in 0 until matW) {
                val sx = (mx * stepX).toInt().coerceIn(0, outW - 1)
                val px = srcPixels[srcRow + sx]
                val idx = dstRow + mx
                srcFloatArray[idx] = ((px ushr 16) and 0xFF) * inv255
                srcFloatArray[planeG + idx] = ((px ushr 8) and 0xFF) * inv255
                srcFloatArray[planeB + idx] = (px and 0xFF) * inv255
            }
        }

        val directSrc = srcDirectBuf ?: return false
        directSrc.rewind()
        directSrc.put(srcFloatArray)
        directSrc.rewind()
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
            ortSession.run(inputs).use { results ->
                for (entry in results) {
                    val tensor = entry.value as? OnnxTensor ?: continue
                    val fb = tensor.floatBuffer
                    fb.rewind()
                    when (entry.key) {
                        "fgr" -> {
                            val count = min(fgrArray.size, fb.remaining())
                            fb.get(fgrArray, 0, count)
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

            if (!gotPha) return false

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
        } catch (_: Throwable) {
            resetStates()
            return false
        } finally {
            try { srcTensor?.close() } catch (_: Throwable) {}
            try { ratioTensor?.close() } catch (_: Throwable) {}
            for (i in 0 until 4) {
                try { rTensors[i]?.close() } catch (_: Throwable) {}
            }
        }

        compositeOntoHdFrame(
            srcPixels = srcPixels,
            outPixels = outPixels,
            outW = outW,
            outH = outH,
            matW = matW,
            matH = matH,
            sensitivity = sensitivity,
            lightWrapEnabled = lightWrapEnabled,
            lightWrapColor = lightWrapColor,
        )
        return true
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

    private fun compositeOntoHdFrame(
        srcPixels: IntArray,
        outPixels: IntArray,
        outW: Int,
        outH: Int,
        matW: Int,
        matH: Int,
        sensitivity: Float,
        lightWrapEnabled: Boolean,
        lightWrapColor: Int,
    ) {
        val lo = (sensitivity - 0.35f).coerceIn(0.03f, 0.38f)
        val hi = (0.72f + sensitivity * 0.24f).coerceIn(0.75f, 0.96f)
        val invRange = 1.0f / max(0.05f, hi - lo)

        val scaleX = (matW - 1).toFloat() / max(1, outW - 1).toFloat()
        val scaleY = (matH - 1).toFloat() / max(1, outH - 1).toFloat()
        val planeG = matW * matH
        val planeB = planeG * 2

        val wrapR = ((lightWrapColor ushr 16) and 0xFF).toFloat()
        val wrapG = ((lightWrapColor ushr 8) and 0xFF).toFloat()
        val wrapB = (lightWrapColor and 0xFF).toFloat()

        for (y in 0 until outH) {
            val fy = y * scaleY
            val y0 = fy.toInt().coerceIn(0, matH - 1)
            val y1 = min(y0 + 1, matH - 1)
            val wy = fy - y0
            val wyInv = 1.0f - wy
            val row0 = y0 * matW
            val row1 = y1 * matW
            val dstRow = y * outW

            for (x in 0 until outW) {
                val fx = x * scaleX
                val x0 = fx.toInt().coerceIn(0, matW - 1)
                val x1 = min(x0 + 1, matW - 1)
                val wx = fx - x0

                val p00 = phaArray[row0 + x0]
                val p10 = phaArray[row0 + x1]
                val p01 = phaArray[row1 + x0]
                val p11 = phaArray[row1 + x1]
                val rawAlpha = (p00 + (p10 - p00) * wx) * wyInv +
                    (p01 + (p11 - p01) * wx) * wy

                val idx = dstRow + x
                if (rawAlpha <= lo) {
                    outPixels[idx] = 0
                    continue
                }

                if (rawAlpha >= hi) {
                    outPixels[idx] = (0xFF shl 24) or (srcPixels[idx] and 0x00FFFFFF)
                    continue
                }

                val t = ((rawAlpha - lo) * invRange).coerceIn(0f, 1f)
                val smoothAlpha = t * t * (3f - 2f * t)
                val a = (smoothAlpha * 255f).toInt().coerceIn(0, 255)
                if (a <= 3) {
                    outPixels[idx] = 0
                    continue
                }

                val camPx = srcPixels[idx]
                val camR = (camPx ushr 16) and 0xFF
                val camG = (camPx ushr 8) and 0xFF
                val camB = camPx and 0xFF

                val mIdx = row0 + x0
                val fgrR = (fgrArray[mIdx] * 255f).coerceIn(0f, 255f)
                val fgrG = (fgrArray[planeG + mIdx] * 255f).coerceIn(0f, 255f)
                val fgrB = (fgrArray[planeB + mIdx] * 255f).coerceIn(0f, 255f)

                val edgeWeight = (1.0f - smoothAlpha) * 0.85f
                var outR = camR * (1f - edgeWeight) + fgrR * edgeWeight
                var outG = camG * (1f - edgeWeight) + fgrG * edgeWeight
                var outB = camB * (1f - edgeWeight) + fgrB * edgeWeight

                // Luz de Borde (Light Wrap): refleja suavemente la luz ambiental del estudio 3D
                // en el contorno de 1-2px de hombros y cabello para integración realista de TV
                if (lightWrapEnabled) {
                    val wrapFactor = (1.0f - smoothAlpha) * 0.24f
                    outR = outR * (1f - wrapFactor) + wrapR * wrapFactor
                    outG = outG * (1f - wrapFactor) + wrapG * wrapFactor
                    outB = outB * (1f - wrapFactor) + wrapB * wrapFactor
                }

                val rInt = outR.toInt().coerceIn(0, 255)
                val gInt = outG.toInt().coerceIn(0, 255)
                val bInt = outB.toInt().coerceIn(0, 255)
                outPixels[idx] = (a shl 24) or (rInt shl 16) or (gInt shl 8) or bInt
            }
        }
    }

    fun close() {
        initialized = false
        try {
            session?.close()
        } catch (_: Throwable) {
        }
        session = null
        env = null
    }
}
