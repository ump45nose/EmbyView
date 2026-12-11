package org.moonfin.nativevideo

import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.Tracks
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.analytics.AnalyticsListener

/** A source owns its error callbacks, even when the ExoPlayer is reused. */
internal class SourceErrorListener(
    val sourceToken: Int?,
    private val isCurrentSource: () -> Boolean,
    private val onError: (PlaybackException, Int?) -> Unit,
    private val onVideoCheck: (Int?) -> Unit,
) : AnalyticsListener {
    private var retired = false
    private var prepareRequested = false

    fun markPrepareRequested() {
        prepareRequested = true
    }

    fun retire() {
        retired = true
    }

    private fun accepts(eventTime: AnalyticsListener.EventTime, periodScoped: Boolean = true): Boolean {
        if (retired || !isCurrentSource()) return false
        if (sourceToken != null && !prepareRequested) return false
        // Without a period ID Media3 may use the *current* timeline for an
        // old error. Ownership here comes from the bound player/prepare and
        // the stop-set-prepare barrier below, never from that fallback.
        if (sourceToken != null && !periodScoped) return true
        val timeline = eventTime.timeline
        val mediaId = if (!timeline.isEmpty && eventTime.windowIndex in 0 until timeline.windowCount) {
            timeline.getWindow(eventTime.windowIndex, Timeline.Window()).mediaItem.mediaId
        } else null
        // Only period-scoped events can use their timeline as source evidence.
        return if (sourceToken != null) mediaId == "embyview:$sourceToken"
        else mediaId?.startsWith("embyview:") != true
    }

    override fun onPlayerError(eventTime: AnalyticsListener.EventTime, error: PlaybackException) {
        val errorPeriod = (error as? ExoPlaybackException)?.mediaPeriodId
        if (sourceToken != null && errorPeriod != null && errorPeriod != eventTime.mediaPeriodId) return
        if (accepts(eventTime, periodScoped = errorPeriod != null)) onError(error, sourceToken)
    }

    override fun onPlaybackStateChanged(eventTime: AnalyticsListener.EventTime, state: Int) {
        if (state == Player.STATE_READY && accepts(eventTime)) onVideoCheck(sourceToken)
    }

    override fun onTracksChanged(eventTime: AnalyticsListener.EventTime, tracks: Tracks) {
        if (accepts(eventTime)) onVideoCheck(sourceToken)
    }
}

internal fun prepareSourceWithErrorOwnership(
    player: Player,
    sourceToken: Int?,
    setSource: () -> Unit,
) {
    // Media3 1.10.1 prepare() skips non-IDLE players. Stop first so pending
    // operation acks suppress old updates until prepareInternal clears errors.
    if (sourceToken != null) player.stop()
    setSource()
    player.prepare()
}
