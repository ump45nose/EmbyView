package org.moonfin.nativevideo

import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl

/** Reserve heap for extractor metadata and limit buffer pressure in 32-bit processes. */
@UnstableApi
internal class LoadControlPolicy(
    maxHeapBytes: Long,
    isLowRamDevice: Boolean,
    is64BitProcess: Boolean,
) {
    private val maxBufferBytes = when {
        isLowRamDevice -> 32L * 1024 * 1024
        !is64BitProcess -> 64L * 1024 * 1024
        else -> 192L * 1024 * 1024
    }

    val targetBufferBytes: Int = (maxHeapBytes / if (isLowRamDevice) 5 else 4)
        .coerceIn(DefaultLoadControl.DEFAULT_MIN_BUFFER_SIZE.toLong(), maxBufferBytes)
        .toInt()

    val streamingMaxBufferMs: Int? = when {
        isLowRamDevice -> null
        !is64BitProcess -> 60_000
        else -> 120_000
    }
}
