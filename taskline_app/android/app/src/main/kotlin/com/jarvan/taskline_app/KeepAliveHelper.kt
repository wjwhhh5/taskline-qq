package com.jarvan.taskline_app

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import java.util.Locale

object KeepAliveHelper {
    fun isIgnoringBatteryOptimizations(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
                ?: return false
            pm.isIgnoringBatteryOptimizations(context.packageName)
        } catch (_: Throwable) {
            false
        }
    }

    fun requestIgnoreBatteryOptimizations(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (isIgnoringBatteryOptimizations(context)) return true

        val candidates = listOf(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            },
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            },
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        )

        for (intent in candidates) {
            try {
                context.startActivity(intent)
                return true
            } catch (_: Throwable) {
                continue
            }
        }
        return false
    }

    fun detectOemBrand(): String {
        val raw = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase(Locale.US)
        return when {
            raw.contains("xiaomi") || raw.contains("redmi") || raw.contains("poco") -> "xiaomi"
            raw.contains("huawei") -> "huawei"
            raw.contains("honor") -> "honor"
            raw.contains("oppo") || raw.contains("oneplus") || raw.contains("realme") -> "oppo"
            raw.contains("vivo") || raw.contains("iqoo") -> "vivo"
            raw.contains("samsung") -> "samsung"
            else -> "other"
        }
    }

    fun oemDisplayLabel(brand: String): String {
        return when (brand) {
            "xiaomi" -> "小米 / 红米 (MIUI / HyperOS)"
            "huawei" -> "华为 (HarmonyOS / EMUI)"
            "honor" -> "荣耀 (MagicOS)"
            "oppo" -> "OPPO / 一加 / realme (ColorOS)"
            "vivo" -> "vivo / iQOO (OriginOS)"
            "samsung" -> "三星 (One UI)"
            else -> Build.MANUFACTURER.ifBlank { "Android 通用" }
        }
    }

    fun oemGuideText(brand: String): String {
        return when (brand) {
            "xiaomi" -> "建议打开「自启动」并进入「省电策略」选择「无限制」，同时在最近任务卡片下拉锁定「拾务」。"
            "huawei" -> "建议进入「应用启动管理」，关闭「自动管理」并开启「允许自启动 / 允许关联启动 / 允许后台活动」。"
            "honor" -> "建议进入「应用启动管理」，关闭「自动管理」并全部开启「允许自启动、后台活动与关联启动」。"
            "oppo" -> "建议打开「允许自启动」并在「耗电管理」中设为「允许完全后台行为」或「不优化」。"
            "vivo" -> "建议打开「自启动」并在「电池 → 后台耗电管理」中设为「允许后台高耗电」。"
            "samsung" -> "建议在「电池 → 后台使用限制」中将「拾务」加入「不受限制的应用程序」。"
            else -> "建议在系统「应用详情 → 电池」中设为「不受限制」，并允许自启动与后台运行。"
        }
    }

    fun openOemAutoStartSettings(context: Context): Boolean {
        val brand = detectOemBrand()
        val candidates = mutableListOf<Intent>()

        when (brand) {
            "xiaomi" -> {
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.miui.securitycenter",
                        "com.miui.permcenter.autostart.AutoStartManagementActivity"
                    )
                )
                candidates += Intent("miui.intent.action.OP_AUTO_START").apply {
                    addCategory(Intent.CATEGORY_DEFAULT)
                }
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.miui.powerkeeper",
                        "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"
                    )
                ).apply {
                    putExtra("package_name", context.packageName)
                    putExtra("package_label", "拾务")
                }
            }
            "huawei" -> {
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.huawei.systemmanager",
                        "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.huawei.systemmanager",
                        "com.huawei.systemmanager.optimize.process.ProtectActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.huawei.systemmanager",
                        "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity"
                    )
                )
            }
            "honor" -> {
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.hihonor.systemmanager",
                        "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.hihonor.systemmanager",
                        "com.hihonor.systemmanager.appcontrol.activity.StartupAppControlActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.huawei.systemmanager",
                        "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
                    )
                )
            }
            "oppo" -> {
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.coloros.safecenter",
                        "com.coloros.safecenter.permission.startup.StartupAppListActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.oplus.safecenter",
                        "com.oplus.safecenter.permission.startup.StartupAppListActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.coloros.safecenter",
                        "com.coloros.safecenter.startupapp.StartupAppListActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.oppo.safe",
                        "com.oppo.safe.permission.startup.StartupAppListActivity"
                    )
                )
            }
            "vivo" -> {
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.iqoo.secure",
                        "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.vivo.permissionmanager",
                        "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"
                    )
                )
                candidates += Intent().setComponent(
                    ComponentName(
                        "com.iqoo.secure",
                        "com.iqoo.secure.ui.phoneoptimize.BgStartUpManagerActivity"
                    )
                )
            }
        }

        // Safe fallback to app details page (battery & permissions)
        candidates += Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:${context.packageName}")
        }

        for (intent in candidates) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(intent)
                return true
            } catch (_: Throwable) {
                continue
            }
        }
        return false
    }

    fun openAppDetailsSettings(context: Context): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun isLikelyRestrictedSideload(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        val installer = try {
            context.packageManager
                .getInstallSourceInfo(context.packageName)
                .installingPackageName
        } catch (_: Throwable) {
            null
        }
        // ADB / shell installs are not flagged by Android Restricted Settings
        if (installer == null || installer == "com.android.shell") return false
        val trustedStores = setOf(
            "com.android.vending",
            "com.xiaomi.market",
            "com.huawei.appmarket",
            "com.hihonor.appmarket",
            "com.heytap.market",
            "com.oppo.market",
            "com.bbk.appstore",
            "com.sec.android.app.samsungapps"
        )
        return installer !in trustedStores
    }

    fun getKeepAliveStatus(context: Context): Map<String, Any> {
        val brand = detectOemBrand()
        return mapOf(
            "batteryOptimizedExempt" to isIgnoringBatteryOptimizations(context),
            "foregroundServiceRunning" to KeepAliveForegroundService.isRunning,
            "keepAliveEnabled" to KeepAliveForegroundService.isEnabledInPrefs(context),
            "notificationListenerGranted" to
                QqNotificationListenerService.isNotificationServiceEnabled(context),
            "likelyRestrictedSideload" to isLikelyRestrictedSideload(context),
            "androidSdkInt" to Build.VERSION.SDK_INT,
            "oemBrand" to brand,
            "oemLabel" to oemDisplayLabel(brand),
            "oemGuide" to oemGuideText(brand)
        )
    }
}
