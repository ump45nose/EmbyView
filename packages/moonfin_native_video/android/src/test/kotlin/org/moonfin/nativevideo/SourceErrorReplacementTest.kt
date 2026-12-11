package org.moonfin.nativevideo

import android.os.Handler
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.datasource.TransferListener
import androidx.media3.exoplayer.ExoPlaybackException
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.BaseMediaSource
import androidx.media3.exoplayer.source.MediaPeriod
import androidx.media3.exoplayer.source.MediaSource.MediaPeriodId
import androidx.media3.exoplayer.upstream.Allocator
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import org.robolectric.shadows.ShadowLooper
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
@LooperMode(LooperMode.Mode.PAUSED)
class SourceErrorReplacementTest {
    private class Source(val token: Int, val failure: RuntimeException? = null) : BaseMediaSource() {
        val preparing = CountDownLatch(1)
        override fun getMediaItem(): MediaItem = MediaItem.Builder()
            .setUri("file:///source-$token.mkv").setMediaId("embyview:$token").build()
        override fun prepareSourceInternal(transferListener: TransferListener?) {
            preparing.countDown()
            failure?.let { throw it }
            // Stay preparing, without loading files or starting a decoder.
        }
        override fun maybeThrowSourceInfoRefreshError() {}
        override fun createPeriod(id: MediaPeriodId, allocator: Allocator, startPositionUs: Long): MediaPeriod =
            error("No real media period is published by this source")
        override fun releasePeriod(mediaPeriod: MediaPeriod) {}
        override fun releaseSourceInternal() {}
    }

    private fun playbackBarrier(player: ExoPlayer) {
        val done = CountDownLatch(1)
        Handler(player.playbackLooper).post { done.countDown() }
        assertTrue("playback thread did not finish queued commands", done.await(10, TimeUnit.SECONDS))
    }

    @Test
    fun `Media3 reused player can attach a periodless old error to the replacement timeline`() {
        val player = ExoPlayer.Builder(RuntimeEnvironment.getApplication()).build()
        val cause = IllegalStateException("old source prepare failed")
        val old = Source(11, cause)
        val failures = mutableListOf<Pair<AnalyticsListener.EventTime, PlaybackException>>()
        player.addAnalyticsListener(object : AnalyticsListener {
            override fun onPlayerError(eventTime: AnalyticsListener.EventTime, error: PlaybackException) {
                failures.add(eventTime to error)
            }
        })
        try {
            player.setMediaSource(old)
            player.prepare()
            assertTrue(old.preparing.await(10, TimeUnit.SECONDS))
            playbackBarrier(player)
            // The internal error is queued, but the app has not observed IDLE.
            assertEquals(Player.STATE_BUFFERING, player.playbackState)
            player.setMediaSource(Source(22))
            player.prepare()
            playbackBarrier(player)
            ShadowLooper.shadowMainLooper().idle()

            assertEquals(1, failures.size)
            val (time, error) = failures.single()
            assertNull((error as ExoPlaybackException).mediaPeriodId)
            assertNull(time.mediaPeriodId)
            assertEquals(cause, error.unexpectedException)
            assertEquals("embyview:22", time.timeline.getWindow(time.windowIndex, Timeline.Window()).mediaItem.mediaId)
        } finally {
            player.release()
            ShadowLooper.shadowMainLooper().idle()
        }
    }

    @Test
    fun `scoped prepare barrier drops old periodless error but reports genuine replacement failure`() {
        val player = ExoPlayer.Builder(RuntimeEnvironment.getApplication()).build()
        val old = Source(11, IllegalStateException("old source prepare failed"))
        val failures = mutableListOf<Int?>()
        var currentToken = 11
        var revision = 1
        fun listener(token: Int): SourceErrorListener {
            val preparedRevision = revision
            return SourceErrorListener(
                sourceToken = token,
                isCurrentSource = { currentToken == token && revision == preparedRevision },
                onError = { _, captured -> failures.add(captured) },
                onVideoCheck = {},
            ).also(player::addAnalyticsListener)
        }
        var bound = listener(11)
        try {
            prepareSourceWithErrorOwnership(player, 11) {
                player.setMediaSource(old)
                bound.markPrepareRequested()
            }
            assertTrue(old.preparing.await(10, TimeUnit.SECONDS))
            playbackBarrier(player)
            assertEquals(Player.STATE_BUFFERING, player.playbackState)

            bound.retire()
            player.removeAnalyticsListener(bound)
            currentToken = 22
            revision++
            prepareSourceWithErrorOwnership(player, 22) {
                bound = listener(22)
                player.setMediaSource(Source(22))
                bound.markPrepareRequested()
            }
            playbackBarrier(player)
            ShadowLooper.shadowMainLooper().idle()
            assertEquals(emptyList<Int?>(), failures)
            assertNull(player.playerError)
            assertEquals("embyview:22", player.currentMediaItem?.mediaId)

            // A real failure of the replacement must not be hidden by the fix.
            val cause = IllegalStateException("replacement source prepare failed")
            val failingReplacement = Source(33, cause)
            bound.retire()
            player.removeAnalyticsListener(bound)
            currentToken = 33
            revision++
            prepareSourceWithErrorOwnership(player, 33) {
                bound = listener(33)
                player.setMediaSource(failingReplacement)
                bound.markPrepareRequested()
            }
            assertTrue(failingReplacement.preparing.await(10, TimeUnit.SECONDS))
            playbackBarrier(player)
            ShadowLooper.shadowMainLooper().idle()
            assertEquals(listOf(33), failures)
            assertNull(player.playerError?.mediaPeriodId)
            assertEquals(cause, player.playerError?.unexpectedException)
        } finally {
            bound.retire()
            player.release()
            ShadowLooper.shadowMainLooper().idle()
        }
    }
}
