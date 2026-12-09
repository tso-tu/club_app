package com.raven.raven

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val permissionChannelName = "raven/recording_permissions"
    private val recordingControlChannelName = "raven/recording_controls"
    private var pendingRecordingAction: String? = null
    private var recordingControlChannel: MethodChannel? = null
    private var notificationPermissionResult: MethodChannel.Result? = null
    private val notificationPermissionRequestCode = 7341

    override fun onCreate(savedInstanceState: Bundle?) {
        pendingRecordingAction = recordingAction(intent?.action)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        pendingRecordingAction = recordingAction(intent.action)
        dispatchPendingRecordingAction()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        recordingControlChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, recordingControlChannelName)
        recordingControlChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "start", "update" -> {
                    val title = call.argument<String>("title")
                    val elapsedMs = call.argument<Number>("elapsedMs")?.toLong()
                    val paused = call.argument<Boolean>("paused")
                    if (title.isNullOrBlank() || elapsedMs == null || paused == null) {
                        result.error("BAD_ARGUMENTS", "Recording title, elapsed time and pause state are required.", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val action = if (call.method == "start") {
                            RecordingForegroundService.ACTION_START
                        } else {
                            RecordingForegroundService.ACTION_UPDATE
                        }
                        val serviceIntent = Intent(this, RecordingForegroundService::class.java)
                            .setAction(action)
                            .putExtra(RecordingForegroundService.EXTRA_TITLE, title)
                            .putExtra(RecordingForegroundService.EXTRA_ELAPSED_MS, elapsedMs)
                            .putExtra(RecordingForegroundService.EXTRA_PAUSED, paused)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && call.method == "start") {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("RECORDING_NOTIFICATION_FAILED", error.message ?: "Could not start recording notification.", null)
                    }
                }
                "stop" -> {
                    stopService(
                        Intent(this, RecordingForegroundService::class.java)
                            .setAction(RecordingForegroundService.ACTION_STOP),
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        dispatchPendingRecordingAction()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, permissionChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestNotificationPermission" -> requestNotificationPermission(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun recordingAction(action: String?): String? = when (action) {
        RecordingForegroundService.ACTION_PAUSE -> "pause"
        RecordingForegroundService.ACTION_RESUME -> "resume"
        RecordingForegroundService.ACTION_STOP_RECORDING -> "stop"
        else -> null
    }

    private fun dispatchPendingRecordingAction() {
        val action = pendingRecordingAction ?: return
        val channel = recordingControlChannel ?: return
        channel.invokeMethod(action, null, object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (pendingRecordingAction == action) pendingRecordingAction = null
            }

            override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            }

            override fun notImplemented() {
            }
        })
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        if (notificationPermissionResult != null) {
            result.error("PERMISSION_PENDING", "A notification permission request is already pending.", null)
            return
        }
        notificationPermissionResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationPermissionRequestCode)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationPermissionRequestCode) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            notificationPermissionResult?.success(granted)
            notificationPermissionResult = null
        }
    }
}
