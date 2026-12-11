package org.moonfin.nativevideo

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaExtractor
import android.media.MediaMuxer
import android.os.SystemClock
import java.io.File
import java.nio.ByteOrder

/** Exactly the Mac capture container/encoder settings: AAC-LC, 48 kHz,
 * mono, 96 kbit/s, MP4 audio container. Called off the playback/UI threads.
 */
internal object OriginalAudioAacEncoder {
    private const val RATE = 48_000
    private const val STALL_TIMEOUT_MS = 10_000L

    fun encode(
        cacheDir: File,
        pcm: ShortArray,
        stillCurrent: () -> Boolean = { true },
    ): ByteArray? {
        if (pcm.isEmpty() || pcm.size > RATE * 30) return null
        val file = File.createTempFile("ev-original-", ".m4a", cacheDir)
        var codec: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var started = false
        try {
            val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, RATE, 1).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, 96_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16_384)
            }
            val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC).also { codec = it }
            enc.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            enc.start()
            val out = MediaMuxer(file.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4).also { muxer = it }
            val info = MediaCodec.BufferInfo()
            var track = -1
            var cursor = 0
            var inputEnded = false
            var outputEnded = false
            // The software AAC encoder may be markedly slower than real time
            // on a busy emulator. Bound both total time and lack of progress,
            // and do not wait on every input/output buffer alternately.
            val durationMs = pcm.size * 1000L / RATE
            val deadline = SystemClock.elapsedRealtime() + maxOf(30_000L, durationMs * 5 + 10_000L)
            var lastProgress = SystemClock.elapsedRealtime()
            while (!outputEnded && stillCurrent() &&
                SystemClock.elapsedRealtime() < deadline &&
                SystemClock.elapsedRealtime() - lastProgress < STALL_TIMEOUT_MS
            ) {
                var advanced = false
                while (!inputEnded) {
                    val index = enc.dequeueInputBuffer(0)
                    if (index < 0) break
                    val input = checkNotNull(enc.getInputBuffer(index))
                    input.clear()
                    input.order(ByteOrder.LITTLE_ENDIAN)
                    val count = minOf(input.remaining() / 2, pcm.size - cursor)
                    val pts = cursor * 1_000_000L / RATE
                    if (count > 0) {
                        input.asShortBuffer().put(pcm, cursor, count)
                        enc.queueInputBuffer(index, 0, count * 2, pts, 0)
                        cursor += count
                    } else {
                        check(cursor == pcm.size)
                        enc.queueInputBuffer(index, 0, 0, pts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputEnded = true
                    }
                    advanced = true
                }
                while (!outputEnded) {
                    when (val index = enc.dequeueOutputBuffer(info, 0)) {
                        MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            check(!started)
                            track = out.addTrack(enc.outputFormat)
                            out.start()
                            started = true
                            advanced = true
                        }
                        MediaCodec.INFO_OUTPUT_BUFFERS_CHANGED -> advanced = true
                        MediaCodec.INFO_TRY_AGAIN_LATER -> break
                        else -> {
                            if (index < 0) break
                            val buffer = checkNotNull(enc.getOutputBuffer(index))
                            try {
                                if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                                    check(started)
                                    buffer.position(info.offset)
                                    buffer.limit(info.offset + info.size)
                                    out.writeSampleData(track, buffer, info)
                                }
                                outputEnded = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                                advanced = true
                            } finally {
                                enc.releaseOutputBuffer(index, false)
                            }
                        }
                    }
                }
                if (advanced) lastProgress = SystemClock.elapsedRealtime()
                else Thread.sleep(2)
            }
            if (!outputEnded || !started) return null
            out.stop()
            started = false
            out.release()
            muxer = null
            // Reject incomplete/corrupt output before handing it to storage;
            // the encoder can add a few AAC frames of delay/padding.
            if (!readable(file, pcm.size * 1_000_000L / RATE)) return null
            return file.readBytes().takeIf { it.isNotEmpty() }
        } finally {
            if (started) runCatching { muxer?.stop() }
            runCatching { muxer?.release() }
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            file.delete()
        }
    }

    private fun readable(file: File, expectedDurationUs: Long): Boolean {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(file.absolutePath)
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                if (format.getString(MediaFormat.KEY_MIME) != MediaFormat.MIMETYPE_AUDIO_AAC) continue
                if (format.getInteger(MediaFormat.KEY_SAMPLE_RATE) != RATE ||
                    format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) != 1 ||
                    !format.containsKey(MediaFormat.KEY_DURATION) ||
                    kotlin.math.abs(format.getLong(MediaFormat.KEY_DURATION) - expectedDurationUs) > 100_000L
                ) return false
                extractor.selectTrack(i)
                return extractor.readSampleData(java.nio.ByteBuffer.allocate(16_384), 0) > 0
            }
            return false
        } finally {
            extractor.release()
        }
    }

}
