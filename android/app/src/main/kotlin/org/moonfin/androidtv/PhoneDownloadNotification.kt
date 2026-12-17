package org.moonfin.androidtv

import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioService

// No transport lives here. A separate notification host is necessary because
// flutter_local_notifications cannot forward Service.onTimeout to the queue.
class PhoneDownloadNotification : Service(), ServiceConnection {
    companion object {
        private const val ID = 4404
        private const val CHANNEL = "moonfin_downloads"
        private var pending: ((Boolean) -> Unit)? = null
        private var current: PhoneDownloadNotification? = null
        val active get() = current != null || pending != null

        fun start(app: Context, percent: Int, reply: (Boolean) -> Unit) {
            if (pending != null) {
                reply(false)
                return
            }
            current?.let {
                it.update(percent)
                reply(true)
                return
            }
            if (!phoneDownloadAllowed(isTelevisionOrNull(app))) {
                reply(false)
                return
            }
            pending = reply
            try {
                ContextCompat.startForegroundService(app,
                    Intent(app, PhoneDownloadNotification::class.java).putExtra("progress", percent))
            } catch (_: RuntimeException) {
                acknowledge(false)
            }
        }

        private fun acknowledge(started: Boolean) {
            val reply = pending
            pending = null
            reply?.invoke(started)
        }

        fun stop() {
            acknowledge(false)
            current?.shutdown()
        }
    }

    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val lock by lazy {
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "EmbyView:Download")
    }
    private var bound = false
    private val resources = DownloadResources(
        release = {
            runCatching { if (lock.isHeld) lock.release() }
            if (bound) runCatching { unbindService(this) }
            bound = false
        },
        stop = { stopSelf() },
        pause = { PhoneDownloadChannel.interrupted() },
    )

    override fun onBind(intent: Intent?): IBinder? = null
    override fun onServiceConnected(name: ComponentName, service: IBinder) {}
    override fun onServiceDisconnected(name: ComponentName) {}

    private fun notification(percent: Int): android.app.Notification {
        val intent = Intent(this, MainActivity::class.java)
            .setAction("SELECT_NOTIFICATION")
            .putExtra("payload", "/embyview/downloads")
            .putExtra("notificationId", ID)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = PendingIntent.getActivity(this, ID, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("正在下载")
            .setContentText(if (percent < 0) "准备中" else "已下载 $percent%")
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setOngoing(true).setOnlyAlertOnce(true)
            .setContentIntent(tap)
            .setProgress(100, percent.coerceAtLeast(0), percent < 0)
            .build()
    }

    @SuppressLint("MissingPermission")
    private fun update(percent: Int) {
        // Denied notification visibility does not revoke foreground execution.
        runCatching { notifications.notify(ID, notification(percent)) }
    }

    @SuppressLint("WakelockTimeout")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (pending == null) {
            if (current == null) stopSelf()
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                notifications.createNotificationChannel(
                    NotificationChannel(CHANNEL, "下载", NotificationManager.IMPORTANCE_LOW))
            }
            val note = notification(intent?.getIntExtra("progress", -1) ?: -1)
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(ID, note)
            }
            // The last AudioService unbind destroys the engine owning the queue.
            resources.acquire {
                bound = bindService(Intent(this, AudioService::class.java)
                    .setAction("android.media.browse.MediaBrowserService"), this, BIND_AUTO_CREATE)
                check(bound)
                lock.acquire()
            }
            current = this
            acknowledge(true)
        } catch (_: RuntimeException) {
            shutdown()
            acknowledge(false)
        }
        return START_NOT_STICKY
    }

    private fun shutdown(interrupted: Boolean = false) {
        if (current === this) current = null
        resources.finish(interrupted)
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android owns the cumulative dataSync budget. Stop synchronously,
        // without waiting for a Flutter engine or a network callback.
        shutdown(interrupted = true)
    }

    override fun onDestroy() {
        if (current === this) shutdown(interrupted = true)
        super.onDestroy()
    }
}
