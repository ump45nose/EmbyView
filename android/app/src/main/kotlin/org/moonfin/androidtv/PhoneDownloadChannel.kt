package org.moonfin.androidtv

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import com.ryanheise.audioservice.AudioService
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioService owns the cached engine. Its last unbind destroys the Dart
// queue, so retain a binding from the application until the transfer ends.
internal object PhoneDownloadChannel : ServiceConnection {
    var active = false
        private set
    private var bound = false
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onServiceConnected(name: ComponentName, service: IBinder) {}
    override fun onServiceDisconnected(name: ComponentName) {}

    fun register(context: Context, engine: FlutterEngine) {
        val app = context.applicationContext
        val power = app.getSystemService(Context.POWER_SERVICE) as PowerManager
        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${app.packageName}"))
        fun open(intent: Intent): Boolean = runCatching {
            app.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }.isSuccess
        MethodChannel(engine.dartExecutor.binaryMessenger, "embyview/downloads")
            .setMethodCallHandler { call, result ->
                val success = when (call.method) {
                    "retain" -> {
                        if (!active) {
                            active = true
                            bound = app.bindService(
                                Intent(app, AudioService::class.java).setAction("android.media.browse.MediaBrowserService"),
                                this, Context.BIND_AUTO_CREATE,
                            )
                            wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "EmbyView:Download")
                                .apply { acquire(6 * 60 * 60 * 1000L) }
                        }
                        Build.VERSION.SDK_INT >= 35
                    }
                    "release" -> {
                        active = false
                        wakeLock?.let { if (it.isHeld) it.release() }
                        wakeLock = null
                        if (bound) app.unbindService(this)
                        bound = false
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
