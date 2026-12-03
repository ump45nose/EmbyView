package org.moonfin.nativevideo

import android.app.Activity
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.FlutterView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Android TV's player lives in the Activity, not in Flutter's PlatformViews
 * controller. The transparent FlutterSurfaceView is above the window; the
 * window draws Media3's subtitle views above its independently composed video
 * SurfaceView. The same Media3Bridge still owns the player slot.
 */
class Media3TvSurfaceHost(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "moonfin/media3_tv_surface")
    private var view: Media3VideoView? = null
    private var owner: Int? = null
    val isPlaybackMounted: Boolean get() = owner != null
    private var flutterSurface: FlutterSurfaceView? = null
    private var browsingBackground: Drawable? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Int>("id")
            when (call.method) {
                "layout" -> {
                    val root = findFlutterView(activity.findViewById(android.R.id.content))
                    val surface = root?.let(::findFlutterSurface)
                    val left = call.argument<Int>("left")
                    val top = call.argument<Int>("top")
                    val width = call.argument<Int>("width")
                    val height = call.argument<Int>("height")
                    if (id == null || root == null || surface == null || left == null || top == null ||
                        width == null || height == null || width <= 0 || height <= 0
                    ) {
                        result.error("NO_TV_SURFACE", "TV video host is unavailable", null)
                    } else {
                        if (owner != id) {
                            detach()
                            beginPlayback(surface)
                            owner = id
                            val player = Media3VideoView(activity, TV_VIEW_ID, role = "main")
                            view = player
                            root.addView(player.getView(), 0, layout(left, top, width, height))
                        } else {
                            view?.getView()?.layoutParams = layout(left, top, width, height)
                        }
                        result.success(null)
                    }
                }
                "detach" -> {
                    if (owner == id) detach()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun layout(left: Int, top: Int, width: Int, height: Int) =
        FrameLayout.LayoutParams(width, height, Gravity.TOP or Gravity.LEFT).apply {
            leftMargin = left
            topMargin = top
        }

    private fun findFlutterView(root: View): FlutterView? {
        if (root is FlutterView) return root
        if (root is ViewGroup) {
            for (i in 0 until root.childCount) {
                findFlutterView(root.getChildAt(i))?.let { return it }
            }
        }
        return null
    }

    private fun findFlutterSurface(root: FlutterView): FlutterSurfaceView? =
        (0 until root.childCount).map(root::getChildAt).filterIsInstance<FlutterSurfaceView>().firstOrNull()

    /** Before Android R the initial z-order is fixed, but the buffer can still be opaque. */
    fun prepareBrowsing() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R || owner != null) return
        findFlutterView(activity.findViewById(android.R.id.content))
            ?.let(::findFlutterSurface)?.holder?.setFormat(PixelFormat.OPAQUE)
    }

    private fun beginPlayback(surface: FlutterSurfaceView) {
        flutterSurface = surface
        browsingBackground = activity.window.decorView.background
        activity.window.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        surface.holder.setFormat(PixelFormat.TRANSLUCENT)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) surface.setZOrderOnTop(true)
    }

    private fun restoreBrowsing() {
        val surface = flutterSurface ?: return
        flutterSurface = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) surface.setZOrderOnTop(false)
        surface.holder.setFormat(PixelFormat.OPAQUE)
        activity.window.setBackgroundDrawable(browsingBackground)
        browsingBackground = null
    }

    private fun detach() {
        val player = view ?: return
        view = null
        owner = null
        try {
            player.dispose()
        } finally {
            val nativeView = player.getView()
            (nativeView.parent as? ViewGroup)?.removeView(nativeView)
            restoreBrowsing()
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        detach()
    }

    private companion object {
        // The TV host is unique, and never allocated by PlatformViewsService.
        const val TV_VIEW_ID = Int.MAX_VALUE
    }
}
