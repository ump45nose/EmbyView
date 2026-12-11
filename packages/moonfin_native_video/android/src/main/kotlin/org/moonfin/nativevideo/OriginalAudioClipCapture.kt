package org.moonfin.nativevideo

import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.Executor

/** Read-only decoder tap. The sink's existing forwarding semantics are unchanged. */
@UnstableApi
interface OriginalAudioPcmTap {
    fun configure(input: Format)
    fun setOffset(offsetUs: Long)
    fun clear()
    fun reset()
    fun offer(buffer: ByteBuffer, presentationTimeUs: Long)
}

/** One owner per Media3 view. Allocation and sample reads are strictly opt-in.
 * The decoder thread only copies PCM; encoding and disk I/O run separately.
 */
@UnstableApi
internal class OriginalAudioClipCapture(
    private val cacheDir: File,
    private val allocationExecutor: Executor = allocator,
    private val waitingExecutor: Executor = waiters,
    private val encodingExecutor: Executor = encoder,
    private val nowNs: () -> Long = System::nanoTime,
    private val encodeClip: (ShortArray, () -> Boolean) -> ByteArray? = { pcm, current ->
        OriginalAudioAacEncoder.encode(cacheDir, pcm, current)
    },
) {
    private val lock = Any()
    @Volatile private var enabled = false
    private var epoch = 0L
    private var allocationRevision = 0L
    private var sourceToken: Int? = null
    private var activeTap: Tap? = null
    private var storage: OriginalPcmStorage? = null
    private var ring: OriginalAudioPcmRing? = null
    private val jobs = mutableSetOf<Job>()
    private val mainHandler by lazy { Handler(Looper.getMainLooper()) }

    companion object {
        private const val MAX_REQUESTS = 8
        private const val WAIT_NS = 60_000_000_000L
        // 8 channels, 48 kHz, 30 s, including the widest supported PCM (32-bit).
        internal const val BASE_BYTES = 8 * 48_000 * 30 * 4
        // Bound exceptional formats by the supported maximum 8-channel,
        // 384 kHz, 32-bit, 20-second reserve. Allocation failure is optional
        // capture failure, never a playback failure.
        private const val MAX_BYTES = 8 * 384_000 * 20 * 4
        private val allocator by lazy { Executors.newSingleThreadExecutor() }
        private val waiters by lazy { Executors.newCachedThreadPool() }
        private val encoder by lazy { Executors.newSingleThreadExecutor() }

        // Use the existing reserve for higher-rate PCM when it can cover at
        // least 20 s. Grow off-thread as necessary, subject to a memory bound.
        internal fun requiredBytes(format: OriginalPcmFormat?): Int? {
            val minimum = (format?.sampleRate?.toLong() ?: 0) * (format?.frameBytes ?: 0) * 20
            return maxOf(BASE_BYTES.toLong(), minimum).takeIf { it <= MAX_BYTES }?.toInt()
        }
    }

    fun resetSource(token: Int?) {
        synchronized(lock) {
            if (token == null || token != sourceToken) {
                enabled = false
                releaseStorage()
            } else {
                invalidate()
                bindRing()
            }
            sourceToken = token
        }
    }

    fun invalidateTimeline() = synchronized(lock) { ring?.clear() }

    fun releaseTap() = synchronized(lock) {
        activeTap = null
        releaseStorage()
    }

    private fun invalidate() {
        epoch++
        ring?.retire()
        ring = null
    }

    private fun releaseStorage() {
        invalidate()
        allocationRevision++
        storage = null
    }

    fun setEnabled(value: Boolean, completed: (Boolean) -> Unit = {}) {
        val revision = synchronized(lock) {
            if (enabled != value) {
                enabled = value
                releaseStorage()
            }
            allocationRevision
        }
        if (!value) completed(true)
        else allocate(revision, completed)
    }

    // Only metadata is bound under the owner lock. The large backing array is
    // constructed exclusively on the allocator, even if configure was first.
    private fun bindRing() {
        if (!enabled || ring != null) return
        val pcm = activeTap?.format ?: return
        val block = storage ?: return
        val needed = requiredBytes(pcm) ?: return
        if (block.data.size < needed) return
        ring = OriginalAudioPcmRing(pcm, storage = block)
    }

    private fun allocate(revision: Long, completed: (Boolean) -> Unit = {}) {
        allocationExecutor.execute {
            val success = try { allocateOnWorker(revision) } catch (_: OutOfMemoryError) { false }
            completed(success)
        }
    }

    private fun allocateOnWorker(revision: Long): Boolean {
        while (true) {
            val size = synchronized(lock) {
                if (!enabled || allocationRevision != revision) return false
                val needed = requiredBytes(activeTap?.format) ?: BASE_BYTES
                if ((storage?.data?.size ?: 0) >= needed) {
                    bindRing()
                    return true
                }
                // The current format cannot use the old reserve; release it
                // before growing, rather than retaining two large arrays.
                invalidate()
                storage = null
                needed
            }
            val block = OriginalPcmStorage(size)
            synchronized(lock) {
                if (!enabled || allocationRevision != revision) return false
                // Rebinding invalidates snapshots before storage can be reused.
                invalidate()
                storage = block
                bindRing()
            }
            // Format may have changed while allocation ran.
        }
    }

    fun newTap(): OriginalAudioPcmTap {
        val tap: Tap
        val revision = synchronized(lock) {
            invalidate()
            tap = Tap().also { activeTap = it }
            allocationRevision.takeIf { enabled && storage == null }
        }
        if (revision != null) allocate(revision)
        return tap
    }

    private inner class Tap : OriginalAudioPcmTap {
        var format: OriginalPcmFormat? = null
            private set
        private var streamOffsetUs: Long? = null
        private var lastBuffer: ByteBuffer? = null
        private var lastBufferPts = Long.MIN_VALUE

        override fun configure(input: Format) {
            val configured = if (input.sampleMimeType == MimeTypes.AUDIO_RAW) {
                val encoding = when (input.pcmEncoding) {
                    C.ENCODING_PCM_8BIT -> OriginalPcmEncoding.U8
                    C.ENCODING_PCM_16BIT -> OriginalPcmEncoding.S16
                    C.ENCODING_PCM_16BIT_BIG_ENDIAN -> OriginalPcmEncoding.S16_BE
                    C.ENCODING_PCM_24BIT -> OriginalPcmEncoding.S24
                    C.ENCODING_PCM_32BIT -> OriginalPcmEncoding.S32
                    C.ENCODING_PCM_FLOAT -> OriginalPcmEncoding.FLOAT
                    else -> null
                }
                encoding?.let {
                    runCatching { OriginalPcmFormat(input.sampleRate, input.channelCount, it) }.getOrNull()
                }
            } else null // compressed passthrough/offload is never PCM
            lastBuffer = null
            val revision = synchronized(lock) {
                format = configured
                if (activeTap !== this) return
                invalidate()
                bindRing()
                allocationRevision.takeIf {
                    enabled && configured != null && ring == null && requiredBytes(configured) != null
                }
            }
            if (revision != null) allocate(revision)
        }

        override fun setOffset(offsetUs: Long) {
            if (streamOffsetUs != offsetUs) {
                streamOffsetUs = offsetUs.takeUnless { it == C.TIME_UNSET }
                clear()
            }
        }

        override fun clear() {
            lastBuffer = null
            synchronized(lock) {
                if (activeTap === this) {
                    // Pending requests always have a ring; its version is
                    // enough to cancel them, including a copy in flight.
                    ring?.clear()
                }
            }
        }

        override fun reset() {
            lastBuffer = null
            synchronized(lock) {
                format = null
                if (activeTap === this) invalidate()
            }
        }

        override fun offer(buffer: ByteBuffer, presentationTimeUs: Long) {
            // Track only identity while off, never copy samples. If capture is
            // enabled midway through a partially consumed output, skip that
            // output instead of assigning its remaining bytes the old PTS.
            if (lastBuffer === buffer && lastBufferPts == presentationTimeUs) return
            lastBuffer = buffer
            lastBufferPts = presentationTimeUs
            if (!enabled) return
            val offset = streamOffsetUs ?: return
            if (presentationTimeUs == C.TIME_UNSET || !buffer.hasRemaining()) return
            val target = synchronized(lock) {
                if (!enabled || activeTap !== this) null else ring
            } ?: return
            try {
                target.append(presentationTimeUs - offset, buffer)
            } catch (_: Exception) {
                // Capture is optional and cannot affect real playback.
                synchronized(lock) { if (ring === target) invalidate() }
            }
        }
    }

    internal data class Pending(
        val epoch: Long,
        val ring: OriginalAudioPcmRing,
        val version: Long,
        val startUs: Long,
        val endUs: Long,
    )

    internal fun begin(startUs: Long, endUs: Long): Pending? = synchronized(lock) {
        if (!enabled || startUs < 0 || endUs <= startUs || endUs - startUs > 30_000_000L) return null
        val buffer = ring ?: return null
        val version = buffer.version()
        if (buffer.coverage(startUs, endUs, version) == OriginalAudioPcmRing.Coverage.INVALID) return null
        Pending(epoch, buffer, version, startUs, endUs)
    }

    private fun current(request: Pending): Boolean = synchronized(lock) {
        enabled && epoch == request.epoch && ring === request.ring &&
            request.ring.version() == request.version
    }

    internal data class Request(val epoch: Long, val rate: Int, val samples: ShortArray)

    internal fun snapshot(startUs: Long, endUs: Long): Request? =
        begin(startUs, endUs)?.let { request ->
            request.ring.slice(startUs, endUs, request.version)?.takeIf { current(request) }?.let {
                Request(request.epoch, request.ring.sampleRate, it)
            }
        }

    // Called exclusively on a worker. Sleeping here never blocks PCM delivery
    // or the platform/Dart thread. The clock and wait are injectable for tests.
    internal fun awaitSnapshot(
        request: Pending,
        deadlineNs: Long,
        nowNs: () -> Long = System::nanoTime,
        wait: () -> Unit = { Thread.sleep(20) },
    ): Request? {
        while (nowNs() < deadlineNs && current(request)) {
            when (request.ring.coverage(request.startUs, request.endUs, request.version)) {
                OriginalAudioPcmRing.Coverage.INVALID -> return null
                OriginalAudioPcmRing.Coverage.READY -> {
                    val samples = request.ring.slice(request.startUs, request.endUs, request.version)
                        ?: return null
                    return if (current(request)) Request(request.epoch, request.ring.sampleRate, samples)
                    else null
                }
                OriginalAudioPcmRing.Coverage.WAIT -> wait()
            }
        }
        return null
    }

    private class Job(
        request: Pending,
        val deadlineNs: Long,
        val completed: (ByteArray?) -> Unit,
    ) {
        @Volatile var done = false
        var request: Pending? = request // cleared on completion, guarded by lock
        var snapshot: Request? = null // guarded by the owner lock
    }

    private fun finish(job: Job, bytes: ByteArray?) {
        val valid = synchronized(lock) {
            if (!jobs.remove(job)) return
            val valid = job.request?.let { current(it) } == true
            job.request = null
            job.snapshot = null
            job.done = true
            valid
        }
        job.completed(if (valid) bytes else null)
    }

    /** Admission includes both waiting and encoding jobs. Snapshot each range
     * independently before the serial encoder queue; queue time never eats
     * into the 60-second wait for media coverage.
     */
    internal fun capture(startUs: Long, endUs: Long, completed: (ByteArray?) -> Unit) {
        val job = synchronized(lock) {
            if (jobs.size >= MAX_REQUESTS) null
            else begin(startUs, endUs)?.let { request ->
                Job(request, nowNs() + WAIT_NS, completed).also { jobs.add(it) }
            }
        }
        if (job == null) { completed(null); return }
        waitingExecutor.execute {
            try {
                val request = synchronized(lock) { job.request } ?: return@execute
                val snapshot = awaitSnapshot(request, job.deadlineNs, nowNs)
                if (snapshot == null) { finish(job, null); return@execute }
                synchronized(lock) { job.snapshot = snapshot }
                encodingExecutor.execute {
                    // A canceled queued job drops its snapshot immediately,
                    // not after every earlier encode has finished.
                    val ready = synchronized(lock) {
                        job.snapshot.takeIf { job.request?.let { current(it) } == true }
                    }
                    val bytes = if (ready == null) null else runCatching {
                        encodeClip(resampleClip(ready.samples, ready.rate)) {
                            synchronized(lock) { job.request?.let { current(it) } == true }
                        }
                    }.getOrNull()
                    finish(job, bytes)
                }
                // Observe cancellation during queueing/encoding too. This
                // worker is independent of the audio and serial encoder.
                while (!job.done) {
                    if (!current(request)) { finish(job, null); break }
                    Thread.sleep(20)
                }
            } catch (_: Exception) {
                finish(job, null)
            } catch (_: OutOfMemoryError) {
                // A large snapshot is optional; free the slot on allocation
                // failure just as on an encoder failure.
                finish(job, null)
            }
        }
    }

    /** This view's source token and active-slot check are supplied by the host. */
    fun handle(call: MethodCall, result: MethodChannel.Result, isCurrent: () -> Boolean) {
        if (!isCurrent()) { result.success(null); return }
        when (call.method) {
            "setEmbyViewClipCapture" -> {
                setEnabled(call.argument<Boolean>("enabled") == true) { success ->
                    mainHandler.post { result.success(success && isCurrent()) }
                }
            }
            "captureEmbyViewClip" -> {
                val start = call.argument<Number>("startUs")?.toLong()
                val end = call.argument<Number>("endUs")?.toLong()
                if (start == null || end == null) { result.success(null); return }
                capture(start, end) { bytes ->
                    mainHandler.post { result.success(if (isCurrent()) bytes else null) }
                }
            }
            else -> result.notImplemented()
        }
    }
}
