package org.moonfin.androidtv

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

internal object PhoneDownloadChannel {
    private var channel: MethodChannel? = null
    val active get() = PhoneDownloadNotification.active

    fun interrupted() {
        channel?.invokeMethod("interrupted", null)
    }

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        val power = app.getSystemService(Context.POWER_SERVICE) as PowerManager
        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${app.packageName}"))
        fun open(intent: Intent): Boolean = runCatching {
            app.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }.isSuccess
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "embyview/downloads")
        channel?.setMethodCallHandler { call, result ->
            val success = when (call.method) {
                "publish" -> {
                    PhoneDownloadNotification.start(app, call.argument<Int>("percent")!!,
                        call.argument<String>("owner")!!) { result.success(it) }
                    return@setMethodCallHandler
                }
                "timeouts" -> {
                    val keys = PhoneDownloadNotification.pauses(app).all.keys
                    result.success(PhoneDownloadNotification.markers(app).pending(keys).toList())
                    return@setMethodCallHandler
                }
                "clearTimeout" -> PhoneDownloadNotification.markers(app).clear(call.arguments as String)
                "release" -> {
                    PhoneDownloadNotification.stop()
                    true
                }
                "batteryExempt" -> Build.VERSION.SDK_INT < 23 ||
                    power.isIgnoringBatteryOptimizations(app.packageName)
                "batterySettings" -> (Build.VERSION.SDK_INT >= 23 &&
                    open(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))) || open(details)
                "appSettings" -> open(details)
                "notificationsEnabled" -> NotificationManagerCompat.from(app).areNotificationsEnabled()
                "notificationSettings" -> (Build.VERSION.SDK_INT >= 26 &&
                    open(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName))) || open(details)
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(success)
        }
    }
}
