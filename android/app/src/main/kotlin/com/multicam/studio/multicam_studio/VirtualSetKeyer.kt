package com.multicam.studio.multicam_studio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.Looper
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
import kotlin.math.max
import kotlin.math.min

/**
 * Recorte de persona en tiempo real para el módulo SET 3D (tipo set virtual de televisión):
 * - Modo "ai_person": Google ML Kit Selfie Segmentation (STREAM_MODE, 100% offline en el dispositivo)
 *   para colocar a la persona directamente frente al Estudio TV 3D SIN necesitar tela verde.
 * - Modo "chroma_green" / "chroma_blue": Chroma Key de estudio con supresión de reflejo verde/azul
 *   para calidad broadcast de máxima nitidez con tela verde o azul.
 * - Entrega cuadros RGBA con transparencia real a Flutter mediante SurfaceProducer (Impeller/Vulkan),
 *   y nunca bloquea el hilo de WebRTC ni la conexión de cámaras.
 */
class VirtualSetKeyer(
    appContext: Context,
    private val textureRegistry: TextureRegistry,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NenoCamVirtualKeyer").apply { isDaemon = true }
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
    private var lightWrapEnabled: Boolean = true

    @Volatile
    private var lightWrapColor: Int = 0x38BDF8

    private val frameBusy = AtomicBoolean(false)
    private val hasFirstFrame = AtomicBoolean(false)

    // Buffers reutilizables en el hilo worker (cero GC por cuadro)
    private var yCopy = ByteArray(0)
    private var uCopy = ByteArray(0)
    private var vCopy = ByteArray(0)
    private var srcPixels = IntArray(0)
    private var outPixels = IntArray(0)
    private var prevAlpha = FloatArray(0)
    private var srcBitmap: Bitmap? = null
    private var outBitmap: Bitmap? = null
    private var currentOutW: Int = 0
    private var currentOutH: Int = 0
    private val drawPaint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)

    // Cache de métodos WebRTC por reflexión (evita dependencia de compilación duplicada con flutter_webrtc)
    private var videoSinkClass: Class<*>? = null

    fun start(
        trackId: String,
        mode: String,
        sensitivity: Float,
        smoothness: Float,
        lightWrap: Boolean = true,
        lightWrapColor: Int = 0x38BDF8,
    ): Map<String, Any>? {
        this.mode = mode
        this.sensitivity = sensitivity.coerceIn(0.15f, 0.90f)
        this.smoothness = smoothness.coerceIn(0.04f, 0.45f)
        this.lightWrapEnabled = lightWrap
        this.lightWrapColor = lightWrapColor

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

            // Inicializa RVM (Robust Video Matting multi-persona) en segundo plano; fallback ML Kit si falla
            if (mode == "ai_person") {
                worker.execute {
                    rvmEngine.resetStates()
                    if (!rvmEngine.isAvailable()) {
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
    ) {
        if (mode != null) {
            this.mode = mode
            if (mode == "ai_person") {
                worker.execute {
                    if (!rvmEngine.isAvailable()) {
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
    }

    fun getStatus(): Map<String, Any> {
        return mapOf(
            "active" to active,
            "ready" to hasFirstFrame.get(),
            "textureId" to (surfaceProducer?.id() ?: -1L),
            "width" to currentOutW,
            "height" to currentOutH,
        )
    }

    fun stop() {
        active = false
        hasFirstFrame.set(false)
        detachCurrentSink()
        worker.execute { rvmEngine.resetStates() }
        clearSurfaceTransparent()
    }

    fun release() {
        stop()
        worker.execute {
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
                srcBitmap?.recycle()
                outBitmap?.recycle()
            } catch (_: Throwable) {
            }
            srcBitmap = null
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
            worker.shutdownNow()
        } catch (_: Throwable) {
        }
    }

    private fun ensureProducer(): TextureRegistry.SurfaceProducer? {
        val existing = surfaceProducer
        if (existing != null) return existing
        return try {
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
        worker.execute {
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

            // 1. Buscar directamente con getRemoteTrack(trackId) en FlutterWebRTCPlugin
            val remoteTrack = invokeStringMethod(plugin, "getRemoteTrack", trackId)
                ?: invokeStringMethod(plugin, "getLocalTrack", trackId)
            if (remoteTrack != null && isVideoTrack(remoteTrack)) {
                return remoteTrack
            }

            // 2. Fallback: inspeccionar methodCallHandler (StateProvider)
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
     * Se ejecuta en el hilo receptor de WebRTC: copia los planos YUV en <1ms y libera el buffer
     * nativo de inmediato para no bloquear nunca la decodificación ni la conexión de cámaras.
     */
    private fun onWebRtcFrame(frame: Any) {
        if (!active) return
        if (!frameBusy.compareAndSet(false, true)) return

        var i420: Any? = null
        try {
            val getBuffer = frame.javaClass.getMethod("getBuffer")
            val getRotation = frame.javaClass.getMethod("getRotation")
            val buffer = getBuffer.invoke(frame) ?: run {
                frameBusy.set(false)
                return
            }
            val rotation = (getRotation.invoke(frame) as? Int) ?: 0
            val toI420 = buffer.javaClass.getMethod("toI420")
            i420 = toI420.invoke(buffer)
            if (i420 == null) {
                frameBusy.set(false)
                return
            }

            val i420Cls = i420.javaClass
            val srcW = (i420Cls.getMethod("getWidth").invoke(i420) as? Int) ?: 0
            val srcH = (i420Cls.getMethod("getHeight").invoke(i420) as? Int) ?: 0
            if (srcW < 16 || srcH < 16) {
                frameBusy.set(false)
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

            // Liberar inmediatamente el buffer nativo WebRTC antes de enviar al hilo worker
            try {
                i420Cls.getMethod("release").invoke(i420)
            } catch (_: Throwable) {
            }
            i420 = null

            val ySnap = yCopy
            val uSnap = uCopy
            val vSnap = vCopy
            worker.execute {
                try {
                    processFrameOnWorker(
                        ySnap, uSnap, vSnap,
                        srcW, srcH,
                        strideY, strideU, strideV,
                        rotation,
                    )
                } catch (_: Throwable) {
                } finally {
                    frameBusy.set(false)
                }
            }
        } catch (_: Throwable) {
            if (i420 != null) {
                try {
                    i420.javaClass.getMethod("release").invoke(i420)
                } catch (_: Throwable) {
                }
            }
            frameBusy.set(false)
        }
    }

    private fun processFrameOnWorker(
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

        val rotNorm = ((rotation % 360) + 360) % 360
        val rotatedW = if (rotNorm == 90 || rotNorm == 270) srcH else srcW
        val rotatedH = if (rotNorm == 90 || rotNorm == 270) srcW else srcH

        // Escala óptima: 960px máx para IA en tiempo real suave, 1280px máx para Chroma Verde/Azul HD
        val currentMode = mode
        val maxDim = if (currentMode == "ai_person") 960 else 1280
        val scale = if (max(rotatedW, rotatedH) > maxDim) {
            maxDim.toFloat() / max(rotatedW, rotatedH).toFloat()
        } else {
            1.0f
        }
        val outW = ((rotatedW * scale).toInt() and 0xFFFE).coerceAtLeast(64)
        val outH = ((rotatedH * scale).toInt() and 0xFFFE).coerceAtLeast(64)

        ensureBitmaps(outW, outH, producer)
        val srcBmp = srcBitmap ?: return
        val dstBmp = outBitmap ?: return
        val total = outW * outH

        // 1. Decodificar I420 -> ARGB con aritmética entera 16.16 (sin switch ni floats por píxel: ~3x más rápido)
        val stepXFP = ((rotatedW shl 16) / outW)
        val stepYFP = ((rotatedH shl 16) / outH)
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

        // 2. Aplicar recorte profesional (RVM multi-persona + Luz de Borde del estudio + fallback ML Kit / Chroma)
        if (currentMode == "ai_person") {
            val handledByRvm = rvmEngine.processFrame(
                srcPixels = srcPixels,
                outPixels = outPixels,
                outW = outW,
                outH = outH,
                sensitivity = sensitivity,
                lightWrapEnabled = lightWrapEnabled,
                lightWrapColor = lightWrapColor,
            )
            if (!handledByRvm) {
                srcBmp.setPixels(srcPixels, 0, outW, 0, 0, outW, outH)
                applyMlKitPersonMask(srcBmp, outW, outH)
            }
        } else {
            val isBlue = currentMode == "chroma_blue"
            applyBroadcastChromaKey(total, isBlue)
        }

        dstBmp.setPixels(outPixels, 0, outW, 0, 0, outW, outH)

        // 3. Pintar con transparencia real sobre SurfaceProducer de Flutter (protegido por lock)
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
    }

    private fun applyMlKitPersonMask(srcBmp: Bitmap, outW: Int, outH: Int) {
        val seg = ensureSegmenter()
        if (seg == null) {
            System.arraycopy(srcPixels, 0, outPixels, 0, outW * outH)
            return
        }

        val mask = try {
            val input = InputImage.fromBitmap(srcBmp, 0)
            Tasks.await(seg.process(input), 140, TimeUnit.MILLISECONDS)
        } catch (_: Throwable) {
            null
        }

        if (mask == null) {
            System.arraycopy(srcPixels, 0, outPixels, 0, outW * outH)
            return
        }

        val mw = mask.width
        val mh = mask.height
        val buf = mask.buffer
        buf.rewind()
        val rawMask = FloatArray(mw * mh)
        buf.asFloatBuffer().get(rawMask)

        // Cierre morfológico ligero 3x3 (dilate -> erode) para rellenar huecos en manos y pantalones oscuros
        val dilated = FloatArray(mw * mh)
        val maskFloats = FloatArray(mw * mh)
        for (my in 0 until mh) {
            val yMin = max(0, my - 1)
            val yMax = min(mh - 1, my + 1)
            for (mx in 0 until mw) {
                val xMin = max(0, mx - 1)
                val xMax = min(mw - 1, mx + 1)
                var mxVal = 0f
                for (yy in yMin..yMax) {
                    val row = yy * mw
                    for (xx in xMin..xMax) {
                        val v = rawMask[row + xx]
                        if (v > mxVal) mxVal = v
                    }
                }
                dilated[my * mw + mx] = mxVal
            }
        }
        for (my in 0 until mh) {
            val yMin = max(0, my - 1)
            val yMax = min(mh - 1, my + 1)
            for (mx in 0 until mw) {
                val xMin = max(0, mx - 1)
                val xMax = min(mw - 1, mx + 1)
                var mnVal = 1f
                for (yy in yMin..yMax) {
                    val row = yy * mw
                    for (xx in xMin..xMax) {
                        val v = dilated[row + xx]
                        if (v < mnVal) mnVal = v
                    }
                }
                maskFloats[my * mw + mx] = mnVal
            }
        }

        // Umbral seguro para cuerpo completo (no borra manos, cabello ni pantalones oscuros)
        val center = (0.14f + sensitivity * 0.44f).coerceIn(0.18f, 0.62f)
        val halfFeather = (0.07f + smoothness * 0.42f).coerceIn(0.07f, 0.24f)
        val lo = (center - halfFeather).coerceAtLeast(0.02f)
        val hi = (center + halfFeather).coerceAtMost(0.98f)
        val invRange = 1.0f / max(0.02f, hi - lo)

        val scaleX = (mw - 1).toFloat() / max(1, outW - 1).toFloat()
        val scaleY = (mh - 1).toFloat() / max(1, outH - 1).toFloat()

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

                val c00 = maskFloats[row0 + x0]
                val c10 = maskFloats[row0 + x1]
                val c01 = maskFloats[row1 + x0]
                val c11 = maskFloats[row1 + x1]

                val top = c00 + (c10 - c00) * wx
                val bot = c01 + (c11 - c01) * wx
                val conf = top * wyInv + bot * wy

                // Smoothstep anti-aliased para bordes naturales sin escalones
                val t = ((conf - lo) * invRange).coerceIn(0f, 1f)
                val smooth = t * t * (3f - 2f * t)

                val idx = dstRow + x
                val blended = prevAlpha[idx] * 0.26f + smooth * 0.74f
                prevAlpha[idx] = blended

                val a = (blended * 255f).toInt().coerceIn(0, 255)
                if (a <= 4) {
                    outPixels[idx] = 0
                } else {
                    val rgb = srcPixels[idx] and 0x00FFFFFF
                    outPixels[idx] = (a shl 24) or rgb
                }
            }
        }
    }

    /**
     * Chroma Key de calidad televisiva (Verde o Azul) con supresión automática de reflejo de color
     * en cabello y hombros. Corre en < 4 ms a 30 fps.
     */
    private fun applyBroadcastChromaKey(total: Int, isBlue: Boolean) {
        // Mayor sensitivity -> umbral más bajo (recorta más tonos verdes/azules)
        val keyThreshold = ((1.0f - sensitivity) * 85f + 14f).coerceIn(14f, 92f)
        val feather = (smoothness * 145f + 12f).coerceIn(12f, 75f)
        val invFeather = 1.0f / feather

        for (i in 0 until total) {
            val px = srcPixels[i]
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
                // Persona opaca, pero aplicamos supresión suave si hay ligero rebote verde/azul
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
                // Borde suave semi-transparente con supresión total de color de pantalla
                val t = ((dominance - keyThreshold) * invFeather).coerceIn(0f, 1f)
                val alphaF = 1.0f - (t * t * (3f - 2f * t))
                val a = (alphaF * 255f).toInt().coerceIn(0, 255)
                if (isBlue) {
                    b = min(b, maxOther)
                } else {
                    g = min(g, maxOther)
                }
                outPixels[i] = (a shl 24) or (r shl 16) or (g shl 8) or b
            }
        }
    }

    private fun ensureBitmaps(w: Int, h: Int, producer: TextureRegistry.SurfaceProducer) {
        if (currentOutW == w && currentOutH == h && srcBitmap != null && outBitmap != null) {
            return
        }
        try {
            srcBitmap?.recycle()
            outBitmap?.recycle()
        } catch (_: Throwable) {
        }
        currentOutW = w
        currentOutH = h
        val total = w * h
        srcPixels = IntArray(total)
        outPixels = IntArray(total)
        prevAlpha = FloatArray(total)
        srcBitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        outBitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply {
            setHasAlpha(true)
        }
        // Mantener SurfaceProducer en tamaño fijo 960x540 evita carreras nativas al cambiar tamaño en vivo.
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
