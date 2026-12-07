# 拾务 · TaskLine

> **QQ / 微信群消息自动变待办，DDL 一个不漏。**  
> 开源免费 · 安卓 / iOS 通用 · 免填 API 直接用 · 纯本地存储不存用户信息。

[![Release v1.0.0](https://img.shields.io/badge/Release-v1.0.0-2563EB?style=flat-square)](https://github.com/wjwhhh5/taskline-qq/releases/tag/v1.0.0)
[![iOS Web App](https://img.shields.io/badge/iOS%20Web%20App-在线使用-0EA5E9?style=flat-square)](https://wjwhhh5.github.io/taskline-qq/)
[![User Manual](https://img.shields.io/badge/文档-完整版用户手册-10B981?style=flat-square)](docs/USER_MANUAL.md)

---

## 快速入口

- 📖 **完整版用户手册（强烈推荐先看）**：👉 **[阅读完整版用户手册（原理 + Android / iOS 双端保姆级教程 + FAQ）](docs/USER_MANUAL.md)**
- 📱 **iPhone / iPad 在线使用（免安装）**：[https://wjwhhh5.github.io/taskline-qq/](https://wjwhhh5.github.io/taskline-qq/)
- 🧭 **3 分钟极简图文速查页（适合转发同学）**：[https://wjwhhh5.github.io/taskline-qq/guide.html](https://wjwhhh5.github.io/taskline-qq/guide.html)
- 📦 **全平台安装包下载（Android APK / Windows / macOS）**：[GitHub Releases v1.0.0](https://github.com/wjwhhh5/taskline-qq/releases/tag/v1.0.0)

---

## 核心亮点

- **自动提炼群待办**：自动识别 QQ / 微信群聊中的作业、实验、填表、考试与活动 DDL，智能换算「明天 / 本周五 / 下周三」等相对日期，自动过滤外卖、拼车、二手等水群噪声。
- **安卓 / iOS 通用 + 电脑联动**：
  - **Android 端**独立完整运行，仅读取系统状态栏通知文本，不登录社交账号；可选输入电脑端 **6 位配对码** 补齐免打扰群和历史消息。
  - **iOS 端**提供免安装 PWA 网页 App（支持添加到主屏幕全屏使用），配合轻量化 Windows / macOS 电脑采集器 6 位码 / 扫码一键连接。
- **免填 API，到手即用**：开源免费，API Key 留空时默认使用作者自备的 DeepSeek Key（通过安全代理调用，上传前本机自动脱敏），也可随时填入你自己的 DeepSeek / OpenAI 兼容 API Key；断网或超额自动回退本机正则规则引擎。
- **纯本地存储，不存用户信息**：无账号体系、不收集个人档案、不碰社交聊天库，所有待办与设置保存在你自己的设备本地。
- **简洁界面与双风格切换**：主页极简清爽无广告，可在「设置」页自由切换 **扁平化** / **液态玻璃** 风格以及 **浅色 / 深色** 主题。

---

## 界面预览

| Android 浅色时间线 | Android 深色时间线 | iOS 浅色时间线 | iOS 深色时间线 |
| :---: | :---: | :---: | :---: |
| <img src="docs/images/android_light.png" width="190" /> | <img src="docs/images/android_dark.png" width="190" /> | <img src="docs/images/ios_light.png" width="190" /> | <img src="docs/images/ios_dark.png" width="190" /> |

---

## 两端 1 分钟快速上手

### Android 用户（独立使用）
1. 前往 [Releases v1.0.0](https://github.com/wjwhhh5/taskline-qq/releases/tag/v1.0.0) 下载安装 `TaskLine-Android.apk`。
2. 打开 App，开启 **系统通知使用权** 与 **弹窗通知权限**，并在手机 QQ / 微信设置中开启 **「通知显示消息详情」**。
3. 直接使用！如需补齐免打扰群消息，可在底部「设置」输入电脑端 6 位配对码一键联动。

### iOS 用户（iPhone / iPad + 电脑端）
1. 在 Windows 或 macOS 下载解压对应电脑采集器（[Releases v1.0.0](https://github.com/wjwhhh5/taskline-qq/releases/tag/v1.0.0)）并运行，自动打开本机配置页。
2. 接通微信 / QQ 后，在配置页获取 **6 位配对码或二维码**。
3. 用 iPhone Safari 扫码或访问 [https://wjwhhh5.github.io/taskline-qq/](https://wjwhhh5.github.io/taskline-qq/) 输入 6 位码配对，并点「分享 → 添加到主屏幕」即可全屏使用。

> 详细工作原理、隐私脱敏说明、国产手机后台保活与常见问题排查，请查看 **[完整版用户手册 (docs/USER_MANUAL.md)](docs/USER_MANUAL.md)**。

---

## 仓库结构与开发者构建

| 目录 | 说明 |
| --- | --- |
| `taskline_app/` | Flutter 跨平台客户端（Android 独立 App + macOS 桌面端） |
| `ios_web_app/` | 零依赖纯静态 iOS 网页 App（PWA，自动部署至 GitHub Pages） |
| `pc_collector/` | Python 跨平台电脑采集器（含可视化向导、二维码生成、Win/Mac 打包） |
| `cloud_worker/` | Cloudflare Workers + KV 同步中转与防刷 AI 代理服务 |
| `docs/` | 完整版用户手册与预览图 |

```bash
# 1. 构建干净分享版 Android APK（不含任何 API Key）
chmod +x build_android_apk.sh
./build_android_apk.sh

# 2. 构建并启动 macOS 桌面端
chmod +x build_and_launch.sh
./build_and_launch.sh
```

---

## 隐私与安全承诺

- 本仓库**不包含任何明文 API Key、用户数据或敏感配置**（`data/`、`dist/`、`*.apk`、`*.env` 均已加入 `.gitignore`）。
- 我们**不会存储任何用户信息**，所有任务与偏好数据保存在设备本地；Android 端默认关闭系统云备份（`android:allowBackup="false"`）。
- 使用默认内置 AI 时，通知文本先在本机自动对手机号、身份证号、邮箱打码脱敏再发送；随时可改用个人 API Key 或离线规则模式。
