package org.moonfin.nativevideo

import android.os.SystemClock
import androidx.media3.common.util.Log
import androidx.media3.common.util.UnstableApi

/**
 * Puts media3's own warnings and errors in the diagnostic report.
 *
 * They only ever reached logcat, so a report could show playback sitting in
 * buffering with nothing to explain it while media3 was naming the reason on
 * the device the whole time. The load control saying it hit its byte budget
 * with under half a second of media buffered is one of those, and it is the
 * difference between a stream too rich for the buffer and a loader that died.
 */
@UnstableApi
object Media3LogRelay : Log.Logger {
    // A warning raised from the playback loop repeats many times a second, so
    // repeats inside the window are counted and reported on the next one out
    // rather than written one by one. Logcat is held to the same rate: the
    // transport stream reader alone wrote a line a second all session, which
    // was the largest single draw on a main buffer that only holds minutes.
    private const val REPEAT_WINDOW_MS = 10_000L

    private val DIGIT_RUN = Regex("""\d+""")

    // Same credential policy as Dart LogService.redactCredentials. Redact at
    // this native boundary, before either logcat or the Dart bridge sees it.
    private const val AUTH_HEADERS =
        "authorization|proxy-authorization|x-emby-authorization|x-emby-token|" +
            "x-mediabrowser-token|cookie|set-cookie"

    private val JSON_AUTH_HEADER = Regex(
        """((["'])(?:$AUTH_HEADERS)\2[ \t]*[:=][ \t]*)(?:"(?:\\[^\r\n]|[^"\\\r\n])*"|'(?:\\[^\r\n]|[^'\\\r\n])*'|[^\r\n]*)""",
        RegexOption.IGNORE_CASE,
    )
    private val PLAIN_AUTH_HEADER = Regex(
        """(\b(?:$AUTH_HEADERS)\b[ \t]*[:=][ \t]*)[^\r\n]*""",
        RegexOption.IGNORE_CASE,
    )
    private val URL_PARAMETERS = Regex(
        """((?:https?|wss?)://[^\s<>"?#]+)[?#][^\s<>"]*""",
        RegexOption.IGNORE_CASE,
    )
    private val URL_AUTHORITY = Regex(
        """((?:https?|wss?)://)[^\s/<>"',;()\]}]+""",
        RegexOption.IGNORE_CASE,
    )
    private val CREDENTIAL = Regex(
        """(["']?\b(?:[A-Za-z0-9_-]*(?:api[_-]?key|token|password|passwd|secret|cookie)|pwd|pass|pw|signature|sig|sign)\b["']?[ \t]*[:=][ \t]*)(?:"(?:\\[^\r\n]|[^"\\\r\n])*"|'(?:\\[^\r\n]|[^'\\\r\n])*'|(?:Bearer[ \t]+|Basic[ \t]+)?[^\s&"',;<>{}\[\]\r\n]+)""",
        RegexOption.IGNORE_CASE,
    )
    private val BEARER = Regex(
        """\bBearer\s+[A-Za-z0-9\-._~+/=]{6,}""", RegexOption.IGNORE_CASE,
    )
    private val API_KEY_LITERAL = Regex("""\b(?:sk-[A-Za-z0-9_-]{8,}|AIza[0-9A-Za-z_-]{16,})\b""")

    internal fun redact(text: String): String {
        var safe = JSON_AUTH_HEADER.replace(text) { match ->
            val quote = match.groupValues[2]
            "${match.groupValues[1]}${quote}[REDACTED]$quote"
        }
        safe = PLAIN_AUTH_HEADER.replace(safe) { "${it.groupValues[1]}[REDACTED]" }
        safe = URL_PARAMETERS.replace(safe) { it.groupValues[1] }
        safe = URL_AUTHORITY.replace(safe) { "${it.groupValues[1]}[REDACTED]" }
        safe = CREDENTIAL.replace(safe) { match ->
            val prefix = match.groupValues[1]
            val value = match.value.removePrefix(prefix)
            val quote = when {
                value.startsWith('"') -> "\""
                value.startsWith('\'') -> "'"
                else -> ""
            }
            "$prefix${quote}[REDACTED]$quote"
        }
        safe = BEARER.replace(safe, "Bearer [REDACTED]")
        return API_KEY_LITERAL.replace(safe, "[REDACTED_KEY]")
    }

    internal data class SafeLog(val message: String, val error: String?) {
        val androidMessage: String
            get() = if (error == null) message else "$message\n$error"
    }

    internal fun safeLog(message: String, throwable: Throwable?): SafeLog =
        SafeLog(redact(message), throwable?.stackTraceToString()?.let(::redact))

    private const val SPURIOUS_TIMESTAMP_PREFIX =
        "Spurious audio timestamp (frame position mismatch): "

    private var installed = false
    private var lastKey: String? = null
    private var lastAtMs = 0L
    private var suppressed = 0

    /** Set by the live main view so a corrupt audio clock gets a recovery. */
    @Volatile
    var spuriousAudioPositionListener: ((Long) -> Unit)? = null

    /**
     * The playback head clock a spurious audio timestamp warning reported, in
     * microseconds. It is the fourth value in the message. The warning fires
     * for two opposite reasons and the value tells them apart: a HAL timestamp
     * the sink rightly rejected reads as time the track really played, while
     * a head misread as a 32 bit wrap reads hours longer than the player has
     * even existed.
     */
    private fun spuriousAudioPositionUs(message: String): Long? {
        if (!message.startsWith(SPURIOUS_TIMESTAMP_PREFIX)) return null
        return message
            .removePrefix(SPURIOUS_TIMESTAMP_PREFIX)
            .split(", ")
            .getOrNull(3)
            ?.trim()
            ?.toLongOrNull()
    }

    @Synchronized
    fun install() {
        if (installed) return
        installed = true
        Log.setLogger(this)
    }

    override fun d(tag: String, message: String, throwable: Throwable?) =
        Log.Logger.DEFAULT.d(tag, safeLog(message, throwable).androidMessage, null)

    override fun i(tag: String, message: String, throwable: Throwable?) =
        Log.Logger.DEFAULT.i(tag, safeLog(message, throwable).androidMessage, null)

    override fun w(tag: String, message: String, throwable: Throwable?) {
        // Ahead of the window: the listener drives a recovery, so it has to
        // see every warning even when only one of them is written out.
        spuriousAudioPositionUs(message)?.let {
            spuriousAudioPositionListener?.invoke(it)
        }
        relay("warning", tag, message, throwable)
    }

    override fun e(tag: String, message: String, throwable: Throwable?) =
        relay("error", tag, message, throwable)

    /**
     * The key a repeat is recognised by: the tag and the message with runs of
     * digits replaced. A warning that names a changing value -- an offset, a
     * byte count, a stream position -- reads as a new message every time and
     * would otherwise never count as a repeat at all.
     */
    private fun repeatKey(tag: String, message: String) =
        tag + "|" + DIGIT_RUN.replace(message, "#")

    @Synchronized
    private fun relay(
        level: String,
        tag: String,
        message: String,
        throwable: Throwable?,
    ) {
        val safe = safeLog(message, throwable)
        val key = repeatKey(tag, safe.message)
        val nowMs = SystemClock.elapsedRealtime()
        if (key == lastKey) {
            if (nowMs - lastAtMs < REPEAT_WINDOW_MS) {
                suppressed++
                return
            }
        } else {
            suppressed = 0
        }
        val repeats = suppressed
        lastKey = key
        lastAtMs = nowMs
        suppressed = 0
        val written =
            if (repeats > 0) "${safe.message} (and $repeats more)" else safe.message
        val androidMessage = safe.copy(message = written).androidMessage
        if (level == "error") {
            Log.Logger.DEFAULT.e(tag, androidMessage, null)
        } else {
            Log.Logger.DEFAULT.w(tag, androidMessage, null)
        }
        Media3Bridge.emitEvent(
            mapOf(
                "event" to "media3Log",
                "level" to level,
                "tag" to tag,
                "message" to safe.message,
                "repeats" to repeats,
                "error" to safe.error,
            ),
        )
    }
}
