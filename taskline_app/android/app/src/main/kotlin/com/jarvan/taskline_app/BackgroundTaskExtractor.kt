package com.jarvan.taskline_app

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

object BackgroundTaskExtractor {
    private const val STATE_FILE = "taskline_state.json"
    private const val BG_TASKS_FILE = "bg_extracted_tasks.jsonl"
    private const val BG_INBOX_FILE = "bg_processed_inbox.jsonl"
    private const val MAX_BG_LINES = 200

    private val scheduler = Executors.newSingleThreadScheduledExecutor()
    private val bgFileLock = Any()
    private val debounceLock = Any()
    private var pendingFuture: ScheduledFuture<*>? = null

    private val weekdays = arrayOf("", "周日", "周一", "周二", "周三", "周四", "周五", "周六")

    fun scheduleDebounced(context: Context, delayMs: Long = 2000L) {
        val appCtx = context.applicationContext
        synchronized(debounceLock) {
            pendingFuture?.cancel(false)
            pendingFuture = scheduler.schedule(
                { runExtractionCycle(appCtx) },
                delayMs,
                TimeUnit.MILLISECONDS
            )
        }
    }

    fun drainExtractedTasks(context: Context): List<Map<String, Any?>> {
        return readAndClearJsonl(context, BG_TASKS_FILE)
    }

    fun drainProcessedInbox(context: Context): List<Map<String, Any?>> {
        return readAndClearJsonl(context, BG_INBOX_FILE)
    }

    private fun runExtractionCycle(context: Context) {
        // If Flutter activity is currently visible in foreground, let Dart handle live UI extraction
        if (QqNotificationBridge.isActivityForeground && QqNotificationBridge.liveSink != null) {
            return
        }

        val stateSnapshot = readStateSnapshot(context) ?: return
        val canCallDirect = stateSnapshot.apiKey.isNotBlank()
        val canCallCloud = stateSnapshot.useCloudAi &&
            stateSnapshot.cloudSyncUrl.isNotBlank() &&
            stateSnapshot.cloudAiToken.length >= 6
        if (!stateSnapshot.autoExtract || (!canCallDirect && !canCallCloud)) {
            return
        }

        // Atomically claim queued notifications so Flutter won't double-process them
        val batch = QqNotificationBridge.takeQueueForBackground(context)
        if (batch.isEmpty()) return

        val blockedKeywords = stateSnapshot.blockedKeywords
        val actionable = mutableListOf<Map<String, Any>>()
        val skippedInbox = mutableListOf<JSONObject>()

        for (item in batch) {
            val chatName = (item["chatName"] ?: "").toString()
            if (blockedKeywords.any { kw -> kw.isNotBlank() && chatName.contains(kw) }) {
                continue
            }
            val content = (item["content"] ?: "").toString().trim()
            val isAtAll = item["isAtAll"] == true
            val hasAttachment = item["hasAttachment"] == true
            if (content.length < 4 && !isAtAll && !hasAttachment) {
                skippedInbox.add(
                    JSONObject(item).apply {
                        put("processed", true)
                        put("extractResultNote", "后台跳过短消息")
                    }
                )
                continue
            }
            actionable.add(item)
        }

        if (skippedInbox.isNotEmpty()) {
            appendJsonl(context, BG_INBOX_FILE, skippedInbox)
        }

        if (actionable.isEmpty()) {
            QqNotificationBridge.notifyBackgroundResultsReady()
            return
        }

        try {
            val newTasks = callDeepSeek(stateSnapshot, actionable)

            val resultNote = if (newTasks.isNotEmpty()) {
                "后台 DeepSeek 新增 ${newTasks.size} 条"
            } else {
                "后台 DeepSeek 判定无待办"
            }

            val processedInbox = actionable.map { item ->
                JSONObject(item).apply {
                    put("processed", true)
                    put("extractResultNote", resultNote)
                }
            }
            appendJsonl(context, BG_INBOX_FILE, processedInbox)

            if (newTasks.isNotEmpty()) {
                appendJsonl(context, BG_TASKS_FILE, newTasks.map { it.taskJson })

                if (stateSnapshot.notifyOnNewTask) {
                    TaskNotificationHelper.showNewTasksNotification(
                        context = context,
                        tasks = newTasks.map {
                            NewTaskNotifItem(
                                id = it.id,
                                title = it.title,
                                summary = it.summary,
                                dueLabel = it.dueLabel,
                                chatName = it.chatName
                            )
                        }
                    )
                }

                if (stateSnapshot.deadlineReminderEnabled) {
                    val reminderSpecs = newTasks.mapNotNull { t ->
                        val dueMs = DeadlineReminderScheduler.parseIsoToMillis(t.dueDateIso)
                            ?: return@mapNotNull null
                        ReminderTaskSpec(
                            taskId = t.id,
                            title = t.title,
                            summary = t.summary,
                            dueLabel = t.dueLabel,
                            chatName = t.chatName,
                            dueMillis = dueMs
                        )
                    }
                    if (reminderSpecs.isNotEmpty()) {
                        DeadlineReminderScheduler.scheduleAdditionalTasks(
                            context = context,
                            tasks = reminderSpecs,
                            leadMinutes = stateSnapshot.deadlineReminderMinutes
                        )
                    }
                }
            }

            QqNotificationBridge.notifyBackgroundResultsReady()
        } catch (_: Throwable) {
            // Network error / offline: put actionable items back into queue so nothing is lost
            QqNotificationBridge.requeueForRetry(context, actionable)
        }
    }

    private fun callDeepSeek(
        snap: LocalStateSnapshot,
        notifications: List<Map<String, Any>>
    ): List<ExtractedTaskBundle> {
        val calendarHint = buildCalendarHint()

        val existingTitles = snap.uncompletedTitles
            .take(30)
            .joinToString("\n")

        val useCloudProxy = snap.apiKey.isBlank() &&
            snap.useCloudAi &&
            snap.cloudSyncUrl.isNotBlank() &&
            snap.cloudAiToken.length >= 6

        val msgArray = JSONArray()
        val isoFormatter = SimpleDateFormat("yyyy-MM-dd'T'HH:mm", Locale.US)
        for (i in notifications.indices) {
            val n = notifications[i]
            val tsMs = (n["timestampMs"] as? Number)?.toLong() ?: System.currentTimeMillis()
            val src = resolveSource(n)
            val platformLabel = if (src == "wechat") "微信" else "QQ"
            val chat = (n["chatName"] ?: "${platformLabel}消息").toString()
            val sender = (n["sender"] ?: "").toString().ifBlank { chat }
            val rawContent = (n["content"] ?: "").toString()
            val safeContent = if (useCloudProxy) redactSensitive(rawContent) else rawContent
            val clipped = if (safeContent.length <= 340) safeContent else safeContent.substring(0, 340) + "…"
            msgArray.put(
                JSONObject().apply {
                    put("idx", i)
                    put("platform", if (useCloudProxy) src else platformLabel)
                    put("chat", chat)
                    put("sender", sender)
                    put("time", isoFormatter.format(Date(tsMs)))
                    put("isAtAll", n["isAtAll"] == true)
                    put("hasAttachment", n["hasAttachment"] == true)
                    put("text", clipped)
                }
            )
        }

        val reqBody: JSONObject
        val endpoint: String
        val bearerToken: String

        if (useCloudProxy) {
            val existingArr = JSONArray()
            for (t in snap.uncompletedTitles.take(30)) {
                existingArr.put(t.removePrefix("- "))
            }
            reqBody = JSONObject().apply {
                put("calendarHint", calendarHint)
                put("existingTitles", existingArr)
                put("messages", msgArray)
            }
            endpoint = "${snap.cloudSyncUrl.trimEnd('/')}/api/extract"
            bearerToken = snap.cloudAiToken
        } else {
            val systemPrompt = """
你是面向大学生的 QQ / 微信待办时间线提炼助手。
未来14天日期对照表（请严格按此换算“明天/本周五/下周三”等相对时间）：
$calendarHint

请从提供的 QQ / 微信通知消息中，提炼出**需要用户关注或行动的新待办/作业/实验/考试/报名/截止日程**。

规则：
1. 严格忽略闲聊、广告、拼单、无意义表情，以及「已有待办列表」中已经涵盖的同一件事。
2. 同一件事的多条提醒请合并为 1 条任务；如果新消息是改期或补充要求，请提取为更新任务。
3. 如果全都是无关闲聊，请返回 {"tasks": []}。
4. 如果某条群通知包含 `@全体成员`、`@所有人` 或 `[群公告]`，且内容仅为 `[图片]`、`[文件]`、`[链接]` 或 `[小程序]`（通知栏看不到原图/附件），请生成一条提醒卡片（例如「查看【群名】发布的图片/文件通知」），优先级设为 normal，提醒用户去对应软件核对。
5. 必须严格输出合法 JSON 对象，格式如下（不要输出多余解释）：
{
  "tasks": [
    {
      "title": "简明任务标题（不超过28字，包含课程或事项名）",
      "summary": "具体要求、地点、提交方式等（不超过120字）",
      "dueDate": "YYYY-MM-DDTHH:MM 或 null",
      "dueLabel": "简短截止标签，如 明天 18:00 / 12月12日 / 持续跟进",
      "category": "homework|lab|exam|internship|life|event|notice|other",
      "priority": "urgent|normal|low",
      "sourceIndices": [0]
    }
  ]
}
            """.trimIndent()

            val userPrompt = """
已有待办列表（请勿重复提取相同事项）：
${existingTitles.ifBlank { "（无）" }}

待分析的 QQ / 微信消息：
${msgArray}
            """.trimIndent()

            reqBody = JSONObject().apply {
                put("model", snap.model)
                put("temperature", 0.15)
                put("response_format", JSONObject().put("type", "json_object"))
                put(
                    "messages",
                    JSONArray().apply {
                        put(JSONObject().put("role", "system").put("content", systemPrompt))
                        put(JSONObject().put("role", "user").put("content", userPrompt))
                    }
                )
            }
            endpoint = buildChatCompletionsUrl(snap.baseUrl)
            bearerToken = snap.apiKey
        }

        val conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 20_000
            readTimeout = 45_000
            doOutput = true
            setRequestProperty("User-Agent", "TaskLineApp/1.0")
            setRequestProperty("Content-Type", "application/json; charset=UTF-8")
            setRequestProperty("Authorization", "Bearer $bearerToken")
        }

        try {
            conn.outputStream.use { os ->
                os.write(reqBody.toString().toByteArray(Charsets.UTF_8))
                os.flush()
            }

            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() }
            if (code !in 200..299) {
                throw IllegalStateException("AI HTTP $code: ${body.take(160)}")
            }

            val jsonObj = if (useCloudProxy) {
                JSONObject(body)
            } else {
                val parsed = JSONObject(body)
                val content = parsed
                    .getJSONArray("choices")
                    .getJSONObject(0)
                    .getJSONObject("message")
                    .getString("content")
                JSONObject(extractJsonObject(content))
            }
            val rawTasks = jsonObj.optJSONArray("tasks") ?: return emptyList()

            val fullIsoFmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", Locale.US)
            val out = mutableListOf<ExtractedTaskBundle>()
            val nowMs = System.currentTimeMillis()

            for (i in 0 until rawTasks.length()) {
                val item = rawTasks.optJSONObject(i) ?: continue
                val title = item.optString("title", "").trim()
                if (title.isEmpty()) continue

                val indices = mutableListOf<Int>()
                val rawIndices = item.optJSONArray("sourceIndices")
                if (rawIndices != null) {
                    for (j in 0 until rawIndices.length()) {
                        val idx = rawIndices.optInt(j, -1)
                        if (idx in notifications.indices) indices.add(idx)
                    }
                }
                if (indices.isEmpty()) indices.add(0)

                val primary = notifications[indices.first()]
                val primarySource = resolveSource(primary)
                val primaryPlatform = if (primarySource == "wechat") "微信" else "QQ"
                val primaryChat = (primary["chatName"] ?: "${primaryPlatform}消息").toString()
                val primarySender = (primary["sender"] ?: primaryChat).toString().ifBlank { primaryChat }
                val primaryTs = (primary["timestampMs"] as? Number)?.toLong() ?: nowMs
                val primaryContent = (primary["content"] ?: "").toString()

                val msgFp = buildCandidateFingerprint(primarySource, primaryChat, primaryTs, primaryContent)
                val fp = "ai:$msgFp:${kotlin.math.abs(title.hashCode())}"
                if (snap.dismissedFingerprints.contains(fp) || snap.existingFingerprints.contains(fp)) {
                    continue
                }

                val dueRaw = if (item.isNull("dueDate")) null else item.optString("dueDate", "").trim()
                val dueDateIso = if (!dueRaw.isNullOrEmpty() && dueRaw != "null") dueRaw else null
                val dueLabel = item.optString("dueLabel", "待确认时间").trim().ifBlank { "待确认时间" }
                val summary = item.optString("summary", "").trim()
                val category = item.optString("category", "other").trim().ifBlank { "other" }
                val priority = item.optString("priority", "normal").trim().ifBlank { "normal" }

                val evidences = JSONArray()
                for (idx in indices) {
                    val src = notifications[idx]
                    val sSource = resolveSource(src)
                    val sChat = (src["chatName"] ?: if (sSource == "wechat") "微信消息" else "QQ消息").toString()
                    val sSender = (src["sender"] ?: sChat).toString().ifBlank { sChat }
                    val sTs = (src["timestampMs"] as? Number)?.toLong() ?: nowMs
                    val sText = (src["content"] ?: "").toString()
                    evidences.put(
                        JSONObject().apply {
                            put("source", sSource)
                            put("chatName", sChat)
                            put("chatId", sChat)
                            put("sender", sSender)
                            put("timestamp", fullIsoFmt.format(Date(sTs)))
                            put("content", sText)
                        }
                    )
                }

                val taskId = "ai_bg_${nowMs}_${out.size}"
                val taskJson = JSONObject().apply {
                    put("id", taskId)
                    put("title", title)
                    put("summary", summary)
                    put("source", primarySource)
                    put("chatName", primaryChat)
                    put("chatId", primaryChat)
                    put("sender", primarySender)
                    if (dueDateIso != null) {
                        put("dueDate", dueDateIso)
                    } else {
                        put("dueDate", JSONObject.NULL)
                    }
                    put("dueLabel", dueLabel)
                    put("messageTime", fullIsoFmt.format(Date(primaryTs)))
                    put("category", category)
                    put("priority", priority)
                    put("isCompleted", false)
                    put("completedAt", JSONObject.NULL)
                    put("notes", "")
                    put("evidences", evidences)
                    put("extractedByAi", true)
                    put("fingerprint", fp)
                }

                out.add(
                    ExtractedTaskBundle(
                        id = taskId,
                        title = title,
                        summary = summary,
                        dueDateIso = dueDateIso,
                        dueLabel = dueLabel,
                        chatName = primaryChat,
                        taskJson = taskJson
                    )
                )
            }

            return out
        } finally {
            conn.disconnect()
        }
    }

    private fun resolveSource(notification: Map<String, Any>): String {
        val explicit = (notification["source"] ?: "").toString().trim().lowercase(Locale.US)
        if (explicit == "wechat" || explicit == "qq") return explicit
        val pkg = (notification["packageName"] ?: "").toString().trim()
        return if (pkg == "com.tencent.mm") "wechat" else "qq"
    }

    private fun buildCandidateFingerprint(source: String, chatId: String, tsMs: Long, content: String): String {
        val dayKey = tsMs / 86_400_000L
        val normalized = content
            .replace(Regex("""\s+"""), "")
            .replace(Regex("""[^\u4e00-\u9fa5a-zA-Z0-9]"""), "")
        val head = if (normalized.length > 26) normalized.substring(0, 26) else normalized
        return "$source:$chatId:$dayKey:$head"
    }

    private fun buildCalendarHint(): String {
        val cal = Calendar.getInstance()
        val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val entries = mutableListOf<String>()
        for (i in 0 until 14) {
            val tag = when (i) {
                0 -> "(今天)"
                1 -> "(明天)"
                else -> ""
            }
            val wd = weekdays[cal.get(Calendar.DAY_OF_WEEK)]
            entries.add("${sdf.format(cal.time)} $wd$tag")
            cal.add(Calendar.DAY_OF_YEAR, 1)
        }
        return entries.joinToString("，")
    }

    private fun buildChatCompletionsUrl(baseUrl: String): String {
        val trimmed = baseUrl.trim().trimEnd('/')
        return if (trimmed.endsWith("/chat/completions")) {
            trimmed
        } else {
            "$trimmed/chat/completions"
        }
    }

    private fun redactSensitive(text: String): String {
        var out = text.replace(Regex("""(?<!\d)(1[3-9]\d)\d{4}(\d{4})(?!\d)"""), "$1****$2")
        out = out.replace(Regex("""(?<!\d)(\d{4})\d{10,12}([0-9Xx]{2})(?!\d)"""), "$1************$2")
        out = out.replace(Regex("""([a-zA-Z0-9_.+-]{2})[a-zA-Z0-9_.+-]*(@[a-zA-Z0-9-]+\.[a-zA-Z0-9-.]+)"""), "$1***$2")
        return out
    }

    private fun extractJsonObject(raw: String): String {
        val start = raw.indexOf('{')
        val end = raw.lastIndexOf('}')
        return if (start != -1 && end > start) raw.substring(start, end + 1) else raw
    }

    private fun readStateSnapshot(context: Context): LocalStateSnapshot? {
        return try {
            val file = File(context.filesDir, STATE_FILE)
            if (!file.exists()) return null
            val root = JSONObject(file.readText())
            val settings = root.optJSONObject("settings") ?: JSONObject()

            val apiKey = settings.optString("aiApiKey", "").trim()
            val useCloudAi = settings.optBoolean("useCloudAi", true)
            val cloudSyncUrl = settings.optString(
                "cloudSyncUrl",
                "https://taskline-cloud-sync.wjwhhh5.workers.dev"
            ).trim().ifBlank { "https://taskline-cloud-sync.wjwhhh5.workers.dev" }
            val cloudSyncToken = settings.optString("cloudSyncToken", "").trim()
            val deviceAiToken = settings.optString("deviceAiToken", "").trim()
            val effectiveCloudAiToken = if (cloudSyncToken.length >= 6) cloudSyncToken else deviceAiToken
            val baseUrl = settings.optString("aiBaseUrl", "https://api.deepseek.com/v1")
                .trim()
                .ifBlank { "https://api.deepseek.com/v1" }
            val model = settings.optString("aiModel", "deepseek-chat")
                .trim()
                .ifBlank { "deepseek-chat" }
            val autoExtract = settings.optBoolean("autoExtractOnQqNotification", true)
            val notifyOnNewTask = settings.optBoolean("notifyOnNewTask", true)
            val deadlineReminderEnabled = settings.optBoolean("deadlineReminderEnabled", true)
            val deadlineReminderMinutes = settings.optInt("deadlineReminderMinutes", 60)

            val blocked = mutableListOf<String>()
            val blockedArr = settings.optJSONArray("blockedGroupKeywords")
            if (blockedArr != null) {
                for (i in 0 until blockedArr.length()) {
                    val kw = blockedArr.optString(i, "").trim()
                    if (kw.isNotEmpty()) blocked.add(kw)
                }
            }

            val dismissed = mutableSetOf<String>()
            val dismissedArr = root.optJSONArray("dismissedFingerprints")
            if (dismissedArr != null) {
                for (i in 0 until dismissedArr.length()) {
                    val fp = dismissedArr.optString(i, "").trim()
                    if (fp.isNotEmpty()) dismissed.add(fp)
                }
            }

            val titles = mutableListOf<String>()
            val existingFps = mutableSetOf<String>()
            val tasksArr = root.optJSONArray("tasks")
            if (tasksArr != null) {
                for (i in 0 until tasksArr.length()) {
                    val t = tasksArr.optJSONObject(i) ?: continue
                    val fp = t.optString("fingerprint", "").trim()
                    if (fp.isNotEmpty()) existingFps.add(fp)
                    if (!t.optBoolean("isCompleted", false)) {
                        val title = t.optString("title", "")
                        val chat = t.optString("chatName", "")
                        val due = t.optString("dueLabel", "")
                        if (title.isNotBlank()) {
                            titles.add("- $title（来源：$chat，截止：$due）")
                        }
                    }
                }
            }

            // Also include tasks previously extracted in background before Flutter reopened
            synchronized(bgFileLock) {
                val bgFile = File(context.filesDir, BG_TASKS_FILE)
                if (bgFile.exists()) {
                    for (line in bgFile.readLines()) {
                        val trimmed = line.trim()
                        if (trimmed.isEmpty()) continue
                        try {
                            val t = JSONObject(trimmed)
                            val fp = t.optString("fingerprint", "").trim()
                            if (fp.isNotEmpty()) existingFps.add(fp)
                            val title = t.optString("title", "")
                            val chat = t.optString("chatName", "")
                            val due = t.optString("dueLabel", "")
                            if (title.isNotBlank()) {
                                titles.add(0, "- $title（来源：$chat，截止：$due）")
                            }
                        } catch (_: Throwable) {
                        }
                    }
                }
            }

            LocalStateSnapshot(
                apiKey = apiKey,
                useCloudAi = useCloudAi,
                cloudSyncUrl = cloudSyncUrl,
                cloudAiToken = effectiveCloudAiToken,
                baseUrl = baseUrl,
                model = model,
                autoExtract = autoExtract,
                notifyOnNewTask = notifyOnNewTask,
                deadlineReminderEnabled = deadlineReminderEnabled,
                deadlineReminderMinutes = deadlineReminderMinutes,
                blockedKeywords = blocked,
                uncompletedTitles = titles,
                dismissedFingerprints = dismissed,
                existingFingerprints = existingFps
            )
        } catch (_: Throwable) {
            null
        }
    }

    private fun appendJsonl(context: Context, fileName: String, items: List<JSONObject>) {
        if (items.isEmpty()) return
        synchronized(bgFileLock) {
            try {
                val file = File(context.filesDir, fileName)
                val sb = StringBuilder()
                for (obj in items) {
                    sb.append(obj.toString()).append("\n")
                }
                file.appendText(sb.toString())
                val lines = file.readLines()
                if (lines.size > MAX_BG_LINES) {
                    file.writeText(lines.takeLast(MAX_BG_LINES).joinToString("\n") + "\n")
                }
            } catch (_: Throwable) {
            }
        }
    }

    private fun readAndClearJsonl(context: Context, fileName: String): List<Map<String, Any?>> {
        synchronized(bgFileLock) {
            val file = File(context.filesDir, fileName)
            if (!file.exists()) return emptyList()
            val out = mutableListOf<Map<String, Any?>>()
            try {
                for (line in file.readLines()) {
                    val trimmed = line.trim()
                    if (trimmed.isEmpty()) continue
                    val obj = JSONObject(trimmed)
                    out.add(jsonObjectToMap(obj))
                }
                file.writeText("")
            } catch (_: Throwable) {
            }
            return out
        }
    }

    private fun jsonObjectToMap(obj: JSONObject): Map<String, Any?> {
        val map = mutableMapOf<String, Any?>()
        val keys = obj.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            val v = obj.get(k)
            map[k] = convertJsonValue(v)
        }
        return map
    }

    private fun convertJsonValue(value: Any?): Any? {
        return when (value) {
            null, JSONObject.NULL -> null
            is JSONObject -> jsonObjectToMap(value)
            is JSONArray -> {
                val list = mutableListOf<Any?>()
                for (i in 0 until value.length()) {
                    list.add(convertJsonValue(value.get(i)))
                }
                list
            }
            else -> value
        }
    }

    private data class LocalStateSnapshot(
        val apiKey: String,
        val useCloudAi: Boolean,
        val cloudSyncUrl: String,
        val cloudAiToken: String,
        val baseUrl: String,
        val model: String,
        val autoExtract: Boolean,
        val notifyOnNewTask: Boolean,
        val deadlineReminderEnabled: Boolean,
        val deadlineReminderMinutes: Int,
        val blockedKeywords: List<String>,
        val uncompletedTitles: List<String>,
        val dismissedFingerprints: Set<String>,
        val existingFingerprints: Set<String>
    )

    private data class ExtractedTaskBundle(
        val id: String,
        val title: String,
        val summary: String,
        val dueDateIso: String?,
        val dueLabel: String,
        val chatName: String,
        val taskJson: JSONObject
    )
}
