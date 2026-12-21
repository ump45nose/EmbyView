package org.moonfin.androidtv

import android.app.Activity
import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.provider.Settings
import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max

/**
 * Phone-only native bridge for discrete media volume steps (without
 * FLAG_SHOW_UI), hardware volume key interception while the phone player is
 * foregrounded, and window/system brightness read-write-reset.
 */
class PhonePlayerHardwareChannel(private val activity: Activity) {

    companion object {
        const val CHANNEL = "embyview/phone_player_hardware"
    }

    private var channel: MethodChannel? = null
    @Volatile
    private var interceptVolumeKeys: Boolean = false
    private var lastNonZeroVolumeIndex: Int = -1

    fun register(flutterEngine: FlutterEngine) {
        val methodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL,
        )
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getVolumeState" -> result.success(readVolumeState())
                "setVolumeIndex" -> {
                    val index = (call.argument<Number>("index"))?.toInt()
                    if (index == null) {
                        result.error("BAD_ARGS", "Missing index", null)
                    } else {
                        result.success(writeVolumeIndex(index))
                    }
                }
                "getBrightness" -> result.success(readBrightness())
                "setBrightness" -> {
                    val level = (call.argument<Number>("level"))?.toDouble()
                    if (level == null || level.isNaN()) {
                        result.error("BAD_ARGS", "Missing level", null)
                    } else {
                        writeBrightness(level)
                        result.success(null)
                    }
                }
                "resetBrightness" -> {
                    resetBrightness()
                    result.success(null)
                }
                "setInterceptVolumeKeys" -> {
                    interceptVolumeKeys = call.argument<Boolean>("enabled") ?: false
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        interceptVolumeKeys = false
        channel?.setMethodCallHandler(null)
        channel = null
    }

    /**
     * Intercepts physical volume keys while the phone player is foregrounded
     * (and not in PiP), adjusts STREAM_MUSIC without FLAG_SHOW_UI, and pushes
     * the new discrete volume state to Flutter so it renders the in-app HUD.
     */
    fun onKeyEvent(event: KeyEvent): Boolean {
        if (!interceptVolumeKeys) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
            activity.isInPictureInPictureMode
        ) {
            return false
        }
        val keyCode = event.keyCode
        if (keyCode != KeyEvent.KEYCODE_VOLUME_UP &&
            keyCode != KeyEvent.KEYCODE_VOLUME_DOWN &&
            keyCode != KeyEvent.KEYCODE_VOLUME_MUTE
        ) {
            return false
        }

        if (event.action == KeyEvent.ACTION_DOWN) {
            val am = activity.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                ?: return false
            val minVol = streamMinVolume(am)
            val maxVol = max(1, am.getStreamMaxVolume(AudioManager.STREAM_MUSIC))
            val curVol = am.getStreamVolume(AudioManager.STREAM_MUSIC)
            val nextVol = when (keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> (curVol + 1).coerceAtMost(maxVol)
                KeyEvent.KEYCODE_VOLUME_DOWN -> (curVol - 1).coerceAtLeast(minVol)
                KeyEvent.KEYCODE_VOLUME_MUTE -> {
                    if (curVol > minVol) {
                        lastNonZeroVolumeIndex = curVol
                        minVol
                    } else {
                        val restore = if (lastNonZeroVolumeIndex > minVol) {
                            lastNonZeroVolumeIndex
                        } else {
                            max(minVol + 1, maxVol / 3)
                        }
                        restore.coerceIn(minVol, maxVol)
                    }
                }
                else -> curVol
            }
            val updated = writeVolumeIndex(nextVol)
            activity.runOnUiThread {
                channel?.invokeMethod("onHardwareVolumeChanged", updated)
            }
        }
        // Consume both ACTION_DOWN and ACTION_UP so Android/HyperOS never shows
        // the system volume UI.
        return true
    }

    private fun streamMinVolume(am: AudioManager): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            am.getStreamMinVolume(AudioManager.STREAM_MUSIC)
        } else {
            0
        }
    }

    private fun readVolumeState(): Map<String, Int> {
        val am = activity.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: return mapOf("current" to 7, "min" to 0, "max" to 15)
        val minVol = streamMinVolume(am)
        val maxVol = max(1, am.getStreamMaxVolume(AudioManager.STREAM_MUSIC))
        val curVol = am.getStreamVolume(AudioManager.STREAM_MUSIC).coerceIn(minVol, maxVol)
        if (curVol > minVol) {
            lastNonZeroVolumeIndex = curVol
        }
        return mapOf("current" to curVol, "min" to minVol, "max" to maxVol)
    }

    private fun writeVolumeIndex(index: Int): Map<String, Int> {
        val am = activity.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            ?: return mapOf("current" to 7, "min" to 0, "max" to 15)
        val minVol = streamMinVolume(am)
        val maxVol = max(1, am.getStreamMaxVolume(AudioManager.STREAM_MUSIC))
        val target = index.coerceIn(minVol, maxVol)
        // Flags = 0: explicitly omit AudioManager.FLAG_SHOW_UI.
        am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
        val actual = am.getStreamVolume(AudioManager.STREAM_MUSIC).coerceIn(minVol, maxVol)
        if (actual > minVol) {
            lastNonZeroVolumeIndex = actual
        }
        return mapOf("current" to actual, "min" to minVol, "max" to maxVol)
    }

    private fun readBrightness(): Double {
        val winBrightness = activity.window?.attributes?.screenBrightness ?: -1f
        if (winBrightness >= 0f) {
            return winBrightness.toDouble().coerceIn(0.0, 1.0)
        }
        return readSystemBrightness()
    }

    private fun readSystemBrightness(): Double {
        val resolver = activity.contentResolver
        try {
            val floatVal = Settings.System.getFloat(resolver, "screen_brightness_float", -1f)
            if (floatVal in 0f..1f) {
                return floatVal.toDouble()
            }
        } catch (_: Throwable) {}

        val raw = try {
            Settings.System.getInt(resolver, Settings.System.SCREEN_BRIGHTNESS, 128)
        } catch (_: Throwable) {
            128
        }
        var maxVal = 255
        try {
            val resId = activity.resources.getIdentifier(
                "config_screenBrightnessSettingMaximum",
                "integer",
                "android",
            )
            if (resId != 0) {
                val resMax = activity.resources.getInteger(resId)
                if (resMax > 0) maxVal = resMax
            }
        } catch (_: Throwable) {}
        if (raw > maxVal) {
            maxVal = if (raw <= 4095) 4095 else raw
        }
        return (raw.toDouble() / maxVal.toDouble()).coerceIn(0.0, 1.0)
    }

    private fun writeBrightness(level: Double) {
        val clamped = level.toFloat().coerceIn(0.0f, 1.0f)
        activity.runOnUiThread {
            val win = activity.window ?: return@runOnUiThread
            val lp = win.attributes
            lp.screenBrightness = clamped
            win.attributes = lp
        }
    }

    private fun resetBrightness() {
        activity.runOnUiThread {
            val win = activity.window ?: return@runOnUiThread
            val lp = win.attributes
            lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            win.attributes = lp
        }
    }
}
