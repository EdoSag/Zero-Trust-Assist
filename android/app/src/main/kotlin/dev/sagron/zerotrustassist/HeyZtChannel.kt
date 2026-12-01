package dev.sagron.zerotrustassist

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * The phone test's line to the "Hey ZT" listener (HeyZtListenerService),
 * used by lib/lab/wake_listener.dart:
 *
 * - `zt_assist/wake` methods: hasModel, permissions (asks for the
 *   microphone and notifications), start(threshold), stop.
 * - `zt_assist/wake/events`: what the listener hears, as maps with a
 *   "type" of "status" or "wake".
 */
class HeyZtChannel(private val activity: Activity, engine: FlutterEngine) {
    private var pendingPermissions: MethodChannel.Result? = null

    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "zt_assist/wake")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasModel" -> result.success(hasModel())
                    "permissions" -> askPermissions(result)
                    "start" -> {
                        val threshold = (call.argument<Double>("threshold") ?: 0.5).toFloat()
                        HeyZtListenerService.stage(activity, "asked to start")
                        runCatching {
                            activity.startForegroundService(
                                Intent(activity, HeyZtListenerService::class.java)
                                    .putExtra(HeyZtListenerService.EXTRA_THRESHOLD, threshold),
                            )
                        }.fold(
                            onSuccess = { result.success(null) },
                            onFailure = { result.error("start", "${it.javaClass.simpleName}: ${it.message}", null) },
                        )
                    }
                    "lastStage" -> result.success(HeyZtListenerService.lastStage(activity))
                    "stop" -> {
                        activity.startService(
                            Intent(activity, HeyZtListenerService::class.java)
                                .setAction(HeyZtListenerService.ACTION_STOP),
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(engine.dartExecutor.binaryMessenger, "zt_assist/wake/events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var receiver: BroadcastReceiver? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    val listener = object : BroadcastReceiver() {
                        override fun onReceive(context: Context, intent: Intent) {
                            events.success(toMap(intent))
                        }
                    }
                    val filter = IntentFilter().apply {
                        addAction(HeyZtListenerService.BROADCAST_STATUS)
                        addAction(HeyZtListenerService.BROADCAST_WAKE)
                    }
                    // Not exported: only this app's own listener can talk to it.
                    activity.registerReceiver(listener, filter, Context.RECEIVER_NOT_EXPORTED)
                    receiver = listener
                }

                override fun onCancel(arguments: Any?) {
                    receiver?.let { runCatching { activity.unregisterReceiver(it) } }
                    receiver = null
                }
            })
    }

    private fun hasModel(): Boolean {
        if (activity.filesDir.resolve("wakeword/hey_zt.onnx").isFile) return true
        return runCatching { activity.assets.open("wakeword/hey_zt.onnx").close() }.isSuccess
    }

    private fun askPermissions(result: MethodChannel.Result) {
        val missing = WANTED.filter {
            activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            result.success(answer())
            return
        }
        pendingPermissions?.success(answer())
        pendingPermissions = result
        activity.requestPermissions(missing.toTypedArray(), REQUEST_CODE)
    }

    /** Called by MainActivity with Android's answer to the permission prompt. */
    fun onPermissionsResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        pendingPermissions?.success(answer())
        pendingPermissions = null
        return true
    }

    private fun answer(): Map<String, Boolean> = mapOf(
        "microphone" to granted(Manifest.permission.RECORD_AUDIO),
        "notifications" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            granted(Manifest.permission.POST_NOTIFICATIONS)),
    )

    private fun granted(permission: String) =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun toMap(intent: Intent): Map<String, Any?> {
        val wake = intent.action == HeyZtListenerService.BROADCAST_WAKE
        val extras = intent.extras ?: return mapOf("type" to if (wake) "wake" else "status")
        val values = mutableMapOf<String, Any?>("type" to if (wake) "wake" else "status")
        for (key in extras.keySet()) {
            @Suppress("DEPRECATION")
            values[key] = when (val value = extras.get(key)) {
                is Float -> value.toDouble()
                else -> value
            }
        }
        return values
    }

    companion object {
        private const val REQUEST_CODE = 7302
        // Notifications need asking only from Android 13.
        private val WANTED = listOfNotNull(
            Manifest.permission.RECORD_AUDIO,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Manifest.permission.POST_NOTIFICATIONS else null,
        )
    }
}
