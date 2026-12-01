package dev.sagron.zerotrustassist

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.nio.FloatBuffer

/**
 * Hears "Hey ZT" in the microphone's sound, on the phone, with the three
 * small models of openWakeWord:
 *
 * 1. melspectrogram.onnx turns sound into a picture of its pitches (32 per
 *    10 ms frame),
 * 2. embedding_model.onnx turns the last 76 frames into 96 numbers that
 *    describe speech in general,
 * 3. hey_zt.onnx (trained by tools/wakeword) looks at the last 16 of those
 *    and scores how sure it is the phrase was just said, from 0 to 1.
 *
 * The same steps, in the same order and with the same numbers, as
 * openWakeWord's own streaming code (openwakeword/utils.py, AudioFeatures),
 * which the training used: a model only works on features made the way it
 * was trained.
 *
 * Feed it 1280 samples (80 ms of 16 kHz, 16-bit mono sound) at a time.
 * Not thread safe: one listening thread owns it.
 */
class HeyZtDetector(
    melModel: ByteArray,
    embeddingModel: ByteArray,
    wakeModel: ByteArray,
) : Closeable {
    private val env = OrtEnvironment.getEnvironment().apply {
        // Nothing leaves the phone: ONNX Runtime's own usage telemetry off
        // (its start-up hook is removed in the manifest too).
        runCatching { setTelemetry(false) }
    }

    // One thread each: the models are tiny, and a listener that takes every
    // core would cost battery all day.
    private val options = OrtSession.SessionOptions().apply {
        setIntraOpNumThreads(1)
        setInterOpNumThreads(1)
    }
    private val mel = env.createSession(melModel, options)
    private val embedding = env.createSession(embeddingModel, options)
    private val wake = env.createSession(wakeModel, options)
    private val melInput = mel.inputNames.first()
    private val embeddingInput = embedding.inputNames.first()
    private val wakeInput = wake.inputNames.first()

    /** How many embeddings the wake model looks at (16 for openWakeWord). */
    val windowFrames: Int = (wake.inputInfo.values.first().info as ai.onnxruntime.TensorInfo).shape[1].toInt()

    // The last sound, with 480 samples of the chunk before: the mel model
    // needs them to make 8 whole frames from 1280 new samples.
    private val sound = FloatArray(CHUNK + MEL_OVERLAP)

    // Starts as openWakeWord's does, with frames of ones.
    private val melFrames = ArrayDeque<FloatArray>().apply {
        repeat(EMBEDDING_FRAMES) { add(FloatArray(MEL_BINS) { 1f }) }
    }
    private val embeddings = ArrayDeque<FloatArray>()
    private var heard = 0

    /**
     * Takes the next 80 ms and gives the wake score, or null while there is
     * not yet enough sound to judge (the first 2 seconds).
     */
    fun accept(chunk: ShortArray): Float? {
        require(chunk.size == CHUNK) { "Feed $CHUNK samples at a time" }
        System.arraycopy(sound, CHUNK, sound, 0, MEL_OVERLAP)
        // Sample values as they are (-32768..32767), not scaled to -1..1:
        // openWakeWord feeds the mel model 16-bit numbers.
        for (i in 0 until CHUNK) sound[MEL_OVERLAP + i] = chunk[i].toFloat()

        for (frame in melFrames(sound)) {
            melFrames.addLast(frame)
            if (melFrames.size > EMBEDDING_FRAMES) melFrames.removeFirst()
        }
        // Until 76 heard frames fill the window, part of it is the starting
        // ones: openWakeWord also ignores what those give.
        if (heard < WARM_UP_CHUNKS) {
            heard++
            return null
        }
        embeddings.addLast(embed())
        if (embeddings.size > windowFrames) embeddings.removeFirst()
        if (embeddings.size < windowFrames) return null
        return score()
    }

    /** Forgets what was heard, as after a wake. */
    fun reset() {
        sound.fill(0f)
        melFrames.clear()
        repeat(EMBEDDING_FRAMES) { melFrames.add(FloatArray(MEL_BINS) { 1f }) }
        embeddings.clear()
        heard = 0
    }

    private fun melFrames(samples: FloatArray): List<FloatArray> {
        OnnxTensor.createTensor(env, FloatBuffer.wrap(samples), longArrayOf(1, samples.size.toLong())).use { input ->
            mel.run(mapOf(melInput to input)).use { result ->
                val out = (result[0] as OnnxTensor).floatBuffer
                val frames = out.remaining() / MEL_BINS
                return List(frames) {
                    // openWakeWord's melspec_transform: x / 10 + 2.
                    FloatArray(MEL_BINS) { out.get() / 10f + 2f }
                }
            }
        }
    }

    private fun embed(): FloatArray {
        val window = FloatBuffer.allocate(EMBEDDING_FRAMES * MEL_BINS)
        for (frame in melFrames) window.put(frame)
        window.rewind()
        val shape = longArrayOf(1, EMBEDDING_FRAMES.toLong(), MEL_BINS.toLong(), 1)
        OnnxTensor.createTensor(env, window, shape).use { input ->
            embedding.run(mapOf(embeddingInput to input)).use { result ->
                val out = (result[0] as OnnxTensor).floatBuffer
                return FloatArray(out.remaining()).also { out.get(it) }
            }
        }
    }

    private fun score(): Float {
        val width = embeddings.first().size
        val window = FloatBuffer.allocate(windowFrames * width)
        for (frame in embeddings) window.put(frame)
        window.rewind()
        val shape = longArrayOf(1, windowFrames.toLong(), width.toLong())
        OnnxTensor.createTensor(env, window, shape).use { input ->
            wake.run(mapOf(wakeInput to input)).use { result ->
                return (result[0] as OnnxTensor).floatBuffer.get(0)
            }
        }
    }

    override fun close() {
        wake.close()
        embedding.close()
        mel.close()
        options.close()
    }

    companion object {
        /** 80 ms of 16 kHz sound: what the listener reads at a time. */
        const val CHUNK = 1280
        const val SAMPLE_RATE = 16000
        private const val MEL_OVERLAP = 160 * 3
        private const val MEL_BINS = 32
        private const val EMBEDDING_FRAMES = 76
        // 76 frames at 8 a chunk, rounded up.
        private const val WARM_UP_CHUNKS = 10
    }
}
