package dev.sagron.zerotrustassist

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Reads ZT Assist's answers aloud with the phone's own speech engine (on
 * GrapheneOS: GrapheneOS Speech Services, or any engine the user installed).
 * The engine runs on the phone; ZT Assist sends the text to it and nowhere
 * else. Channel `zt_assist/speech`, used by lib/voice/speaker.dart.
 *
 * Methods: languages (which of "en" and "he" the engine can speak, empty
 * when the phone has no engine), speak(text, language) and stop. The app is
 * told `done` with the utterance's id when it ends or is cut off.
 */
class SpeechChannel(private val context: Context, flutterEngine: FlutterEngine) {
    private val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zt_assist/speech")
    private val main = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ready = false
    private val waiting = mutableListOf<() -> Unit>()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "languages" -> whenReady {
                    result.success(listOf("en", "he").filter { speaks(it) })
                }
                "speak" -> {
                    val text = call.argument<String>("text").orEmpty()
                    val language = call.argument<String>("language") ?: "en"
                    val id = call.argument<String>("id") ?: "0"
                    whenReady {
                        val engine = tts
                        if (engine == null || !speaks(language)) {
                            result.success(false)
                        } else {
                            engine.language = locale(language)
                            // Long answers are cut into pieces the engine
                            // accepts; the last one carries the id.
                            val pieces = pieces(text, TextToSpeech.getMaxSpeechInputLength() - 1)
                            pieces.forEachIndexed { index, piece ->
                                engine.speak(
                                    piece,
                                    if (index == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD,
                                    null,
                                    if (index == pieces.lastIndex) id else "$id-part$index",
                                )
                            }
                            result.success(pieces.isNotEmpty())
                        }
                    }
                }
                "stop" -> {
                    tts?.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun locale(language: String): Locale =
        if (language == "he") Locale("he", "IL") else Locale.US

    private fun speaks(language: String): Boolean {
        val engine = tts ?: return false
        return engine.isLanguageAvailable(locale(language)) >= TextToSpeech.LANG_AVAILABLE
    }

    /** Runs [work] once the engine answered, or at once with no engine. */
    private fun whenReady(work: () -> Unit) {
        if (ready) return work()
        waiting.add(work)
        if (tts != null) return
        tts = TextToSpeech(context.applicationContext) { status ->
            main.post {
                if (status != TextToSpeech.SUCCESS) {
                    tts?.shutdown()
                    tts = null
                } else {
                    tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(id: String?) {}
                        override fun onDone(id: String?) = ended(id)
                        @Deprecated("Deprecated in Java")
                        override fun onError(id: String?) = ended(id)
                        override fun onStop(id: String?, interrupted: Boolean) = ended(id)
                    })
                }
                ready = tts != null
                val run = waiting.toList()
                waiting.clear()
                // With no engine the calls still get their answer.
                val wasReady = ready
                ready = true
                run.forEach { it() }
                ready = wasReady
            }
        }
    }

    private fun ended(id: String?) {
        if (id == null || id.contains("-part")) return
        main.post { channel.invokeMethod("done", id) }
    }

    fun shutdown() {
        tts?.shutdown()
        tts = null
        ready = false
    }

    companion object {
        /** [text] in pieces of at most [limit] letters, cut at sentence ends. */
        fun pieces(text: String, limit: Int): List<String> {
            val out = mutableListOf<String>()
            var rest = text.trim()
            while (rest.length > limit) {
                var cut = rest.lastIndexOfAny(charArrayOf('.', '!', '?', '\n'), limit - 1)
                if (cut < limit / 2) cut = rest.lastIndexOf(' ', limit - 1)
                if (cut < 1) cut = limit - 1
                out.add(rest.substring(0, cut + 1).trim())
                rest = rest.substring(cut + 1).trim()
            }
            if (rest.isNotEmpty()) out.add(rest)
            return out
        }
    }
}
