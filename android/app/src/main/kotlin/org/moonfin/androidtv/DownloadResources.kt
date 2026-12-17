package org.moonfin.androidtv

internal fun phoneDownloadAllowed(television: Boolean?) = television == false

/** One lifetime per foreground interval, even on failure partway through acquisition. */
internal class DownloadResources(
    private val release: () -> Unit,
    private val stop: () -> Unit,
    private val pause: () -> Unit,
    private val persist: () -> Unit = {},
) {
    private var held = false

    fun acquire(start: () -> Unit) {
        if (held) return
        held = true
        start()
    }

    fun finish(interrupted: Boolean) {
        stop()
        if (!held) return
        held = false
        if (interrupted) {
            runCatching(persist)
            runCatching(pause)
        }
        runCatching(release)
    }
}

/** Main-looper only. A late intent must never acknowledge a newer request. */
internal class ForegroundStart {
    private var serial = 0L
    private var reply: ((Boolean) -> Unit)? = null
    val pending get() = reply != null
    fun begin(callback: (Boolean) -> Unit): Long {
        check(!pending)
        reply = callback
        return ++serial
    }
    fun accepts(id: Long) = pending && id == serial
    fun finish(id: Long = serial, started: Boolean = false) {
        if (!accepts(id)) return
        val callback = reply
        reply = null
        callback?.invoke(started)
    }
}
