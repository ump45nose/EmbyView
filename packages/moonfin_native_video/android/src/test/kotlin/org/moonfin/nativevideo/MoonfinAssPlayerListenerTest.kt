package org.moonfin.nativevideo

import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.Player
import androidx.media3.common.TrackGroup
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import com.google.common.collect.ImmutableList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class MoonfinAssPlayerListenerTest {

    private fun videoTracks(width: Int, height: Int): Tracks {
        val format = Format.Builder()
            .setSampleMimeType(MimeTypes.VIDEO_H264)
            .setWidth(width).setHeight(height)
            .build()
        return Tracks(ImmutableList.of(
            Tracks.Group(TrackGroup(format), false, intArrayOf(C.FORMAT_HANDLED), booleanArrayOf(true)),
        ))
    }

    @Test
    fun `player callbacks do not wait while the loader starts libass`() {
        val harness = MoonfinAssOverlayTestHarness()
        val listener = MoonfinAssPlayerListener(harness.handler, harness.dialogue, harness.overlay)
        val held = CountDownLatch(1)
        val finish = CountDownLatch(1)
        val loader = Thread {
            synchronized(harness.handler) {
                held.countDown()
                finish.await(10, TimeUnit.SECONDS)
            }
        }.apply { start() }
        assertTrue(held.await(5, TimeUnit.SECONDS))

        val caller = Thread {
            listener.onTracksChanged(videoTracks(1920, 1080))
            listener.onSurfaceSizeChanged(2400, 1080)
        }.apply { start() }
        caller.join(2_000)
        val returned = !caller.isAlive
        finish.countDown()
        loader.join(5_000)

        assertTrue(returned)
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
        while (harness.handler.surfaceSize.width != 2400 && System.nanoTime() < deadline) Thread.sleep(5)
        assertEquals(1920, harness.handler.videoSize.width)
        assertEquals(2400, harness.handler.surfaceSize.width)
    }

    @Test
    fun `a late track change of the previous item is dropped`() {
        val harness = MoonfinAssOverlayTestHarness()
        val queue = RecordingExecutor()
        val listener = MoonfinAssPlayerListener(harness.handler, harness.dialogue, harness.overlay, queue)

        listener.onTracksChanged(videoTracks(1280, 720))
        listener.onMediaItemTransition(MediaItem.EMPTY, Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED)
        listener.onTracksChanged(videoTracks(1920, 1080))
        assertEquals(2, queue.requests.size)

        queue.requests[0].run()
        assertTrue(harness.handler.videoSize.width != 1280)
        queue.requests[1].run()
        assertEquals(1920, harness.handler.videoSize.width)
    }
}
