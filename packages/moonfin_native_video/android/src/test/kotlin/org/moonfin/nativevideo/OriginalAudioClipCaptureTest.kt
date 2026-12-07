package org.moonfin.nativevideo

import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executor
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28], manifest = Config.NONE)
class OriginalAudioClipCaptureTest {
    @Test
    fun ringCapacityAndWrap() {
        val ring = OriginalAudioPcmRing(OriginalPcmFormat(8000, 1, OriginalPcmEncoding.S16), seconds = 30)
        fun samples(start: Int, size: Int) = ShortArray(size) { (start + it).toShort() }
        ring.append(0, raw(samples(0,160000)))
        ring.append(20_000_000, raw(samples(160000,160000)))
        assertNull(ring.slice(9_999_000, 10_000_000))
        assertArrayEquals(samples(80000, 240000), ring.slice(10_000_000,40_000_000))
        assertNull(ring.slice(10_000_000,40_001_000))
        assertArrayEquals(samples(239992,24), ring.slice(29_999_000,30_002_000))
        ring.append(40_000_000, raw(samples(320000,320000)))
        assertArrayEquals(samples(400000,240000), ring.slice(50_000_000,80_000_000))
    }

    private fun raw(samples: ShortArray): ByteBuffer =
        ByteBuffer.allocate(samples.size * 2).order(ByteOrder.LITTLE_ENDIAN).apply {
            samples.forEach { putShort(it) }
            flip()
        }

    @Test
    fun mediaTimeDiscontinuityNeverFabricatesSilence() {
        val ring = OriginalAudioPcmRing(OriginalPcmFormat(8000, 1, OriginalPcmEncoding.S16))
        ring.append(1_000_000, raw(ShortArray(8000) { 7 }))
        ring.append(2_001_000, raw(ShortArray(8000) { 9 }))
        assertArrayEquals(ShortArray(16) { if (it < 8) 7 else 9 }, ring.slice(1_999_000, 2_001_000))
        ring.append(10_000_000, raw(ShortArray(4000) { 11 }))
        assertNull(ring.slice(1_000_000, 1_100_000))
        assertNull(ring.slice(9_000_000, 10_010_000))
        assertArrayEquals(ShortArray(8) { 11 }, ring.slice(10_000_000, 10_001_000))
        ring.append(3_000_000, raw(ShortArray(160) { 12 }))
        assertNull(ring.slice(10_000_000, 10_001_000))
        assertNull(ring.slice(-1, 20))
    }

    private fun pcmFormat() = Format.Builder()
        .setSampleMimeType(MimeTypes.AUDIO_RAW)
        .setSampleRate(8000)
        .setChannelCount(2)
        .setPcmEncoding(C.ENCODING_PCM_16BIT)
        .build()

    private fun stereo(frames: Int): ByteBuffer =
        ByteBuffer.allocate(frames * 4 + 4).order(ByteOrder.LITTLE_ENDIAN).apply {
            putInt(0)
            repeat(frames) { putShort(100); putShort(300) }
            flip()
            position(4)
        }

    @Test
    fun onlyEnabledRawPcmMediaOffsetAndReadOnlyRetries() {
        val capture = OriginalAudioClipCapture(File("."), allocationExecutor = Executor { it.run() })
        val tap = capture.newTap()
        capture.resetSource(1)
        tap.configure(pcmFormat())
        tap.setOffset(1_000_000_000L)
        val disabledBuffer = stereo(80)
        tap.offer(disabledBuffer, 1_001_000_000L)
        assertNull(capture.snapshot(1_000_000, 1_010_000))
        capture.setEnabled(true)
        disabledBuffer.position(8)
        tap.offer(disabledBuffer, 1_001_000_000L)
        assertNull(capture.snapshot(1_000_000, 1_010_000))
        val buffer = stereo(80)
        tap.offer(buffer, 1_001_010_000L)
        assertEquals(4, buffer.position())
        assertEquals(ByteOrder.LITTLE_ENDIAN, buffer.order())
        buffer.position(12)
        tap.offer(buffer, 1_001_010_000L)
        tap.offer(stereo(80), 1_001_020_000L)
        val samples = capture.snapshot(1_010_000, 1_030_000)!!.samples
        assertArrayEquals(ShortArray(160) { 200 }, samples)
        assertNull(capture.snapshot(1_009_000, 1_030_000))
        assertNull(capture.snapshot(1_010_000, 1_031_000))
        tap.clear()
        assertNull(capture.snapshot(1_010_000, 1_030_000))
        tap.offer(stereo(80), 1_002_000_000L)
        assertNotNull(capture.snapshot(2_000_000, 2_010_000))
        tap.configure(Format.Builder().setSampleMimeType(MimeTypes.AUDIO_AC3).build())
        tap.offer(stereo(80), 1_002_010_000L)
        assertNull(capture.snapshot(2_000_000, 2_010_000))
        assertNull(capture.snapshot(2_010_000, 2_020_000))
        tap.configure(Format.Builder().setSampleMimeType(MimeTypes.AUDIO_DTS).build())
        tap.offer(stereo(80), 1_002_020_000L)
        assertNull(capture.snapshot(2_020_000, 2_030_000))
    }

    @Test
    fun sourceAndTapReplacementDoNotLeakPreviousPcm() {
        val capture = OriginalAudioClipCapture(File("."), allocationExecutor = Executor { it.run() })
        capture.resetSource(1)
        val old = capture.newTap()
        old.configure(pcmFormat())
        old.setOffset(0)
        capture.setEnabled(true)
        old.offer(stereo(80), 0)
        assertNotNull(capture.snapshot(0, 10_000))
        capture.resetSource(2)
        old.offer(stereo(80), 10_000)
        assertNull(capture.snapshot(10_000, 20_000))
        val next = capture.newTap()
        next.configure(pcmFormat())
        next.setOffset(0)
        capture.setEnabled(true)
        next.offer(stereo(80), 0)
        old.clear()
        assertNotNull(capture.snapshot(0, 10_000))
        capture.setEnabled(false)
        assertNull(capture.snapshot(0, 10_000))
    }

    private fun waitingFixture(): Pair<OriginalAudioClipCapture, OriginalAudioPcmTap> {
        val owner = OriginalAudioClipCapture(File("."), allocationExecutor = Executor { it.run() })
        owner.resetSource(1)
        val tap = owner.newTap()
        tap.configure(pcmFormat())
        tap.setOffset(0)
        owner.setEnabled(true)
        tap.offer(stereo(80), 0)
        return owner to tap
    }

    @Test
    fun waitsForFutureTailAndReturnsWholeInterval() {
        val (owner, tap) = waitingFixture()
        val pending = owner.begin(0, 20_000)!!
        var waits = 0
        val result = owner.awaitSnapshot(pending, 60_000_000_000, { 0L }) {
            waits++
            tap.offer(stereo(80), 10_000)
        }
        assertEquals(1, waits)
        assertArrayEquals(ShortArray(160) { 200 }, result!!.samples)
    }

    @Test
    fun timesOutAtSixtySeconds() {
        val (owner, _) = waitingFixture()
        var now = 0L
        val result = owner.awaitSnapshot(owner.begin(0, 20_000)!!, 60_000_000_000, { now }) {
            now += 20_000_000
        }
        assertNull(result)
        assertEquals(60_000_000_000L, now)
    }

    @Test
    fun pendingCancelsOnSeekDiscontinuitySourceCloseDisableOrOverwrite() {
        val actions: List<(OriginalAudioClipCapture, OriginalAudioPcmTap) -> Unit> = listOf(
            { _, tap -> tap.clear() },
            { _, tap -> tap.offer(stereo(80), 30_000) },
            { owner, _ -> owner.resetSource(2) },
            { owner, _ -> owner.releaseTap() },
            { owner, _ -> owner.setEnabled(false) },
            { _, tap -> tap.offer(stereo(8000 * 31), 10_000) },
        )
        for (action in actions) {
            val (owner, tap) = waitingFixture()
            var waits = 0
            assertNull(owner.awaitSnapshot(owner.begin(0, 20_000)!!, 60_000_000_000, { 0L }) {
                assertEquals(0, waits++)
                action(owner, tap)
            })
        }
    }

    private class QueuedExecutor : Executor {
        private val queue = LinkedBlockingQueue<Runnable>()
        override fun execute(command: Runnable) { queue.add(command) }
        fun next(): Runnable = checkNotNull(queue.poll(5, TimeUnit.SECONDS)) { "worker did not queue" }
        fun empty() = queue.isEmpty()
    }

    private fun concurrentFixture(
        encoder: Executor, clock: AtomicLong = AtomicLong(),
    ): Pair<OriginalAudioClipCapture, OriginalAudioPcmTap> {
        val owner = OriginalAudioClipCapture(
            File("."), allocationExecutor = Executor { it.run() },
            encodingExecutor = encoder, nowNs = clock::get,
            encodeClip = { pcm, current ->
                if (current()) java.nio.ByteBuffer.allocate(4).putInt(pcm.size).array() else null
            },
        )
        owner.resetSource(1)
        val tap = owner.newTap()
        tap.configure(pcmFormat())
        tap.setOffset(0)
        owner.setEnabled(true)
        tap.offer(stereo(80), 0)
        return owner to tap
    }

    private fun OriginalAudioClipCapture.request(start: Long, end: Long): CompletableFuture<ByteArray?> =
        CompletableFuture<ByteArray?>().also { future -> capture(start, end) { future.complete(it) } }
    private fun CompletableFuture<ByteArray?>.result() = get(5, TimeUnit.SECONDS)
    private fun ByteArray.frames() = ByteBuffer.wrap(this).int

    @Test
    fun overlappingRequestsWaitIndependentlyAndQueueAfterSnapshot() {
        val encoder = QueuedExecutor()
        val clock = AtomicLong()
        val (owner, tap) = concurrentFixture(encoder, clock)
        val first = owner.request(0, 20_000)
        val second = owner.request(5_000, 30_000)
        assertFalse(first.isDone)
        assertFalse(second.isDone)
        tap.offer(stereo(80), 10_000)
        val firstEncode = encoder.next()
        tap.offer(stereo(80), 20_000)
        val secondEncode = encoder.next()
        // Encoding may be queued for more than the waiting limit after both
        // snapshots are valid; neither request expires in the encoder queue.
        clock.set(70_000_000_000)
        firstEncode.run()
        secondEncode.run()
        assertEquals(960, first.result()!!.frames())
        assertEquals(1200, second.result()!!.frames())
        owner.setEnabled(false)
    }

    @Test
    fun nonOverlappingRequestsDoNotBlockOnEarlierEncoder() {
        val encoder = QueuedExecutor()
        val (owner, tap) = concurrentFixture(encoder)
        val first = owner.request(0, 10_000)
        val firstEncode = encoder.next()
        tap.offer(stereo(80), 10_000)
        val second = owner.request(10_000, 30_000)
        tap.offer(stereo(80), 20_000)
        val secondEncode = encoder.next()
        firstEncode.run()
        secondEncode.run()
        assertEquals(480, first.result()!!.frames())
        assertEquals(960, second.result()!!.frames())
        owner.setEnabled(false)
    }

    @Test
    fun earlierTimeoutDoesNotAffectLaterRequest() {
        val encoder = QueuedExecutor()
        val clock = AtomicLong()
        val (owner, tap) = concurrentFixture(encoder, clock)
        val expired = owner.request(0, 30_000)
        clock.set(50_000_000_000)
        val later = owner.request(0, 20_000)
        clock.set(60_000_000_000)
        assertNull(expired.result())
        assertFalse(later.isDone)
        tap.offer(stereo(80), 10_000)
        encoder.next().run()
        assertEquals(960, later.result()!!.frames())
        owner.setEnabled(false)
    }

    @Test
    fun eightRequestLimitAndQueuedCancellationReleaseSlots() {
        val encoder = QueuedExecutor()
        val (owner, _) = concurrentFixture(encoder)
        val accepted = List(8) { owner.request(0, 10_000) }
        val queued = List(8) { encoder.next() }
        assertNull(owner.request(0, 10_000).result())
        owner.invalidateTimeline()
        accepted.forEach { assertNull(it.result()) }
        queued.forEach { it.run() } // canceled jobs cannot encode
        owner.setEnabled(false)
    }

    @Test
    fun enablePreallocatesBeforeConfigureAndFormatGrowthIsDeferred() {
        val allocator = QueuedExecutor()
        val owner = OriginalAudioClipCapture(File("."), allocationExecutor = allocator)
        owner.resetSource(1)
        val tap = owner.newTap()
        val enabled = CompletableFuture<Boolean>()
        owner.setEnabled(true) { enabled.complete(it) }
        assertFalse(enabled.isDone)
        allocator.next().run() // no format yet: reserve 8ch/48k/32-bit
        assertTrue(enabled.resultBoolean())
        tap.configure(pcmFormat())
        tap.setOffset(0)
        assertTrue(allocator.empty()) // no allocation scheduled on normal configure
        tap.offer(stereo(80), 0)
        assertNotNull(owner.snapshot(0, 10_000))
        val high = Format.Builder().setSampleMimeType(MimeTypes.AUDIO_RAW)
            .setSampleRate(96_000).setChannelCount(8).setPcmEncoding(C.ENCODING_PCM_FLOAT).build()
        tap.configure(high)
        val grow = allocator.next() // backing capacity < 20 seconds at this byte rate
        assertNull(owner.snapshot(0, 10_000))
        grow.run()
        assertEquals(61_440_000, OriginalAudioClipCapture.requiredBytes(
            OriginalPcmFormat(96_000, 8, OriginalPcmEncoding.FLOAT)))
        assertEquals(122_880_000, OriginalAudioClipCapture.requiredBytes(
            OriginalPcmFormat(192_000, 8, OriginalPcmEncoding.FLOAT)))
        tap.offer(ByteBuffer.allocate(96_000 * 8 * 4 / 100), 0)
        assertNotNull(owner.snapshot(0, 10_000))
        owner.setEnabled(false)
        assertNull(owner.snapshot(0, 10_000))
        val again = CompletableFuture<Boolean>()
        owner.setEnabled(true) { again.complete(it) }
        assertFalse(again.isDone) // previous block was released
        owner.setEnabled(false)
        allocator.next().run()
        assertFalse(again.resultBoolean()) // never publish after disable
    }

    private fun CompletableFuture<Boolean>.resultBoolean() = get(5, TimeUnit.SECONDS)

    @Test
    fun surroundDownmixPreservesQuietDialogueAndDropsLfe() {
        val format = OriginalPcmFormat(48000, 6, OriginalPcmEncoding.S16)
        fun mix(vararg values: Int) = format.mono(raw(ShortArray(values.size) { values[it].toShort() }))[0].toInt()
        assertEquals(0, mix(0, 0, 0, 32767, 0, 0))
        assertEquals(16000, mix(0, 0, 16000, 0, 0, 0))
        assertEquals(7070, mix(10000, 0, 0, 0, 0, 0))
        assertEquals(5000, mix(0, 0, 0, 0, 10000, 0))
        assertEquals(2414, mix(1000, 1000, 1000, 32767, 0, 0))
    }

    @Test
    fun surroundDownmixLimitsWholeClipOnlyWhenPeakExceedsMinusOneDb() {
        val format = OriginalPcmFormat(48000, 6, OriginalPcmEncoding.S16)
        val samples = format.mono(raw(shortArrayOf(
            0, 0, 10000, 0, 0, 0,
            0, 0, -10000, 0, 0, 0,
            30000, 30000, 30000, 30000, 30000, 30000,
        )))
        val peak = 32767.0 * Math.pow(10.0, -1.0 / 20.0)
        val gain = peak / (30000 * 3.414)
        assertEquals(Math.round(10000 * gain).toInt(), samples[0].toInt())
        assertEquals(-samples[0].toInt(), samples[1].toInt())
        assertEquals(Math.round(peak).toInt(), samples[2].toInt())
        val quiet = format.mono(raw(shortArrayOf(0, 0, 28000, 0, 0, 0)))
        assertEquals(28000, quiet[0].toInt())
        val negativePeak = format.mono(raw(shortArrayOf(0, 0, -32768, 0, 0, 0)))
        assertEquals(-Math.round(peak).toInt(), negativePeak[0].toInt())
    }

    @Test
    fun stereoContinuesToUseAverageWithoutPeakScaling() {
        val format = OriginalPcmFormat(48000, 2, OriginalPcmEncoding.S16)
        assertArrayEquals(shortArrayOf(200, 32767, -32768),
            format.mono(raw(shortArrayOf(100, 300, 32767, 32767, -32768, -32768))))
    }

    @Test
    fun resamplingPreservesDurationAndMono() {
        val pcm = ShortArray(44100) { 1000 }
        val resampled = resampleClip(pcm, 44100)
        assertEquals(48000, resampled.size)
        assertTrue(resampled.all { it == 1000.toShort() })
    }
}
