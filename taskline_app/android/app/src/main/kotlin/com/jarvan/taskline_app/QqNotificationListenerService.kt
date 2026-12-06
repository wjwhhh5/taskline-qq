package com.jarvan.taskline_app

import android.app.Notification
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.File
import java.util.concurrent.ConcurrentHashMap

object QqNotificationBridge {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    var liveSink: ((Map<String, Any>) -> Unit)? = null

    private const val QUEUE_FILE = "qq_captured_queue.jsonl"
    private const val MAX_QUEUE_LINES = 200
    private val fileLock = Any()

    fun appendAndEmit(context: Context, payload: Map<String, Any>) {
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
        val sink = liveSink
        if (sink != null) {
            mainHandler.post {
                try {
                    sink(payload)
                } catch (_: Throwable) {
                }
            }
        }
    }

    fun readQueue(context: Context): List<Map<String, Any>> {
        synchronized(fileLock) {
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
    }

    fun clearQueue(context: Context) {
        synchronized(fileLock) {
            try {
                val file = File(context.filesDir, QUEUE_FILE)
                if (file.exists()) file.writeText("")
            } catch (_: Throwable) {
            }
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
        private val IGNORED_PHRASES = listOf(
            "QQ正在后台运行",
            "正在后台运行",
            "语音通话中",
            "视频通话中",
            "正在下载",
            "正在上传",
            "新消息通知"
        )
        private val recentDedup = ConcurrentHashMap<String, Long>()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg !in QQ_PACKAGES) return

        val notification = sbn.notification ?: return
        // Ignore ongoing background status bar notifications
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras ?: return
        val rawTitle = (
            extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)
                ?: extras.getCharSequence(Notification.EXTRA_TITLE)
                ?: ""
            ).toString().trim()

        val extractedBody = extractFullBody(extras)
        if (extractedBody.isBlank()) return
        if (IGNORED_PHRASES.any { extractedBody.contains(it) || rawTitle.contains(it) }) return

        // Clean trailing count like "应用物理学24-1班 (3条新消息)"
        val chatName = rawTitle
            .replace(Regex("""\s*[（(]\d+条新?消息[)）]$"""), "")
            .ifBlank { "QQ消息" }

        // Parse optional "发送人: 正文" prefix common in QQ group notifications
        var sender = chatName
        var content = extractedBody
        val cleanForSplit = content
            .replace(Regex("""^\[有人@我\]\s*"""), "")
            .replace(Regex("""^\[全体成员\]\s*"""), "@全体成员 ")
            .replace(Regex("""^\[@\s*所有人\]\s*"""), "@全体成员 ")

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
            if (maybeSender.isNotEmpty() && rest.isNotEmpty() && !maybeSender.contains("http")) {
                sender = maybeSender
                content = rest
            } else {
                content = cleanForSplit
            }
        } else {
            content = cleanForSplit
        }

        val isAtAll = extractedBody.contains("全体成员") ||
            extractedBody.contains("有人@我") ||
            extractedBody.contains("@所有人")
        val hasAttachment = content.contains("[文件") ||
            content.contains("[图片") ||
            content.contains("[分享")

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

        val payload = mapOf<String, Any>(
            "id" to "qqnotif_${postTime}_${dedupKey.hashCode().and(0x7fffffff)}",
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
