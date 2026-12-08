package org.moonfin.nativevideo

import androidx.media3.exoplayer.DefaultLoadControl
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LoadControlPolicyTest {
    private val mib = 1024L * 1024

    @Test
    fun `low RAM uses one fifth of heap subject to a 32 MiB cap and default durations`() {
        val small = LoadControlPolicy(128 * mib, true, false)
        assertEquals((128 * mib / 5).toInt(), small.targetBufferBytes)
        assertNull(small.streamingMaxBufferMs)
        val large = LoadControlPolicy(512 * mib, true, true)
        assertEquals((32 * mib).toInt(), large.targetBufferBytes)
        assertNull(large.streamingMaxBufferMs)
    }

    @Test
    fun `32 bit 192 MiB heap targets 48 MiB`() {
        val policy = LoadControlPolicy(192 * mib, false, false)
        assertEquals((48 * mib).toInt(), policy.targetBufferBytes)
        assertEquals(60_000, policy.streamingMaxBufferMs)
    }

    @Test
    fun `32 bit large heap remains capped at 64 MiB`() {
        val policy = LoadControlPolicy(512 * mib, false, false)
        assertEquals((64 * mib).toInt(), policy.targetBufferBytes)
        assertEquals(60_000, policy.streamingMaxBufferMs)
    }

    @Test
    fun `64 bit large heap targets one quarter up to 192 MiB`() {
        val policy = LoadControlPolicy(512 * mib, false, true)
        assertEquals((128 * mib).toInt(), policy.targetBufferBytes)
        assertEquals(120_000, policy.streamingMaxBufferMs)
        assertEquals((192 * mib).toInt(),
            LoadControlPolicy(1024 * mib, false, true).targetBufferBytes)
    }

    @Test
    fun `tiny heap respects Media3 minimum in all modes`() {
        for (lowRam in listOf(false, true)) {
            for (is64Bit in listOf(false, true)) {
                assertEquals(DefaultLoadControl.DEFAULT_MIN_BUFFER_SIZE,
                    LoadControlPolicy(1, lowRam, is64Bit).targetBufferBytes)
            }
        }
    }
}
