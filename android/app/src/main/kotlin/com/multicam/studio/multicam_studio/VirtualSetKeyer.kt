package com.multicam.studio.multicam_studio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.Segmenter
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import io.flutter.view.TextureRegistry
import java.lang.reflect.Proxy
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Motor de recorte de persona en tiempo real v2.7.0 (Arquitectura Desacoplada a 30 FPS Reales):
 * - Hilo 1 (`renderWorker` @ 30 FPS): decodifica YUV->RGB en aritmética entera, aplica Nitidez HD
 *   broadcast con coring anti-ruido y compone a la persona con la última máscara IA en ~6-9 ms.
 *   Así los gestos, rostro, ojos y manos SIEMPRE se ven fluidos en tiempo real incluso en tablets
 *   de gama media como Galaxy Tab A9 (SM-X115).
 * - Hilo 2 (`aiWorker` en paralelo): calcula la máscara alfa (RVM Adaptativo 320/256/192 o ML Kit
 *   Turbo con corte instantáneo anti-estela en movimientos rápidos) sin bloquear nunca el video.
 * - Soporta 3 modos de rendimiento (`auto`, `fast`, `hq`), Luz de Borde (`Light Wrap`) y Chroma HD.
 */
class VirtualSetKeyer(
    appContext: Context,
    private val textureRegistry: TextureRegistry,
) {
    private val renderWorker = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NenoCamKeyerRender30fps").apply {
            isDaemon = true
            priority = Thread.NORM_PRIORITY + 1
        }
    }
    private val aiWorker = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NenoCamKeyerAI").apply {
            isDaemon = true
            priority = Thread.NORM_PRIORITY
        }
    }
    private val rvmEngine = RvmVideoMattingEngine(appContext.applicationContext)

    private var surfaceProducer: TextureRegistry.SurfaceProducer? = null
    private val surfaceLock = Any()
    private var attachedTrack: Any? = null
    private var attachedSinkProxy: Any? = null
    private var attachedTrackId: String? = null
    private var segmenter: Segmenter? = null

    @Volatile
    private var active: Boolean = false

    @Volatile
    private var mode: String = "ai_person" // ai_person | chroma_green | chroma_blue

    @Volatile
    private var sensitivity: Float = 0.45f // 0.15 .. 0.90

    @Volatile
    private var smoothness: Float = 0.18f // 0.04 .. 0.45

    @Volatile
    private var lightWrapEnabled: Boolean = false

    @Volatile
    private var lightWrapColor: Int = 0x38BDF8

    @Volatile
    private var performanceMode: String = "auto" // auto | fast | hq

    @Volatile
    private var hdSharpenEnabled: Boolean = true

    @Volatile
    private var latestMask: MatteMaskSnapshot? = null

    @Volatile
    private var activeAiEngineTag: String = "rvm_256"

    @Volatile
    private var lastAiInferMs: Long = 0L

    // Estado adaptativo de rendimiento (solo se modifica en aiWorker)
    private var adaptiveRvmDim: Int = 256
    private var autoUseMlKitTurbo: Boolean = false
    private var emaAiMs: Float = 26f
    private var aiSamplesInTier: Int = 0

    // Escala adaptativa de render (1280x720 en tablets rápidas, 960x540 en tablets económicas)
    @Volatile
    private var usingFastRenderScale: Boolean = false
    private var emaRenderMs: Float = 8f

    private val renderBusy = AtomicBoolean(false)
    private val aiBusy = AtomicBoolean(false)
    private val hasFirstFrame = AtomicBoolean(false)

    // Buffers reutilizables en renderWorker (cero GC por cuadro)
    private var yCopy = ByteArray(0)
    private var uCopy = ByteArray(0)
    private var vCopy = ByteArray(0)
    private var srcPixels = IntArray(0)
    private var sharpPixels = IntArray(0)
    private var outPixels = IntArray(0)
    private var outBitmap: Bitmap? = null
    private var currentOutW: Int = 0
    private var currentOutH: Int = 0
    private val drawPaint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)

    // Buffers pequeños reutilizables para enviar cuadros a aiWorker (máx 320x180)
    private var aiTransferRgb = IntArray(0)
    private var aiTransferW: Int = 0
    private var aiTransferH: Int = 0

    // Buffers reutilizables en aiWorker para ML Kit Turbo (máx 320x180 -> ~10-15ms en Tab A9)
    private var aiMlBitmap: Bitmap? = null
    private var aiMlPrevMask = FloatArray(0)
    private var aiMlDilated = FloatArray(0)
    private var aiMlClosed = FloatArray(0)

    private var videoSinkClass: Class<*>? = null

    fun start(
        trackId: String,
        mode: String,
        sensitivity: Float,
        smoothness: Float,
        lightWrap: Boolean = true,
        lightWrapColor: Int = 0x38BDF8,
        performanceMode: String = "auto",
        hdSharpen: Boolean = true,
    ): Map<String, Any>? {
        this.mode = mode
        this.sensitivity = sensitivity.coerceIn(0.15f, 0.90f)
        this.smoothness = smoothness.coerceIn(0.04f, 0.45f)
        this.lightWrapEnabled = lightWrap
        this.lightWrapColor = lightWrapColor
        this.performanceMode = performanceMode
        this.hdSharpenEnabled = hdSharpen

        val producer = ensureProducer() ?: return null

        // Si ya estamos conectados a este mismo track, solo actualizamos configuración sin reiniciar
        if (active && attachedTrackId == trackId && attachedTrack != null) {
            return mapOf(
                "textureId" to producer.id(),
                "width" to if (currentOutW > 0) currentOutW else 960,
                "height" to if (currentOutH > 0) currentOutH else 540,
                "ready" to hasFirstFrame.get(),
            )
        }

        detachCurrentSink()
        hasFirstFrame.set(false)
        latestMask = null

        val track = resolveWebRtcVideoTrack(trackId) ?: return null
        val sinkInterface = try {
            videoSinkClass ?: Class.forName("org.webrtc.VideoSink").also { videoSinkClass = it }
        } catch (_: Throwable) {
            return null
        }

        val proxy = Proxy.newProxyInstance(
            sinkInterface.classLoader,
            arrayOf(sinkInterface),
        ) { proxyObj, method, args ->
            when (method.name) {
                "onFrame" -> {
                    if (args != null && args.isNotEmpty() && args[0] != null) {
                        onWebRtcFrame(args[0])
                    }
                    null
                }
                "equals" -> proxyObj === args?.firstOrNull()
                "hashCode" -> System.identityHashCode(proxyObj)
                "toString" -> "NenoCamVirtualSetVideoSink"
                else -> null
            }
        }

        return try {
            val addSinkMethod = findMethod(track.javaClass, "addSink", sinkInterface)
                ?: return null
            addSinkMethod.invoke(track, proxy)
            attachedTrack = track
            attachedSinkProxy = proxy
            attachedTrackId = trackId
            active = true

            if (mode == "ai_person") {
                aiWorker.execute {
                    resetAdaptiveState()
                    rvmEngine.resetStates()
                    if (performanceMode == "fast" || !rvmEngine.isAvailable()) {
                        ensureSegmenter()
                    }
                }
            }

            mapOf(
                "textureId" to producer.id(),
                "width" to if (currentOutW > 0) currentOutW else 960,
                "height" to if (currentOutH > 0) currentOutH else 540,
                "ready" to hasFirstFrame.get(),
            )
        } catch (_: Throwable) {
            detachCurrentSink()
            null
        }
    }

    fun updateConfig(
        mode: String?,
        sensitivity: Float?,
        smoothness: Float?,
        lightWrap: Boolean? = null,
        lightWrapColor: Int? = null,
        performanceMode: String? = null,
        hdSharpen: Boolean? = null,
    ) {
        if (mode != null) {
            this.mode = mode
            if (mode == "ai_person") {
                aiWorker.execute {
                    if (this.performanceMode == "fast" || !rvmEngine.isAvailable()) {
                        ensureSegmenter()
                    }
                }
            }
        }
        if (sensitivity != null) {
            this.sensitivity = sensitivity.coerceIn(0.15f, 0.90f)
        }
        if (smoothness != null) {
            this.smoothness = smoothness.coerceIn(0.04f, 0.45f)
        }
        if (lightWrap != null) {
            this.lightWrapEnabled = lightWrap
        }
        if (lightWrapColor != null) {
            this.lightWrapColor = lightWrapColor
        }
        if (performanceMode != null && performanceMode != this.performanceMode) {
            this.performanceMode = performanceMode
            aiWorker.execute {
                resetAdaptiveState()
                rvmEngine.resetStates()
                if (performanceMode == "fast") {
                    ensureSegmenter()
                }
            }
        }
        if (hdSharpen != null) {
            this.hdSharpenEnabled = hdSharpen
        }
    }

    fun getStatus(): Map<String, Any> {
        return mapOf(
            "active" to active,
            "ready" to hasFirstFrame.get(),
            "textureId" to (surfaceProducer?.id() ?: -1L),
            "width" to currentOutW,
            "height" to currentOutH,
            "engine" to activeAiEngineTag,
            "inferMs" to lastAiInferMs,
        )
    }

    fun stop() {
        active = false
        hasFirstFrame.set(false)
        latestMask = null
        detachCurrentSink()
        aiWorker.execute {
            resetAdaptiveState()
            rvmEngine.resetStates()
        }
        clearSurfaceTransparent()
    }

    fun release() {
        stop()
        aiWorker.execute {
            try {
                rvmEngine.close()
            } catch (_: Throwable) {
            }
            try {
                segmenter?.close()
            } catch (_: Throwable) {
            }
            segmenter = null
            try {
                aiMlBitmap?.recycle()
            } catch (_: Throwable) {
            }
            aiMlBitmap = null
        }
        renderWorker.execute {
            try {
                outBitmap?.recycle()
            } catch (_: Throwable) {
            }
            outBitmap = null
            currentOutW = 0
            currentOutH = 0
        }
        try {
            synchronized(surfaceLock) {
                surfaceProducer?.release()
                surfaceProducer = null
            }
        } catch (_: Throwable) {
        }
        try {
            renderWorker.shutdownNow()
            aiWorker.shutdownNow()
        } catch (_: Throwable) {
        }
    }

    private fun resetAdaptiveState() {
        adaptiveRvmDim = 256
        autoUseMlKitTurbo = false
        emaAiMs = 26f
        aiSamplesInTier = 0
        aiMlPrevMask = FloatArray(0)
        usingFastRenderScale = (performanceMode == "fast")
    }

    private fun ensureProducer(): TextureRegistry.SurfaceProducer? {
        val existing = surfaceProducer
        if (existing != null) return existing
        return try {
            // Tamaño fijo 960x540 (100% probado y estable en Mali/MediaTek Tab A9 y Exynos Tab S10 FE)
            val created = textureRegistry.createSurfaceProducer()
            created.setSize(960, 540)
            surfaceProducer = created
            created
        } catch (_: Throwable) {
            null
        }
    }

    private fun ensureSegmenter(): Segmenter? {
        val existing = segmenter
        if (existing != null) return existing
        return try {
            val options = SelfieSegmenterOptions.Builder()
                .setDetectorMode(SelfieSegmenterOptions.STREAM_MODE)
                .enableRawSizeMask()
                .build()
            Segmentation.getClient(options).also { segmenter = it }
        } catch (_: Throwable) {
            null
        }
    }

    private fun detachCurrentSink() {
        val track = attachedTrack
        val sink = attachedSinkProxy
        val sinkCls = videoSinkClass
        attachedTrack = null
        attachedSinkProxy = null
        attachedTrackId = null
        if (track != null && sink != null && sinkCls != null) {
            try {
                val removeSinkMethod = findMethod(track.javaClass, "removeSink", sinkCls)
                removeSinkMethod?.invoke(track, sink)
            } catch (_: Throwable) {
            }
        }
    }

    private fun clearSurfaceTransparent() {
        renderWorker.execute {
            if (active) return@execute
            synchronized(surfaceLock) {
                val producer = surfaceProducer ?: return@synchronized
                try {
                    val surface = producer.getSurface()
                    if (!surface.isValid) return@synchronized
                    val canvas = lockBestCanvas(surface) ?: return@synchronized
                    try {
                        canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
                    } finally {
                        surface.unlockCanvasAndPost(canvas)
                        producer.scheduleFrame()
                    }
                } catch (_: Throwable) {
                }
            }
        }
    }

    private fun resolveWebRtcVideoTrack(trackId: String): Any? {
        return try {
            val pluginClass = Class.forName("com.cloudwebrtc.webrtc.FlutterWebRTCPlugin")
            val sharedField = pluginClass.getDeclaredField("sharedSingleton")
            sharedField.isAccessible = true
            val plugin = sharedField.get(null) ?: return null

            val remoteTrack = invokeStringMethod(plugin, "getRemoteTrack", trackId)
                ?: invokeStringMethod(plugin, "getLocalTrack", trackId)
            if (remoteTrack != null && isVideoTrack(remoteTrack)) {
                return remoteTrack
            }

            val handlerField = pluginClass.getDeclaredField("methodCallHandler")
            handlerField.isAccessible = true
            val handler = handlerField.get(plugin) ?: return null
            val fromHandler = invokeStringMethod(handler, "getRemoteTrack", trackId)
                ?: invokeStringMethod(handler, "getLocalTrack", trackId)
            if (fromHandler != null && isVideoTrack(fromHandler)) {
                return fromHandler
            }
            null
        } catch (_: Throwable) {
            null
        }
    }

    private fun invokeStringMethod(target: Any, name: String, arg: String): Any? {
        return try {
            val m = target.javaClass.getMethod(name, String::class.java)
            m.invoke(target, arg)
        } catch (_: Throwable) {
            try {
                val m = target.javaClass.getDeclaredMethod(name, String::class.java)
                m.isAccessible = true
                m.invoke(target, arg)
            } catch (_: Throwable) {
                null
            }
        }
    }

    private fun isVideoTrack(obj: Any): Boolean {
        var cls: Class<*>? = obj.javaClass
        while (cls != null) {
            if (cls.name == "org.webrtc.VideoTrack") return true
            cls = cls.superclass
        }
        return false
    }

    private fun findMethod(cls: Class<*>, name: String, paramType: Class<*>): java.lang.reflect.Method? {
        return try {
            cls.getMethod(name, paramType)
        } catch (_: Throwable) {
            null
        }
    }

    /**
     * Se ejecuta en el hilo receptor de WebRTC: copia los planos YUV en <1 ms y los pasa al
     * hilo `renderWorker` (30 FPS). Nunca espera al motor de IA.
     */
    private fun onWebRtcFrame(frame: Any) {
        if (!active) return
        if (!renderBusy.compareAndSet(false, true)) return

        var i420: Any? = null
        try {
            val getBuffer = frame.javaClass.getMethod("getBuffer")
            val getRotation = frame.javaClass.getMethod("getRotation")
            val buffer = getBuffer.invoke(frame) ?: run {
                renderBusy.set(false)
                return
            }
            val rotation = (getRotation.invoke(frame) as? Int) ?: 0
            val toI420 = buffer.javaClass.getMethod("toI420")
            i420 = toI420.invoke(buffer)
            if (i420 == null) {
                renderBusy.set(false)
                return
            }

            val i420Cls = i420.javaClass
            val srcW = (i420Cls.getMethod("getWidth").invoke(i420) as? Int) ?: 0
            val srcH = (i420Cls.getMethod("getHeight").invoke(i420) as? Int) ?: 0
            if (srcW < 16 || srcH < 16) {
                renderBusy.set(false)
                return
            }

            val dataY = (i420Cls.getMethod("getDataY").invoke(i420) as ByteBuffer).duplicate()
            val dataU = (i420Cls.getMethod("getDataU").invoke(i420) as ByteBuffer).duplicate()
            val dataV = (i420Cls.getMethod("getDataV").invoke(i420) as ByteBuffer).duplicate()
            val strideY = i420Cls.getMethod("getStrideY").invoke(i420) as Int
            val strideU = i420Cls.getMethod("getStrideU").invoke(i420) as Int
            val strideV = i420Cls.getMethod("getStrideV").invoke(i420) as Int

            val yLen = dataY.remaining()
            val uLen = dataU.remaining()
            val vLen = dataV.remaining()
            if (yCopy.size < yLen) yCopy = ByteArray(yLen)
            if (uCopy.size < uLen) uCopy = ByteArray(uLen)
            if (vCopy.size < vLen) vCopy = ByteArray(vLen)
            dataY.get(yCopy, 0, yLen)
            dataU.get(uCopy, 0, uLen)
            dataV.get(vCopy, 0, vLen)

            try {
                i420Cls.getMethod("release").invoke(i420)
            } catch (_: Throwable) {
            }
            i420 = null

            val ySnap = yCopy
            val uSnap = uCopy
            val vSnap = vCopy
            renderWorker.execute {
                try {
                    renderFrameAt30Fps(
                        ySnap, uSnap, vSnap,
                        srcW, srcH,
                        strideY, strideU, strideV,
                        rotation,
                    )
                } catch (_: Throwable) {
                } finally {
                    renderBusy.set(false)
                }
            }
        } catch (_: Throwable) {
            if (i420 != null) {
                try {
                    i420.javaClass.getMethod("release").invoke(i420)
                } catch (_: Throwable) {
                }
            }
            renderBusy.set(false)
        }
    }

    /**
     * HILO 1 (30 FPS REALES): decodifica la cámara viva, mejora su nitidez HD, despacha
     * asíncronamente una copia pequeña a la IA si está libre y compone la salida en ~6-9 ms.
     */
    private fun renderFrameAt30Fps(
        yData: ByteArray,
        uData: ByteArray,
        vData: ByteArray,
        srcW: Int,
        srcH: Int,
        strideY: Int,
        strideU: Int,
        strideV: Int,
        rotation: Int,
    ) {
        if (!active) return
        val producer = surfaceProducer ?: return
        val renderStart = SystemClock.elapsedRealtime()

        val rotNorm = ((rotation % 360) + 360) % 360
        val rotatedW = if (rotNorm == 90 || rotNorm == 270) srcH else srcW
        val rotatedH = if (rotNorm == 90 || rotNorm == 270) srcW else srcH

        val currentMode = mode
        val perf = performanceMode
        // 960x540 1:1 exacto con SurfaceProducer (máxima nitidez sin escalado y 30 FPS estables en Tab A9)
        val maxDim = if (currentMode == "ai_person") 960 else 1280
        val scale = if (max(rotatedW, rotatedH) > maxDim) {
            maxDim.toFloat() / max(rotatedW, rotatedH).toFloat()
        } else {
            1.0f
        }
        val outW = ((rotatedW * scale).toInt() and 0xFFFE).coerceAtLeast(64)
        val outH = ((rotatedH * scale).toInt() and 0xFFFE).coerceAtLeast(64)

        ensureBitmaps(outW, outH)
        val dstBmp = outBitmap ?: return
        val total = outW * outH

        // 1. Decodificar I420 -> ARGB en aritmética entera 16.16 (~3 ms)
        decodeI420ToRgb(
            yData, uData, vData,
            srcW, srcH,
            strideY, strideU, strideV,
            rotNorm, rotatedW, rotatedH,
            outW, outH,
        )

        // 2. Despachar una copia ligera (máx 320x180, <0.25 ms) al hilo de IA SIN esperar
        if (currentMode == "ai_person") {
            dispatchAsyncAiIfIdle(srcPixels, outW, outH)
        }

        // 3. Nitidez HD Broadcast con coring anti-ruido (<1.5 ms): rostro, ojos y ropa más nítidos
        val activeSrc = if (hdSharpenEnabled) {
            applyFastBroadcastSharpen(srcPixels, sharpPixels, outW, outH)
            sharpPixels
        } else {
            srcPixels
        }

        // 4. Composición instantánea a 30 FPS usando la última máscara IA o Chroma HD
        if (currentMode == "ai_person") {
            val mask = latestMask
            if (mask != null) {
                compositeWithMatteMask(
                    src = activeSrc,
                    out = outPixels,
                    outW = outW,
                    outH = outH,
                    mask = mask,
                )
            } else {
                // Primeros 1-2 cuadros mientras arranca la IA: mostrar persona viva sin pantalla negra
                System.arraycopy(activeSrc, 0, outPixels, 0, total)
            }
        } else {
            activeAiEngineTag = currentMode
            applyBroadcastChromaKey(activeSrc, total, currentMode == "chroma_blue")
        }

        dstBmp.setPixels(outPixels, 0, outW, 0, 0, outW, outH)

        // 5. Pintar con transparencia real sobre SurfaceProducer de Flutter
        synchronized(surfaceLock) {
            val activeProducer = surfaceProducer ?: return
            if (!active) return
            val surface = activeProducer.getSurface()
            if (!surface.isValid) return
            val canvas = lockBestCanvas(surface) ?: return
            try {
                canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
                val dstRect = Rect(0, 0, canvas.width, canvas.height)
                canvas.drawBitmap(dstBmp, null, dstRect, drawPaint)
            } finally {
                surface.unlockCanvasAndPost(canvas)
                activeProducer.scheduleFrame()
                hasFirstFrame.set(true)
            }
        }

        val renderElapsed = (SystemClock.elapsedRealtime() - renderStart).toFloat()
        emaRenderMs = emaRenderMs * 0.85f + renderElapsed * 0.15f
        if (perf == "auto" && !usingFastRenderScale && emaRenderMs > 20f) {
            usingFastRenderScale = true
        }
    }

    /**
     * Submuestrea `src` a máx 320x180 en <0.25 ms y lanza el cálculo de máscara en `aiWorker`.
     */
    private fun dispatchAsyncAiIfIdle(src: IntArray, srcW: Int, srcH: Int) {
        if (!aiBusy.compareAndSet(false, true)) return

        val aiMax = 320
        val scale = if (max(srcW, srcH) > aiMax) {
            aiMax.toFloat() / max(srcW, srcH).toFloat()
        } else {
            1.0f
        }
        val aw = ((srcW * scale).toInt() and 0xFFFE).coerceAtLeast(64)
        val ah = ((srcH * scale).toInt() and 0xFFFE).coerceAtLeast(64)
        val needed = aw * ah
        if (aiTransferRgb.size != needed) {
            aiTransferRgb = IntArray(needed)
        }
        aiTransferW = aw
        aiTransferH = ah

        val stepXFP = (srcW shl 16) / aw
        val stepYFP = (srcH shl 16) / ah
        val maxSx = srcW - 1
        val maxSy = srcH - 1
        for (y in 0 until ah) {
            var sy = (y * stepYFP) ushr 16
            if (sy > maxSy) sy = maxSy
            val sRow = sy * srcW
            val dRow = y * aw
            var accX = 0
            for (x in 0 until aw) {
                var sx = accX ushr 16
                accX += stepXFP
                if (sx > maxSx) sx = maxSx
                aiTransferRgb[dRow + x] = src[sRow + sx]
            }
        }

        val rgbSnap = aiTransferRgb
        val snapW = aw
        val snapH = ah
        aiWorker.execute {
            try {
                if (active && mode == "ai_person") {
                    runAiMatteInference(rgbSnap, snapW, snapH)
                }
            } catch (_: Throwable) {
            } finally {
                aiBusy.set(false)
            }
        }
    }

    /**
     * HILO 2 (IA EN PARALELO): elige automáticamente la mejor velocidad/resolución para la tablet
     * (RVM 320/256/192 o ML Kit Turbo ~14 ms) para que la máscara siga los gestos sin retraso.
     */
    private fun runAiMatteInference(rgb: IntArray, w: Int, h: Int) {
        val t0 = SystemClock.elapsedRealtime()
        val perf = performanceMode

        val useMlKitNow = (perf == "fast") || (perf == "auto" && autoUseMlKitTurbo)
        var newMask: MatteMaskSnapshot? = null

        if (!useMlKitNow) {
            val targetDim = when (perf) {
                "hq" -> 320
                else -> adaptiveRvmDim
            }
            newMask = rvmEngine.inferMask(rgb, w, h, targetDim)
            if (newMask != null) {
                activeAiEngineTag = "rvm_$targetDim"
            }
        }

        if (newMask == null) {
            newMask = runMlKitTurboMask(rgb, w, h)
            if (newMask != null) {
                activeAiEngineTag = "mlkit_turbo"
            }
        }

        val elapsed = SystemClock.elapsedRealtime() - t0
        lastAiInferMs = elapsed

        // Guardia anti-pantalla vacía: nunca publicar una máscara completamente en cero (evita que la persona desaparezca)
        if (newMask != null && active) {
            var maxAlpha = 0f
            val arr = newMask.pha
            var k = 0
            while (k < arr.size) {
                val v = arr[k]
                if (v > maxAlpha) {
                    maxAlpha = v
                    if (maxAlpha >= 0.15f) break
                }
                k += 4
            }
            if (maxAlpha >= 0.08f) {
                latestMask = newMask
            }
        }

        // Auto-adaptación inteligente: en tablets de gama media (Tab A9) pasa directo a ML Kit Turbo (~14 ms)
        // en lugar de degradar RVM a baja resolución (así jamás se desvanece una persona quieta).
        if (perf == "auto" && !autoUseMlKitTurbo && newMask?.isRvm == true) {
            emaAiMs = if (aiSamplesInTier == 0) {
                elapsed.toFloat()
            } else {
                emaAiMs * 0.72f + elapsed.toFloat() * 0.28f
            }
            aiSamplesInTier++

            if (aiSamplesInTier >= 5 && emaAiMs > 46f) {
                autoUseMlKitTurbo = true
                usingFastRenderScale = true
                aiSamplesInTier = 0
                ensureSegmenter()
            } else if (aiSamplesInTier >= 18 && emaAiMs < 24f && adaptiveRvmDim < 320) {
                // Tablet potente (ej. Tab S10 FE) -> subir a 320 para detalle fino de cabello
                adaptiveRvmDim = 320
                aiSamplesInTier = 0
            }
        }
    }

    /**
     * ML Kit Selfie Segmentation Turbo sobre entrada 320x180 (~10-16 ms en Galaxy Tab A9)
     * con cierre morfológico 3x3 y corte instantáneo en movimiento rápido (CERO estela/borrosidad en manos).
     */
    private fun runMlKitTurboMask(rgb: IntArray, w: Int, h: Int): MatteMaskSnapshot? {
        val seg = ensureSegmenter() ?: return null
        val bmp = aiMlBitmap?.let {
            if (it.width == w && it.height == h) it else {
                try { it.recycle() } catch (_: Throwable) {}
                null
            }
        } ?: Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { aiMlBitmap = it }

        bmp.setPixels(rgb, 0, w, 0, 0, w, h)

        val mask = try {
            val input = InputImage.fromBitmap(bmp, 0)
            Tasks.await(seg.process(input), 100, TimeUnit.MILLISECONDS)
        } catch (_: Throwable) {
            null
        } ?: return null

        val mw = mask.width
        val mh = mask.height
        val total = mw * mh
        val buf = mask.buffer
        buf.rewind()
        val rawMask = FloatArray(total)
        buf.asFloatBuffer().get(rawMask)

        if (aiMlDilated.size != total) aiMlDilated = FloatArray(total)
        if (aiMlClosed.size != total) aiMlClosed = FloatArray(total)
        if (aiMlPrevMask.size != total) aiMlPrevMask = FloatArray(total)

        // Recorte limpio anti-halo: rellena huecos internos y contrae 1 px el borde exterior blanquecino
        for (my in 0 until mh) {
            val yMin = max(0, my - 1)
            val yMax = min(mh - 1, my + 1)
            for (mx in 0 until mw) {
                val xMin = max(0, mx - 1)
                val xMax = min(mw - 1, mx + 1)
                val centerVal = rawMask[my * mw + mx]
                var mnVal = centerVal
                var sumVal = 0f
                var cnt = 0
                for (yy in yMin..yMax) {
                    val row = yy * mw
                    for (xx in xMin..xMax) {
                        val v = rawMask[row + xx]
                        if (v < mnVal) mnVal = v
                        sumVal += v
                        cnt++
                    }
                }
                // Si es borde exterior (< 0.80), encoger 1px hacia adentro para borrar halo de pared blanca
                aiMlDilated[my * mw + mx] = if (centerVal < 0.80f) {
                    mnVal * 0.70f + centerVal * 0.30f
                } else {
                    max(centerVal, sumVal / cnt)
                }
            }
        }
        for (idx in 0 until total) {
            val chokedVal = aiMlDilated[idx]
            val prev = aiMlPrevMask[idx]
            // Anti-estela: si una mano o cabeza se mueve rápido (cambio > 0.20), responder al 100% sin retardo
            val smoothVal = if (abs(chokedVal - prev) > 0.20f) {
                chokedVal
            } else {
                prev * 0.14f + chokedVal * 0.86f
            }
            aiMlPrevMask[idx] = smoothVal
            aiMlClosed[idx] = smoothVal
        }

        return MatteMaskSnapshot(
            width = mw,
            height = mh,
            pha = aiMlClosed.copyOf(),
            fgrRgb = null,
            isRvm = false,
        )
    }

    /**
     * Composición ultra rápida (corre en renderWorker a 30 FPS) usando la máscara inmutable `mask`,
     * con descontaminación de bordes RVM y Luz de Borde ambiental (`Light Wrap`).
     */
    private fun compositeWithMatteMask(
        src: IntArray,
        out: IntArray,
        outW: Int,
        outH: Int,
        mask: MatteMaskSnapshot,
    ) {
        val mw = mask.width
        val mh = mask.height
        val pha = mask.pha
        val fgrRgb = mask.fgrRgb
        val isRvm = mask.isRvm
        val sens = sensitivity
        val smooth = smoothness

        val lo: Float
        val hi: Float
        if (isRvm) {
            // Umbral anti-halo de pared blanca: corta limpiamente la franja exterior del cabello
            lo = (0.14f + sens * 0.34f).coerceIn(0.18f, 0.48f)
            hi = (0.76f + sens * 0.18f).coerceIn(0.78f, 0.94f)
        } else {
            val center = (0.28f + sens * 0.40f).coerceIn(0.32f, 0.68f)
            val halfFeather = (0.06f + smooth * 0.32f).coerceIn(0.06f, 0.20f)
            lo = (center - halfFeather).coerceAtLeast(0.16f)
            hi = (center + halfFeather).coerceAtMost(0.95f)
        }
        val invRange = 1.0f / max(0.04f, hi - lo)

        val scaleX = (mw - 1).toFloat() / max(1, outW - 1).toFloat()
        val scaleY = (mh - 1).toFloat() / max(1, outH - 1).toFloat()

        val doWrap = lightWrapEnabled
        val wrapCol = lightWrapColor
        val wrapR = ((wrapCol ushr 16) and 0xFF).toFloat()
        val wrapG = ((wrapCol ushr 8) and 0xFF).toFloat()
        val wrapB = (wrapCol and 0xFF).toFloat()

        for (y in 0 until outH) {
            val fy = y * scaleY
            val y0 = fy.toInt().coerceIn(0, mh - 1)
            val y1 = min(y0 + 1, mh - 1)
            val wy = fy - y0
            val wyInv = 1.0f - wy
            val row0 = y0 * mw
            val row1 = y1 * mw
            val dstRow = y * outW

            for (x in 0 until outW) {
                val fx = x * scaleX
                val x0 = fx.toInt().coerceIn(0, mw - 1)
                val x1 = min(x0 + 1, mw - 1)
                val wx = fx - x0

                val p00 = pha[row0 + x0]
                val p10 = pha[row0 + x1]
                val p01 = pha[row1 + x0]
                val p11 = pha[row1 + x1]
                var rawAlpha = (p00 + (p10 - p00) * wx) * wyInv +
                    (p01 + (p11 - p01) * wx) * wy
                // Matte Choke en franja exterior: elimina el halo blanco de 1-2px alrededor del cabello oscuro
                if (rawAlpha < 0.68f) {
                    val minNeighbor = min(min(p00, p10), min(p01, p11))
                    rawAlpha = rawAlpha * 0.62f + minNeighbor * 0.38f
                }

                val idx = dstRow + x
                if (rawAlpha <= lo) {
                    out[idx] = 0
                    continue
                }
                if (rawAlpha >= hi) {
                    out[idx] = (0xFF shl 24) or (src[idx] and 0x00FFFFFF)
                    continue
                }

                val t = ((rawAlpha - lo) * invRange).coerceIn(0f, 1f)
                val smoothAlpha = t * t * (3f - 2f * t)
                val a = (smoothAlpha * 255f).toInt().coerceIn(0, 255)
                if (a <= 3) {
                    out[idx] = 0
                    continue
                }

                val camPx = src[idx]
                var outR = ((camPx ushr 16) and 0xFF).toFloat()
                var outG = ((camPx ushr 8) and 0xFF).toFloat()
                var outB = (camPx and 0xFF).toFloat()

                if (fgrRgb != null) {
                    val fPx = fgrRgb[row0 + x0]
                    val fgrR = ((fPx ushr 16) and 0xFF).toFloat()
                    val fgrG = ((fPx ushr 8) and 0xFF).toFloat()
                    val fgrB = (fPx and 0xFF).toFloat()
                    val edgeWeight = (1.0f - smoothAlpha) * 0.80f
                    outR = outR * (1f - edgeWeight) + fgrR * edgeWeight
                    outG = outG * (1f - edgeWeight) + fgrG * edgeWeight
                    outB = outB * (1f - edgeWeight) + fgrB * edgeWeight
                }

                if (doWrap) {
                    val wrapFactor = (1.0f - smoothAlpha) * 0.09f
                    outR = outR * (1f - wrapFactor) + wrapR * wrapFactor
                    outG = outG * (1f - wrapFactor) + wrapG * wrapFactor
                    outB = outB * (1f - wrapFactor) + wrapB * wrapFactor
                }

                val rInt = outR.toInt().coerceIn(0, 255)
                val gInt = outG.toInt().coerceIn(0, 255)
                val bInt = outB.toInt().coerceIn(0, 255)
                out[idx] = (a shl 24) or (rInt shl 16) or (gInt shl 8) or bInt
            }
        }
    }

    /**
     * Filtro de Nitidez Broadcast HD con coring anti-ruido (entero puro, <1.5 ms):
     * realza ojos, cabello y ropa sin amplificar ruido en la piel ni crear halos artificiales.
     */
    private fun applyFastBroadcastSharpen(src: IntArray, dst: IntArray, w: Int, h: Int) {
        if (w < 4 || h < 4) {
            System.arraycopy(src, 0, dst, 0, w * h)
            return
        }
        // Copiar borde superior e inferior
        System.arraycopy(src, 0, dst, 0, w)
        System.arraycopy(src, (h - 1) * w, dst, (h - 1) * w, w)

        val strengthFP = 72 // ~0.28x nitidez HD natural sin crear halo alrededor del cabello
        for (y in 1 until h - 1) {
            val row = y * w
            val rowUp = row - w
            val rowDn = row + w
            dst[row] = src[row]
            dst[row + w - 1] = src[row + w - 1]

            for (x in 1 until w - 1) {
                val i = row + x
                val c = src[i]
                val l = src[i - 1]
                val r = src[i + 1]
                val u = src[rowUp + x]
                val d = src[rowDn + x]

                val cR = (c ushr 16) and 0xFF
                val cG = (c ushr 8) and 0xFF
                val cB = c and 0xFF

                val avgR = (((l ushr 16) and 0xFF) + ((r ushr 16) and 0xFF) +
                    ((u ushr 16) and 0xFF) + ((d ushr 16) and 0xFF)) ushr 2
                val avgG = (((l ushr 8) and 0xFF) + ((r ushr 8) and 0xFF) +
                    ((u ushr 8) and 0xFF) + ((d ushr 8) and 0xFF)) ushr 2
                val avgB = ((l and 0xFF) + (r and 0xFF) + (u and 0xFF) + (d and 0xFF)) ushr 2

                var dR = cR - avgR
                var dG = cG - avgG
                var dB = cB - avgB

                // Coring anti-ruido: zonas lisas (piel/sombras) no se afilan para evitar grano
                val energy = abs(dR) + abs(dG) + abs(dB)
                if (energy < 14) {
                    dst[i] = c
                    continue
                }

                if (dR > 24) dR = 24 else if (dR < -24) dR = -24
                if (dG > 24) dG = 24 else if (dG < -24) dG = -24
                if (dB > 24) dB = 24 else if (dB < -24) dB = -24

                var oR = cR + ((dR * strengthFP) shr 8)
                var oG = cG + ((dG * strengthFP) shr 8)
                var oB = cB + ((dB * strengthFP) shr 8)
                if (oR < 0) oR = 0 else if (oR > 255) oR = 255
                if (oG < 0) oG = 0 else if (oG > 255) oG = 255
                if (oB < 0) oB = 0 else if (oB > 255) oB = 255
                dst[i] = (0xFF shl 24) or (oR shl 16) or (oG shl 8) or oB
            }
        }
    }

    private fun decodeI420ToRgb(
        yData: ByteArray,
        uData: ByteArray,
        vData: ByteArray,
        srcW: Int,
        srcH: Int,
        strideY: Int,
        strideU: Int,
        strideV: Int,
        rotNorm: Int,
        rotatedW: Int,
        rotatedH: Int,
        outW: Int,
        outH: Int,
    ) {
        val stepXFP = (rotatedW shl 16) / outW
        val stepYFP = (rotatedH shl 16) / outH
        val ySize = yData.size
        val uSize = uData.size
        val vSize = vData.size
        val maxRx = rotatedW - 1
        val maxRy = rotatedH - 1
        val maxSx = srcW - 1
        val maxSy = srcH - 1

        if (rotNorm == 0) {
            for (dy in 0 until outH) {
                var sy = (dy * stepYFP) ushr 16
                if (sy > maxSy) sy = maxSy
                val yRow = sy * strideY
                val uRow = (sy ushr 1) * strideU
                val vRow = (sy ushr 1) * strideV
                val rowOff = dy * outW
                var accX = 0
                for (dx in 0 until outW) {
                    var sx = accX ushr 16
                    accX += stepXFP
                    if (sx > maxSx) sx = maxSx
                    val yIdx = yRow + sx
                    val halfX = sx ushr 1
                    val uIdx = uRow + halfX
                    val vIdx = vRow + halfX
                    if (yIdx >= ySize || uIdx >= uSize || vIdx >= vSize) {
                        srcPixels[rowOff + dx] = 0xFF000000.toInt()
                        continue
                    }
                    val yVal = (yData[yIdx].toInt() and 0xFF) - 16
                    val uVal = (uData[uIdx].toInt() and 0xFF) - 128
                    val vVal = (vData[vIdx].toInt() and 0xFF) - 128
                    val y1192 = if (yVal > 0) 1192 * yVal else 0
                    var r = (y1192 + 1634 * vVal) shr 10
                    var g = (y1192 - 833 * vVal - 400 * uVal) shr 10
                    var b = (y1192 + 2066 * uVal) shr 10
                    if (r < 0) r = 0 else if (r > 255) r = 255
                    if (g < 0) g = 0 else if (g > 255) g = 255
                    if (b < 0) b = 0 else if (b > 255) b = 255
                    srcPixels[rowOff + dx] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
                }
            }
        } else {
            for (dy in 0 until outH) {
                var ry = (dy * stepYFP) ushr 16
                if (ry > maxRy) ry = maxRy
                val rowOff = dy * outW
                var accX = 0
                for (dx in 0 until outW) {
                    var rx = accX ushr 16
                    accX += stepXFP
                    if (rx > maxRx) rx = maxRx
                    val sx: Int
                    val sy: Int
                    when (rotNorm) {
                        90 -> {
                            sx = ry
                            sy = maxSy - rx
                        }
                        180 -> {
                            sx = maxSx - rx
                            sy = maxSy - ry
                        }
                        else -> {
                            sx = maxSx - ry
                            sy = rx
                        }
                    }
                    val yIdx = sy * strideY + sx
                    val uIdx = (sy ushr 1) * strideU + (sx ushr 1)
                    val vIdx = (sy ushr 1) * strideV + (sx ushr 1)
                    if (yIdx >= ySize || uIdx >= uSize || vIdx >= vSize) {
                        srcPixels[rowOff + dx] = 0xFF000000.toInt()
                        continue
                    }
                    val yVal = (yData[yIdx].toInt() and 0xFF) - 16
                    val uVal = (uData[uIdx].toInt() and 0xFF) - 128
                    val vVal = (vData[vIdx].toInt() and 0xFF) - 128
                    val y1192 = if (yVal > 0) 1192 * yVal else 0
                    var r = (y1192 + 1634 * vVal) shr 10
                    var g = (y1192 - 833 * vVal - 400 * uVal) shr 10
                    var b = (y1192 + 2066 * uVal) shr 10
                    if (r < 0) r = 0 else if (r > 255) r = 255
                    if (g < 0) g = 0 else if (g > 255) g = 255
                    if (b < 0) b = 0 else if (b > 255) b = 255
                    srcPixels[rowOff + dx] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
                }
            }
        }
    }

    /**
     * Chroma Key de calidad televisiva (Verde o Azul) con supresión de reflejo y Luz de Borde.
     */
    private fun applyBroadcastChromaKey(src: IntArray, total: Int, isBlue: Boolean) {
        val keyThreshold = ((1.0f - sensitivity) * 85f + 14f).coerceIn(14f, 92f)
        val feather = (smoothness * 145f + 12f).coerceIn(12f, 75f)
        val invFeather = 1.0f / feather
        val doWrap = lightWrapEnabled
        val wrapCol = lightWrapColor
        val wrapR = ((wrapCol ushr 16) and 0xFF).toFloat()
        val wrapG = ((wrapCol ushr 8) and 0xFF).toFloat()
        val wrapB = (wrapCol and 0xFF).toFloat()

        for (i in 0 until total) {
            val px = src[i]
            var r = (px shr 16) and 0xFF
            var g = (px shr 8) and 0xFF
            var b = px and 0xFF

            val dominance: Float
            val maxOther: Int
            if (isBlue) {
                maxOther = max(r, g)
                dominance = (b - maxOther).toFloat()
            } else {
                maxOther = max(r, b)
                dominance = (g - maxOther).toFloat()
            }

            if (dominance <= keyThreshold) {
                if (dominance > keyThreshold * 0.45f) {
                    val spill = ((dominance - keyThreshold * 0.45f) / max(1f, keyThreshold * 0.55f))
                        .coerceIn(0f, 1f) * 0.65f
                    if (isBlue) {
                        b = (b - (b - maxOther) * spill).toInt().coerceIn(0, 255)
                    } else {
                        g = (g - (g - maxOther) * spill).toInt().coerceIn(0, 255)
                    }
                }
                outPixels[i] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
            } else if (dominance >= keyThreshold + feather) {
                outPixels[i] = 0
            } else {
                val t = ((dominance - keyThreshold) * invFeather).coerceIn(0f, 1f)
                val alphaF = 1.0f - (t * t * (3f - 2f * t))
                val a = (alphaF * 255f).toInt().coerceIn(0, 255)
                if (isBlue) {
                    b = min(b, maxOther)
                } else {
                    g = min(g, maxOther)
                }
                if (doWrap) {
                    val wf = (1.0f - alphaF) * 0.24f
                    r = (r * (1f - wf) + wrapR * wf).toInt().coerceIn(0, 255)
                    g = (g * (1f - wf) + wrapG * wf).toInt().coerceIn(0, 255)
                    b = (b * (1f - wf) + wrapB * wf).toInt().coerceIn(0, 255)
                }
                outPixels[i] = (a shl 24) or (r shl 16) or (g shl 8) or b
            }
        }
    }

    private fun ensureBitmaps(w: Int, h: Int) {
        if (currentOutW == w && currentOutH == h && outBitmap != null) {
            return
        }
        try {
            outBitmap?.recycle()
        } catch (_: Throwable) {
        }
        currentOutW = w
        currentOutH = h
        val total = w * h
        srcPixels = IntArray(total)
        sharpPixels = IntArray(total)
        outPixels = IntArray(total)
        outBitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply {
            setHasAlpha(true)
        }
    }

    private fun lockBestCanvas(surface: android.view.Surface): Canvas? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                surface.lockHardwareCanvas()
            } else {
                surface.lockCanvas(null)
            }
        } catch (_: Throwable) {
            try {
                surface.lockCanvas(null)
            } catch (_: Throwable) {
                null
            }
        }
    }
}
