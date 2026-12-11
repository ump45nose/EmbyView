package org.moonfin.nativevideo

import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.Tracks
import androidx.media3.exoplayer.analytics.AnalyticsListener

/** A source owns its error callbacks, even when the ExoPlayer is reused. */
internal class SourceErrorListener(
    val sourceToken: Int?,
    private val onError: (PlaybackException, Int?) -> Unit,
    private val onVideoCheck: (Int?) -> Unit,
) : AnalyticsListener {
    private var retired = false

    fun retire() {
        retired = true
    }

    private fun accepts(eventTime: AnalyticsListener.EventTime): Boolean {
        if (retired) return false
        val timeline = eventTime.timeline
        val mediaId = if (!timeline.isEmpty && eventTime.windowIndex in 0 until timeline.windowCount) {
            timeline.getWindow(eventTime.windowIndex, Timeline.Window()).mediaItem.mediaId
        } else null
        // The EventTime describes the media that failed, not the player's
        // current item. A newly attached listener can still see an old event.
        return if (sourceToken != null) mediaId == "embyview:$sourceToken"
        else mediaId?.startsWith("embyview:") != true
    }

    override fun onPlayerError(eventTime: AnalyticsListener.EventTime, error: PlaybackException) {
        if (accepts(eventTime)) onError(error, sourceToken)
    }

    override fun onPlaybackStateChanged(eventTime: AnalyticsListener.EventTime, state: Int) {
        if (state == Player.STATE_READY && accepts(eventTime)) onVideoCheck(sourceToken)
    }

    override fun onTracksChanged(eventTime: AnalyticsListener.EventTime, tracks: Tracks) {
        if (accepts(eventTime)) onVideoCheck(sourceToken)
    }
}
