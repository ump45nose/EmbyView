package org.moonfin.nativevideo

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.roundToInt
import kotlin.math.roundToLong
import kotlin.math.pow
import kotlin.math.abs

/**
 * Single audio-thread writer, worker-thread readers. Only frame indexes are
 * locked. Reserve the overwritten range BEFORE copying; readers validate
 * again after copying that neither a discontinuity nor overwrite occurred.
 */
internal class OriginalPcmStorage(bytes: Int) {
    val data = ByteArray(bytes)
    // A retired tap may still be finishing a single bulk copy while a new
    // format/tap binds this storage. Never let the two writes overlap.
    val writing = AtomicBoolean(false)
}

internal class OriginalAudioPcmRing(
    val format: OriginalPcmFormat,
    seconds: Int = 30,
    private val storage: OriginalPcmStorage = OriginalPcmStorage(format.sampleRate * seconds * format.frameBytes),
) {
    val sampleRate = format.sampleRate
    private val frameBytes = format.frameBytes
    private val data = storage.data
    private val capacity = minOf(sampleRate * seconds, data.size / frameBytes)
    private val lock = Any()
    private var first = 0L
    private var next = 0L
    private var hasData = false
    private var generation = 0L
    private var retired = false
    private val jitter = (sampleRate / 500).coerceAtLeast(1)

    private fun frame(us: Long) = (us.toDouble() * sampleRate / 1_000_000.0).roundToLong()
    private fun index(frame: Long) = ((frame % capacity + capacity) % capacity).toInt()

    fun clear() = synchronized(lock) { generation++; hasData = false }
    fun retire() = synchronized(lock) { retired = true; generation++; hasData = false }
    fun version(): Long = synchronized(lock) { generation }

    // No buffer view, array allocation, downmix or resampling on the writer.
    fun append(startUs: Long, buffer: ByteBuffer) {
        if (!storage.writing.compareAndSet(false, true)) return
        try {
            appendExclusive(startUs, buffer)
        } finally {
            storage.writing.set(false)
        }
    }

    private fun appendExclusive(startUs: Long, buffer: ByteBuffer) {
        val frames = buffer.remaining() / frameBytes
        if (frames == 0) return
        val original = buffer.position()
        val skip = (frames - capacity).coerceAtLeast(0)
        val start: Long
        val end: Long
        val version: Long
        synchronized(lock) {
            if (retired) return
            val pts = frame(startUs)
            if (!hasData || kotlin.math.abs(pts - next) > jitter) {
                generation++
                first = pts
                next = pts
                hasData = true
            }
            start = next + skip
            end = next + frames
            // Exclude even the not-yet-written area from old snapshots.
            first = maxOf(first, end - capacity)
            version = generation
        }
        try {
            // Bulk copy works on older Android versions as well. Restore the
            // position; the original mark (<= original position) stays valid.
            buffer.position(original + skip * frameBytes)
            val offset = index(start)
            val count = minOf(capacity - offset, (end - start).toInt())
            buffer.get(data, offset * frameBytes, count * frameBytes)
            val remaining = (end - start).toInt() - count
            if (remaining > 0) buffer.get(data, 0, remaining * frameBytes)
        } finally {
            buffer.position(original)
        }
        synchronized(lock) {
            if (generation == version) next = end
        }
    }

    enum class Coverage { READY, WAIT, INVALID }

    fun coverage(startUs: Long, endUs: Long, version: Long): Coverage = synchronized(lock) {
        val start = frame(startUs)
        val end = frame(endUs)
        when {
            retired || version != generation || !hasData || startUs < 0 || end <= start ||
                end - start > capacity || start < first || start >= next -> Coverage.INVALID
            end > next -> Coverage.WAIT
            else -> Coverage.READY
        }
    }

    fun slice(startUs: Long, endUs: Long, version: Long = version()): ShortArray? {
        if (coverage(startUs, endUs, version) != Coverage.READY) return null
        val start = frame(startUs)
        val count = (frame(endUs) - start).toInt()
        val result = ByteArray(count * frameBytes)
        val offset = index(start)
        val firstCount = minOf(capacity - offset, count)
        data.copyInto(result, 0, offset * frameBytes, (offset + firstCount) * frameBytes)
        if (firstCount < count) {
            data.copyInto(result, firstCount * frameBytes, 0, (count - firstCount) * frameBytes)
        }
        if (coverage(startUs, endUs, version) != Coverage.READY) return null
        return format.mono(ByteBuffer.wrap(result))
    }
}

/** The tap sees the decoder's PCM format (before effects and delay).
 * Encoded passthrough has no PCM format. The worker decodes a private snapshot, not the renderer buffer.
 */
internal enum class OriginalPcmEncoding(val bytes: Int) {
    U8(1), S16(2), S16_BE(2), S24(3), S32(4), FLOAT(4)
}

internal data class OriginalPcmFormat(
    val sampleRate: Int,
    val channels: Int,
    val encoding: OriginalPcmEncoding,
) {
    init {
        require(sampleRate in 8_000..384_000 && channels in 1..32)
    }

    val frameBytes = channels * encoding.bytes

    fun mono(buffer: ByteBuffer): ShortArray {
        val read = buffer.asReadOnlyBuffer().order(
            if (encoding == OriginalPcmEncoding.S16_BE) ByteOrder.BIG_ENDIAN else ByteOrder.LITTLE_ENDIAN
        )
        val frames = read.remaining() / (channels * encoding.bytes)
        // Android's canonical 5.1 PCM channel order: FL FR FC LFE BL BR.
        val weights = if (channels == 6) doubleArrayOf(.707, .707, 1.0, 0.0, .5, .5)
            else DoubleArray(channels) { 1.0 }
        fun readWeightedFrame(): Double {
            var total = 0.0
            repeat(channels) { channel ->
                val sample = when (encoding) {
                    OriginalPcmEncoding.U8 -> ((read.get().toInt() and 255) - 128) shl 8
                    OriginalPcmEncoding.S16, OriginalPcmEncoding.S16_BE -> read.short.toInt()
                    OriginalPcmEncoding.S24 -> {
                        read.get() // least significant byte
                        val mid = read.get().toInt() and 255
                        (read.get().toInt() shl 8) or mid
                    }
                    OriginalPcmEncoding.S32 -> read.int shr 16
                    OriginalPcmEncoding.FLOAT -> {
                        val value = read.float
                        if (value.isFinite()) (value.coerceIn(-1f, 1f) * 32767f).roundToInt() else 0
                    }
                }
                total += sample * weights[channel]
            }
            return total
        }
        if (channels != 6) {
            return ShortArray(frames) {
                (readWeightedFrame() / channels).roundToInt().coerceIn(-32768, 32767).toShort()
            }
        }

        // Preserve center-channel gain for quiet dialogue. Work in floating
        // point until the whole clip's peak is known; never clip individual
        // samples or boost a quiet clip. This runs on the snapshot worker.
        var peak = 0.0
        val mixed = DoubleArray(frames) {
            readWeightedFrame().also { peak = maxOf(peak, abs(it)) }
        }
        val ceiling = 32767.0 * 10.0.pow(-1.0 / 20.0)
        val gain = if (peak > ceiling) ceiling / peak else 1.0
        return ShortArray(frames) { (mixed[it] * gain).roundToInt().toShort() }
    }
}

/** Resample a self-contained clip to the Mac's 48 kHz mono format. */
internal fun resampleClip(pcm: ShortArray, inputRate: Int, outputRate: Int = 48_000): ShortArray {
    if (inputRate == outputRate || pcm.isEmpty()) return pcm
    val count = (pcm.size.toDouble() * outputRate / inputRate).roundToInt().coerceAtLeast(1)
    return ShortArray(count) { i ->
        val position = i.toDouble() * inputRate / outputRate
        val lower = position.toInt().coerceAtMost(pcm.lastIndex)
        val upper = (lower + 1).coerceAtMost(pcm.lastIndex)
        val fraction = position - lower
        (pcm[lower] * (1 - fraction) + pcm[upper] * fraction).roundToInt().toShort()
    }
}
