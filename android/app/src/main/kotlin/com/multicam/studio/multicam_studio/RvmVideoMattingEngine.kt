package com.multicam.studio.multicam_studio

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.max
import kotlin.math.min

/**
 * Motor de recorte de video profesional basado en Robust Video Matting (RVM MobileNetV3, ONNX):
 * - Diseñado específicamente para video en movimiento con 1, 2, 3 o más personas de cuerpo completo.
 * - Memoria temporal recurrente integrada (r1..r4) que evita que desaparezcan manos, brazos,
 *   cabezas o pantalones oscuros al moverse.
 * - Entrega tanto el canal alfa refinado por Deep Guided Filter (`pha`) como el color
 *   descontaminado de bordes (`fgr`), eliminando el halo blanco/gris de la pared original
 *   para que las personas se vean integradas de forma natural dentro del Estudio 3D.
 */
class RvmVideoMattingEngine(private val context: Context) {

    companion object {
        private const val MODEL_ASSET_NAME = "rvm_mobilenetv3_fp32.onnx"
        private const val MAX_MATTE_DIM = 512
        private const val DOWNSAMPLE_RATIO = 0.5f
    }

    private var env: OrtEnvironment? = null
    private var session: OrtSession? = null
    private var initialized = false
    private var failed = false

    // Índices exactos de salidas en el modelo ONNX (evita java.util.Optional para minSdk 23)
    private var idxFgr = 0
    private var idxPha = 1
    private var idxR1 = 2
    private var idxR2 = 3
    private var idxR3 = 4
    private var idxR4 = 5

    // Estados recurrentes copiados de forma segura entre cuadros (cero fugas de memoria nativa)
    private var rData = Array(4) { floatArrayOf(0f) }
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
        var opts: OrtSession.SessionOptions? = null
        return try {
            val ortEnv = OrtEnvironment.getEnvironment()
            opts = OrtSession.SessionOptions().apply {
                setIntraOpNumThreads(4)
                setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                setMemoryPatternOptimization(true)
                try {
                    addXnnpack(emptyMap())
                } catch (_: Throwable) {
                }
            }
            val modelBytes = context.assets.open(MODEL_ASSET_NAME).use { it.readBytes() }
            if (modelBytes.size < 1_000_000) {
                failed = true
                return false
            }
            val ortSession = ortEnv.createSession(modelBytes, opts)

            // Mapear índices de salida por nombre de forma segura
            val outNames = ortSession.outputNames.toList()
            idxFgr = outNames.indexOf("fgr").takeIf { it >= 0 } ?: 0
            idxPha = outNames.indexOf("pha").takeIf { it >= 0 } ?: 1
            idxR1 = outNames.indexOf("r1o").takeIf { it >= 0 } ?: 2
            idxR2 = outNames.indexOf("r2o").takeIf { it >= 0 } ?: 3
            idxR3 = outNames.indexOf("r3o").takeIf { it >= 0 } ?: 4
            idxR4 = outNames.indexOf("r4o").takeIf { it >= 0 } ?: 5

            env = ortEnv
            session = ortSession
            resetStates()
            initialized = true
            true
        } catch (_: Throwable) {
            failed = true
            false
        } finally {
            try {
                opts?.close()
            } catch (_: Throwable) {
            }
        }
    }

    fun resetStates() {
        for (i in 0 until 4) {
            rData[i] = floatArrayOf(0f)
            rShapes[i] = longArrayOf(1L, 1L, 1L, 1L)
        }
        lastMatW = 0
        lastMatH = 0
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
    ): Boolean {
        if (!isAvailable()) return false
        val ortEnv = env ?: return false
        val ortSession = session ?: return false

        // Dimensiones múltiplos de 16 óptimas para RVM (512x288 en 16:9)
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
                rTensors[i] = OnnxTensor.createTensor(
                    ortEnv,
                    FloatBuffer.wrap(rData[i]),
                    rShapes[i],
                )
            }

            val inputs = mapOf(
                "src" to srcTensor,
                "r1i" to rTensors[0]!!,
                "r2i" to rTensors[1]!!,
                "r3i" to rTensors[2]!!,
                "r4i" to rTensors[3]!!,
                "downsample_ratio" to ratioTensor,
            )

            ortSession.run(inputs).use { results ->
                val fgrTensor = results[idxFgr] as OnnxTensor
                val phaTensor = results[idxPha] as OnnxTensor

                val fgrBuf = fgrTensor.floatBuffer
                fgrBuf.rewind()
                fgrBuf.get(fgrArray, 0, min(fgrArray.size, fgrBuf.remaining()))

                val phaBuf = phaTensor.floatBuffer
                phaBuf.rewind()
                phaBuf.get(phaArray, 0, min(phaArray.size, phaBuf.remaining()))

                // Copiar nuevos estados recurrentes ANTES de cerrar `results`
                val rOutIndices = intArrayOf(idxR1, idxR2, idxR3, idxR4)
                for (i in 0 until 4) {
                    val rt = results[rOutIndices[i]] as OnnxTensor
                    val shape = rt.info.shape
                    val fb = rt.floatBuffer
                    fb.rewind()
                    val count = fb.remaining()
                    if (rData[i].size != count) {
                        rData[i] = FloatArray(count)
                    }
                    fb.get(rData[i], 0, count)
                    rShapes[i] = shape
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

        // 2. Componer mate alfa refinado + descontaminación de color de bordes sobre cámara HD
        compositeOntoHdFrame(
            srcPixels = srcPixels,
            outPixels = outPixels,
            outW = outW,
            outH = outH,
            matW = matW,
            matH = matH,
            sensitivity = sensitivity,
        )
        return true
    }

    private fun compositeOntoHdFrame(
        srcPixels: IntArray,
        outPixels: IntArray,
        outW: Int,
        outH: Int,
        matW: Int,
        matH: Int,
        sensitivity: Float,
    ) {
        // Curva suave calibrada para cuerpo completo y múltiples personas (sin borrar manos ni pantalones)
        // sensitivity default = 0.45 -> lo = 0.10 (limpia ruido fondo), hi = 0.83 (cuerpo 100% sólido)
        val lo = (sensitivity - 0.35f).coerceIn(0.03f, 0.38f)
        val hi = (0.72f + sensitivity * 0.24f).coerceIn(0.75f, 0.96f)
        val invRange = 1.0f / max(0.05f, hi - lo)

        val scaleX = (matW - 1).toFloat() / max(1, outW - 1).toFloat()
        val scaleY = (matH - 1).toFloat() / max(1, outH - 1).toFloat()
        val planeG = matW * matH
        val planeB = planeG * 2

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
                    // Interior sólido de cabeza, manos, ropa y pantalones: 100% cámara HD original
                    outPixels[idx] = (0xFF shl 24) or (srcPixels[idx] and 0x00FFFFFF)
                    continue
                }

                // Zona de borde (cabello, mangas, dedos): suavizado + color descontaminado `fgr` de RVM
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

                // Muestrear color descontaminado del primer plano (elimina halo blanco/gris de la pared)
                val mIdx = row0 + x0
                val fgrR = (fgrArray[mIdx] * 255f).coerceIn(0f, 255f)
                val fgrG = (fgrArray[planeG + mIdx] * 255f).coerceIn(0f, 255f)
                val fgrB = (fgrArray[planeB + mIdx] * 255f).coerceIn(0f, 255f)

                // Cuanto más cerca del borde externo, más peso al RGB descontaminado de RVM
                val edgeWeight = (1.0f - smoothAlpha) * 0.85f
                val outR = (camR * (1f - edgeWeight) + fgrR * edgeWeight).toInt().coerceIn(0, 255)
                val outG = (camG * (1f - edgeWeight) + fgrG * edgeWeight).toInt().coerceIn(0, 255)
                val outB = (camB * (1f - edgeWeight) + fgrB * edgeWeight).toInt().coerceIn(0, 255)

                outPixels[idx] = (a shl 24) or (outR shl 16) or (outG shl 8) or outB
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
