package dev.sagron.zerotrustassist

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The owner's own "Hey ZT" recordings, for checking a model against the
 * voice that will really use it. They stay in the app's private files on
 * this phone: never synced, never uploaded, and removed with one tap.
 */
class VoiceSamples(private val context: Context) {
    private val folder: File get() = context.filesDir.resolve("wakeword/voice")

    fun files(): List<File> =
        folder.listFiles { file -> file.name.endsWith(".pcm") }?.sortedBy { it.name } ?: emptyList()

    fun clear() {
        files().forEach { it.delete() }
    }

    /**
     * Records [SECONDS] of the microphone, the same way the listener hears
     * it, and keeps it. Blocks for that long: call off the main thread.
     */
    @SuppressLint("MissingPermission")
    fun record(): Int {
        val wanted = WakeScorer.SAMPLE_RATE * SECONDS
        val minBuffer = AudioRecord.getMinBufferSize(
            WakeScorer.SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
        )
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            WakeScorer.SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minBuffer, WakeScorer.CHUNK * 2 * 4),
        )
        val sound = ShortArray(wanted)
        try {
            recorder.startRecording()
            var read = 0
            while (read < wanted) {
                val n = recorder.read(sound, read, wanted - read)
                if (n <= 0) throw IllegalStateException("The microphone stopped (error $n)")
                read += n
            }
        } finally {
            runCatching { recorder.stop() }
            recorder.release()
        }
        folder.mkdirs()
        val bytes = ByteBuffer.allocate(sound.size * 2).order(ByteOrder.LITTLE_ENDIAN)
        bytes.asShortBuffer().put(sound)
        folder.resolve("${System.currentTimeMillis()}.pcm").writeBytes(bytes.array())
        return files().size
    }

    /**
     * The highest score [scorer] gives each recording, in the order they
     * were made. Each starts fresh, after two seconds of silence (what a
     * model needs before it can judge) and is followed by half a second
     * more, so a phrase said at the very end still counts.
     */
    fun scores(scorer: WakeScorer): List<Float> = files().map { file ->
        val bytes = ByteBuffer.wrap(file.readBytes()).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        val clip = ShortArray(bytes.remaining()).also { bytes.get(it) }
        val sound = ShortArray(LEAD_IN + clip.size + TAIL)
        System.arraycopy(clip, 0, sound, LEAD_IN, clip.size)
        scorer.reset()
        var best = 0f
        val chunk = ShortArray(WakeScorer.CHUNK)
        var at = 0
        while (at + chunk.size <= sound.size) {
            System.arraycopy(sound, at, chunk, 0, chunk.size)
            best = maxOf(best, scorer.accept(chunk) ?: 0f)
            at += chunk.size
        }
        best
    }

    companion object {
        const val SECONDS = 3
        private const val LEAD_IN = WakeScorer.SAMPLE_RATE * 2
        private const val TAIL = WakeScorer.SAMPLE_RATE / 2
    }
}
