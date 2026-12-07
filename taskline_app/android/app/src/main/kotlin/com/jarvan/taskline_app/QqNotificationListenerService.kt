package com.jarvan.taskline_app

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.File
import java.util.concurrent.ConcurrentHashMap

object QqNotificationBridge {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    var liveSink: ((Map<String, Any>) -> Unit)? = null
    @Volatile
    var isActivityForeground: Boolean = false

    private const val QUEUE_FILE = "qq_captured_queue.jsonl"
    private const val MAX_QUEUE_LINES = 200
    private val fileLock = Any()

    fun appendAndEmit(context: Context, payload: Map<String, Any>) {
        val sink = liveSink
        if (isActivityForeground && sink != null) {
            mainHandler.post {
                try {
                    sink(payload)
                } catch (_: Throwable) {
                }
            }
            return
        }

        synchronized(fileLock) {
            try {
                val file = File(context.filesDir, QUEUE_FILE)
                val json = JSONObject(payload).toString()
                file.appendText(json + "\n")
                val lines = file.readLines()
                if (lines.size > MAX_QUEUE_LINES) {
                    file.writeText(lines.takeLast(MAX_QUEUE_LINES).joinToString("\n") + "\n")
                }
            } catch (_: Throwable) {
            }
        }

        // Trigger native background DeepSeek extraction + system notification popup
        BackgroundTaskExtractor.scheduleDebounced(context.applicationContext)
    }

    fun takeQueueForBackground(context: Context): List<Map<String, Any>> {
        synchronized(fileLock) {
            val items = readQueueLocked(context)
            clearQueueLocked(context)
            return items
        }
    }

    fun requeueForRetry(context: Context, items: List<Map<String, Any>>) {
        if (items.isEmpty()) return
        synchronized(fileLock) {
            try {
                val existing = readQueueLocked(context)
                val combined = (items + existing).takeLast(MAX_QUEUE_LINES)
                val file = File(context.filesDir, QUEUE_FILE)
                val content = combined.joinToString("\n") { JSONObject(it).toString() }
                file.writeText(if (content.isEmpty()) "" else "$content\n")
            } catch (_: Throwable) {
            }
        }
    }

    fun notifyBackgroundResultsReady() {
        val sink = liveSink ?: return
        mainHandler.post {
            try {
                sink(mapOf("_eventType" to "bg_extracted_ready"))
            } catch (_: Throwable) {
            }
        }
    }

    fun readQueue(context: Context): List<Map<String, Any>> {
        synchronized(fileLock) {
            return readQueueLocked(context)
        }
    }

    fun clearQueue(context: Context) {
        synchronized(fileLock) {
            clearQueueLocked(context)
        }
    }

    private fun readQueueLocked(context: Context): List<Map<String, Any>> {
        val file = File(context.filesDir, QUEUE_FILE)
        if (!file.exists()) return emptyList()
        val out = mutableListOf<Map<String, Any>>()
        try {
            for (line in file.readLines()) {
                val trimmed = line.trim()
                if (trimmed.isEmpty()) continue
                val obj = JSONObject(trimmed)
                val map = mutableMapOf<String, Any>()
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    map[k] = obj.get(k)
                }
                out.add(map)
            }
        } catch (_: Throwable) {
        }
        return out
    }

    private fun clearQueueLocked(context: Context) {
        try {
            val file = File(context.filesDir, QUEUE_FILE)
            if (file.exists()) file.writeText("")
        } catch (_: Throwable) {
        }
    }
}

class QqNotificationListenerService : NotificationListenerService() {
    companion object {
        private val QQ_PACKAGES = setOf(
            "com.tencent.mobileqq",
            "com.tencent.tim",
            "com.tencent.qqlite",
            "com.tencent.minihd.qq"
        )
        private val WECHAT_PACKAGES = setOf(
            "com.tencent.mm"
        )
        private val MONITORED_PACKAGES = QQ_PACKAGES + WECHAT_PACKAGES

        private val IGNORED_PHRASES = listOf(
            "QQ正在后台运行",
            "微信正在后台运行",
            "微信正在运行",
            "正在后台运行",
            "语音通话中",
            "视频通话中",
            "正在进行语音通话",
            "正在进行视频通话",
            "邀请你进行语音通话",
            "邀请你进行视频通话",
            "正在下载",
            "正在上传",
            "新消息通知",
            "已登录Windows",
            "已登录Mac",
            "已登录iPad",
            "桌面微信已登录"
        )
        private val EXACT_IGNORED_BODIES = setOf(
            "你收到了一条消息",
            "收到一条消息",
            "发来一条消息",
            "你收到了一条新消息",
            "新消息"
        )
        private val recentDedup = ConcurrentHashMap<String, Long>()

        @Volatile
        var isListenerConnected: Boolean = false

        fun isNotificationServiceEnabled(context: Context): Boolean {
            return try {
                val cn = ComponentName(context, QqNotificationListenerService::class.java)
                val flat = Settings.Secure.getString(
                    context.contentResolver,
                    "enabled_notification_listeners"
                ) ?: return false
                flat.split(":").any { item ->
                    val parsed = ComponentName.unflattenFromString(item)
                    parsed != null &&
                        parsed.packageName == cn.packageName &&
                        parsed.className == cn.className
                }
            } catch (_: Throwable) {
                false
            }
        }

        fun requestRebindSafely(context: Context): Boolean {
            val appCtx = context.applicationContext
            if (!isNotificationServiceEnabled(appCtx)) {
                return false
            }
            if (isListenerConnected) {
                return true
            }
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
                return false
            }
            return try {
                requestRebind(ComponentName(appCtx, QqNotificationListenerService::class.java))
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        isListenerConnected = true
        try {
            KeepAliveForegroundService.startIfEnabled(applicationContext)
        } catch (_: Throwable) {
        }
    }

    override fun onListenerDisconnected() {
        isListenerConnected = false
        super.onListenerDisconnected()
        try {
            requestRebindSafely(applicationContext)
        } catch (_: Throwable) {
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg !in MONITORED_PACKAGES) return

        val notification = sbn.notification ?: return
        // Ignore ongoing background status bar notifications
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras ?: return
        val isWechat = pkg in WECHAT_PACKAGES
        val source = if (isWechat) "wechat" else "qq"

        val rawTitle = (
            extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)
                ?: extras.getCharSequence(Notification.EXTRA_TITLE)
                ?: ""
            ).toString().trim()

        val extractedBody = extractFullBody(extras)
        if (extractedBody.isBlank()) return
        if (EXACT_IGNORED_BODIES.contains(extractedBody)) return
        if (IGNORED_PHRASES.any { extractedBody.contains(it) || rawTitle.contains(it) }) return

        // Clean trailing count like "应用物理学24-1班 (3条新消息)" or WeChat's "课程群 (5条)"
        val chatName = rawTitle
            .replace(Regex("""\s*[（(]\d+条新?消息[)）]$"""), "")
            .replace(Regex("""\s*[（(]\d+条[)）]$"""), "")
            .ifBlank { if (isWechat) "微信消息" else "QQ消息" }

        // Parse optional WeChat/QQ prefixes like "[3条]", "[有人@我]", "[群公告]" and "发送人: 正文"
        var sender = chatName
        var content = extractedBody
        val isGroupAnnouncement = extractedBody.contains("[群公告]")
        val cleanForSplit = content
            .replace(Regex("""^\[\d+条\]\s*"""), "")
            .replace(Regex("""^\[有人@[我你]\]\s*"""), "")
            .replace(Regex("""^\[\d+条\]\s*"""), "")
            .replace(Regex("""^\[全体成员\]\s*"""), "@全体成员 ")
            .replace(Regex("""^\[@\s*所有人\]\s*"""), "@所有人 ")
            .replace(Regex("""^\[群公告\]\s*"""), "[群公告] ")

        val colonIdx = cleanForSplit.indexOf(':')
        val cnColonIdx = cleanForSplit.indexOf('：')
        val splitIdx = when {
            colonIdx in 1..20 && (cnColonIdx == -1 || colonIdx < cnColonIdx) -> colonIdx
            cnColonIdx in 1..20 -> cnColonIdx
            else -> -1
        }
        if (splitIdx > 0) {
            val maybeSender = cleanForSplit.substring(0, splitIdx).trim()
            val rest = cleanForSplit.substring(splitIdx + 1).trim()
            if (maybeSender.isNotEmpty() &&
                rest.isNotEmpty() &&
                !maybeSender.contains("http") &&
                !maybeSender.startsWith("[群公告]")
            ) {
                sender = maybeSender
                content = rest
            } else {
                content = cleanForSplit
            }
        } else {
            content = cleanForSplit
        }

        val isAtAll = isGroupAnnouncement ||
            extractedBody.contains("全体成员") ||
            extractedBody.contains("有人@我") ||
            extractedBody.contains("有人@你") ||
            extractedBody.contains("@所有人")
        val hasAttachment = content.contains("[文件") ||
            content.contains("[图片") ||
            content.contains("[分享") ||
            content.contains("[链接") ||
            content.contains("[小程序")

        val postTime = if (sbn.postTime > 0) sbn.postTime else System.currentTimeMillis()
        val dedupKey = "$pkg|$chatName|$sender|${content.take(48)}"
        val now = System.currentTimeMillis()
        val prev = recentDedup[dedupKey]
        if (prev != null && (now - prev) < 6000L) {
            return
        }
        recentDedup[dedupKey] = now
        if (recentDedup.size > 200) {
            recentDedup.entries.removeIf { now - it.value > 60_000L }
        }

        val idPrefix = if (isWechat) "wxnotif" else "qqnotif"
        val payload = mapOf<String, Any>(
            "id" to "${idPrefix}_${postTime}_${dedupKey.hashCode().and(0x7fffffff)}",
            "source" to source,
            "packageName" to pkg,
            "chatName" to chatName,
            "sender" to sender,
            "content" to content,
            "rawText" to extractedBody,
            "timestampMs" to postTime,
            "isAtAll" to isAtAll,
            "hasAttachment" to hasAttachment
        )
        QqNotificationBridge.appendAndEmit(applicationContext, payload)
    }

    private fun extractFullBody(extras: Bundle): String {
        // 1. Check MessagingStyle messages array (Android 7+)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val parcelables = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
            if (parcelables != null && parcelables.isNotEmpty()) {
                val last = parcelables.lastOrNull() as? Bundle
                val text = last?.getCharSequence("text")?.toString()?.trim().orEmpty()
                val sender = last?.getCharSequence("sender")?.toString()?.trim().orEmpty()
                if (text.isNotEmpty()) {
                    return if (sender.isNotEmpty() && !text.startsWith("$sender:")) {
                        "$sender: $text"
                    } else {
                        text
                    }
                }
            }
        }

        // 2. Expanded big text
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
        if (!bigText.isNullOrEmpty()) return bigText

        // 3. InboxStyle text lines
        val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
        if (lines != null && lines.isNotEmpty()) {
            val lastLine = lines.lastOrNull()?.toString()?.trim()
            if (!lastLine.isNullOrEmpty()) return lastLine
        }

        // 4. Standard text
        return extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
    }
}
