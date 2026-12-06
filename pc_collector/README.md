# 拾务 TaskLine — 适配 iOS 的 Win / Mac 后台抓取程序

由于 iOS 系统不允许任何第三方 App 后台读取微信/QQ 聊天或拦截系统通知，本程序采用 **「电脑端无感抓取 + 手机端看时间线与收锁屏提醒」** 的解耦架构：

```text
[Windows / macOS 电脑后台]
   ├── QQ 消息抓取（NapCat OneBot 11 / Windows 桌面通知免配置）
   ├── 微信消息抓取（macOS wx-cli 只读库 / Windows 桌面通知免配置或解密库）
   ├── 本地过滤闲聊 + 敏感信息脱敏（手机号/身份证/邮箱）
   └── 本地规则提取 / DeepSeek AI 提炼
          │
          ├──▶ 内置 iPhone Safari 网页应用（添加到主屏幕，立即可用）
          ├──▶ 可选云同步：Supabase / 坚果云 WebDAV / 自定义 HTTP
          └──▶ Bark 推送：新待办 & 截止前 60 分钟直达 iPhone 锁屏
```

> **零第三方依赖**：仅需系统自带或官方安装的 **Python 3.9+**，无需 `pip install`。

---

## 一、3 分钟快速启动

### 1. macOS（Apple Silicon / Intel）

1. 生成个人配置（`config.json` 已加入 `.gitignore`，不会上传 GitHub）：
   ```bash
   cd pc_collector
   python3 collector.py --init-config
   ```
2. 检查本机抓取源状态：
   ```bash
   python3 collector.py --doctor
   ```
3. 先做一次**只读试运行**（不改数据、不发推送）：
   ```bash
   python3 collector.py --once --dry-run
   ```
4. 正式启动后台抓取 + iPhone 预览页（也可以直接双击 `scripts/start_macos.command`）：
   ```bash
   python3 collector.py --serve
   ```
5. 开机静默自启动：
   ```bash
   chmod +x scripts/start_macos.command scripts/install_macos_launchd.sh
   ./scripts/install_macos_launchd.sh
   ```

### 2. Windows 10 / 11

Windows 提供 **两种抓取方式**，按需二选一（默认 `auto` 自动选择）：

- **方式 A（推荐，零折腾、免解密、免 Docker）— Windows 原生桌面通知抓取**：
  1. 确保电脑版 **微信** 和 **QQ** 已开启「消息通知显示消息内容」。
  2. 打开 Windows `设置 -> 隐私和安全性 -> 通知`，允许桌面应用访问通知。
  3. 双击 `scripts\start_windows.bat` 即可同时捕获电脑端 QQ + 微信的实时通知！
- **方式 B（全量历史消息）— NapCat QQ + 解密微信 SQLite 库**：
  - QQ：启动 NapCat OneBot 11 HTTP（默认 `http://127.0.0.1:3000`）。
  - 微信：在 `config.json` 中填写 `wechat_windows.db_dir`（指向 PyWxDump / WeFlow 解密后的 `MSG*.db` + `MicroMsg.db` 或 WeChat 4.x `message_*.db` 目录），程序以 SQLite 只读模式 (`?mode=ro`) 增量扫描，不会锁定微信。

开机静默无黑框自启动（在 PowerShell 中执行）：
```powershell
cd pc_collector\scripts
.\install_windows_startup.ps1
```

---

## 二、在 iPhone 上使用（两种互补方式）

### 1. iPhone 锁屏提醒（Bark，30 秒配好）
1. 在 iPhone App Store 免费下载 **Bark**，复制里面给你的 `device_key`。
2. 填入 `config.json` 的 `notify.bark.device_key`（如开启了局域网/Tailscale 预览，还可把预览地址填到 `open_url`，点击锁屏通知直接跳转待办页）。
3. 测试锁屏推送是否通畅：
   ```bash
   python3 collector.py --test-notify
   ```
- 新提炼到待办会立刻推送（首次运行不会拿旧消息轰炸手机）。
- 临近截止（默认提前 60 分钟）会自动发一条高优先级 `timeSensitive` 提醒。

### 2. iPhone 时间线界面（免 App Store 签名，立刻可用）
运行 `collector.py --serve` 后，终端会打印类似地址：
`http://192.168.x.x:8787`

用 iPhone **Safari** 打开该地址 -> 点击底部「分享」-> **「添加到主屏幕」**：
- 支持勾选完成、查看 QQ/微信原话依据、删除待办、一键屏蔽广告群、手动触发电脑同步。
- 如想在宿舍/外出用 4G/5G 也能随时打开，在电脑和 iPhone 上装免费的 **Tailscale** 组网即可直接访问，无需买云服务器。

---

## 三、可选外网云同步（不走局域网也能同步）

在 `config.json` 的 `sync.backend` 中切换：

| 模式 | `sync.backend` | 说明 |
| --- | --- | --- |
| 本地文件（默认） | `"local"` | 写入 `runtime/taskline_state.json`，与内置 PWA 和桌面端完全兼容 |
| Supabase 免费云库 | `"supabase"` | 在 Supabase SQL Editor 执行一次 [`supabase_schema.sql`](supabase_schema.sql)，填入 `url` 和 `api_key` |
| 坚果云 WebDAV | `"webdav"` | 填入坚果云应用密码与 `https://dav.jianguoyun.com/dav/TaskLine/taskline_state.json` |
| 自定义 HTTP | `"http"` | 适配 Cloudflare Workers / FastAPI 自建接口 |

> 手机端勾选完成、删除任务、屏蔽群聊后，电脑端下一轮同步会自动拉取并尊重你的操作，不会重复把删掉的任务抓回来。

---

## 四、隐私与安全说明

1. **原始聊天留在电脑本地**：所有历史聊天记录只在你的 Mac / Windows 本地做关键词筛选与去重，不会把整段聊天上传到任何中转服务器。
2. **可选 PII 脱敏**：若配置了 DeepSeek API Key，默认开启 `llm.redact_pii: true`，发送给模型前自动把手机号、身份证号、邮箱前缀打码；如果不填 API Key，则 100% 在本机用规则提取，完全断网也能用。
3. **凭据不入库**：支持通过环境变量注入密钥（`TASKLINE_LLM_API_KEY`、`TASKLINE_BARK_KEY`、`TASKLINE_SUPABASE_KEY`、`TASKLINE_ACCESS_TOKEN`），无需把密码明文写入文件。
