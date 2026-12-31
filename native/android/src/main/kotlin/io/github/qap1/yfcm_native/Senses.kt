package io.github.qap1.yfcm_native

import android.Manifest
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.text.Normalizer
import java.util.Locale

/**
 * The word that shoots, heard by the part of Android that understands speech on the phone itself. Android finds faces but no
 * smiles and no hands without a library that belongs to somebody, so those two are not here.
 * `lib/around/hands_free/senses.dart` is the other side.
 */
internal class Senses(
    private val context: Context,
    messenger: BinaryMessenger,
    private val allowed: ((Boolean) -> Unit) -> Unit,
) : MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {
    private val door = MethodChannel(messenger, "yfcm/senses").also { it.setMethodCallHandler(this) }
    private val felt = EventChannel(messenger, "yfcm/senses/felt").also { it.setStreamHandler(this) }
    private var sink: EventChannel.EventSink? = null
    private var ears: Ears? = null

    /** Only since Android 13 can it listen for longer than one sentence. Before that it would start and beep again and again. */
    private val hears: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    fun end() {
        quiet()
        door.setMethodCallHandler(null)
        felt.setStreamHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "here") result.success(if (hears) listOf("word") else emptyList<String>()) else result.notImplemented()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        val wish = arguments as? Map<*, *> ?: return
        val word = wish["word"] as? String ?: ""
        sink = events
        if (word.isEmpty() || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !hears) return
        allowed { ok ->
            // The person may have turned it off while the question was open.
            if (sink !== events) return@allowed
            if (ok) {
                val language = wish["language"] as? String ?: ""
                ears = Ears(context, word, language, { sink?.success(mapOf("word" to true)) }, ::refused).also { it.listen() }
            } else {
                refused()
            }
        }
    }

    private fun refused() {
        sink?.error("refused", null, null)
    }

    override fun onCancel(arguments: Any?) = quiet()

    private fun quiet() {
        sink = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ears?.stop()
        ears = null
    }

    companion object {
        const val RIGHT = Manifest.permission.RECORD_AUDIO
    }
}

/** Everything here happens on the main thread, as the system wants it. */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private class Ears(
    private val context: Context,
    word: String,
    private val language: String,
    private val heard: () -> Unit,
    private val refused: () -> Unit,
) : RecognitionListener {
    private val word = plain(word)
    private val main = Handler(Looper.getMainLooper())
    private var ear: SpeechRecognizer? = null
    private var wrong = 0

    /** How often the word stood in what was said so far. The text of one session only grows. */
    private var count = 0

    fun listen() {
        stop()
        val new = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        ear = new
        count = 0
        new.setRecognitionListener(this)
        val wish = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language.ifEmpty { Locale.getDefault().toLanguageTag() })
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            .putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, arrayListOf(word))
            // It goes on over the pauses between sentences.
            .putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 10_000)
            .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS)
        new.startListening(wish)
    }

    fun stop() {
        main.removeCallbacksAndMessages(null)
        ear?.destroy()
        ear = null
    }

    private fun look(said: Bundle?) {
        val all = said?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) ?: return
        val now = all.maxOfOrNull { plain(it).split(word).size - 1 } ?: 0
        if (now > count) heard()
        count = now
        wrong = 0
    }

    private fun again(after: Long) {
        main.removeCallbacksAndMessages(null)
        main.postDelayed({ if (ear != null) listen() }, after)
    }

    override fun onPartialResults(partialResults: Bundle?) = look(partialResults)

    override fun onResults(results: Bundle?) {
        look(results)
        again(200)
    }

    override fun onSegmentResults(segmentResults: Bundle) {
        look(segmentResults)
        // The next segment begins with nothing said.
        count = 0
    }

    override fun onEndOfSegmentedSession() = again(200)

    override fun onError(error: Int) {
        when (error) {
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS,
            SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
            SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE,
            -> refused()
            // Nobody said anything, or somebody else has the microphone. It gets slower when that stays so.
            else -> again(minOf(500L shl minOf(wrong++, 5), 15_000L))
        }
    }

    override fun onReadyForSpeech(params: Bundle?) = Unit

    override fun onBeginningOfSpeech() = Unit

    override fun onRmsChanged(rmsdB: Float) = Unit

    override fun onBufferReceived(buffer: ByteArray?) = Unit

    override fun onEndOfSpeech() = Unit

    override fun onEvent(eventType: Int, params: Bundle?) = Unit

    private companion object {
        val marks = Regex("\\p{Mn}+")

        fun plain(s: String): String = Normalizer.normalize(s.lowercase(Locale.ROOT), Normalizer.Form.NFD).replace(marks, "")
    }
}
