"""Lightweight threaded HTTP server providing:
1. Full iOS Safari PWA timeline & bidirectional sync API (serves ios_web_app/).
2. Localhost-only PC visual setup dashboard at /setup (no manual JSON editing needed).
"""

from __future__ import annotations

import ipaddress
import json
import mimetypes
import os
import socket
import subprocess
import sys
import threading
import urllib.parse
from datetime import datetime
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Callable, Dict, Optional

from sync.cloud_sync import SyncBackend


DEFAULT_PUBLIC_PWA_URL = "https://wjwhhh5.github.io/taskline-qq/"


def _is_usable_lan_ip(ip_str: str) -> bool:
    try:
        addr = ipaddress.ip_address(ip_str)
    except ValueError:
        return False
    if addr.version != 4 or addr.is_loopback or addr.is_link_local:
        return False
    # Skip Clash/Mihomo/Surge TUN benchmark range 198.18.0.0/15
    if ipaddress.IPv4Address("198.18.0.0") <= addr <= ipaddress.IPv4Address("198.19.255.255"):
        return False
    return addr.is_private


def detect_lan_ip() -> str:
    """Best-effort LAN IP detection that skips Clash/TUN fake-IP 198.18.x.x interfaces."""
    if sys.platform == "darwin":
        for iface in ("en0", "en1", "en2"):
            try:
                proc = subprocess.run(
                    ["ipconfig", "getifaddr", iface],
                    capture_output=True,
                    text=True,
                    timeout=2,
                    check=False,
                )
                ip = proc.stdout.strip()
                if proc.returncode == 0 and _is_usable_lan_ip(ip):
                    return ip
            except Exception:  # noqa: BLE001
                continue

    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if _is_usable_lan_ip(ip):
                return ip
    except Exception:  # noqa: BLE001
        pass

    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.connect(("8.8.8.8", 80))
        ip = sock.getsockname()[0]
        sock.close()
        if _is_usable_lan_ip(ip):
            return ip
    except Exception:  # noqa: BLE001
        pass
    return "127.0.0.1"


def resolve_ios_web_dir() -> Optional[str]:
    """Locate standalone ios_web_app directory both in source tree and PyInstaller bundles."""
    candidates = []
    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        candidates.append(os.path.join(meipass, "ios_web_app"))
    here = os.path.dirname(os.path.abspath(__file__))
    candidates.append(os.path.abspath(os.path.join(here, "..", "..", "ios_web_app")))
    candidates.append(os.path.abspath(os.path.join(here, "..", "ios_web_app")))
    for path in candidates:
        if os.path.isfile(os.path.join(path, "index.html")):
            return path
    return None


PWA_MANIFEST: Dict[str, Any] = {
    "name": "拾务 TaskLine",
    "short_name": "拾务",
    "start_url": "/",
    "display": "standalone",
    "background_color": "#F3F6FB",
    "theme_color": "#2563EB",
}


SETUP_DASHBOARD_HTML = r"""<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>拾务采集器 · 电脑端设置中心</title>
  <style>
    :root { --bg:#F3F6FB; --card:#FFFFFF; --text:#0F172A; --muted:#64748B; --border:#E2E8F0; --accent:#2563EB; --ok:#16A34A; --warn:#D97706; }
    * { box-sizing:border-box; }
    body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","PingFang SC","Microsoft YaHei",sans-serif; background:var(--bg); color:var(--text); }
    .wrap { max-width:920px; margin:0 auto; padding:24px 18px 48px; }
    .hero { display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:14px; margin-bottom:18px; }
    h1 { margin:0; font-size:24px; }
    .sub { color:var(--muted); font-size:13px; margin-top:4px; }
    .grid { display:grid; grid-template-columns:repeat(auto-fit,minmax(220px,1fr)); gap:12px; margin-bottom:18px; }
    .stat { background:var(--card); border:1px solid var(--border); border-radius:14px; padding:14px; }
    .stat-k { font-size:12px; color:var(--muted); }
    .stat-v { font-size:15px; font-weight:700; margin-top:6px; word-break:break-all; }
    .ok { color:var(--ok); }
    .warn { color:var(--warn); }
    .card { background:var(--card); border:1px solid var(--border); border-radius:16px; padding:18px; margin-bottom:16px; }
    .card h2 { margin:0 0 12px; font-size:16px; }
    .row { display:grid; grid-template-columns:repeat(auto-fit,minmax(260px,1fr)); gap:12px; margin-bottom:12px; }
    label { display:flex; flex-direction:column; gap:6px; font-size:13px; font-weight:600; color:var(--muted); }
    input, select { padding:9px 11px; border:1px solid var(--border); border-radius:10px; font-size:14px; color:var(--text); background:#FAFCFF; }
    .chk { flex-direction:row; align-items:center; gap:8px; color:var(--text); }
    .chk input { width:auto; }
    .btns { display:flex; flex-wrap:wrap; gap:10px; }
    button, .link-btn { border:none; border-radius:10px; padding:10px 16px; font-size:14px; font-weight:600; cursor:pointer; text-decoration:none; display:inline-flex; align-items:center; gap:6px; }
    .primary { background:var(--accent); color:#fff; }
    .secondary { background:#EEF2F9; color:var(--text); border:1px solid var(--border); }
    .pair-box { background:#F8FAFC; border:1px solid var(--border); border-radius:12px; padding:12px; font-family:ui-monospace,SFMono-Regular,Menlo,monospace; font-size:12px; word-break:break-all; margin:8px 0; }
    .pair-hero { display:flex; flex-wrap:wrap; align-items:center; gap:24px; }
    .qr-frame { width:196px; height:196px; border-radius:16px; border:1px solid var(--border); background:#fff; padding:8px; display:grid; place-items:center; flex:0 0 auto; }
    .qr-frame svg { width:100%; height:100%; display:block; }
    .code-big { font-size:38px; font-weight:800; letter-spacing:0.18em; color:var(--accent); font-family:ui-monospace,SFMono-Regular,Menlo,monospace; margin:6px 0; }
    details.adv { margin-top:12px; }
    details.adv summary { cursor:pointer; font-size:13px; color:var(--muted); font-weight:600; }
    #msg { position:fixed; right:20px; bottom:20px; background:#0F172A; color:#fff; padding:10px 16px; border-radius:10px; font-size:13px; display:none; z-index:99; }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="hero">
      <div>
        <h1>拾务采集器 · 电脑端设置中心</h1>
        <div class="sub">自动抓取本机 QQ + 微信待办，同步到 iPhone 网页 App 并发送锁屏提醒（本页仅本机可访问）</div>
      </div>
      <div class="btns">
        <a class="link-btn secondary" href="/" target="_blank">打开手机版预览</a>
        <button class="secondary" onclick="runSyncNow()">立即抓取一次</button>
        <button class="primary" onclick="saveConfig()">保存配置并生效</button>
      </div>
    </div>

    <div class="grid" id="statusCards"></div>

    <div class="card">
      <h2>1. 手机 10 秒配对 iPhone（扫码 或 输入 6 位数字）</h2>
      <div class="pair-hero">
        <div class="qr-frame" id="qrBox"><span class="sub">生成二维码中...</span></div>
        <div style="flex:1;min-width:240px">
          <div class="sub" id="pairHint">用 iPhone 相机直接扫描左侧二维码，或在 Safari 打开 <strong>https://wjwhhh5.github.io/taskline-qq/</strong> 后输入下方 6 位配对码：</div>
          <div class="code-big" id="pairCodeDisplay">------</div>
          <div class="sub" id="pairExpire" style="margin-bottom:12px">一次性有效（10 分钟自动过期），配对完后点 Safari 底部「分享 → 添加到主屏幕」即可像原生 App 使用。</div>
          <div class="btns">
            <button class="primary" onclick="refreshPairCode()">刷新配对码 / 二维码</button>
            <button class="secondary" onclick="copyText('pwaShortUrl')">复制 iPhone 网址</button>
          </div>
        </div>
      </div>
      <details class="adv">
        <summary>展开备选链接（局域网直连 / 长配对链接）</summary>
        <div class="sub" style="margin-top:8px">iPhone 网页 App 固定入口：</div>
        <div class="pair-box" id="pwaShortUrl">https://wjwhhh5.github.io/taskline-qq/</div>
        <div class="sub">同 Wi-Fi 局域网直连地址：</div>
        <div class="pair-box" id="lanLink">加载中...</div>
        <div class="sub">一次性公网直链：</div>
        <div class="pair-box" id="cloudLink">加载中...</div>
        <div class="btns">
          <button class="secondary" onclick="copyText('lanLink')">复制局域网链接</button>
          <button class="secondary" onclick="copyText('cloudLink')">复制公网直链</button>
        </div>
      </details>
    </div>

    <div class="card">
      <h2>2. QQ 与微信抓取设置</h2>
      <div class="row">
        <label class="chk"><input type="checkbox" id="qqEnabled" /> 启用 QQ 抓取（NapCat OneBot 11）</label>
        <label>NapCat HTTP 地址<input type="text" id="napcatUrl" placeholder="http://127.0.0.1:3000" /></label>
      </div>
      <div class="row">
        <label>macOS 微信 wx-cli 路径<input type="text" id="wxCliPath" placeholder="~/.local/bin/wx-cli" /></label>
        <label>Windows 微信抓取模式
          <select id="winMode">
            <option value="auto">自动（推荐：有解密库读库，否则读系统通知）</option>
            <option value="win_notifications">免解密桌面通知（同时抓微信 + QQ 弹窗）</option>
            <option value="sqlite_db">只读扫描解密微信 SQLite 库</option>
          </select>
        </label>
      </div>
      <div class="row">
        <label>Windows 解密微信目录（仅 sqlite_db 模式需要）<input type="text" id="winDbDir" placeholder="例如 C:\WeChatDecrypted" /></label>
        <label>自动抓取间隔（秒）<input type="number" id="pollInterval" min="30" max="3600" /></label>
      </div>
    </div>

    <div class="card">
      <h2>3. AI 智能提炼（已默认免费开启云端 AI，免填 Key）</h2>
      <div class="row">
        <label class="chk"><input type="checkbox" id="useCloudAi" /> 使用内置免费云端 AI 提炼（推荐：无需填写个人 API Key，本地先打码脱敏）</label>
        <label class="chk"><input type="checkbox" id="redactPii" /> 发送给 AI 前自动对手机号 / 身份证 / 邮箱脱敏</label>
      </div>
      <div class="row">
        <label>个人 DeepSeek / OpenAI 兼容 API Key（可选，留空即免费用云端 AI）<input type="password" id="llmKey" placeholder="留空自动使用免费云端 AI" /></label>
        <label>模型名称（仅填个人 Key 时生效）<input type="text" id="llmModel" placeholder="deepseek-chat" /></label>
      </div>
      <div class="row">
        <label>API Base URL（仅填个人 Key 时生效）<input type="text" id="llmBaseUrl" placeholder="https://api.deepseek.com/v1" /></label>
      </div>
    </div>

    <div class="card">
      <h2>4. 云端同步与 iPhone 锁屏提醒（Bark）</h2>
      <div class="row">
        <label>同步方式
          <select id="syncBackend">
            <option value="local">仅本机文件（配合局域网 / Tailscale 使用）</option>
            <option value="http">Cloudflare Worker / 自定义 HTTP 云端同步</option>
            <option value="supabase">Supabase 免费云库</option>
            <option value="webdav">坚果云 WebDAV</option>
          </select>
        </label>
        <label>局域网 / 云端访问口令（至少 6 位，手机端填相同口令）<input type="text" id="accessToken" placeholder="自定义同步密码" /></label>
      </div>
      <div class="row">
        <label>Cloudflare Worker 云端地址（sync=http 时填写）<input type="url" id="httpUrl" placeholder="https://taskline-cloud-sync.xxx.workers.dev" /></label>
        <label>Bark Device Key（iPhone App Store 免费搜 Bark 获取）<input type="text" id="barkKey" placeholder="填入后新待办 & 临近截止自动推锁屏" /></label>
      </div>
      <div class="row">
        <label>Supabase URL（sync=supabase 时）<input type="url" id="sbUrl" placeholder="https://xxxx.supabase.co" /></label>
        <label>Supabase API Key（sync=supabase 时）<input type="password" id="sbKey" placeholder="service_role / anon key" /></label>
      </div>
      <div class="btns">
        <button class="secondary" onclick="testBark()">测试 iPhone 锁屏推送</button>
        <button class="primary" onclick="saveConfig()">保存配置并立即同步</button>
      </div>
    </div>
  </div>

  <div id="msg"></div>
  <script>
    let meta = {};
    function toast(text) {
      const m = document.getElementById('msg');
      m.textContent = text;
      m.style.display = 'block';
      clearTimeout(window._t);
      window._t = setTimeout(() => m.style.display = 'none', 2800);
    }
    async function loadSetup() {
      const res = await fetch('/api/setup/config');
      const data = await res.json();
      meta = data;
      const c = data.config || {};
      const st = data.status || {};
      document.getElementById('qqEnabled').checked = !!(c.qq && c.qq.enabled !== false);
      document.getElementById('napcatUrl').value = (c.qq && c.qq.napcat_url) || 'http://127.0.0.1:3000';
      document.getElementById('wxCliPath').value = (c.wechat_macos && c.wechat_macos.wx_cli_path) || '~/.local/bin/wx-cli';
      document.getElementById('winMode').value = (c.wechat_windows && c.wechat_windows.mode) || 'auto';
      document.getElementById('winDbDir').value = (c.wechat_windows && c.wechat_windows.db_dir) || '';
      document.getElementById('pollInterval').value = c.poll_interval_seconds || 180;
      document.getElementById('useCloudAi').checked = !(c.llm && c.llm.use_cloud_ai === false);
      document.getElementById('llmKey').value = (c.llm && c.llm.api_key) || '';
      document.getElementById('llmModel').value = (c.llm && c.llm.model) || 'deepseek-chat';
      document.getElementById('llmBaseUrl').value = (c.llm && c.llm.base_url) || 'https://api.deepseek.com/v1';
      document.getElementById('redactPii').checked = !(c.llm && c.llm.redact_pii === false);
      document.getElementById('syncBackend').value = (c.sync && c.sync.backend) || 'local';
      document.getElementById('httpUrl').value = (c.sync && c.sync.http && c.sync.http.url) || '';
      document.getElementById('accessToken').value = (c.sync && c.sync.http && c.sync.http.token) || (c.server && c.server.access_token) || '';
      document.getElementById('sbUrl').value = (c.sync && c.sync.supabase && c.sync.supabase.url) || '';
      document.getElementById('sbKey').value = (c.sync && c.sync.supabase && c.sync.supabase.api_key) || '';
      document.getElementById('barkKey').value = (c.notify && c.notify.bark && c.notify.bark.device_key) || '';

      document.getElementById('lanLink').textContent = data.lan_url || '';
      document.getElementById('cloudLink').textContent = data.public_pair_url || '';

      const cards = [
        { k: '运行环境', v: `${st.os || ''} · 配置文件在 ${data.config_path || ''}`, cls: '' },
        { k: 'QQ（NapCat）', v: st.qq && st.qq.online ? '已连接 ' + (st.qq.nickname || '') : ('未连接：' + ((st.qq && st.qq.error) || '已关闭')), cls: st.qq && st.qq.online ? 'ok' : 'warn' },
        { k: '微信抓取', v: st.wechat && st.wechat.available ? ('已就绪（' + (st.wechat.mode || 'wx-cli') + '）') : ('待配置：' + ((st.wechat && st.wechat.error) || '')), cls: st.wechat && st.wechat.available ? 'ok' : 'warn' },
        { k: '当前同步后端', v: st.sync_backend || 'local', cls: 'ok' }
      ];
      document.getElementById('statusCards').innerHTML = cards.map(x =>
        `<div class="stat"><div class="stat-k">${x.k}</div><div class="stat-v ${x.cls}">${x.v}</div></div>`
      ).join('');
    }
    async function saveConfig() {
      const token = document.getElementById('accessToken').value.trim();
      const payload = {
        poll_interval_seconds: parseInt(document.getElementById('pollInterval').value || '180', 10),
        qq: { enabled: document.getElementById('qqEnabled').checked, napcat_url: document.getElementById('napcatUrl').value.trim() },
        wechat_macos: { enabled: true, wx_cli_path: document.getElementById('wxCliPath').value.trim() },
        wechat_windows: { enabled: true, mode: document.getElementById('winMode').value, db_dir: document.getElementById('winDbDir').value.trim() },
        llm: {
          enabled: true,
          use_cloud_ai: document.getElementById('useCloudAi').checked,
          api_key: document.getElementById('llmKey').value.trim(),
          model: document.getElementById('llmModel').value.trim() || 'deepseek-chat',
          base_url: document.getElementById('llmBaseUrl').value.trim() || 'https://api.deepseek.com/v1',
          redact_pii: document.getElementById('redactPii').checked
        },
        sync: {
          backend: document.getElementById('syncBackend').value,
          http: { url: document.getElementById('httpUrl').value.trim(), token },
          supabase: { url: document.getElementById('sbUrl').value.trim(), api_key: document.getElementById('sbKey').value.trim(), user_id: 'default' }
        },
        notify: { bark: { device_key: document.getElementById('barkKey').value.trim() } },
        server: { access_token: token }
      };
      const res = await fetch('/api/setup/config', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload) });
      const j = await res.json();
      toast(j.message || '配置已保存');
      await loadSetup();
    }
    async function runSyncNow() {
      toast('正在抓取 QQ / 微信消息...');
      const res = await fetch('/api/setup/sync', { method: 'POST' });
      const j = await res.json();
      toast(j.message || '同步完成');
    }
    async function testBark() {
      const res = await fetch('/api/setup/test-notify', { method: 'POST' });
      const j = await res.json();
      toast(j.sent > 0 ? '已发送测试提醒，请看 iPhone 锁屏！' : ('发送失败：' + (j.errors || ['请先填写并保存 Bark device_key']).join('; ')));
    }
    async function refreshPairCode() {
      const qrBox = document.getElementById('qrBox');
      const codeEl = document.getElementById('pairCodeDisplay');
      const expEl = document.getElementById('pairExpire');
      qrBox.innerHTML = '<span class="sub">生成中...</span>';
      try {
        const res = await fetch('/api/setup/pair', { method: 'POST' });
        const p = await res.json();
        if (p.qr_svg) qrBox.innerHTML = p.qr_svg;
        if (p.code) {
          codeEl.textContent = p.code.slice(0, 3) + ' ' + p.code.slice(3);
          expEl.textContent = '10 分钟内有效（一次性使用），手机配对成功后自动失效。';
        } else {
          codeEl.textContent = '扫码直连';
          expEl.textContent = p.error || '当前为局域网直连模式，请直接用 iPhone 相机扫描左侧二维码。';
        }
      } catch (e) {
        codeEl.textContent = '获取失败';
        expEl.textContent = '无法生成配对码：' + e.message;
      }
    }
    async function copyText(id) {
      const txt = document.getElementById(id).textContent;
      await navigator.clipboard.writeText(txt);
      toast('已复制到剪贴板');
    }
    loadSetup().then(refreshPairCode);
  </script>
</body>
</html>
"""


class TaskLineWebServer:
    """Thread-safe HTTP server exposing iPhone PWA, sync REST endpoints, and localhost /setup UI."""

    def __init__(
        self,
        *,
        host: str,
        port: int,
        sync_backend: SyncBackend,
        access_token: str = "",
        on_manual_sync: Optional[Callable[[], Dict[str, Any]]] = None,
        on_get_setup: Optional[Callable[[], Dict[str, Any]]] = None,
        on_save_setup: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
        on_test_notify: Optional[Callable[[], Dict[str, Any]]] = None,
        on_create_pair: Optional[Callable[[], Dict[str, Any]]] = None,
        state_lock: Optional[threading.Lock] = None,
        ios_web_dir: Optional[str] = None,
    ) -> None:
        self.host = host
        self.port = port
        self.sync_backend = sync_backend
        self.access_token = access_token.strip()
        self.on_manual_sync = on_manual_sync
        self.on_get_setup = on_get_setup
        self.on_save_setup = on_save_setup
        self.on_test_notify = on_test_notify
        self.on_create_pair = on_create_pair
        self.state_lock = state_lock or threading.Lock()
        self.ios_web_dir = ios_web_dir if ios_web_dir is not None else resolve_ios_web_dir()
        self._httpd: Optional[ThreadingHTTPServer] = None
        self._thread: Optional[threading.Thread] = None

    def _build_handler(self):
        parent = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, fmt: str, *args: Any) -> None:  # noqa: A002
                return

            def _is_localhost(self) -> bool:
                addr = self.client_address[0] if self.client_address else ""
                return addr in ("127.0.0.1", "::1", "localhost")

            def _send_cors_headers(self) -> None:
                self.send_header("Access-Control-Allow-Origin", "*")
                self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
                self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")

            def _send_json(self, data: Any, status: int = 200) -> None:
                body = json.dumps(data, ensure_ascii=False).encode("utf-8")
                self.send_response(status)
                self._send_cors_headers()
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Cache-Control", "no-store")
                self.end_headers()
                self.wfile.write(body)

            def _send_bytes(self, content: bytes, content_type: str, status: int = 200) -> None:
                self.send_response(status)
                self._send_cors_headers()
                self.send_header("Content-Type", content_type)
                self.send_header("Content-Length", str(len(content)))
                self.end_headers()
                self.wfile.write(content)

            def _serve_static_asset(self, rel_path: str) -> bool:
                if not parent.ios_web_dir:
                    return False
                clean = rel_path.lstrip("/") or "index.html"
                if ".." in clean or "/" in clean:
                    return False
                full = os.path.join(parent.ios_web_dir, clean)
                if not os.path.isfile(full):
                    return False
                ctype, _ = mimetypes.guess_type(full)
                if clean.endswith(".svg"):
                    ctype = "image/svg+xml"
                elif clean.endswith(".json"):
                    ctype = "application/json; charset=utf-8"
                elif clean.endswith(".js"):
                    ctype = "application/javascript; charset=utf-8"
                elif clean.endswith(".css"):
                    ctype = "text/css; charset=utf-8"
                elif clean.endswith(".html"):
                    ctype = "text/html; charset=utf-8"
                with open(full, "rb") as f:
                    self._send_bytes(f.read(), ctype or "application/octet-stream")
                return True

            def _is_authorized(self, parsed_url: urllib.parse.ParseResult) -> bool:
                if not parent.access_token:
                    return True
                auth = self.headers.get("Authorization", "")
                if auth == f"Bearer {parent.access_token}":
                    return True
                qs = urllib.parse.parse_qs(parsed_url.query)
                if qs.get("token", [""])[0] == parent.access_token:
                    return True
                return False

            def _read_json_body(self) -> Dict[str, Any]:
                length = int(self.headers.get("Content-Length") or 0)
                if length <= 0:
                    return {}
                raw = self.rfile.read(min(length, 524288)).decode("utf-8")
                return json.loads(raw) if raw.strip() else {}

            def do_OPTIONS(self) -> None:  # noqa: N802
                self.send_response(HTTPStatus.NO_CONTENT)
                self._send_cors_headers()
                self.end_headers()

            def do_GET(self) -> None:  # noqa: N802
                parsed = urllib.parse.urlparse(self.path)
                p = parsed.path

                if p == "/health":
                    self._send_json({"ok": True, "service": "taskline-pc-collector"})
                    return

                # Localhost-only desktop setup UI
                if p == "/setup":
                    if not self._is_localhost():
                        self._send_json({"error": "setup page is localhost-only"}, status=403)
                        return
                    self._send_bytes(SETUP_DASHBOARD_HTML.encode("utf-8"), "text/html; charset=utf-8")
                    return

                if p == "/api/setup/config":
                    if not self._is_localhost():
                        self._send_json({"error": "localhost-only"}, status=403)
                        return
                    data = parent.on_get_setup() if parent.on_get_setup else {"config": {}, "status": {}}
                    self._send_json(data)
                    return

                # Serve standalone ios_web_app static files
                if p in ("/", "/index.html", "/styles.css", "/app.js", "/manifest.json", "/sw.js", "/icon.svg"):
                    target = "index.html" if p == "/" else p.lstrip("/")
                    if self._serve_static_asset(target):
                        return
                    if target == "manifest.json":
                        self._send_json(PWA_MANIFEST)
                        return
                    self._send_bytes(
                        b"<!doctype html><html><body><h1>TaskLine</h1></body></html>",
                        "text/html; charset=utf-8",
                    )
                    return

                if not self._is_authorized(parsed):
                    self._send_json({"error": "unauthorized"}, status=401)
                    return

                if p == "/api/state":
                    with parent.state_lock:
                        snap = parent.sync_backend.pull()
                    self._send_json(snap)
                    return

                self._send_json({"error": "not_found"}, status=404)

            def do_POST(self) -> None:  # noqa: N802
                parsed = urllib.parse.urlparse(self.path)
                p = parsed.path

                if p.startswith("/api/setup/"):
                    if not self._is_localhost():
                        self._send_json({"error": "localhost-only"}, status=403)
                        return
                    if p == "/api/setup/config":
                        body = self._read_json_body()
                        res = parent.on_save_setup(body) if parent.on_save_setup else {"ok": False}
                        self._send_json(res)
                        return
                    if p == "/api/setup/sync":
                        res = parent.on_manual_sync() if parent.on_manual_sync else {"summary": "OK"}
                        self._send_json({"ok": True, "message": res.get("summary", "同步完成"), "result": res})
                        return
                    if p == "/api/setup/test-notify":
                        res = parent.on_test_notify() if parent.on_test_notify else {"sent": 0}
                        self._send_json(res)
                        return
                    if p == "/api/setup/pair":
                        res = parent.on_create_pair() if parent.on_create_pair else {"ok": False}
                        self._send_json(res)
                        return

                if not self._is_authorized(parsed):
                    self._send_json({"error": "unauthorized"}, status=401)
                    return

                if p == "/api/sync":
                    if parent.on_manual_sync:
                        result = parent.on_manual_sync()
                        self._send_json({"ok": True, "message": result.get("summary", "同步完成"), "result": result})
                    else:
                        self._send_json({"ok": True, "message": "已刷新状态"})
                    return

                if p == "/api/tasks":
                    body = self._read_json_body()
                    title = str(body.get("title") or "").strip()
                    if not title:
                        self._send_json({"error": "missing title"}, status=400)
                        return
                    now_iso = datetime.now().isoformat()
                    task = {
                        "id": str(body.get("id") or f"manual_{int(datetime.now().timestamp())}"),
                        "title": title,
                        "summary": str(body.get("summary") or "").strip(),
                        "source": str(body.get("source") or "manual"),
                        "chatName": str(body.get("chatName") or "iPhone 手动添加"),
                        "chatId": str(body.get("chatId") or "manual_ios"),
                        "sender": str(body.get("sender") or "我"),
                        "dueDate": body.get("dueDate"),
                        "dueLabel": str(body.get("dueLabel") or "待确认时间"),
                        "messageTime": str(body.get("messageTime") or now_iso),
                        "category": str(body.get("category") or "other"),
                        "priority": str(body.get("priority") or "normal"),
                        "isCompleted": bool(body.get("isCompleted", False)),
                        "completedAt": body.get("completedAt"),
                        "notes": str(body.get("notes") or ""),
                        "evidences": list(body.get("evidences") or []),
                        "extractedByAi": False,
                        "fingerprint": str(body.get("fingerprint") or f"manual:{int(datetime.now().timestamp())}"),
                        "updatedAt": now_iso,
                    }
                    with parent.state_lock:
                        snap = parent.sync_backend.pull()
                        tasks = [task] + [t for t in (snap.get("tasks") or []) if str(t.get("id")) != task["id"]]
                        snap["tasks"] = tasks
                        snap["lastSyncAt"] = now_iso
                        parent.sync_backend.push(snap)
                    self._send_json({"ok": True, "task": task})
                    return

                if p == "/api/block-group":
                    body = self._read_json_body()
                    kw = str(body.get("keyword") or "").strip()
                    if not kw:
                        self._send_json({"error": "missing keyword"}, status=400)
                        return
                    with parent.state_lock:
                        snap = parent.sync_backend.pull()
                        blocked = list(snap.get("blockedGroupKeywords") or [])
                        if kw not in blocked:
                            blocked.append(kw)
                        snap["blockedGroupKeywords"] = blocked
                        snap["tasks"] = [
                            t for t in (snap.get("tasks") or []) if kw not in str(t.get("chatName") or "")
                        ]
                        snap["lastSyncAt"] = datetime.now().isoformat()
                        parent.sync_backend.push(snap)
                    self._send_json({"ok": True, "blockedGroupKeywords": blocked})
                    return

                if p.startswith("/api/tasks/") and p.endswith("/toggle"):
                    task_id = urllib.parse.unquote(p[len("/api/tasks/") : -len("/toggle")])
                    now_iso = datetime.now().isoformat()
                    found = False
                    with parent.state_lock:
                        snap = parent.sync_backend.pull()
                        for t in snap.get("tasks") or []:
                            if str(t.get("id")) == task_id:
                                new_done = not bool(t.get("isCompleted", False))
                                t["isCompleted"] = new_done
                                t["completedAt"] = now_iso if new_done else None
                                t["updatedAt"] = now_iso
                                found = True
                                break
                        if found:
                            snap["lastSyncAt"] = now_iso
                            parent.sync_backend.push(snap)
                    if not found:
                        self._send_json({"error": "task_not_found"}, status=404)
                        return
                    self._send_json({"ok": True, "id": task_id})
                    return

                self._send_json({"error": "not_found"}, status=404)

            def do_DELETE(self) -> None:  # noqa: N802
                parsed = urllib.parse.urlparse(self.path)
                if not self._is_authorized(parsed):
                    self._send_json({"error": "unauthorized"}, status=401)
                    return

                if parsed.path.startswith("/api/tasks/"):
                    task_id = urllib.parse.unquote(parsed.path[len("/api/tasks/") :])
                    now_iso = datetime.now().isoformat()
                    with parent.state_lock:
                        snap = parent.sync_backend.pull()
                        kept = []
                        dismissed = set(snap.get("dismissedFingerprints") or [])
                        for t in snap.get("tasks") or []:
                            if str(t.get("id")) == task_id:
                                fp = str(t.get("fingerprint") or "")
                                if fp:
                                    dismissed.add(fp)
                            else:
                                kept.append(t)
                        snap["tasks"] = kept
                        snap["dismissedFingerprints"] = sorted(dismissed)
                        snap["lastSyncAt"] = now_iso
                        parent.sync_backend.push(snap)
                    self._send_json({"ok": True, "deleted": task_id})
                    return

                self._send_json({"error": "not_found"}, status=404)

        return Handler

    def start(self) -> int:
        self._httpd = ThreadingHTTPServer((self.host, self.port), self._build_handler())
        bound_port = int(self._httpd.server_address[1])
        self._thread = threading.Thread(
            target=self._httpd.serve_forever,
            name="taskline-ios-pwa-server",
            daemon=True,
        )
        self._thread.start()
        return bound_port

    def shutdown(self) -> None:
        if self._httpd is not None:
            self._httpd.shutdown()
            self._httpd.server_close()
            self._httpd = None
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
