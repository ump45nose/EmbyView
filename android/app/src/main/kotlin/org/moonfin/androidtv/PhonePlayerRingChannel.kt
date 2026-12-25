package org.moonfin.androidtv

import android.app.Activity
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.PorterDuff
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import android.view.Choreographer
import android.view.Surface
import android.view.SurfaceControl
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.util.concurrent.atomic.AtomicInteger

/**
 * The phone player's loading ring, on a small surface of its own above the
 * window.
 *
 * While the video view is on screen Flutter builds and draws on the main
 * thread, and opening a file keeps that thread busy, so a ring drawn by
 * Flutter stops and jumps. This one needs the main thread once, to be placed;
 * it turns and is taken away on its own thread.
 *
 * Android 12 and older can't place such a surface: the channel is not there
 * and Flutter keeps drawing the ring itself.
 */
class PhonePlayerRingChannel(private val activity: Activity) {

    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())

    // Not started until a phone player first loads something; TVs never do.
    private val ringThread = lazy {
        HandlerThread("phone-player-ring", Process.THREAD_PRIORITY_DISPLAY).also { it.start() }
    }
    private val onRing by lazy { Handler(ringThread.value.looper) }
    private var ring: Ring? = null // ring thread only

    // Goes up with every call. Work that finds a newer number is out of date.
    private val latest = AtomicInteger()

    @Volatile
    private var disposed = false

    fun register(engine: FlutterEngine) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val messenger = engine.dartExecutor.binaryMessenger
        channel = MethodChannel(
            messenger,
            "embyview/phone_player_ring",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Window pixels; turns is how far the ring has already come.
                    "show" -> show(
                        latest.incrementAndGet(),
                        call.argument<Number>("left")!!.toFloat(),
                        call.argument<Number>("top")!!.toFloat(),
                        call.argument<Number>("size")!!.toInt(),
                        call.argument<Number>("turns")!!.toFloat(),
                        result,
                    )
                    "hide" -> {
                        latest.incrementAndGet()
                        if (!disposed && ringThread.isInitialized()) onRing.post { clear() }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun show(id: Int, left: Float, top: Float, size: Int, turns: Float, result: MethodChannel.Result) {
        val asked = System.nanoTime()
        main.post {
            // On the main thread, as the window's surface can go away under
            // any other; dispose() runs here too.
            val placed = if (disposed || id != latest.get()) null else Ring.create(activity, left, top, size)
            if (placed == null) {
                if (!disposed && ringThread.isInitialized()) onRing.post { if (id == latest.get()) clear() }
                result.success(false)
                return@post
            }
            onRing.post {
                val current = id == latest.get()
                if (current) {
                    clear()
                    ring = placed
                    placed.start(asked - (turns * PERIOD_NANOS).toLong())
                } else {
                    placed.remove()
                }
                result.success(current)
            }
        }
    }

    private fun clear() {
        ring?.remove()
        ring = null
    }

    fun dispose() {
        disposed = true
        latest.incrementAndGet()
        channel?.setMethodCallHandler(null)
        channel = null
        if (ringThread.isInitialized()) {
            onRing.post { clear() }
            // Lets what is already queued run first.
            ringThread.value.quitSafely()
        }
    }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private class Ring(
        private val control: SurfaceControl,
        private val attach: SurfaceControl.Transaction,
        private val size: Int,
    ) : Choreographer.FrameCallback {
        private val surface = Surface(control)
        private var startNanos = 0L
        private val inset = size * STROKE / 2
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeWidth = size * STROKE
        }

        fun start(startNanos: Long) {
            this.startNanos = startNanos
            draw(System.nanoTime())
            attach.apply()
            Choreographer.getInstance().postFrameCallback(this)
        }

        override fun doFrame(frameTimeNanos: Long) {
            draw(frameTimeNanos)
            Choreographer.getInstance().postFrameCallback(this)
        }

        private fun draw(nanos: Long) {
            // So small that software drawing costs next to nothing, and it stays
            // off the render thread, which waits for the main one.
            val canvas = runCatching { surface.lockCanvas(null) }.getOrNull() ?: return
            paint(canvas, ((nanos - startNanos) % PERIOD_NANOS) * 360f / PERIOD_NANOS)
            runCatching { surface.unlockCanvasAndPost(canvas) }
        }

        private fun paint(canvas: Canvas, degrees: Float) {
            canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
            val end = size - inset
            paint.color = 0x33FFFFFF
            canvas.drawOval(inset, inset, end, end, paint)
            paint.color = Color.WHITE
            canvas.drawArc(inset, inset, end, end, degrees - 90f, SWEEP, false, paint)
        }

        fun remove() {
            Choreographer.getInstance().removeFrameCallback(this)
            attach.close()
            SurfaceControl.Transaction().use { it.reparent(control, null).apply() }
            surface.release()
            control.release()
        }

        companion object {
            private const val STROKE = 3f / 40f
            private const val SWEEP = 99f

            /** Null when the window has no surface to stand on. Main thread. */
            fun create(activity: Activity, left: Float, top: Float, size: Int): Ring? = runCatching {
                val root = activity.window.decorView.rootSurfaceControl ?: return null
                val control = SurfaceControl.Builder()
                    .setName("phone-player-ring")
                    .setBufferSize(size, size)
                    .setFormat(PixelFormat.TRANSLUCENT)
                    .build()
                val attach = runCatching { root.buildReparentTransaction(control) }.getOrNull()
                if (attach == null) {
                    control.release()
                    return null
                }
                attach.setPosition(control, left, top).setLayer(control, 1).setVisibility(control, true)
                Ring(control, attach, size)
            }.getOrNull()
        }
    }

    private companion object {
        const val PERIOD_NANOS = 800_000_000L
    }
}
