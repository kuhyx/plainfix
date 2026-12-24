package com.kuhy.plainfix

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Android stops an app soon after another one covers it. While this service
 * runs, it lets the app send on.
 */
class SendService : Service() {
    companion object {
        private const val CHANNEL = "send"
        private const val LONGEST_MS = 60 * 60 * 1000L
        private var wanted = false
        private var running: SendService? = null

        fun set(context: Context, on: Boolean) {
            wanted = on
            if (!on) {
                running?.stopSelf()
            } else if (running == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                try {
                    context.startForegroundService(Intent(context, SendService::class.java))
                } catch (_: IllegalStateException) {
                    // Not allowed behind other apps. The next sync with the app
                    // in front asks again.
                }
            }
        }
    }

    private var lock: PowerManager.WakeLock? = null

    override fun onCreate() {
        running = this
        startForeground(1, notice())
        lock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "plainfix:send")
            .apply { acquire(LONGEST_MS) }
    }

    // Stopped here and not before: Android ends an app whose service was asked
    // for and then never showed its notice.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!wanted) stopSelf()
        return START_NOT_STICKY
    }

    // Android gives a service like this six hours a day.
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    override fun onDestroy() {
        running = null
        lock?.run { if (isHeld) release() }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun notice(): Notification {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Sending to your PC", NotificationManager.IMPORTANCE_LOW),
        )
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL)
            .setContentTitle("Sends your question to your PC")
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentIntent(open)
            .build()
    }
}

/** An update ends the app. This starts it again, to send what it had left. */
class UpdatedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        SendService.set(context.applicationContext, true)
        AppEngine.get(context)
    }
}
