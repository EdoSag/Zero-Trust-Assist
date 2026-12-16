package dev.sagron.zerotrustassist

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.content.Context
import java.io.Closeable
import java.nio.FloatBuffer
import java.nio.LongBuffer

/**
 * Something that hears "Hey ZT": fed 1280 samples (80 ms of 16 kHz, 16-bit
 * mono sound) at a time, it gives a score from 0 to 1, or null while it has
 * not heard enough to judge. Not thread safe: one thread owns it.
 *
 * Two kinds of model can be behind it, told apart by the model file itself:
 * - openWakeWord's three models ([HeyZtDetector]),
 * - LiveKit WakeWord's one streaming model ([StreamingWakeDetector]).
 */
interface WakeScorer : Closeable {
    fun accept(chunk: ShortArray): Float?

    /** Forgets what was heard, as after a wake. */
    fun reset()

    /** "openWakeWord" or "LiveKit": shown in the phone test. */
    val engine: String

    companion object {
        const val CHUNK = 1280
        const val SAMPLE_RATE = 16000
        private const val MODEL = "wakeword/hey_zt.onnx"

        /** A model loaded in the phone test wins over the built-in one. */
        fun loadedModel(context: Context) = context.filesDir.resolve(MODEL)

        fun wakeModel(context: Context): ByteArray {
            val loaded = loadedModel(context)
            return if (loaded.isFile) loaded.readBytes() else asset(context, MODEL)
        }

        fun open(context: Context): WakeScorer = open(context, wakeModel(context))

        fun open(context: Context, wakeModel: ByteArray): WakeScorer =
            if (isStreaming(wakeModel)) {
                StreamingWakeDetector(wakeModel)
            } else {
                HeyZtDetector(
                    asset(context, "wakeword/melspectrogram.onnx"),
                    asset(context, "wakeword/embedding_model.onnx"),
                    wakeModel,
                )
            }

        /** LiveKit's models take the sound itself, as an input named "chunk". */
        fun isStreaming(wakeModel: ByteArray): Boolean =
            quietOptions().use { options ->
                OrtEnvironment.getEnvironment().createSession(wakeModel, options).use {
                    StreamingWakeDetector.SOUND in it.inputNames
                }
            }

        // One thread each: the models are small, and a listener that takes
        // every core would cost battery all day.
        fun quietOptions() = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(1)
            setInterOpNumThreads(1)
        }

        private fun asset(context: Context, path: String): ByteArray =
            context.assets.open(path).use { it.readBytes() }
    }
}

/**
 * Hears the phrase with one LiveKit WakeWord model (Apache-2.0,
 * github.com/livekit/livekit-wakeword): a single file that takes 80 ms of
 * sound and its own memory of what came before, and gives the score and the
 * memory for the next step.
 *
 * The same steps as LiveKit's own client (client/python/.../model.py):
 * sound scaled to -1..1, the memory starting at zero and then warmed up on
 * two seconds of silence, as in training.
 */
class StreamingWakeDetector(wakeModel: ByteArray) : WakeScorer {
    private val env = OrtEnvironment.getEnvironment().apply {
        // Nothing leaves the phone: ONNX Runtime's own usage telemetry off.
        runCatching { setTelemetry(false) }
    }
    private val options = WakeScorer.quietOptions()
    private val session = env.createSession(wakeModel, options)

    /** One piece of the model's memory: its numbers and their shape. */
    private class Kept(val shape: LongArray, val floats: FloatArray?, val longs: LongArray?)

    // The outputs after the score are the memory, named "<input>_out".
    private val keptNames: List<String> = session.outputNames.drop(1).map { it.removeSuffix("_out") }
    private var kept: Map<String, Kept> = zeroState()
    private val warm: Map<String, Kept>
    private val sound = FloatArray(WakeScorer.CHUNK)

    override val engine = "LiveKit"

    init {
        repeat(WARM_UP_CHUNKS) { step() }
        // Never changed in place (each step makes new arrays), so this is a
        // safe place to return to.
        warm = kept
    }

    override fun accept(chunk: ShortArray): Float {
        require(chunk.size == WakeScorer.CHUNK) { "Feed ${WakeScorer.CHUNK} samples at a time" }
        for (i in chunk.indices) sound[i] = chunk[i] / 32768f
        return step()
    }

    override fun reset() {
        kept = warm
    }

    private fun zeroState(): Map<String, Kept> = buildMap {
        for ((name, node) in session.inputInfo) {
            if (name == SOUND) continue
            val info = node.info as TensorInfo
            val size = info.shape.fold(1L) { all, n -> all * n }.toInt()
            val whole = info.type == ai.onnxruntime.OnnxJavaType.INT64
            put(name, Kept(info.shape, if (whole) null else FloatArray(size), if (whole) LongArray(size) else null))
        }
    }

    private fun step(): Float {
        val inputs = HashMap<String, OnnxTensor>()
        try {
            inputs[SOUND] = OnnxTensor.createTensor(
                env, FloatBuffer.wrap(sound), longArrayOf(1, WakeScorer.CHUNK.toLong()),
            )
            for ((name, value) in kept) {
                inputs[name] = if (value.floats != null) {
                    OnnxTensor.createTensor(env, FloatBuffer.wrap(value.floats), value.shape)
                } else {
                    OnnxTensor.createTensor(env, LongBuffer.wrap(value.longs!!), value.shape)
                }
            }
            session.run(inputs).use { result ->
                val score = (result[0] as OnnxTensor).floatBuffer.get(0)
                val next = HashMap<String, Kept>()
                for ((i, name) in keptNames.withIndex()) {
                    val out = result[i + 1] as OnnxTensor
                    val shape = out.info.shape
                    next[name] = if (kept[name]?.longs != null) {
                        val buffer = out.longBuffer
                        Kept(shape, null, LongArray(buffer.remaining()).also { buffer.get(it) })
                    } else {
                        val buffer = out.floatBuffer
                        Kept(shape, FloatArray(buffer.remaining()).also { buffer.get(it) }, null)
                    }
                }
                kept = next
                return score
            }
        } finally {
            inputs.values.forEach { it.close() }
        }
    }

    override fun close() {
        session.close()
        options.close()
    }

    companion object {
        const val SOUND = "chunk"

        // 2 s of silence: the state every stream starts from.
        private const val WARM_UP_CHUNKS = 25
    }
}
