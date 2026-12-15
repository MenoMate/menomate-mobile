package com.menomate.menomate_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock

/** Keeps the app's existing BLE connection awake for an explicitly started session. */
class WearableSessionService : Service() {
    companion object {
        private const val CHANNEL = "wearable_active_session"
        private const val NOTIFICATION = 24918
        private const val TOKEN = "session_token"
        private const val LABEL = "session_label"
        private const val STOP = "stop_wearable_session"
        private var requestedToken: String? = null
        private var activeToken: String? = null

        fun start(context: Context, label: String): String? {
            val notifications = context.getSystemService(NotificationManager::class.java)
            if (!notifications.areNotificationsEnabled()) return null
            val token = SystemClock.elapsedRealtimeNanos().toString()
            requestedToken = token
            val intent = Intent(context, WearableSessionService::class.java)
                .putExtra(TOKEN, token)
                .putExtra(LABEL, label)
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                token
            } catch (_: RuntimeException) {
                requestedToken = null
                null
            }
        }

        fun isActive(token: String): Boolean =
            requestedToken == token && activeToken == token

        fun stop(context: Context, token: String) {
            if (requestedToken != token) return
            requestedToken = null
            activeToken = null
            context.stopService(Intent(context, WearableSessionService::class.java))
        }
    }

    private var ownToken: String? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val token = intent?.getStringExtra(TOKEN) ?: return START_NOT_STICKY.also { stopSelf() }
        if (intent.action == STOP) {
            // Revoking the token prevents the next BLE keepalive even if a Stop write fails.
            if (requestedToken == token) stop(this, token)
            else if (requestedToken == null && activeToken == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        if (token != requestedToken) {
            if (activeToken == null) stopSelf(startId)
            return START_NOT_STICKY
        }

        ownToken = token
        try {
            val notification = sessionNotification(token, intent.getStringExtra(LABEL) ?: "Wearable active")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(NOTIFICATION, notification)
            }
            releaseWakeLock()
            val power = getSystemService(PowerManager::class.java)
            wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MenoMate:WearableSession").apply {
                acquire(31 * 60 * 1000L)
            }
            activeToken = token
        } catch (_: RuntimeException) {
            stop(this, token)
        }
        return START_NOT_STICKY
    }

    private fun sessionNotification(token: String, label: String): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Wearable sessions", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        check(manager.areNotificationsEnabled())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            check(manager.getNotificationChannel(CHANNEL).importance != NotificationManager.IMPORTANCE_NONE)
        }
        val stop = PendingIntent.getService(
            this, token.hashCode(),
            Intent(this, WearableSessionService::class.java).setAction(STOP).putExtra(TOKEN, token),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return builder
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("MenoMate wearable")
            .setContentText(label)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .setUsesChronometer(true)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel), "Stop", stop).build())
            .build()
    }

    private fun releaseWakeLock() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    override fun onDestroy() {
        if (activeToken == ownToken) activeToken = null
        if (requestedToken == ownToken) requestedToken = null
        releaseWakeLock()
        super.onDestroy()
    }
}
