package com.jarvan.taskline_app

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

data class ReminderTaskSpec(
    val taskId: String,
    val title: String,
    val summary: String,
    val dueLabel: String,
    val chatName: String,
    val dueMillis: Long
)

data class ScheduledReminderEntry(
    val taskId: String,
    val title: String,
    val summary: String,
    val dueLabel: String,
    val chatName: String,
    val dueMillis: Long,
    val triggerMillis: Long,
    val leadText: String
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("taskId", taskId)
        put("title", title)
        put("summary", summary)
        put("dueLabel", dueLabel)
        put("chatName", chatName)
        put("dueMillis", dueMillis)
        put("triggerMillis", triggerMillis)
        put("leadText", leadText)
    }

    companion object {
        fun fromJson(obj: JSONObject): ScheduledReminderEntry? {
            val taskId = obj.optString("taskId", "").trim()
            val title = obj.optString("title", "").trim()
            val dueMillis = obj.optLong("dueMillis", 0L)
            val triggerMillis = obj.optLong("triggerMillis", 0L)
            if (taskId.isEmpty() || title.isEmpty() || dueMillis <= 0L || triggerMillis <= 0L) {
                return null
            }
            return ScheduledReminderEntry(
                taskId = taskId,
                title = title,
                summary = obj.optString("summary", ""),
                dueLabel = obj.optString("dueLabel", ""),
                chatName = obj.optString("chatName", ""),
                dueMillis = dueMillis,
                triggerMillis = triggerMillis,
                leadText = obj.optString("leadText", "即将截止")
            )
        }
    }
}

object DeadlineReminderScheduler {
    private const val PREFS_NAME = "taskline_deadline_reminders"
    private const val KEY_ENTRIES = "scheduled_entries_json"
    private const val ACTION_DEADLINE_ALARM = "com.jarvan.taskline_app.ACTION_DEADLINE_REMINDER"
    private const val TEST_TASK_ID = "__test_deadline_alarm__"

    private val lock = Any()

    fun syncReminders(
        context: Context,
        tasks: List<ReminderTaskSpec>,
        enabled: Boolean,
        leadMinutes: Int
    ): Int {
        synchronized(lock) {
            val appCtx = context.applicationContext
            // 1. Cancel all previously registered alarms
            val previous = loadEntries(appCtx)
            for (old in previous) {
                cancelAlarm(appCtx, old.taskId)
            }

            if (!enabled || leadMinutes <= 0) {
                saveEntries(appCtx, emptyList())
                return 0
            }

            val now = System.currentTimeMillis()
            val scheduled = mutableListOf<ScheduledReminderEntry>()

            for (task in tasks) {
                val entry = buildEntryForTask(task, leadMinutes, now) ?: continue
                if (scheduleEntryAlarm(appCtx, entry)) {
                    scheduled.add(entry)
                }
            }

            saveEntries(appCtx, scheduled)
            return scheduled.size
        }
    }

    fun scheduleAdditionalTasks(
        context: Context,
        tasks: List<ReminderTaskSpec>,
        leadMinutes: Int
    ): Int {
        if (tasks.isEmpty() || leadMinutes <= 0) return 0
        synchronized(lock) {
            val appCtx = context.applicationContext
            val now = System.currentTimeMillis()
            val existing = loadEntries(appCtx)
                .filter { it.triggerMillis > now }
                .associateBy { it.taskId }
                .toMutableMap()

            var added = 0
            for (task in tasks) {
                val entry = buildEntryForTask(task, leadMinutes, now) ?: continue
                cancelAlarm(appCtx, entry.taskId)
                if (scheduleEntryAlarm(appCtx, entry)) {
                    existing[entry.taskId] = entry
                    added++
                }
            }
            saveEntries(appCtx, existing.values.toList())
            return added
        }
    }

    fun scheduleTestReminderInSeconds(context: Context, seconds: Int = 10): Long {
        val appCtx = context.applicationContext
        val triggerAt = System.currentTimeMillis() + seconds.coerceAtLeast(3) * 1000L
        val intent = Intent(appCtx, DeadlineReminderReceiver::class.java).apply {
            action = ACTION_DEADLINE_ALARM
            putExtra("isTest", true)
            putExtra("taskId", TEST_TASK_ID)
            putExtra("title", "近代物理实验报告（定时测试）")
            putExtra("summary", "这是一条真实的 Android 定时闹钟弹窗测试，即使锁屏或关闭 App 也会准时弹出！")
            putExtra("dueLabel", "10秒测试")
            putExtra("chatName", "拾务定时引擎")
            putExtra("leadText", "还有 1 小时截止")
        }
        val pi = pendingIntentFor(appCtx, TEST_TASK_ID, intent)
        scheduleRawAlarm(appCtx, triggerAt, pi)
        return triggerAt
    }

    fun rescheduleAllFromDisk(context: Context) {
        synchronized(lock) {
            val appCtx = context.applicationContext
            val now = System.currentTimeMillis()
            val entries = loadEntries(appCtx).filter { it.triggerMillis > now + 2_000L }
            val active = mutableListOf<ScheduledReminderEntry>()
            for (entry in entries) {
                if (scheduleEntryAlarm(appCtx, entry)) {
                    active.add(entry)
                }
            }
            saveEntries(appCtx, active)
        }
    }

    fun scheduledCount(context: Context): Int {
        synchronized(lock) {
            val now = System.currentTimeMillis()
            return loadEntries(context.applicationContext).count { it.triggerMillis > now }
        }
    }

    fun canScheduleExactAlarms(context: Context): Boolean {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            am.canScheduleExactAlarms()
        } else {
            true
        }
    }

    fun parseIsoToMillis(raw: String?): Long? {
        val s = raw?.trim().orEmpty()
        if (s.isEmpty() || s == "null") return null
        val patterns = listOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd"
        )
        for (p in patterns) {
            try {
                val sdf = SimpleDateFormat(p, Locale.US)
                sdf.isLenient = false
                sdf.timeZone = TimeZone.getDefault()
                val date = sdf.parse(s)
                if (date != null) return date.time
            } catch (_: Throwable) {
            }
        }
        return null
    }

    private fun buildEntryForTask(
        task: ReminderTaskSpec,
        leadMinutes: Int,
        now: Long
    ): ScheduledReminderEntry? {
        if (task.dueMillis <= now + 60_000L) return null

        val primaryTrigger = task.dueMillis - leadMinutes * 60_000L
        if (primaryTrigger > now + 5_000L) {
            return ScheduledReminderEntry(
                taskId = task.taskId,
                title = task.title,
                summary = task.summary,
                dueLabel = task.dueLabel,
                chatName = task.chatName,
                dueMillis = task.dueMillis,
                triggerMillis = primaryTrigger,
                leadText = "还有 ${formatLeadDuration(leadMinutes)} 截止"
            )
        }

        // If the configured lead window already passed, schedule a last-call reminder 15 min before due
        val fallbackTrigger = task.dueMillis - 15 * 60_000L
        if (fallbackTrigger > now + 5_000L) {
            return ScheduledReminderEntry(
                taskId = task.taskId,
                title = task.title,
                summary = task.summary,
                dueLabel = task.dueLabel,
                chatName = task.chatName,
                dueMillis = task.dueMillis,
                triggerMillis = fallbackTrigger,
                leadText = "还有 15 分钟截止"
            )
        }

        return null
    }

    private fun formatLeadDuration(minutes: Int): String {
        return when {
            minutes >= 1440 && minutes % 1440 == 0 -> "${minutes / 1440} 天"
            minutes >= 60 && minutes % 60 == 0 -> "${minutes / 60} 小时"
            minutes > 60 -> "${minutes / 60} 小时 ${minutes % 60} 分钟"
            else -> "$minutes 分钟"
        }
    }

    private fun scheduleEntryAlarm(context: Context, entry: ScheduledReminderEntry): Boolean {
        val intent = Intent(context, DeadlineReminderReceiver::class.java).apply {
            action = ACTION_DEADLINE_ALARM
            putExtra("isTest", false)
            putExtra("taskId", entry.taskId)
            putExtra("title", entry.title)
            putExtra("summary", entry.summary)
            putExtra("dueLabel", entry.dueLabel)
            putExtra("chatName", entry.chatName)
            putExtra("leadText", entry.leadText)
        }
        val pi = pendingIntentFor(context, entry.taskId, intent)
        return scheduleRawAlarm(context, entry.triggerMillis, pi)
    }

    private fun scheduleRawAlarm(context: Context, triggerAtMillis: Long, pi: PendingIntent): Boolean {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return false
        return try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
                    if (am.canScheduleExactAlarms()) {
                        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                    } else {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                    }
                }
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.M -> {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                }
                else -> {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                }
            }
            true
        } catch (_: SecurityException) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                }
                true
            } catch (_: Throwable) {
                false
            }
        } catch (_: Throwable) {
            false
        }
    }

    private fun cancelAlarm(context: Context, taskId: String) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val intent = Intent(context, DeadlineReminderReceiver::class.java).apply {
            action = ACTION_DEADLINE_ALARM
        }
        val pi = pendingIntentFor(context, taskId, intent)
        try {
            am.cancel(pi)
        } catch (_: Throwable) {
        }
    }

    private fun pendingIntentFor(context: Context, taskId: String, intent: Intent): PendingIntent {
        val reqCode = 30000 + (taskId.hashCode() and 0x0fffffff) % 60000
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getBroadcast(context, reqCode, intent, flags)
    }

    private fun loadEntries(context: Context): List<ScheduledReminderEntry> {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_ENTRIES, null) ?: return emptyList()
        val out = mutableListOf<ScheduledReminderEntry>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                ScheduledReminderEntry.fromJson(obj)?.let(out::add)
            }
        } catch (_: Throwable) {
        }
        return out
    }

    private fun saveEntries(context: Context, entries: List<ScheduledReminderEntry>) {
        val arr = JSONArray()
        for (e in entries) {
            arr.put(e.toJson())
        }
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_ENTRIES, arr.toString())
            .apply()
    }
}

class DeadlineReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        val isTest = intent.getBooleanExtra("isTest", false)
        val taskId = intent.getStringExtra("taskId") ?: return
        val title = intent.getStringExtra("title") ?: return
        val summary = intent.getStringExtra("summary") ?: ""
        val dueLabel = intent.getStringExtra("dueLabel") ?: ""
        val chatName = intent.getStringExtra("chatName") ?: ""
        val leadText = intent.getStringExtra("leadText") ?: "即将截止"

        if (!isTest && isTaskCompletedOrRemoved(context, taskId)) {
            return
        }

        TaskNotificationHelper.showDeadlineReminderNotification(
            context = context,
            taskId = taskId,
            title = title,
            summary = summary,
            dueLabel = dueLabel,
            chatName = chatName,
            leadText = leadText
        )
    }

    private fun isTaskCompletedOrRemoved(context: Context, taskId: String): Boolean {
        try {
            val stateFile = File(context.filesDir, "taskline_state.json")
            if (!stateFile.exists()) return false
            val root = JSONObject(stateFile.readText())
            val tasks = root.optJSONArray("tasks") ?: return false
            for (i in 0 until tasks.length()) {
                val t = tasks.optJSONObject(i) ?: continue
                if (t.optString("id") == taskId) {
                    return t.optBoolean("isCompleted", false)
                }
            }
            // Task might still be waiting in bg_extracted_tasks.jsonl before Flutter merged it
            val bgFile = File(context.filesDir, "bg_extracted_tasks.jsonl")
            if (bgFile.exists()) {
                for (line in bgFile.readLines()) {
                    val trimmed = line.trim()
                    if (trimmed.isEmpty()) continue
                    val t = JSONObject(trimmed)
                    if (t.optString("id") == taskId) {
                        return t.optBoolean("isCompleted", false)
                    }
                }
            }
            return true
        } catch (_: Throwable) {
            return false
        }
    }
}

class BootCompletedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON"
        ) {
            try {
                DeadlineReminderScheduler.rescheduleAllFromDisk(context)
            } catch (_: Throwable) {
            }
            try {
                QqNotificationListenerService.requestRebindSafely(context)
            } catch (_: Throwable) {
            }
            try {
                KeepAliveForegroundService.startIfEnabled(context)
            } catch (_: Throwable) {
            }
        }
    }
}
