package org.moonfin.nativevideo

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import java.io.File

/**
 * Mirrors `org.moonfin.androidtv.TvDevice` so the native video plugin applies
 * the exact same TV classification (Leanback, legacy television feature,
 * Fire TV, persisted `known_tv` marker, and non-touchscreen TV UI mode).
 *
 * Returns `true` when the device is a TV or cannot be confirmed as non-TV,
 * ensuring TV behavior never regresses onto phone-only branches.
 */
internal object TvDeviceDetector {
    fun isTelevisionOrNull(context: Context): Boolean? {
        val hasLeanback = runCatching {
            val pm = context.packageManager
            pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                pm.hasSystemFeature("android.hardware.type.television") ||
                pm.hasSystemFeature("amazon.hardware.fire_tv")
        }.getOrNull()
        if (hasLeanback == true) {
            return true
        }
        if (isKnownTv(context)) return true

        val uiModeType = runCatching {
            (context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager)?.currentModeType
        }.getOrNull()
        val hasTouchscreen = runCatching {
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
        }.getOrNull()
        if (uiModeType == Configuration.UI_MODE_TYPE_TELEVISION && hasTouchscreen != true) {
            return true
        }

        return if (hasLeanback == false && uiModeType != null) false else null
    }

    /** True only when the device is positively confirmed not to be a TV. */
    fun isConfirmedPhoneOrTablet(context: Context): Boolean = isTelevisionOrNull(context) == false

    private fun isKnownTv(context: Context): Boolean =
        runCatching { File(context.noBackupFilesDir, "known_tv").exists() }.getOrDefault(false)
}
