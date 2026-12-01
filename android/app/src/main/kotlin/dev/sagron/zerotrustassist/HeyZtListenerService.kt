package dev.sagron.zerotrustassist

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.BatteryManager
import android.os.IBinder
import android.os.Process
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import kotlin.concurrent.thread

/**
 * Listens for "Hey ZT" while the phone test asks it to: a foreground
 * service (Android shows its notification the whole time the microphone is
 * open), in a process of its own so a listener running all day never holds
 * the chat's memory.
 *
 * Nothing is recorded or kept: each 80 ms of sound is scored and dropped.
 * Nothing leaves the phone.
 *
 * Tells the app what it hears with broadcasts that only this app receives
 * (see MainActivity): a status twice a second, and a wake each time the
 * score reaches the threshold.
 */
class HeyZtListenerService : Service() {
    @Volatile private var listening = false
    private var worker: Thread? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopListening()
            stopSelf()
            return START_NOT_STICKY
        }
        val threshold = intent?.getFloatExtra(EXTRA_THRESHOLD, DEFAULT_THRESHOLD) ?: DEFAULT_THRESHOLD
        stage(this, "starting")
        val shown = runCatching {
            startForeground(NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        }
        shown.exceptionOrNull()?.let { problem ->
            // Android refused to let it listen: say why instead of dying.
            val text = "${problem.javaClass.simpleName}: ${problem.message}"
            stage(this, "error: $text")
            send(Intent(BROADCAST_STATUS).putExtra(EXTRA_LISTENING, false).putExtra(EXTRA_PROBLEM, text))
            stopSelf()
            return START_NOT_STICKY
        }
        if (!listening) startListening(threshold)
        // Not restarted by Android after being killed: a test that stopped
        // should look stopped, not quietly come back.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopListening()
        super.onDestroy()
    }

    @SuppressLint("MissingPermission") // Checked just below.
    private fun startListening(threshold: Float) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            send(Intent(BROADCAST_STATUS).putExtra(EXTRA_PROBLEM, "no_microphone"))
            stopSelf()
            return
        }
        listening = true
        worker = thread(name = "hey-zt") {
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            val problem = runCatching { listen(threshold) }.exceptionOrNull()
            listening = false
            stage(this, problem?.let { "error: ${it.javaClass.simpleName}: ${it.message}" } ?: "stopped")
            send(
                Intent(BROADCAST_STATUS)
                    .putExtra(EXTRA_LISTENING, false)
                    .putExtra(EXTRA_PROBLEM, problem?.let { "${it.javaClass.simpleName}: ${it.message}" }),
            )
            stopSelf()
        }
    }

    private fun stopListening() {
        listening = false
        worker?.join(1000)
        worker = null
    }

    @SuppressLint("MissingPermission")
    private fun listen(threshold: Float) {
        stage(this, "loading the models")
        val detector = HeyZtDetector(
            asset("wakeword/melspectrogram.onnx"),
            asset("wakeword/embedding_model.onnx"),
            wakeModel(),
        )
        val minBuffer = AudioRecord.getMinBufferSize(
            HeyZtDetector.SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        )
        // VOICE_RECOGNITION: the phone's own noise and echo processing for
        // speech to a machine, without the loudness pumping of a call.
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            HeyZtDetector.SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minBuffer, HeyZtDetector.CHUNK * 2 * 4),
        )
        val battery = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val startedAt = System.currentTimeMillis()
        val startBattery = battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        val startCpu = Process.getElapsedCpuTime()
        val chunk = ShortArray(HeyZtDetector.CHUNK)
        var wakes = 0
        var peak = 0f
        var lastWake = 0L
        var lastStatus = 0L
        var chunks = 0L
        var busyNanos = 0L
        // Charged at any moment of the run: then its battery numbers say
        // nothing about what listening costs.
        var charged = battery.isCharging
        try {
            stage(this, "opening the microphone")
            recorder.startRecording()
            stage(this, "listening")
            while (listening) {
                var read = 0
                while (read < chunk.size && listening) {
                    val n = recorder.read(chunk, read, chunk.size - read)
                    if (n < 0) throw IllegalStateException("The microphone stopped (error $n)")
                    read += n
                }
                if (!listening) break
                val before = System.nanoTime()
                val score = detector.accept(chunk) ?: 0f
                busyNanos += System.nanoTime() - before
                chunks++
                peak = maxOf(peak, score)
                val now = SystemClock.elapsedRealtime()
                // One "Hey ZT" scores high for several chunks in a row: it
                // counts once, and the next can come after a short pause.
                if (score >= threshold && now - lastWake > COOLDOWN_MS) {
                    lastWake = now
                    wakes++
                    buzz()
                    send(Intent(BROADCAST_WAKE).putExtra(EXTRA_SCORE, score).putExtra(EXTRA_WAKES, wakes))
                }
                if (now - lastStatus >= STATUS_EVERY_MS) {
                    lastStatus = now
                    charged = charged || battery.isCharging
                    send(
                        Intent(BROADCAST_STATUS)
                            .putExtra(EXTRA_LISTENING, true)
                            .putExtra(EXTRA_PEAK, peak)
                            .putExtra(EXTRA_WAKES, wakes)
                            .putExtra(EXTRA_STARTED_AT, startedAt)
                            .putExtra(EXTRA_CPU_MS, Process.getElapsedCpuTime() - startCpu)
                            .putExtra(EXTRA_BATTERY_START, startBattery)
                            .putExtra(EXTRA_BATTERY_NOW, battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY))
                            .putExtra(EXTRA_CHARGING, charged)
                            .putExtra(EXTRA_MS_PER_CHUNK, if (chunks == 0L) 0.0 else busyNanos / 1e6 / chunks),
                    )
                    peak = 0f
                }
            }
        } finally {
            runCatching { recorder.stop() }
            recorder.release()
            detector.close()
        }
    }

    /** A model copied in by hand (for trying a new one) wins over the built-in one. */
    private fun wakeModel(): ByteArray {
        val copied = filesDir.resolve("wakeword/hey_zt.onnx")
        return if (copied.isFile) copied.readBytes() else asset("wakeword/hey_zt.onnx")
    }

    private fun asset(path: String): ByteArray = assets.open(path).use { it.readBytes() }

    private fun buzz() {
        val vibrator = (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        vibrator.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK))
    }

    private fun send(intent: Intent) {
        // Only this app (its main process) receives it.
        sendBroadcast(intent.setPackage(packageName))
    }

    private fun notification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Listening for Hey ZT", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Shown while ZT Assist listens for \"Hey ZT\"."
            },
        )
        val stop = PendingIntent.getService(
            this, 0,
            Intent(this, HeyZtListenerService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 1, it, PendingIntent.FLAG_IMMUTABLE)
        }
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("Listening for \"Hey ZT\"")
            .setContentText("Phone test. Nothing is recorded or sent.")
            .setOngoing(true)
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "Stop", stop).build())
            .build()
    }

    companion object {
        /**
         * Where the listener got to, kept in a file both processes can read:
         * if its process dies (native code can take it down without a word),
         * the phone test can still say at which step.
         */
        fun stage(context: Context, text: String) {
            runCatching {
                val file = context.filesDir.resolve("wakeword/listener_stage.txt")
                file.parentFile?.mkdirs()
                file.writeText(text)
            }
        }

        fun lastStage(context: Context): String? = runCatching {
            context.filesDir.resolve("wakeword/listener_stage.txt").takeIf { it.isFile }?.readText()
        }.getOrNull()

        const val ACTION_STOP = "dev.sagron.zerotrustassist.STOP_LISTENING"
        const val BROADCAST_STATUS = "dev.sagron.zerotrustassist.HEY_ZT_STATUS"
        const val BROADCAST_WAKE = "dev.sagron.zerotrustassist.HEY_ZT_WAKE"
        const val EXTRA_THRESHOLD = "threshold"
        const val EXTRA_LISTENING = "listening"
        const val EXTRA_PROBLEM = "problem"
        const val EXTRA_SCORE = "score"
        const val EXTRA_PEAK = "peak"
        const val EXTRA_WAKES = "wakes"
        const val EXTRA_STARTED_AT = "startedAt"
        const val EXTRA_CPU_MS = "cpuMs"
        const val EXTRA_BATTERY_START = "batteryStart"
        const val EXTRA_BATTERY_NOW = "batteryNow"
        const val EXTRA_CHARGING = "charging"
        const val EXTRA_MS_PER_CHUNK = "msPerChunk"
        const val DEFAULT_THRESHOLD = 0.5f
        private const val CHANNEL = "hey_zt_listening"
        private const val NOTIFICATION_ID = 7301
        private const val COOLDOWN_MS = 1500L
        private const val STATUS_EVERY_MS = 500L
    }
}
