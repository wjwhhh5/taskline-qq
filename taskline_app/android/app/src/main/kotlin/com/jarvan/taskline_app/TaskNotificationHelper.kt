package com.jarvan.taskline_app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import java.util.concurrent.atomic.AtomicInteger

data class NewTaskNotifItem(
    val id: String,
    val title: String,
    val summary: String,
    val dueLabel: String,
    val chatName: String
)

object TaskNotificationHelper {
    const val CHANNEL_NEW_TASKS = "taskline_new_tasks"
    const val CHANNEL_DEADLINE = "taskline_deadline_reminders"
    const val CHANNEL_KEEP_ALIVE = "taskline_keep_alive"
    const val KEEP_ALIVE_NOTIF_ID = 1001

    private val dynamicNotifId = AtomicInteger(2000)

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return

        val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        if (nm.getNotificationChannel(CHANNEL_NEW_TASKS) == null) {
            val ch = NotificationChannel(
                CHANNEL_NEW_TASKS,
                "新作业提炼提醒",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "后台捕获 QQ / 微信通知并用 DeepSeek 提炼出新作业时立刻弹窗提醒"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 220, 120, 220)
                setSound(soundUri, audioAttrs)
                setShowBadge(true)
            }
            nm.createNotificationChannel(ch)
        }

        if (nm.getNotificationChannel(CHANNEL_DEADLINE) == null) {
            val ch = NotificationChannel(
                CHANNEL_DEADLINE,
                "作业截止前定时提醒",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "在作业或实验截止前按设定的提前时间弹窗提醒"
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 300, 150, 300, 150, 300)
                setSound(soundUri, audioAttrs)
                setShowBadge(true)
            }
            nm.createNotificationChannel(ch)
        }

        if (nm.getNotificationChannel(CHANNEL_KEEP_ALIVE) == null) {
            val ch = NotificationChannel(
                CHANNEL_KEEP_ALIVE,
                "后台保活常驻服务",
                NotificationManager.IMPORTANCE_MIN
            ).apply {
                description = "静默低打扰常驻通知，防止系统清理后台导致 QQ / 微信通知监听中断"
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            nm.createNotificationChannel(ch)
        }
    }

    fun buildKeepAliveNotification(context: Context): Notification {
        ensureChannels(context)
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_NEW_TASK
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val contentIntent = PendingIntent.getActivity(context, KEEP_ALIVE_NOTIF_ID, launchIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_KEEP_ALIVE)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_MIN)
                .setSound(null)
        }

        return builder
            .setSmallIcon(R.drawable.ic_stat_taskline)
            .setContentTitle("拾务后台守护运行中")
            .setContentText("正在静默守护 QQ / 微信通知监听与截止提醒")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)
            .setContentIntent(contentIntent)
            .build()
    }

    fun canPostNotifications(context: Context): Boolean {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && !nm.areNotificationsEnabled()) {
            return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    fun showNewTasksNotification(context: Context, tasks: List<NewTaskNotifItem>): Boolean {
        if (tasks.isEmpty() || !canPostNotifications(context)) return false
        ensureChannels(context)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false

        val title: String
        val shortText: String
        val bigText: String

        if (tasks.size == 1) {
            val t = tasks.first()
            title = "📌 新待办：${t.title}"
            val meta = listOf(t.dueLabel, t.chatName).filter { it.isNotBlank() }.joinToString(" · ")
            shortText = meta.ifBlank { t.summary.ifBlank { "点击查看时间线详情" } }
            bigText = buildString {
                if (meta.isNotBlank()) append(meta)
                if (t.summary.isNotBlank()) {
                    if (isNotEmpty()) append("\n")
                    append(t.summary)
                }
            }.ifBlank { "已自动排入拾务时间线" }
        } else {
            title = "📌 新提炼 ${tasks.size} 条待办"
            val first = tasks.first()
            shortText = "${first.title}（${first.dueLabel}）等 ${tasks.size} 项"
            bigText = tasks.take(5).joinToString("\n") { t ->
                val due = if (t.dueLabel.isNotBlank()) " · ${t.dueLabel}" else ""
                "• ${t.title}$due"
            } + if (tasks.size > 5) "\n…共 ${tasks.size} 条，点击查看完整时间线" else ""
        }

        val notif = buildNotification(
            context = context,
            channelId = CHANNEL_NEW_TASKS,
            title = title,
            shortText = shortText,
            bigText = bigText,
            requestCode = dynamicNotifId.incrementAndGet()
        )
        nm.notify(dynamicNotifId.get(), notif)
        return true
    }

    fun showDeadlineReminderNotification(
        context: Context,
        taskId: String,
        title: String,
        summary: String,
        dueLabel: String,
        chatName: String,
        leadText: String
    ): Boolean {
        if (!canPostNotifications(context)) return false
        ensureChannels(context)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false

        val notifTitle = "⏰ 作业即将截止：$title"
        val meta = listOf(leadText, dueLabel, chatName)
            .filter { it.isNotBlank() }
            .joinToString(" · ")
        val shortText = meta.ifBlank { "请尽快完成并提交" }
        val bigText = buildString {
            append(shortText)
            if (summary.isNotBlank()) {
                append("\n")
                append(summary)
            }
        }

        val notifId = 5000 + (taskId.hashCode() and 0x0fffffff) % 50000
        val notif = buildNotification(
            context = context,
            channelId = CHANNEL_DEADLINE,
            title = notifTitle,
            shortText = shortText,
            bigText = bigText,
            requestCode = notifId
        )
        nm.notify(notifId, notif)
        return true
    }

    fun showTestNotification(context: Context): Boolean {
        if (!canPostNotifications(context)) return false
        ensureChannels(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false

        val notif = buildNotification(
            context = context,
            channelId = CHANNEL_NEW_TASKS,
            title = "📌 拾务弹窗提醒已就绪",
            shortText = "后台提炼出新作业或临近截止时，将像这样立刻弹出通知！",
            bigText = "后台提炼出新作业或临近截止时，将像这样立刻弹出通知！点击通知可直接回到拾务时间线。",
            requestCode = 1999
        )
        nm.notify(1999, notif)
        return true
    }

    private fun buildNotification(
        context: Context,
        channelId: String,
        title: String,
        shortText: String,
        bigText: String,
        requestCode: Int
    ): Notification {
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_NEW_TASK
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val contentIntent = PendingIntent.getActivity(context, requestCode, launchIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }

        return builder
            .setSmallIcon(R.drawable.ic_stat_taskline)
            .setContentTitle(title)
            .setContentText(shortText)
            .setStyle(Notification.BigTextStyle().bigText(bigText))
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .setContentIntent(contentIntent)
            .build()
    }
}
