package com.jarvan.taskline_app

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

class KeepAliveForegroundService : Service() {
    companion object {
        private const val PREFS_NAME = "taskline_keep_alive"
        private const val KEY_KEEP_ALIVE_ENABLED = "keep_alive_enabled"

        @Volatile
        var isRunning: Boolean = false

        fun isEnabledInPrefs(context: Context): Boolean {
            return context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getBoolean(KEY_KEEP_ALIVE_ENABLED, true)
        }

        fun setEnabledInPrefs(context: Context, enabled: Boolean) {
            context.applicationContext
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_KEEP_ALIVE_ENABLED, enabled)
                .apply()
        }

        fun startIfEnabled(context: Context): Boolean {
            val appCtx = context.applicationContext
            if (!isEnabledInPrefs(appCtx)) {
                return false
            }
            return try {
                val intent = Intent(appCtx, KeepAliveForegroundService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    appCtx.startForegroundService(intent)
                } else {
                    appCtx.startService(intent)
                }
                true
            } catch (_: Throwable) {
                isRunning = false
                false
            }
        }

        fun stop(context: Context) {
            val appCtx = context.applicationContext
            isRunning = false
            try {
                appCtx.stopService(Intent(appCtx, KeepAliveForegroundService::class.java))
            } catch (_: Throwable) {
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val appCtx = applicationContext
        if (!isEnabledInPrefs(appCtx)) {
            isRunning = false
            stopSelf()
            return START_NOT_STICKY
        }

        TaskNotificationHelper.ensureChannels(appCtx)
        val notification = TaskNotificationHelper.buildKeepAliveNotification(appCtx)

        val started = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    TaskNotificationHelper.KEEP_ALIVE_NOTIF_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(TaskNotificationHelper.KEEP_ALIVE_NOTIF_ID, notification)
            }
            true
        } catch (_: Throwable) {
            false
        }

        if (!started) {
            isRunning = false
            stopSelf()
            return START_NOT_STICKY
        }

        isRunning = true
        try {
            QqNotificationListenerService.requestRebindSafely(appCtx)
        } catch (_: Throwable) {
        }
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        try {
            QqNotificationListenerService.requestRebindSafely(applicationContext)
        } catch (_: Throwable) {
        }
    }

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }
}
