package com.jarvan.taskline_app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.jarvan.taskline/android"
        private const val EVENT_CHANNEL = "com.jarvan.taskline/qq_notifications"
        private const val REQ_POST_NOTIFICATIONS = 10042
    }

    private var pendingSharedText: String? = null
    private var pendingNotifPermResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        TaskNotificationHelper.ensureChannels(applicationContext)
        KeepAliveForegroundService.startIfEnabled(applicationContext)
        captureSharedIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        QqNotificationBridge.isActivityForeground = true
    }

    override fun onPause() {
        QqNotificationBridge.isActivityForeground = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureSharedIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotifPermResult?.success(granted)
            pendingNotifPermResult = null
        }
    }

    private fun captureSharedIntent(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!shared.isNullOrEmpty()) {
                pendingSharedText = shared
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            METHOD_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationPermissionGranted" -> {
                    result.success(
                        QqNotificationListenerService.isNotificationServiceEnabled(applicationContext)
                    )
                }
                "openNotificationListenerSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_SETTINGS_FAILED", e.message, null)
                    }
                }
                "isPostNotificationPermissionGranted" -> {
                    result.success(TaskNotificationHelper.canPostNotifications(applicationContext))
                }
                "requestPostNotificationPermission" -> {
                    if (TaskNotificationHelper.canPostNotifications(applicationContext)) {
                        result.success(true)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pendingNotifPermResult?.success(false)
                        pendingNotifPermResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_POST_NOTIFICATIONS
                        )
                    } else {
                        openAppNotificationSettings()
                        result.success(false)
                    }
                }
                "openAppNotificationSettings" -> {
                    result.success(openAppNotificationSettings())
                }
                "isExactAlarmPermissionGranted" -> {
                    result.success(DeadlineReminderScheduler.canScheduleExactAlarms(applicationContext))
                }
                "openExactAlarmSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        try {
                            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(true)
                    }
                }
                "getAppDataDir" -> {
                    result.success(applicationContext.filesDir.absolutePath)
                }
                "getCapturedNotifications" -> {
                    result.success(QqNotificationBridge.readQueue(applicationContext))
                }
                "clearCapturedNotifications" -> {
                    QqNotificationBridge.clearQueue(applicationContext)
                    result.success(true)
                }
                "drainBackgroundResults" -> {
                    val tasks = BackgroundTaskExtractor.drainExtractedTasks(applicationContext)
                    val inbox = BackgroundTaskExtractor.drainProcessedInbox(applicationContext)
                    result.success(
                        mapOf(
                            "tasks" to tasks,
                            "inbox" to inbox
                        )
                    )
                }
                "showNewTasksNotification" -> {
                    val rawList = call.argument<List<Map<String, Any?>>>("tasks").orEmpty()
                    val items = rawList.mapNotNull { m ->
                        val title = (m["title"] ?: "").toString().trim()
                        if (title.isEmpty()) return@mapNotNull null
                        NewTaskNotifItem(
                            id = (m["id"] ?: "").toString(),
                            title = title,
                            summary = (m["summary"] ?: "").toString(),
                            dueLabel = (m["dueLabel"] ?: "").toString(),
                            chatName = (m["chatName"] ?: "").toString()
                        )
                    }
                    result.success(TaskNotificationHelper.showNewTasksNotification(applicationContext, items))
                }
                "showTestNotification" -> {
                    result.success(TaskNotificationHelper.showTestNotification(applicationContext))
                }
                "scheduleTestReminder" -> {
                    val seconds = call.argument<Int>("seconds") ?: 10
                    val triggerAt = DeadlineReminderScheduler.scheduleTestReminderInSeconds(
                        applicationContext,
                        seconds
                    )
                    result.success(triggerAt)
                }
                "syncDeadlineReminders" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    val leadMinutes = call.argument<Int>("leadMinutes") ?: 60
                    val rawTasks = call.argument<List<Map<String, Any?>>>("tasks").orEmpty()
                    val specs = rawTasks.mapNotNull { m ->
                        val id = (m["id"] ?: "").toString().trim()
                        val title = (m["title"] ?: "").toString().trim()
                        val dueMs = (m["dueMillis"] as? Number)?.toLong() ?: 0L
                        if (id.isEmpty() || title.isEmpty() || dueMs <= 0L) return@mapNotNull null
                        ReminderTaskSpec(
                            taskId = id,
                            title = title,
                            summary = (m["summary"] ?: "").toString(),
                            dueLabel = (m["dueLabel"] ?: "").toString(),
                            chatName = (m["chatName"] ?: "").toString(),
                            dueMillis = dueMs
                        )
                    }
                    val count = DeadlineReminderScheduler.syncReminders(
                        context = applicationContext,
                        tasks = specs,
                        enabled = enabled,
                        leadMinutes = leadMinutes
                    )
                    result.success(count)
                }
                "getScheduledReminderCount" -> {
                    result.success(DeadlineReminderScheduler.scheduledCount(applicationContext))
                }
                "consumeSharedText" -> {
                    val text = pendingSharedText
                    pendingSharedText = null
                    result.success(text)
                }
                "isIgnoringBatteryOptimizations" -> {
                    result.success(KeepAliveHelper.isIgnoringBatteryOptimizations(applicationContext))
                }
                "requestIgnoreBatteryOptimizations" -> {
                    result.success(KeepAliveHelper.requestIgnoreBatteryOptimizations(this))
                }
                "isKeepAliveServiceRunning" -> {
                    result.success(KeepAliveForegroundService.isRunning)
                }
                "setKeepAliveEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    KeepAliveForegroundService.setEnabledInPrefs(applicationContext, enabled)
                    if (enabled) {
                        KeepAliveForegroundService.startIfEnabled(applicationContext)
                    } else {
                        KeepAliveForegroundService.stop(applicationContext)
                    }
                    result.success(KeepAliveForegroundService.isRunning)
                }
                "requestNotificationListenerRebind" -> {
                    result.success(QqNotificationListenerService.requestRebindSafely(applicationContext))
                }
                "getKeepAliveStatus" -> {
                    result.success(KeepAliveHelper.getKeepAliveStatus(applicationContext))
                }
                "openOemAutoStartSettings" -> {
                    result.success(KeepAliveHelper.openOemAutoStartSettings(this))
                }
                "openAppDetailsSettings" -> {
                    result.success(KeepAliveHelper.openAppDetailsSettings(this))
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            EVENT_CHANNEL
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                QqNotificationBridge.liveSink = { payload ->
                    events?.success(payload)
                }
            }

            override fun onCancel(arguments: Any?) {
                QqNotificationBridge.liveSink = null
            }
        })
    }

    private fun openAppNotificationSettings(): Boolean {
        return try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }
}
