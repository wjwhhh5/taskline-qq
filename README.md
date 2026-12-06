# 拾务 · TaskLine

> 基于 Flutter 的 **QQ / 微信待办时间线提取助手**（支持 Android 独立运行 + macOS 桌面端）

将群聊中零散的作业、实验、考试、报名、截止日期自动提炼并按时间线排列，支持查看原始聊天依据、一键屏蔽噪声群与 DeepSeek / OpenAI 兼容大模型智能解析。

---

## 核心特性

### 1. Android 手机独立版（聚焦 QQ）
- **零登录、零封号风险**：基于 Android 原生 `NotificationListenerService`（[QqNotificationListenerService.kt](taskline_app/android/app/src/main/kotlin/com/jarvan/taskline_app/QqNotificationListenerService.kt)），仅读取手机 QQ / TIM 状态栏通知文本，不登录 QQ 账号、不碰本地聊天库。
- **DeepSeek 智能提炼**：内置未来 14 天日期-星期对照表，准确换算「明天 / 本周五 / 下周三」等相对日期；支持过滤闲聊、自动合并连发通知，以及 `@全体成员` 图片/文件核对提醒。
- **时间线 + 捕获池**：支持实时查看捕获到的 QQ 通知、模拟/粘贴测试、从 QQ 直接系统分享导入，以及点击任务卡查看原文依据与屏蔽噪声群。

### 2. macOS 桌面端（QQ + 微信双端只读）
- 支持对接本地 **NapCat OneBot 11**（QQ 只读）与 **`wx-cli`**（微信本地 SQLCipher 只读，按非噪声群逐群直查，避免刷屏大群截断）。
- 三栏 macOS 桌面布局：左侧时间区间与来源导航 + 中间垂直时间线 + 右侧详情编辑与原始消息证据抽屉。
- 双引擎模式：离线本地中文正则规则引擎（0 成本） + 可选接入 DeepSeek / Gemini / SiliconFlow / OpenAI / 本地 Ollama。

---

## 快速构建

### 环境要求
- Flutter 3.x（支持 Android / macOS 桌面端）
- Android 打包需配置 `ANDROID_HOME`（Android SDK 35+）与 JDK 17/21/25

### 1. 构建 Android APK（干净分享版，不含任何 API Key）
```bash
chmod +x build_android_apk.sh
./build_android_apk.sh
```
产物输出到 `dist/TaskLine-QQ.apk`。安装后在 App 底部 **「DeepSeek」** 页面填入你自己的 API Key，并开启系统「通知使用权」即可使用。

### 2. 构建并启动 macOS 桌面端
```bash
chmod +x build_and_launch.sh
./build_and_launch.sh
```

---

## 隐私与安全说明

- 本仓库**不包含任何 API Key、本地用户数据或编译产物**（`data/`、`dist/`、`*.apk`、`*.env` 均已加入 `.gitignore`）。
- Android 端默认关闭系统云备份（`android:allowBackup="false"`），所有待办与捕获队列均存储在应用私有目录内，无任何开发者云端服务器。
- 开启 AI 提炼时，待分析通知通过 HTTPS 直连用户自行配置的模型接口（如 DeepSeek 官方 API）。
