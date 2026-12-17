package org.moonfin.androidtv

internal fun phoneDownloadAllowed(television: Boolean?) = television == false

/** One lifetime per foreground interval, even on failure partway through acquisition. */
internal class DownloadResources(
    private val release: () -> Unit,
    private val stop: () -> Unit,
    private val pause: () -> Unit,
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
        if (interrupted) runCatching(pause)
        runCatching(release)
    }
}
