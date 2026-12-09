package dev.sagron.zerotrustassist

import android.content.Intent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// ZT Assist as a panel at the bottom of whatever app is on screen. Opened
// by the Quick Settings tile (PanelTileService), by the phone's assistant
// gesture when ZT Assist is picked as the digital assistant app, and from
// Settings in the app.
//
// It runs the Dart function assistPanelMain in an engine of its own, with
// a see-through window. It never opens the account's vault: it answers
// general questions and sets timers and alarms, and hands anything else to
// the app (PanelHandOff).
class PanelActivity : FlutterActivity() {
    private var speech: SpeechChannel? = null

    override fun getDartEntrypointFunctionName(): String = "assistPanelMain"

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val intents = ActionIntents(this)
        MethodChannel(messenger, "zt_assist/actions").setMethodCallHandler { call, result ->
            when (call.method) {
                "send" -> result.success(intents.send(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()))
                else -> result.notImplemented()
            }
        }
        speech = SpeechChannel(this, flutterEngine)
        MethodChannel(messenger, "zt_assist/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "keepAwake" -> {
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
        MethodChannel(messenger, "zt_assist/panel").setMethodCallHandler { call, result ->
            when (call.method) {
                "close" -> {
                    result.success(null)
                    finish()
                }
                "openApp" -> {
                    PanelHandOff.pending = call.arguments as? String
                    startActivity(
                        Intent(this, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            .putExtra(PanelHandOff.EXTRA_FROM_PANEL, true),
                    )
                    result.success(null)
                    finish()
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        speech?.shutdown()
        super.onDestroy()
    }
}

// A conversation on its way from the panel to the app. Both live in this
// one process, so it is handed over in memory: it never rides in an intent,
// and no other app can put one here.
object PanelHandOff {
    const val EXTRA_FROM_PANEL = "dev.sagron.zerotrustassist.FROM_PANEL"

    @Volatile
    var pending: String? = null
}
