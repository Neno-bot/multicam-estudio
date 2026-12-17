package com.multicam.studio.multicam_studio

import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.nenocam.studio/rtmp"
        private const val EVENT_CHANNEL = "com.nenocam.studio/rtmp_events"
        private const val RECORDER_METHOD_CHANNEL = "com.nenocam.studio/recorder"
        private const val RECORDER_EVENT_CHANNEL = "com.nenocam.studio/recorder_events"
        private const val AUDIO_METER_EVENT_CHANNEL = "com.nenocam.studio/audio_meter"
        private const val VIRTUAL_SET_KEYER_CHANNEL = "com.nenocam.studio/virtual_set_keyer"
    }

    private var eventSink: EventChannel.EventSink? = null
    private var recorderEventSink: EventChannel.EventSink? = null
    private var audioMeterSink: EventChannel.EventSink? = null
    private var virtualSetKeyer: VirtualSetKeyer? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private val audioMeterTicker = object : Runnable {
        override fun run() {
            val sink = audioMeterSink ?: return
            try {
                sink.success(DirectorAudioRouter.getAudioMeterSnapshot())
            } catch (_: Exception) {
            }
            if (audioMeterSink != null) {
                mainHandler.postDelayed(this, 90L)
            }
        }
    }

    // Usa FlutterTextureView para que PixelCopy capture el video real (cámaras, videos, capas)
    // sin quedar en negro por el agujero de SurfaceView.
    override fun getRenderMode(): RenderMode = RenderMode.texture

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ProgramCanvasCapture.attachActivity(this)
        acquireWifiMulticastLock()
    }

    private fun acquireWifiMulticastLock() {
        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
            val lock = wm.createMulticastLock("NenoCamStudioDiscovery")
            lock.setReferenceCounted(false)
            lock.acquire()
            multicastLock = lock
        } catch (_: Exception) {
        }
    }

    override fun onResume() {
        super.onResume()
        ProgramCanvasCapture.attachActivity(this)
        ProgramCanvasCapture.setActivityPaused(false)
        // Al volver de la Galería / selector de archivos en pleno vivo, re-asegura el audio USB-C
        DirectorAudioRouter.onActivityResumed(applicationContext)
    }

    override fun onPause() {
        // Congela el último cuadro limpio mientras se abre Galería / otra pantalla del sistema
        ProgramCanvasCapture.setActivityPaused(true)
        DirectorAudioRouter.onActivityPaused()
        super.onPause()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(audioMeterTicker)
        audioMeterSink = null
        DirectorAudioRouter.stopIdleMeter(keepWanted = false)
        BackgroundAudioDeck.stopPlayback()
        virtualSetKeyer?.release()
        virtualSetKeyer = null
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
        }
        multicastLock = null
        ProgramCanvasCapture.detachActivity(this)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ProgramCanvasCapture.attachActivity(this)

        // --- Canal de Vúmetro de Audio en tiempo real (Consola USB-C / Micrófono Director) ---
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_METER_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    audioMeterSink = events
                    DirectorAudioRouter.startIdleMeter(applicationContext)
                    mainHandler.removeCallbacks(audioMeterTicker)
                    mainHandler.post(audioMeterTicker)
                }

                override fun onCancel(arguments: Any?) {
                    mainHandler.removeCallbacks(audioMeterTicker)
                    audioMeterSink = null
                    DirectorAudioRouter.stopIdleMeter(keepWanted = false)
                }
            })

        // --- Canal de eventos y comandos RTMP (YouTube / Facebook Live — SOLO cuadro EN VIVO) ---
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    RtmpStreamService.eventCallback = { eventType, message ->
                        mainHandler.post {
                            eventSink?.success(
                                mapOf("event" to eventType, "message" to message)
                            )
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    RtmpStreamService.eventCallback = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAudioMixerConfig" -> {
                        BackgroundAudioDeck.updateConfig(
                            enabled = call.argument<Boolean>("enabled"),
                            micGain = call.argument<Double>("micGain")?.toFloat(),
                            micMuted = call.argument<Boolean>("micMuted"),
                            musicGain = call.argument<Double>("musicGain")?.toFloat(),
                            musicMuted = call.argument<Boolean>("musicMuted"),
                            autoDucking = call.argument<Boolean>("autoDucking"),
                            monitorLocally = call.argument<Boolean>("monitorLocally"),
                            loopEnabled = call.argument<Boolean>("loopEnabled"),
                            audioSyncDelayMs = call.argument<Int>("audioSyncDelayMs"),
                            noiseGateEnabled = call.argument<Boolean>("noiseGateEnabled"),
                            noiseGateThreshold = call.argument<Double>("noiseGateThreshold")?.toFloat(),
                        )
                        result.success(BackgroundAudioDeck.getStateSnapshot())
                    }

                    "playAudioTrack" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "Ruta de audio inválida", null)
                            return@setMethodCallHandler
                        }
                        BackgroundAudioDeck.playTrack(path)
                        result.success(BackgroundAudioDeck.getStateSnapshot())
                    }

                    "stopAudioTrack" -> {
                        BackgroundAudioDeck.stopPlayback()
                        result.success(BackgroundAudioDeck.getStateSnapshot())
                    }

                    "getAudioMixerState" -> {
                        result.success(BackgroundAudioDeck.getStateSnapshot())
                    }

                    "setFreezeFrame" -> {
                        val frozen = call.argument<Boolean>("frozen") ?: false
                        ProgramCanvasCapture.setUiFrozen(frozen)
                        result.success(true)
                    }

                    "refreshAudioRouting" -> {
                        DirectorAudioRouter.rebindActiveAudioInputs(applicationContext)
                        result.success(DirectorAudioRouter.getAudioInputInfo(applicationContext))
                    }

                    "getAudioInputInfo" -> {
                        result.success(DirectorAudioRouter.getAudioInputInfo(applicationContext))
                    }

                    "updateCaptureRect" -> {
                        val left = call.argument<Int>("left") ?: 0
                        val top = call.argument<Int>("top") ?: 0
                        val right = call.argument<Int>("right") ?: 0
                        val bottom = call.argument<Int>("bottom") ?: 0
                        ProgramCanvasCapture.updateCropRect(left, top, right, bottom)
                        result.success(true)
                    }

                    "startStream" -> {
                        val url = call.argument<String>("url")
                        val bitrateKbps = call.argument<Int>("bitrateKbps") ?: 2500
                        val audioEnabled = call.argument<Boolean>("audioEnabled") ?: true

                        if (url.isNullOrBlank()) {
                            result.error("INVALID_URL", "Falta la URL o clave RTMP", null)
                            return@setMethodCallHandler
                        }

                        ProgramCanvasCapture.attachActivity(this)
                        val serviceIntent = Intent(this, RtmpStreamService::class.java).apply {
                            action = RtmpStreamService.ACTION_START
                            putExtra(RtmpStreamService.EXTRA_URL, url)
                            putExtra(RtmpStreamService.EXTRA_BITRATE, bitrateKbps * 1024)
                            putExtra(RtmpStreamService.EXTRA_AUDIO_ENABLED, audioEnabled)
                        }

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    }

                    "stopStream" -> {
                        val stopIntent = Intent(this, RtmpStreamService::class.java).apply {
                            action = RtmpStreamService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    }

                    "isStreaming" -> {
                        result.success(RtmpStreamService.isLiveStreaming)
                    }

                    else -> result.notImplemented()
                }
            }

        // --- Canal de eventos y comandos Grabación Local a Galería (MP4 — SOLO cuadro EN VIVO) ---
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, RECORDER_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    recorderEventSink = events
                    ScreenRecordService.eventCallback = { eventType, message ->
                        mainHandler.post {
                            recorderEventSink?.success(
                                mapOf("event" to eventType, "message" to message)
                            )
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    recorderEventSink = null
                    ScreenRecordService.eventCallback = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RECORDER_METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecording" -> {
                        val width = call.argument<Int>("width") ?: 1280
                        val height = call.argument<Int>("height") ?: 720
                        val bitrateKbps = call.argument<Int>("bitrateKbps") ?: 4000
                        val audioEnabled = call.argument<Boolean>("audioEnabled") ?: true

                        ProgramCanvasCapture.attachActivity(this)
                        val serviceIntent = Intent(this, ScreenRecordService::class.java).apply {
                            action = ScreenRecordService.ACTION_START
                            putExtra(ScreenRecordService.EXTRA_WIDTH, width)
                            putExtra(ScreenRecordService.EXTRA_HEIGHT, height)
                            putExtra(ScreenRecordService.EXTRA_BITRATE, bitrateKbps * 1000)
                            putExtra(ScreenRecordService.EXTRA_AUDIO_ENABLED, audioEnabled)
                        }

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(true)
                    }

                    "stopRecording" -> {
                        val stopIntent = Intent(this, ScreenRecordService::class.java).apply {
                            action = ScreenRecordService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    }

                    "isRecording" -> {
                        result.success(ScreenRecordService.isRecording)
                    }

                    else -> result.notImplemented()
                }
            }

        // --- Canal nativo de Recorte de Persona (RVM multi-persona + Chroma) para SET 3D ---
        val keyer = VirtualSetKeyer(applicationContext, flutterEngine.renderer)
        virtualSetKeyer = keyer
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VIRTUAL_SET_KEYER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startKeyer" -> {
                        val trackId = call.argument<String>("trackId")
                        val mode = call.argument<String>("mode") ?: "ai_person"
                        val sensitivity = call.argument<Double>("sensitivity")?.toFloat() ?: 0.45f
                        val smoothness = call.argument<Double>("smoothness")?.toFloat() ?: 0.18f
                        val lightWrap = call.argument<Boolean>("lightWrap") ?: false
                        val lightWrapColor = call.argument<Number>("lightWrapColor")?.toInt() ?: 0x38BDF8
                        val performanceMode = call.argument<String>("performanceMode") ?: "auto"
                        val hdSharpen = call.argument<Boolean>("hdSharpen") ?: true
                        if (trackId.isNullOrBlank()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        result.success(
                            keyer.start(
                                trackId,
                                mode,
                                sensitivity,
                                smoothness,
                                lightWrap,
                                lightWrapColor,
                                performanceMode,
                                hdSharpen,
                            ),
                        )
                    }

                    "updateConfig" -> {
                        val mode = call.argument<String>("mode")
                        val sensitivity = call.argument<Double>("sensitivity")?.toFloat()
                        val smoothness = call.argument<Double>("smoothness")?.toFloat()
                        val lightWrap = call.argument<Boolean>("lightWrap")
                        val lightWrapColor = call.argument<Number>("lightWrapColor")?.toInt()
                        val performanceMode = call.argument<String>("performanceMode")
                        val hdSharpen = call.argument<Boolean>("hdSharpen")
                        keyer.updateConfig(
                            mode,
                            sensitivity,
                            smoothness,
                            lightWrap,
                            lightWrapColor,
                            performanceMode,
                            hdSharpen,
                        )
                        result.success(keyer.getStatus())
                    }

                    "getStatus" -> {
                        result.success(keyer.getStatus())
                    }

                    "stopKeyer" -> {
                        keyer.stop()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
