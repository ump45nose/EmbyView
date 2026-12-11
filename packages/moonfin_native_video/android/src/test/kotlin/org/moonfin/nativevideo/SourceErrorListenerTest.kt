package org.moonfin.nativevideo

import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.Tracks
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.SinglePeriodTimeline
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class SourceErrorListenerTest {
    private val errors = mutableListOf<Int?>()
    private val videoChecks = mutableListOf<Int?>()
    private val error = PlaybackException("failed", null, PlaybackException.ERROR_CODE_IO_UNSPECIFIED)

    private fun listener(token: Int?) = SourceErrorListener(
        token, { _, captured -> errors.add(captured) }, { captured -> videoChecks.add(captured) },
    )

    private fun timeline(token: Int?) = SinglePeriodTimeline(
        60_000_000L, true, false, false, null,
        MediaItem.Builder().setUri("file:///movie.mkv")
            .setMediaId(token?.let { "embyview:$it" } ?: "moonfin").build(),
    )

    private fun event(source: Timeline, current: Timeline = source) = AnalyticsListener.EventTime(
        0L, source, 0, null, 0L, current, 0, null, 0L, 0L,
    )

    @Test
    fun `callback carries the failing source token even when current timeline differs`() {
        listener(11).onPlayerError(event(timeline(11), timeline(22)), error)
        assertEquals(listOf(11), errors)
    }

    @Test
    fun `replacement rejects late events both on retired and newly attached listeners`() {
        val old = listener(11)
        val replacement = listener(22)
        old.retire()
        val late = event(timeline(11), timeline(22))
        old.onPlayerError(late, error)
        replacement.onPlayerError(late, error)
        replacement.onPlaybackStateChanged(late, Player.STATE_READY)
        replacement.onTracksChanged(late, Tracks.EMPTY)
        assertEquals(emptyList<Int?>(), errors)
        assertEquals(emptyList<Int?>(), videoChecks)
        replacement.onPlayerError(event(timeline(22)), error)
        assertEquals(listOf(22), errors)
    }

    @Test
    fun `stop retires errors and video checks even with the old event timeline intact`() {
        val stopped = listener(11)
        stopped.retire()
        val late = event(timeline(11), Timeline.EMPTY)
        stopped.onPlayerError(late, error)
        stopped.onTracksChanged(late, Tracks.EMPTY)
        stopped.onPlaybackStateChanged(late, Player.STATE_READY)
        assertEquals(emptyList<Int?>(), errors)
        assertEquals(emptyList<Int?>(), videoChecks)
    }

    @Test
    fun `EmbyView rejects empty or untagged event timelines`() {
        val scoped = listener(11)
        scoped.onPlayerError(event(Timeline.EMPTY), error)
        scoped.onPlayerError(event(timeline(null)), error)
        assertEquals(emptyList<Int?>(), errors)
    }

    @Test
    fun `video checks use the same captured source as terminal errors`() {
        val scoped = listener(11)
        scoped.onPlaybackStateChanged(event(timeline(11)), Player.STATE_BUFFERING)
        scoped.onPlaybackStateChanged(event(timeline(11)), Player.STATE_READY)
        scoped.onTracksChanged(event(timeline(11)), Tracks.EMPTY)
        assertEquals(listOf(11, 11), videoChecks)
    }

    @Test
    fun `legacy Moonfin accepts untagged errors but rejects retired EmbyView sources`() {
        val legacy = listener(null)
        legacy.onPlayerError(event(Timeline.EMPTY), error)
        legacy.onPlayerError(event(timeline(null)), error)
        legacy.onPlayerError(event(timeline(11), timeline(null)), error)
        assertEquals(listOf(null, null), errors)
    }
}
