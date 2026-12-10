package dev.sagron.zerotrustassist

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * The phone test's line to the "Hey ZT" listener (HeyZtListenerService),
 * used by lib/lab/wake_listener.dart:
 *
 * - `zt_assist/wake` methods: hasModel, permissions (asks for the
 *   microphone and notifications), start(threshold), stop; the owner's own
 *   recordings (sampleCount, recordSample, clearSamples, scoreSamples); and
 *   the model that listens (modelInfo, loadModel, forgetModel).
 * - `zt_assist/wake/events`: what the listener hears, as maps with a
 *   "type" of "status" or "wake".
 */
class HeyZtChannel(private val activity: Activity, engine: FlutterEngine) {
    private var pendingPermissions: MethodChannel.Result? = null
    private var pendingModel: MethodChannel.Result? = null
    private val samples = VoiceSamples(activity)

    // Recording and scoring take seconds: never on the screen's thread.
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private fun <T> offMain(result: MethodChannel.Result, work: () -> T) {
        worker.execute {
            val outcome = runCatching(work)
            main.post {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = { result.error("wake", "${it.javaClass.simpleName}: ${it.message}", null) },
                )
            }
        }
    }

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
                    // The owner's own recordings (see VoiceSamples).
                    "sampleCount" -> result.success(samples.files().size)
                    "recordSample" -> offMain(result) { samples.record() }
                    "clearSamples" -> {
                        samples.clear()
                        result.success(null)
                    }
                    "scoreSamples" -> offMain(result) {
                        WakeScorer.open(activity).use { scorer ->
                            samples.scores(scorer).map { it.toDouble() }
                        }
                    }
                    // Which model listens: the built-in one, or one loaded
                    // from a file to try it without a new build.
                    "modelInfo" -> offMain(result) { modelInfo() }
                    "loadModel" -> pickModel(result)
                    "forgetModel" -> {
                        WakeScorer.loadedModel(activity).delete()
                        result.success(null)
                    }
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

    private fun modelInfo(): Map<String, Any?> {
        val loaded = WakeScorer.loadedModel(activity).isFile
        val engine = runCatching {
            if (WakeScorer.isStreaming(WakeScorer.wakeModel(activity))) "LiveKit" else "openWakeWord"
        }.getOrNull()
        return mapOf("loaded" to loaded, "engine" to engine)
    }

    private fun pickModel(result: MethodChannel.Result) {
        pendingModel?.success(false)
        pendingModel = result
        runCatching {
            activity.startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*"),
                MODEL_REQUEST,
            )
        }.onFailure {
            pendingModel = null
            result.error("wake", "${it.javaClass.simpleName}: ${it.message}", null)
        }
    }

    /** Called by MainActivity with the file the person picked, if any. */
    fun onActivityResult(requestCode: Int, data: Intent?): Boolean {
        if (requestCode != MODEL_REQUEST) return false
        val result = pendingModel ?: return true
        pendingModel = null
        val uri = data?.data
        if (uri == null) {
            result.success(false)
            return true
        }
        offMain(result) {
            val bytes = activity.contentResolver.openInputStream(uri)!!.use { input ->
                // A wake model is a few megabytes: anything far bigger is
                // not one, and is not read into memory.
                val out = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    out.write(buffer, 0, n)
                    require(out.size() <= MAX_MODEL_BYTES) { "This file is too big to be a wake model" }
                }
                out.toByteArray()
            }
            // Run on three seconds of silence before it is kept: a file
            // that opens but cannot score sound (some other model) must
            // not replace the one that works.
            WakeScorer.open(activity, bytes).use { scorer ->
                val silence = ShortArray(WakeScorer.CHUNK)
                var scored = false
                repeat(TRIAL_CHUNKS) { scored = scorer.accept(silence) != null || scored }
                require(scored) { "This file is not a wake model" }
            }
            val target = WakeScorer.loadedModel(activity)
            target.parentFile?.mkdirs()
            target.writeBytes(bytes)
            true
        }
        return true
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
        private const val MODEL_REQUEST = 7303
        // Past the warm-up of either kind of model.
        private const val TRIAL_CHUNKS = 40
        private const val MAX_MODEL_BYTES = 40 * 1024 * 1024
        // Notifications need asking only from Android 13.
        private val WANTED = listOfNotNull(
            Manifest.permission.RECORD_AUDIO,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Manifest.permission.POST_NOTIFICATIONS else null,
        )
    }
}
