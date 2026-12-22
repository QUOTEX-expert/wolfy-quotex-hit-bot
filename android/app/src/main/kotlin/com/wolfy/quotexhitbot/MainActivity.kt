package com.wolfy.quotexhitbot

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts

class MainActivity : FlutterActivity() {
    private lateinit var screenCaptureLauncher: ActivityResultLauncher<Intent>
    private var pendingStartResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        screenCaptureLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            val pending = pendingStartResult
            pendingStartResult = null
            if (result.resultCode != Activity.RESULT_OK || result.data == null) {
                pending?.success(false)
                return@registerForActivityResult
            }
            val serviceIntent = Intent(this, ScreenCaptureService::class.java).apply {
                putExtra(ScreenCaptureService.EXTRA_RESULT_CODE, result.resultCode)
                putExtra(ScreenCaptureService.EXTRA_RESULT_DATA, result.data)
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(serviceIntent)
                } else {
                    startService(serviceIntent)
                }
                pending?.success(true)
            } catch (error: Exception) {
                pending?.error("CAPTURE_START_FAILED", error.message, null)
            }
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    if (pendingStartResult != null) {
                        result.error("CAPTURE_REQUEST_PENDING", "A screen-sharing request is already in progress.", null)
                        return@setMethodCallHandler
                    }
                    pendingStartResult = result
                    val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    screenCaptureLauncher.launch(manager.createScreenCaptureIntent())
                }
                "stop" -> {
                    stopService(Intent(this, ScreenCaptureService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                ScreenCaptureService.eventSink = events
            }

            override fun onCancel(arguments: Any?) {
                ScreenCaptureService.eventSink = null
            }
        })
    }

    override fun onDestroy() {
        if (isFinishing) stopService(Intent(this, ScreenCaptureService::class.java))
        pendingStartResult?.error("ACTIVITY_CLOSED", "The screen capture request was cancelled because the app closed.", null)
        pendingStartResult = null
        super.onDestroy()
    }

    companion object {
        private const val METHOD_CHANNEL = "com.wolfyquotex/screen_capture"
        private const val EVENT_CHANNEL = "com.wolfyquotex/screen_readouts"
    }
}
