package dev.sagron.zerotrustassist

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.os.BatteryManager
import android.os.Build
import android.os.Debug
import android.os.PowerManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

// FlutterFragmentActivity, not FlutterActivity: the fingerprint prompt that
// unlocks the app needs a fragment activity.
class MainActivity : FlutterFragmentActivity() {
    private var heyZt: HeyZtChannel? = null
    private var speech: SpeechChannel? = null
    private var panel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        actions(flutterEngine)
        // The "Hey ZT" listener test: see HeyZtChannel.
        heyZt = HeyZtChannel(this, flutterEngine)
        // Answers read aloud: see SpeechChannel.
        speech = SpeechChannel(this, flutterEngine)
        // The panel over other apps: opened from Settings, and the place a
        // conversation started there is picked up (see PanelActivity).
        panel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt_assist/panel").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "show" -> {
                        startActivity(Intent(this, PanelActivity::class.java))
                        result.success(null)
                    }
                    "take" -> {
                        result.success(PanelHandOff.pending)
                        PanelHandOff.pending = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // What the phone test records next to its speed numbers: which phone,
        // how much memory, how hot, how much battery. Read by
        // lib/lab/device_info.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt_assist/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Reading this app's memory walks every mapped page of a
                    // multi-gigabyte model, so it runs off the main thread
                    // and the screen never waits for it.
                    "snapshot" -> thread {
                        val values = runCatching { snapshot() }
                        runOnUiThread {
                            values.fold(
                                onSuccess = { result.success(it) },
                                onFailure = { result.error("snapshot", it.message, null) },
                            )
                        }
                    }
                    "keepAwake" -> {
                        // A long test must not stop because the screen timed out.
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // Already running when the panel handed a conversation over.
        if (intent.getBooleanExtra(PanelHandOff.EXTRA_FROM_PANEL, false)) {
            panel?.invokeMethod("arrived", null)
        }
    }

    override fun onDestroy() {
        speech?.shutdown()
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (heyZt?.onActivityResult(requestCode, if (resultCode == RESULT_OK) data else null) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        heyZt?.onPermissionsResult(requestCode)
    }

    private fun actions(flutterEngine: FlutterEngine) {
        // ZT Assist's simple actions: see ActionIntents.
        val intents = ActionIntents(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt_assist/actions")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "send" -> result.success(intents.send(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()))
                    else -> result.notImplemented()
                }
            }
    }

    private fun snapshot(): Map<String, Any?> {
        val activityManager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memory = ActivityManager.MemoryInfo().also { activityManager.getMemoryInfo(it) }
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        val battery = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val soc = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            "${Build.SOC_MANUFACTURER} ${Build.SOC_MODEL}"
        } else {
            Build.HARDWARE
        }
        // Proportional set size: this app's real share of the phone's memory,
        // model included. Reported in kilobytes.
        val appMemory = Debug.MemoryInfo().also { Debug.getMemoryInfo(it) }
        return mapOf(
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "soc" to soc,
            "sdk" to Build.VERSION.SDK_INT,
            "totalRamBytes" to memory.totalMem,
            "availableRamBytes" to memory.availMem,
            "lowMemory" to memory.lowMemory,
            "appMemoryBytes" to appMemory.totalPss.toLong() * 1024,
            "freeStorageBytes" to filesDir.usableSpace,
            "thermalStatus" to power.currentThermalStatus,
            "batteryPercent" to battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
            "charging" to battery.isCharging,
        )
    }
}
