package com.wolfy.quotexhitbot

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.DisplayMetrics
import android.view.WindowManager
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.EventChannel
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.Executor

class ScreenCaptureService : Service() {
    private var projection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var workerThread: HandlerThread? = null
    private var worker: Handler? = null
    private val workerExecutor = Executor { command -> worker?.post(command) }
    private var recognizer: TextRecognizer? = null
    private val processing = AtomicBoolean(false)
    private var lastProcessedAt = 0L
    private var stopped = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopCapture()
            stopSelf()
            return START_NOT_STICKY
        }
        if (projection != null) return START_NOT_STICKY
        val resultCode = intent?.getIntExtra(EXTRA_RESULT_CODE, 0) ?: 0
        val resultData = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent?.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_RESULT_DATA)
        }
        if (resultCode == 0 || resultData == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        startCaptureForeground()
        startProjection(resultCode, resultData)
        return START_NOT_STICKY
    }

    private fun startCaptureForeground() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Quotex screen reading", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Shown while you have explicitly started screen reading."
                },
            )
        }
        val stopIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, ScreenCaptureService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
            .setSmallIcon(android.R.drawable.ic_menu_view)
            .setContentTitle("WOLFY screen reading is active")
            .setContentText("Visible chart text is being processed on this device.")
            .setCategory(Notification.CATEGORY_SERVICE)
            .setOngoing(true)
            .addAction(android.R.drawable.ic_media_pause, "Stop", stopIntent)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun startProjection(resultCode: Int, resultData: Intent) {
        stopped = false
        recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val activeProjection = manager.getMediaProjection(resultCode, resultData)
            ?: throw IllegalStateException("Android did not provide a screen capture session.")
        projection = activeProjection
        activeProjection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stopCapture()
                stopSelf()
            }
        }, Handler(Looper.getMainLooper()))

        val metrics = DisplayMetrics()
        @Suppress("DEPRECATION")
        (getSystemService(WINDOW_SERVICE) as WindowManager).defaultDisplay.getRealMetrics(metrics)
        val width = metrics.widthPixels
        val height = metrics.heightPixels
        val density = metrics.densityDpi
        imageReader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
        workerThread = HandlerThread("WolfyScreenReader").apply { start() }
        worker = Handler(workerThread!!.looper)
        imageReader!!.setOnImageAvailableListener({ reader -> processLatestImage(reader) }, worker)
        virtualDisplay = activeProjection.createVirtualDisplay(
            "WolfyScreenReadout",
            width,
            height,
            density,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            imageReader!!.surface,
            null,
            worker,
        )
    }

    private fun processLatestImage(reader: ImageReader) {
        val now = SystemClock.elapsedRealtime()
        if (now - lastProcessedAt < MIN_CAPTURE_INTERVAL_MS || !processing.compareAndSet(false, true)) {
            val stale = reader.acquireLatestImage()
            stale?.close()
            return
        }
        lastProcessedAt = now
        val image = reader.acquireLatestImage()
        if (image == null) {
            processing.set(false)
            return
        }
        val bitmap = try {
            image.toBitmap()
        } catch (error: Exception) {
            emitError("Could not read the captured display image.")
            processing.set(false)
            null
        } finally {
            image.close()
        } ?: return

        val activeRecognizer = recognizer
        if (activeRecognizer == null) {
            bitmap.recycle()
            processing.set(false)
            return
        }
        activeRecognizer.process(InputImage.fromBitmap(bitmap, 0))
            .addOnSuccessListener(workerExecutor) { recognized ->
                val lines = recognized.textBlocks.flatMap { it.lines }
                    .filter { line ->
                        val bounds = line.boundingBox ?: return@filter false
                        val centerY = bounds.centerY()
                        centerY >= bitmap.height * CHART_TOP_FRACTION && centerY <= bitmap.height * CHART_BOTTOM_FRACTION
                    }
                    .take(MAX_LINES)
                    .map { it.text.trim() }
                    .filter { it.isNotEmpty() }
                val visibleText = lines.joinToString("\n").take(MAX_TEXT_LENGTH)
                val numbers = PRICE_PATTERN.findAll(visibleText)
                    .map { it.value.replace(',', '.') }
                    .distinct()
                    .take(MAX_PRICE_CANDIDATES)
                    .toList()
                val chartContext = CHART_CONTEXT_PATTERN.containsMatchIn(visibleText)
                val result = mapOf(
                    "visibleText" to visibleText,
                    "priceCandidates" to numbers,
                    "chartContextFound" to chartContext,
                    "capturedAt" to System.currentTimeMillis(),
                )
                mainHandler.post {
                    eventSink?.success(result)
                }
            }
            .addOnFailureListener(workerExecutor) {
                emitError("On-device text recognition failed.")
            }
            .addOnCompleteListener(workerExecutor) {
                bitmap.recycle()
                processing.set(false)
            }
    }

    private fun Image.toBitmap(): Bitmap {
        val plane = planes.first()
        val buffer = plane.buffer
        val rowStride = plane.rowStride
        val pixelStride = plane.pixelStride
        val bytes = ByteArray(buffer.remaining())
        buffer.get(bytes)
        val pixels = IntArray(width * height)
        for (y in 0 until height) {
            val rowOffset = y * rowStride
            for (x in 0 until width) {
                val offset = rowOffset + x * pixelStride
                val red = bytes[offset].toInt() and 0xff
                val green = bytes[offset + 1].toInt() and 0xff
                val blue = bytes[offset + 2].toInt() and 0xff
                val alpha = bytes[offset + 3].toInt() and 0xff
                pixels[y * width + x] = (alpha shl 24) or (red shl 16) or (green shl 8) or blue
            }
        }
        return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
    }

    private fun emitError(message: String) {
        mainHandler.post { eventSink?.error("SCREEN_READER_ERROR", message, null) }
    }

    private fun stopCapture() {
        if (stopped) return
        stopped = true
        virtualDisplay?.release()
        virtualDisplay = null
        imageReader?.setOnImageAvailableListener(null, null)
        imageReader?.close()
        imageReader = null
        projection?.let { active ->
            projection = null
            active.stop()
        }
        recognizer?.close()
        recognizer = null
        workerThread?.quitSafely()
        workerThread = null
        worker = null
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    override fun onDestroy() {
        stopCapture()
        super.onDestroy()
    }

    companion object {
        const val EXTRA_RESULT_CODE = "projection_result_code"
        const val EXTRA_RESULT_DATA = "projection_result_data"
        const val ACTION_STOP = "com.wolfyquotex.action.STOP_SCREEN_READER"
        private const val CHANNEL_ID = "wolfy_screen_reading"
        private const val NOTIFICATION_ID = 8201
        private const val MIN_CAPTURE_INTERVAL_MS = 1800L
        private const val CHART_TOP_FRACTION = 0.15f
        private const val CHART_BOTTOM_FRACTION = 0.86f
        private const val MAX_LINES = 24
        private const val MAX_TEXT_LENGTH = 1600
        private const val MAX_PRICE_CANDIDATES = 8
        private val PRICE_PATTERN = Regex("""(?<![A-Za-z])\d{1,6}[.,]\d{2,6}(?!\d)""")
        private val CHART_CONTEXT_PATTERN = Regex(
            """(?i)\b(OTC|CALL|PUT|BUY|SELL|EUR/?USD|GBP/?USD|USD/?JPY|AUD/?USD|USD/?CAD|EUR/?GBP|GBP/?JPY|BTC/?USD|ETH/?USD|RSI|MACD|BOLLINGER|[1-5]\s*(SEC|S|MIN|M))\b""",
        )
        private val mainHandler = Handler(Looper.getMainLooper())

        @Volatile
        var eventSink: EventChannel.EventSink? = null
    }
}
