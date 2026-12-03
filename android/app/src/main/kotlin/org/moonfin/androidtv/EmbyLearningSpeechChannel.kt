package org.moonfin.androidtv

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/** On-device speech. One current utterance, including while the engine initializes. */
internal class EmbyLearningSpeechChannel(context: Context, messenger: BinaryMessenger) {
    private val handler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "embyview/learning_speech")
    private val appContext = context.applicationContext
    private var engine: TextToSpeech? = null
    private var ready = false
    private var initializing = false
    private var closed = false
    private var revision = 0L
    private data class Pending(val id: String, val text: String, val language: String?, val result: MethodChannel.Result)
    private var pending: Pending? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text")?.trim().orEmpty()
                    cancel()
                    if (text.isEmpty()) result.success(null)
                    else {
                        pending = Pending((++revision).toString(), text, call.argument("language"), result)
                        if (ready) speakPending() else initialize()
                    }
                }
                "stop" -> { cancel(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun initialize() {
        if (closed || initializing) return
        initializing = true
        // Post even if the constructor delivers an immediate callback.
        engine = TextToSpeech(appContext) { status -> handler.post {
            if (closed) return@post
            initializing = false
            ready = status == TextToSpeech.SUCCESS
            if (!ready) {
                fail("系统语音合成服务不可用")
                engine?.shutdown()
                engine = null
            } else {
                engine?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String) {}
                    override fun onDone(id: String) { handler.post { finish(id) } }
                    @Deprecated("Deprecated by Android")
                    override fun onError(id: String) { handler.post { if (pending?.id == id) fail("朗读失败") } }
                    override fun onStop(id: String, interrupted: Boolean) { handler.post { finish(id) } }
                })
                speakPending()
            }
        } }
    }

    private fun speakPending() {
        val request = pending ?: return
        val tts = engine ?: return
        val language = request.language?.trim()?.lowercase()?.let {
            when (it) {
                "eng" -> "en"; "jpn" -> "ja"; "kor" -> "ko"; "fra", "fre" -> "fr"
                "deu", "ger" -> "de"; "spa" -> "es"; "zho", "chi" -> "zh"
                else -> it.replace('_', '-')
            }
        }
        val locale = if (language.isNullOrBlank()) Locale.getDefault() else Locale.forLanguageTag(language)
        if (tts.setLanguage(locale) < TextToSpeech.LANG_AVAILABLE && tts.setLanguage(Locale.getDefault()) < TextToSpeech.LANG_AVAILABLE) {
            fail("没有可用的朗读语音")
            return
        }
        if (tts.speak(request.text, TextToSpeech.QUEUE_FLUSH, null, request.id) != TextToSpeech.SUCCESS) fail("朗读失败")
    }

    private fun finish(id: String) {
        if (pending?.id != id) return
        val result = pending?.result
        pending = null
        result?.success(null)
    }

    private fun fail(message: String) {
        val result = pending?.result
        pending = null
        result?.error("TTS_UNAVAILABLE", message, null)
    }

    private fun cancel() {
        pending?.let { finish(it.id) }
        engine?.stop()
    }

    fun close() {
        closed = true
        cancel()
        engine?.shutdown()
        engine = null
        channel.setMethodCallHandler(null)
    }
}
