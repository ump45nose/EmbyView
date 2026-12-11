package org.moonfin.nativevideo

import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.Tracks
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.SinglePeriodTimeline
import androidx.media3.exoplayer.source.MediaSource.MediaPeriodId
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
    private val periodlessError = PlaybackException("failed", null, PlaybackException.ERROR_CODE_IO_UNSPECIFIED)
    private val error = ExoPlaybackException.createForRenderer(
        IllegalStateException("failed"), "decoder", 0, null, C.FORMAT_HANDLED,
        MediaPeriodId(timeline(11).getUidOfPeriod(0)), false, PlaybackException.ERROR_CODE_DECODING_FAILED,
    )

    private fun listener(
        token: Int?,
        prepared: Boolean = true,
        current: () -> Boolean = { true },
    ) = SourceErrorListener(
        token, current, { _, captured -> errors.add(captured) }, { captured -> videoChecks.add(captured) },
    ).also { if (prepared) it.markPrepareRequested() }

    private fun timeline(token: Int?) = SinglePeriodTimeline(
        60_000_000L, true, false, false, null,
        MediaItem.Builder().setUri("file:///movie.mkv")
            .setMediaId(token?.let { "embyview:$it" } ?: "moonfin").build(),
    )

    private fun event(
        source: Timeline,
        current: Timeline = source,
        periodId: MediaPeriodId? = if (source.isEmpty) null else MediaPeriodId(source.getUidOfPeriod(0)),
    ) = AnalyticsListener.EventTime(
        0L, source, 0, periodId, 0L, current, 0, null, 0L, 0L,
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
    fun `period-scoped EmbyView errors reject empty or untagged event timelines`() {
        val scoped = listener(11)
        scoped.onPlayerError(event(Timeline.EMPTY, periodId = MediaPeriodId("unknown")), error)
        scoped.onPlayerError(event(timeline(null)), error)
        assertEquals(emptyList<Int?>(), errors)
    }

    @Test
    fun `periodless errors require this prepare and its current player ownership`() {
        var current = true
        val scoped = listener(11, prepared = false, current = { current })
        // The collector can fill the current period even though the error
        // itself has none. Neither that ID nor its timeline proves ownership.
        val fallback = event(timeline(22))
        scoped.onPlayerError(fallback, periodlessError)
        assertEquals(emptyList<Int?>(), errors)
        scoped.markPrepareRequested()
        current = false
        scoped.onPlayerError(fallback, periodlessError)
        assertEquals(emptyList<Int?>(), errors)
        current = true
        scoped.onPlayerError(fallback, periodlessError)
        scoped.onPlayerError(event(Timeline.EMPTY), periodlessError)
        assertEquals(listOf(11, 11), errors)
        scoped.retire()
        scoped.onPlayerError(fallback, periodlessError)
        assertEquals(listOf(11, 11), errors)
    }

    @Test
    fun `an error with an unknown old period cannot use the collector fallback period`() {
        listener(11).onPlayerError(event(timeline(11), periodId = null), error)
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
