#!/usr/bin/env python3
"""Packaged desktop launcher for TaskLine PC Collector (Windows .exe & macOS .app).

Double-clicking the packaged executable:
1. Checks if TaskLineCollector is already running on localhost:8787; if so, opens /setup in browser.
2. Otherwise starts the background QQ/WeChat incremental collector + iOS PWA & /setup server,
   stores config & runtime state in a clean user AppData directory, and opens the visual setup page.
"""

from __future__ import annotations

import argparse
import copy
import json
import os
import platform
import secrets
import signal
import sys
import threading
import urllib.parse
import urllib.request
import webbrowser
from typing import Any, Dict, List, Optional

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from collector import (  # noqa: E402
    CollectorEngine,
    DEFAULT_CONFIG,
    _deep_merge,
    _log,
    load_config,
)
from extractors.qq_napcat import check_napcat_status  # noqa: E402
from extractors.wechat_macos import check_wechat_macos_status  # noqa: E402
from extractors.wechat_windows import check_windows_collector_status  # noqa: E402
from sync.notifier import dispatch_alerts  # noqa: E402
from web_preview.qr_svg import make_qr_svg  # noqa: E402
from web_preview.server import DEFAULT_PUBLIC_PWA_URL, TaskLineWebServer, detect_lan_ip  # noqa: E402

DEFAULT_CLOUD_SYNC_URL = "https://taskline-cloud-sync.wjwhhh5.workers.dev"


def default_user_data_dir() -> str:
    """Return writable data dir: OS AppData when frozen, pc_collector/ when running from source."""
    if not getattr(sys, "frozen", False):
        return SCRIPT_DIR
    if sys.platform == "darwin":
        return os.path.expanduser("~/Library/Application Support/TaskLineCollector")
    if sys.platform == "win32":
        appdata = os.environ.get("APPDATA") or os.path.expanduser("~")
        return os.path.join(appdata, "TaskLineCollector")
    return os.path.expanduser("~/.config/TaskLineCollector")


def _already_running(port: int) -> bool:
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=1.5) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            return bool(data.get("ok"))
    except Exception:  # noqa: BLE001
        return False


def _save_json_atomic(path: str, data: Dict[str, Any]) -> None:
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = f"{path}.tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="TaskLine Desktop Collector Launcher")
    parser.add_argument("--data-dir", default="", help="Override config/runtime directory")
    parser.add_argument("--port", type=int, default=0, help="Override HTTP server port")
    parser.add_argument("--no-browser", action="store_true", help="Do not auto-open setup dashboard")
    args = parser.parse_args(argv)

    data_dir = os.path.abspath(os.path.expanduser(args.data_dir)) if args.data_dir else default_user_data_dir()
    os.makedirs(data_dir, exist_ok=True)
    config_path = os.path.join(data_dir, "config.json")

    if not os.path.isfile(config_path):
        initial_cfg = copy.deepcopy(DEFAULT_CONFIG)
        auto_token = secrets.token_hex(12)
        initial_cfg["sync"]["backend"] = "http"
        initial_cfg["sync"]["http"]["url"] = DEFAULT_CLOUD_SYNC_URL
        initial_cfg["sync"]["http"]["token"] = auto_token
        initial_cfg["server"]["access_token"] = auto_token
        _save_json_atomic(config_path, initial_cfg)

    cfg = load_config(config_path)
    srv_cfg = cfg.get("server") or {}
    host = str(srv_cfg.get("host") or "0.0.0.0")
    port = args.port or int(srv_cfg.get("port") or 8787)

    if _already_running(port):
        if not args.no_browser:
            webbrowser.open(f"http://127.0.0.1:{port}/setup")
        return 0

    engine_holder = {"engine": CollectorEngine(cfg, base_dir=data_dir)}
    server_holder: Dict[str, Optional[TaskLineWebServer]] = {"server": None}

    def get_setup_payload() -> Dict[str, Any]:
        cur_cfg = load_config(config_path)
        eng = engine_holder["engine"]
        qq_cfg = cur_cfg.get("qq") or {}
        qq_st = (
            check_napcat_status(str(qq_cfg.get("napcat_url") or "http://127.0.0.1:3000"))
            if qq_cfg.get("enabled", True)
            else {"online": False, "error": "已关闭"}
        )
        if sys.platform == "darwin":
            wx_st = check_wechat_macos_status(str((cur_cfg.get("wechat_macos") or {}).get("wx_cli_path") or ""))
            wx_st["mode"] = "wx-cli"
        else:
            wx_st = check_windows_collector_status(cur_cfg.get("wechat_windows") or {})

        lan_ip = detect_lan_ip()
        tok = str((cur_cfg.get("server") or {}).get("access_token") or "")
        lan_url = f"http://{lan_ip}:{port}" + (f"#token={urllib.parse.quote(tok)}" if tok else "")

        sync_cfg = cur_cfg.get("sync") or {}
        http_cfg = sync_cfg.get("http") or {}
        sb_cfg = sync_cfg.get("supabase") or {}
        pair_qs = urllib.parse.urlencode(
            {
                k: v
                for k, v in (
                    ("sync", str(http_cfg.get("url") or "").strip()),
                    ("token", str(http_cfg.get("token") or tok).strip()),
                )
                if v
            }
        )
        if sync_cfg.get("backend") == "supabase" and sb_cfg.get("url") and sb_cfg.get("api_key"):
            pair_qs = urllib.parse.urlencode(
                {
                    "sb_url": str(sb_cfg.get("url")).strip(),
                    "sb_key": str(sb_cfg.get("api_key")).strip(),
                    "sb_user": str(sb_cfg.get("user_id") or "default").strip(),
                }
            )
        public_pair = f"{DEFAULT_PUBLIC_PWA_URL}#{pair_qs}" if pair_qs else DEFAULT_PUBLIC_PWA_URL

        return {
            "config": cur_cfg,
            "config_path": config_path,
            "lan_url": lan_url,
            "public_pair_url": public_pair,
            "status": {
                "os": f"{platform.system()} {platform.machine()}",
                "qq": qq_st,
                "wechat": wx_st,
                "sync_backend": eng.sync_backend.describe(),
            },
        }

    def save_setup_payload(updates: Dict[str, Any]) -> Dict[str, Any]:
        cur = load_config(config_path)
        merged = _deep_merge(cur, updates)
        _save_json_atomic(config_path, merged)
        new_engine = CollectorEngine(merged, base_dir=data_dir)
        engine_holder["engine"] = new_engine
        srv = server_holder.get("server")
        if srv is not None:
            srv.sync_backend = new_engine.sync_backend
            srv.access_token = str((merged.get("server") or {}).get("access_token") or "").strip()
        try:
            report = new_engine.run_cycle(dry_run=False)
            return {"ok": True, "message": "配置已保存！" + report.get("summary", "")}
        except Exception as exc:  # noqa: BLE001
            return {"ok": True, "message": f"配置已保存（首次同步提示：{exc}）"}

    def run_manual_sync() -> Dict[str, Any]:
        return engine_holder["engine"].run_cycle(dry_run=False)

    def create_pairing_payload() -> Dict[str, Any]:
        cur_cfg = load_config(config_path)
        sync_cfg = cur_cfg.get("sync") or {}
        http_cfg = sync_cfg.get("http") or {}
        backend_type = str(sync_cfg.get("backend") or "local").strip().lower()
        cloud_url = str(http_cfg.get("url") or "").strip().rstrip("/")
        token = str(http_cfg.get("token") or (cur_cfg.get("server") or {}).get("access_token") or "").strip()

        # Cloud 6-digit pairing code mode (default & easiest for classmates)
        if backend_type == "http" and cloud_url:
            if len(token) < 6:
                token = secrets.token_hex(12)
                cur_cfg["sync"]["http"]["token"] = token
                cur_cfg["server"]["access_token"] = token
                _save_json_atomic(config_path, cur_cfg)
                new_engine = CollectorEngine(cur_cfg, base_dir=data_dir)
                engine_holder["engine"] = new_engine
                srv = server_holder.get("server")
                if srv is not None:
                    srv.sync_backend = new_engine.sync_backend
                    srv.access_token = token
            try:
                req = urllib.request.Request(
                    f"{cloud_url}/api/pair/create",
                    data=b"{}",
                    headers={
                        "User-Agent": "TaskLineCollector/1.0",
                        "Authorization": f"Bearer {token}",
                        "Content-Type": "application/json",
                    },
                    method="POST",
                )
                with urllib.request.urlopen(req, timeout=12) as resp:
                    res = json.loads(resp.read().decode("utf-8"))
                code = str(res.get("code") or "")
                if len(code) == 6:
                    if cloud_url == DEFAULT_CLOUD_SYNC_URL:
                        qr_url = f"{DEFAULT_PUBLIC_PWA_URL}#pair={code}"
                    else:
                        qs = urllib.parse.urlencode({"sync": cloud_url, "pair": code})
                        qr_url = f"{DEFAULT_PUBLIC_PWA_URL}#{qs}"
                    return {
                        "ok": True,
                        "mode": "cloud_code",
                        "code": code,
                        "expires_in": int(res.get("expiresIn") or 600),
                        "qr_url": qr_url,
                        "pwa_url": DEFAULT_PUBLIC_PWA_URL,
                        "qr_svg": make_qr_svg(qr_url, scale=5, border=3),
                    }
            except Exception as exc:  # noqa: BLE001
                lan_ip = detect_lan_ip()
                lan_url = f"http://{lan_ip}:{port}" + (f"#token={urllib.parse.quote(token)}" if token else "")
                return {
                    "ok": False,
                    "mode": "lan_fallback",
                    "error": f"云端配对码获取失败（{exc}），当前可先用下方局域网二维码直连",
                    "qr_url": lan_url,
                    "pwa_url": DEFAULT_PUBLIC_PWA_URL,
                    "qr_svg": make_qr_svg(lan_url, scale=5, border=3),
                }

        # Fallback: LAN / direct URL QR code
        lan_ip = detect_lan_ip()
        lan_url = f"http://{lan_ip}:{port}" + (f"#token={urllib.parse.quote(token)}" if token else "")
        return {
            "ok": True,
            "mode": "lan_direct",
            "code": "",
            "qr_url": lan_url,
            "pwa_url": DEFAULT_PUBLIC_PWA_URL,
            "qr_svg": make_qr_svg(lan_url, scale=5, border=3),
        }

    def run_test_notify() -> Dict[str, Any]:
        eng = engine_holder["engine"]
        return dispatch_alerts(
            [
                {
                    "event": "test",
                    "title": "拾务 TaskLine 锁屏推送测试成功",
                    "body": f"来自 {platform.node()} ({platform.system()}) 电脑采集器的测试提醒。",
                    "urgent": False,
                }
            ],
            bark=eng.bark,
            webhook=eng.webhook,
        )

    web_server = TaskLineWebServer(
        host=host,
        port=port,
        sync_backend=engine_holder["engine"].sync_backend,
        access_token=str(srv_cfg.get("access_token") or ""),
        on_manual_sync=run_manual_sync,
        on_get_setup=get_setup_payload,
        on_save_setup=save_setup_payload,
        on_test_notify=run_test_notify,
        on_create_pair=create_pairing_payload,
        state_lock=engine_holder["engine"].lock,
    )
    server_holder["server"] = web_server
    bound_port = web_server.start()
    lan_ip = detect_lan_ip()
    _log(f"电脑设置中心：http://127.0.0.1:{bound_port}/setup")
    _log(f"iPhone 局域网访问：http://{lan_ip}:{bound_port}")

    if not args.no_browser:
        threading.Timer(0.6, lambda: webbrowser.open(f"http://127.0.0.1:{bound_port}/setup")).start()

    stop_event = threading.Event()

    def _on_sig(_s: int, _f: Any) -> None:
        stop_event.set()

    signal.signal(signal.SIGINT, _on_sig)
    signal.signal(signal.SIGTERM, _on_sig)

    try:
        while not stop_event.is_set():
            try:
                engine_holder["engine"].run_cycle(dry_run=False)
            except Exception as exc:  # noqa: BLE001
                _log(f"同步周期异常：{exc}")
            interval = max(30, int(engine_holder["engine"].cfg.get("poll_interval_seconds") or 180))
            stop_event.wait(interval)
    finally:
        web_server.shutdown()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
