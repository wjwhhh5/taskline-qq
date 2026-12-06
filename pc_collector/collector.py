#!/usr/bin/env python3
"""TaskLine PC Collector (Windows & macOS) — decoupled background extractor for iOS.

Usage examples:
  python3 collector.py --doctor            # Check QQ/WeChat/Sync/Push readiness
  python3 collector.py --once --dry-run    # Safe read-only preview without saving/pushing
  python3 collector.py --once              # Run one full incremental sync cycle
  python3 collector.py --serve             # Run periodic background collector + iPhone PWA server
  python3 collector.py --test-notify       # Send a test alert to Bark / Webhook
"""

from __future__ import annotations

import argparse
import copy
import json
import os
import platform
import shutil
import signal
import sys
import threading
import time
from datetime import datetime
from typing import Any, Dict, List, Optional, Set, Tuple

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from extractors.deepseek_llm import extract_tasks_via_cloud_ai, extract_tasks_with_llm  # noqa: E402
from extractors.models import DEFAULT_BLOCKED_KEYWORDS, RawMessage, TodoTask, merge_task_lists  # noqa: E402
from extractors.qq_napcat import check_napcat_status, collect_qq_messages  # noqa: E402
from extractors.rule_filter import extract_tasks_by_rules, is_candidate_actionable  # noqa: E402
from extractors.wechat_macos import check_wechat_macos_status, collect_wechat_macos_messages  # noqa: E402
from extractors.wechat_windows import check_windows_collector_status, collect_wechat_windows_messages  # noqa: E402
from sync.cloud_sync import SyncBackend, create_sync_backend  # noqa: E402
from sync.notifier import BarkNotifier, DeadlineAlertTracker, WebhookNotifier, dispatch_alerts  # noqa: E402
from web_preview.server import TaskLineWebServer, detect_lan_ip  # noqa: E402


DEFAULT_CONFIG: Dict[str, Any] = {
    "poll_interval_seconds": 180,
    "scan_days": 15,
    "course_long_scan_days": 45,
    "include_private_chats": True,
    "blocked_group_keywords": [],
    "qq": {
        "enabled": True,
        "napcat_url": "http://127.0.0.1:3000",
        "napcat_token": "",
    },
    "wechat_macos": {
        "enabled": True,
        "wx_cli_path": "~/.local/bin/wx-cli",
    },
    "wechat_windows": {
        "enabled": True,
        "mode": "auto",
        "db_dir": "",
        "capture_qq_toasts": True,
        "capture_wechat_toasts": True,
        "external_cli_cmd": "",
    },
    "llm": {
        "enabled": True,
        "use_cloud_ai": True,
        "base_url": "https://api.deepseek.com/v1",
        "model": "deepseek-chat",
        "api_key": "",
        "redact_pii": True,
    },
    "sync": {
        "backend": "local",
        "local_state_path": "runtime/taskline_state.json",
        "supabase": {"url": "", "api_key": "", "user_id": "default"},
        "webdav": {"url": "", "username": "", "password": ""},
        "http": {"url": "", "token": ""},
    },
    "notify": {
        "deadline_lead_minutes": 60,
        "bark": {
            "server_url": "https://api.day.app",
            "device_key": "",
            "group": "TaskLine",
            "sound": "minuet",
            "open_url": "",
        },
        "webhook": {"url": "", "token": ""},
    },
    "server": {
        "host": "0.0.0.0",
        "port": 8787,
        "access_token": "",
    },
}


def _deep_merge(base: Dict[str, Any], override: Dict[str, Any]) -> Dict[str, Any]:
    out = copy.deepcopy(base)
    for k, v in override.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _deep_merge(out[k], v)
        else:
            out[k] = v
    return out


def _resolve_relative_path(path_value: str, base_dir: str) -> str:
    expanded = os.path.expanduser(path_value)
    if os.path.isabs(expanded):
        return expanded
    return os.path.abspath(os.path.join(base_dir, expanded))


def load_config(config_path: str) -> Dict[str, Any]:
    cfg = copy.deepcopy(DEFAULT_CONFIG)
    if os.path.isfile(config_path):
        with open(config_path, "r", encoding="utf-8") as f:
            user_cfg = json.load(f)
        if isinstance(user_cfg, dict):
            cfg = _deep_merge(cfg, user_cfg)

    # Optional environment variable overrides for keeping secrets out of config.json
    if os.environ.get("TASKLINE_LLM_API_KEY"):
        cfg["llm"]["api_key"] = os.environ["TASKLINE_LLM_API_KEY"]
    if os.environ.get("TASKLINE_BARK_KEY"):
        cfg["notify"]["bark"]["device_key"] = os.environ["TASKLINE_BARK_KEY"]
    if os.environ.get("TASKLINE_SUPABASE_KEY"):
        cfg["sync"]["supabase"]["api_key"] = os.environ["TASKLINE_SUPABASE_KEY"]
    if os.environ.get("TASKLINE_HTTP_TOKEN"):
        cfg["sync"]["http"]["token"] = os.environ["TASKLINE_HTTP_TOKEN"]
    if os.environ.get("TASKLINE_ACCESS_TOKEN"):
        cfg["server"]["access_token"] = os.environ["TASKLINE_ACCESS_TOKEN"]
    return cfg


def _load_cursor_state(path: str) -> Dict[str, Any]:
    default_state = {
        "initialized": False,
        "cursors": {"qq": 0.0, "wechat_macos": 0.0, "wechat_windows": 0.0},
        "notified_ids": [],
        "deadline_reminded_ids": [],
    }
    if not os.path.isfile(path):
        return default_state
    try:
        with open(path, "r", encoding="utf-8") as f:
            loaded = json.load(f)
        if isinstance(loaded, dict):
            return _deep_merge(default_state, loaded)
    except Exception:  # noqa: BLE001
        pass
    return default_state


def _save_cursor_state(path: str, data: Dict[str, Any]) -> None:
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = f"{path}.tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)


def _log(msg: str) -> None:
    ts = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    line = f"[{ts}] {msg}"
    if sys.stdout is not None:
        try:
            print(line, flush=True)
        except Exception:  # noqa: BLE001
            pass


class CollectorEngine:
    """Coordinates incremental message collection, extraction, bidirectional sync, and push alerts."""

    def __init__(self, cfg: Dict[str, Any], base_dir: str = SCRIPT_DIR) -> None:
        self.cfg = cfg
        self.base_dir = base_dir
        self.lock = threading.Lock()
        self.cursor_path = os.path.join(base_dir, "runtime", "collector_cursor.json")

        sync_cfg = copy.deepcopy(cfg.get("sync") or {})
        local_rel = str(sync_cfg.get("local_state_path") or "runtime/taskline_state.json")
        default_local = _resolve_relative_path(local_rel, base_dir)
        sync_cfg["local_state_path"] = default_local
        self.sync_backend: SyncBackend = create_sync_backend(sync_cfg, default_local)

        notify_cfg = cfg.get("notify") or {}
        bark_cfg = notify_cfg.get("bark") or {}
        self.bark = BarkNotifier(
            device_key=str(bark_cfg.get("device_key") or ""),
            server_url=str(bark_cfg.get("server_url") or "https://api.day.app"),
            group=str(bark_cfg.get("group") or "TaskLine"),
            sound=str(bark_cfg.get("sound") or "minuet"),
            open_url=str(bark_cfg.get("open_url") or ""),
        )
        wh_cfg = notify_cfg.get("webhook") or {}
        self.webhook = WebhookNotifier(
            url=str(wh_cfg.get("url") or ""),
            token=str(wh_cfg.get("token") or ""),
        )

    def run_cycle(self, *, dry_run: bool = False) -> Dict[str, Any]:
        with self.lock:
            now = datetime.now()
            cursor_state = _load_cursor_state(self.cursor_path)
            cursors = dict(cursor_state.get("cursors") or {})
            is_initial_run = not bool(cursor_state.get("initialized"))

            # 1. Pull latest state from sync backend (captures iPhone completions / deletions / blocks)
            try:
                remote_snap = self.sync_backend.pull()
            except Exception as exc:  # noqa: BLE001
                _log(f"拉取远端同步状态失败，将仅基于空状态继续: {exc}")
                remote_snap = {
                    "tasks": [],
                    "dismissedFingerprints": [],
                    "blockedGroupKeywords": [],
                }

            remote_tasks = [
                TodoTask.from_dict(t)
                for t in (remote_snap.get("tasks") or [])
                if isinstance(t, dict)
            ]
            dismissed_set: Set[str] = set(remote_snap.get("dismissedFingerprints") or [])
            blocked_keywords: List[str] = list(
                dict.fromkeys(
                    list(DEFAULT_BLOCKED_KEYWORDS)
                    + list(self.cfg.get("blocked_group_keywords") or [])
                    + list(remote_snap.get("blockedGroupKeywords") or [])
                )
            )

            scan_days = int(self.cfg.get("scan_days") or 15)
            course_days = int(self.cfg.get("course_long_scan_days") or 45)
            include_private = bool(self.cfg.get("include_private_chats", True))

            collected: List[RawMessage] = []
            source_stats: Dict[str, Any] = {}

            # 2A. Cross-platform QQ via NapCat OneBot 11
            qq_cfg = self.cfg.get("qq") or {}
            if qq_cfg.get("enabled", True):
                qq_msgs, qq_meta = collect_qq_messages(
                    base_url=str(qq_cfg.get("napcat_url") or "http://127.0.0.1:3000"),
                    token=str(qq_cfg.get("napcat_token") or ""),
                    since_ts=float(cursors.get("qq") or 0.0),
                    scan_days=scan_days,
                    course_long_scan_days=course_days,
                    include_private_chats=include_private,
                    blocked_keywords=blocked_keywords,
                    now=now,
                )
                collected.extend(qq_msgs)
                source_stats["qq"] = qq_meta
                if qq_meta.get("max_ts", 0.0) > float(cursors.get("qq") or 0.0):
                    cursors["qq"] = float(qq_meta["max_ts"])

            # 2B. macOS WeChat via wx-cli
            wx_mac_cfg = self.cfg.get("wechat_macos") or {}
            if wx_mac_cfg.get("enabled", True) and sys.platform == "darwin":
                wx_msgs, wx_meta = collect_wechat_macos_messages(
                    wx_cli_path=str(wx_mac_cfg.get("wx_cli_path") or ""),
                    since_ts=float(cursors.get("wechat_macos") or 0.0),
                    scan_days=scan_days,
                    include_private_chats=include_private,
                    blocked_keywords=blocked_keywords,
                    now=now,
                )
                collected.extend(wx_msgs)
                source_stats["wechat_macos"] = wx_meta
                if wx_meta.get("max_ts", 0.0) > float(cursors.get("wechat_macos") or 0.0):
                    cursors["wechat_macos"] = float(wx_meta["max_ts"])

            # 2C. Windows WeChat / zero-config Windows Toast notifications
            wx_win_cfg = self.cfg.get("wechat_windows") or {}
            if wx_win_cfg.get("enabled", True) and (
                sys.platform == "win32"
                or str(wx_win_cfg.get("db_dir") or "").strip()
                or str(wx_win_cfg.get("external_cli_cmd") or "").strip()
            ):
                win_msgs, win_meta = collect_wechat_windows_messages(
                    cfg=wx_win_cfg,
                    since_ts=float(cursors.get("wechat_windows") or 0.0),
                    scan_days=scan_days,
                    include_private_chats=include_private,
                    blocked_keywords=blocked_keywords,
                    now=now,
                )
                collected.extend(win_msgs)
                source_stats["wechat_windows"] = win_meta
                if win_meta.get("max_ts", 0.0) > float(cursors.get("wechat_windows") or 0.0):
                    cursors["wechat_windows"] = float(win_meta["max_ts"])

            # 3. Fast local filter & deduplication before AI/rule extraction
            seen_fps: Set[str] = {t.fingerprint for t in remote_tasks if t.fingerprint} | dismissed_set
            candidates: List[RawMessage] = []
            for m in collected:
                if not is_candidate_actionable(
                    m,
                    blocked_keywords=blocked_keywords,
                    include_private_chats=include_private,
                ):
                    continue
                if m.fingerprint in seen_fps:
                    continue
                candidates.append(m)
                seen_fps.add(m.fingerprint)

            # 4. Extract structured tasks (Own API Key -> Default Cloud AI -> Local Rule Fallback)
            llm_cfg = self.cfg.get("llm") or {}
            llm_enabled = bool(llm_cfg.get("enabled", True))
            llm_key = str(llm_cfg.get("api_key") or "").strip()
            sync_http = (self.cfg.get("sync") or {}).get("http") or {}
            cloud_ai_url = str(sync_http.get("url") or "").strip()
            cloud_ai_token = str(
                sync_http.get("token") or (self.cfg.get("server") or {}).get("access_token") or ""
            ).strip()
            use_cloud_ai = (
                llm_enabled
                and not llm_key
                and bool(llm_cfg.get("use_cloud_ai", True))
                and bool(cloud_ai_url)
                and len(cloud_ai_token) >= 6
            )
            extracted_tasks: List[TodoTask] = []
            extractor_used = "rules"

            if candidates:
                if llm_enabled and llm_key:
                    try:
                        extracted_tasks = extract_tasks_with_llm(
                            api_key=llm_key,
                            base_url=str(llm_cfg.get("base_url") or "https://api.deepseek.com/v1"),
                            model=str(llm_cfg.get("model") or "deepseek-chat"),
                            candidates=candidates,
                            existing_tasks=remote_tasks,
                            dismissed=dismissed_set,
                            redact_pii=bool(llm_cfg.get("redact_pii", True)),
                            now=now,
                        )
                        extractor_used = f"llm({llm_cfg.get('model') or 'deepseek-chat'})"
                    except Exception as exc:  # noqa: BLE001
                        _log(f"AI 提炼失败，自动降级为本地规则提取: {exc}")
                        extracted_tasks = extract_tasks_by_rules(
                            candidates,
                            existing_tasks=remote_tasks,
                            dismissed=dismissed_set,
                            now=now,
                        )
                        extractor_used = "rules(fallback)"
                elif use_cloud_ai:
                    try:
                        extracted_tasks = extract_tasks_via_cloud_ai(
                            cloud_url=cloud_ai_url,
                            auth_token=cloud_ai_token,
                            candidates=candidates,
                            existing_tasks=remote_tasks,
                            dismissed=dismissed_set,
                            redact_pii=bool(llm_cfg.get("redact_pii", True)),
                            now=now,
                        )
                        extractor_used = "cloud_ai"
                    except Exception as exc:  # noqa: BLE001
                        _log(f"云端共享 AI 暂不可用，自动降级为本地规则提取: {exc}")
                        extracted_tasks = extract_tasks_by_rules(
                            candidates,
                            existing_tasks=remote_tasks,
                            dismissed=dismissed_set,
                            now=now,
                        )
                        extractor_used = "rules(fallback)"
                else:
                    extracted_tasks = extract_tasks_by_rules(
                        candidates,
                        existing_tasks=remote_tasks,
                        dismissed=dismissed_set,
                        now=now,
                    )

            # 5. Bidirectional merge (preserves iPhone completions/deletions)
            merged_tasks = merge_task_lists(remote_tasks, extracted_tasks, dismissed_set)

            # 6. Prepare lock-screen & pre-deadline alerts
            tracker = DeadlineAlertTracker(
                notified_ids=cursor_state.get("notified_ids") or [],
                deadline_reminded_ids=cursor_state.get("deadline_reminded_ids") or [],
            )
            lead_mins = int((self.cfg.get("notify") or {}).get("deadline_lead_minutes") or 60)
            new_alerts = tracker.collect_new_task_alerts(merged_tasks, is_initial_run=is_initial_run)
            ddl_alerts = tracker.collect_deadline_alerts(merged_tasks, lead_minutes=lead_mins, now=now)
            all_alerts = new_alerts + ddl_alerts

            push_result: Dict[str, Any] = {"alerts_count": len(all_alerts), "sent": 0, "errors": []}

            if not dry_run:
                snapshot = {
                    "tasks": [t.to_dict() for t in merged_tasks],
                    "dismissedFingerprints": sorted(dismissed_set),
                    "blockedGroupKeywords": blocked_keywords,
                    "lastSyncAt": now.isoformat(),
                }
                self.sync_backend.push(snapshot)

                if all_alerts:
                    push_result = dispatch_alerts(all_alerts, bark=self.bark, webhook=self.webhook)

                tracker_state = tracker.to_state_dict()
                _save_cursor_state(
                    self.cursor_path,
                    {
                        "initialized": True,
                        "cursors": cursors,
                        "notified_ids": tracker_state["notified_ids"],
                        "deadline_reminded_ids": tracker_state["deadline_reminded_ids"],
                    },
                )

            summary = (
                f"抓取 {len(collected)} 条原始消息 -> 过滤候选 {len(candidates)} 条 -> "
                f"新提炼 {len(extracted_tasks)} 条待办（共 {len(merged_tasks)} 条，方式：{extractor_used}）"
            )
            _log(("[试运行] " if dry_run else "") + summary)

            return {
                "dry_run": dry_run,
                "summary": summary,
                "collected_count": len(collected),
                "candidates_count": len(candidates),
                "new_tasks_count": len(extracted_tasks),
                "total_tasks_count": len(merged_tasks),
                "extractor_used": extractor_used,
                "sources": source_stats,
                "push": push_result,
                "preview_tasks": [t.to_dict() for t in extracted_tasks[:10]],
            }


def run_doctor(cfg: Dict[str, Any], engine: CollectorEngine) -> int:
    print("=== TaskLine PC Collector 环境体检 (--doctor) ===")
    print(f"操作系统 : {platform.system()} {platform.release()} ({platform.machine()})")
    print(f"Python   : {sys.version.split()[0]}")
    print(f"同步后端 : {engine.sync_backend.describe()}")

    qq_cfg = cfg.get("qq") or {}
    if qq_cfg.get("enabled", True):
        qq_st = check_napcat_status(
            str(qq_cfg.get("napcat_url") or "http://127.0.0.1:3000"),
            token=str(qq_cfg.get("napcat_token") or ""),
        )
        if qq_st.get("online"):
            print(f"[OK]   QQ (NapCat) : 已连接 ({qq_st.get('nickname') or qq_st.get('user_id')})")
        else:
            print(f"[WARN] QQ (NapCat) : 未连接 ({qq_st.get('error')})")
    else:
        print("[SKIP] QQ (NapCat) : 已在配置中关闭")

    if sys.platform == "darwin":
        wx_st = check_wechat_macos_status(str((cfg.get("wechat_macos") or {}).get("wx_cli_path") or ""))
        if wx_st.get("available"):
            print(f"[OK]   macOS 微信  : wx-cli 可用 ({wx_st.get('path')})")
        else:
            print(f"[WARN] macOS 微信  : {wx_st.get('error')}")
    else:
        win_st = check_windows_collector_status(cfg.get("wechat_windows") or {})
        if win_st.get("available"):
            print(f"[OK]   Windows抓取 : 模式={win_st.get('mode')} 就绪")
        else:
            print(f"[WARN] Windows抓取 : 模式={win_st.get('mode')} ({win_st.get('error')})")

    llm_cfg = cfg.get("llm") or {}
    has_key = bool(str(llm_cfg.get("api_key") or "").strip())
    sync_http = (cfg.get("sync") or {}).get("http") or {}
    has_cloud_ai = bool(llm_cfg.get("use_cloud_ai", True)) and bool(str(sync_http.get("url") or "").strip())
    if llm_cfg.get("enabled", True) and has_key:
        print(f"[OK]   AI 提炼     : 已配置个人 {llm_cfg.get('model')} (脱敏={'开' if llm_cfg.get('redact_pii', True) else '关'})")
    elif llm_cfg.get("enabled", True) and has_cloud_ai:
        print(f"[OK]   AI 提炼     : 已启用免费云端 AI 提炼（无需个人 Key，脱敏={'开' if llm_cfg.get('redact_pii', True) else '关'}）")
    else:
        print("[INFO] AI 提炼     : 未填写 api_key，将自动使用零成本本地规则提取")

    if engine.bark.enabled:
        print(f"[OK]   Bark 推送   : 已配置 ({engine.bark.server_url})")
    else:
        print("[INFO] Bark 推送   : 未配置 device_key（填写后可向 iPhone 发锁屏提醒）")

    if engine.webhook.enabled:
        print("[OK]   Webhook     : 已配置")

    srv_cfg = cfg.get("server") or {}
    lan_ip = detect_lan_ip()
    print(f"[INFO] iPhone 预览 : 运行 --serve 后访问 http://{lan_ip}:{srv_cfg.get('port', 8787)}")
    return 0


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="TaskLine PC Collector (Win/Mac -> iOS)")
    parser.add_argument(
        "--config",
        default=os.path.join(SCRIPT_DIR, "config.json"),
        help="配置文件路径（默认 pc_collector/config.json）",
    )
    parser.add_argument("--init-config", action="store_true", help="从 config.example.json 生成 config.json")
    parser.add_argument("--doctor", action="store_true", help="检查本机抓取与同步配置状态")
    parser.add_argument("--once", action="store_true", help="仅执行一次同步后退出")
    parser.add_argument("--dry-run", action="store_true", help="试运行：只读取和预览，不写文件也不发推送")
    parser.add_argument("--serve", action="store_true", help="同时启动内置 iPhone Safari PWA 预览服务")
    parser.add_argument("--host", default="", help="覆盖 PWA 服务监听地址")
    parser.add_argument("--port", type=int, default=0, help="覆盖 PWA 服务端口")
    parser.add_argument("--interval", type=int, default=0, help="覆盖轮询间隔秒数")
    parser.add_argument("--test-notify", action="store_true", help="向已配置的 Bark/Webhook 发送测试推送")
    args = parser.parse_args(argv)

    if args.init_config:
        example = os.path.join(SCRIPT_DIR, "config.example.json")
        if os.path.exists(args.config):
            print(f"配置文件已存在：{args.config}")
        else:
            shutil.copyfile(example, args.config)
            print(f"已生成配置文件：{args.config}（请按需填写 DeepSeek / Bark / 同步信息）")
        return 0

    cfg = load_config(args.config)
    engine = CollectorEngine(cfg, base_dir=SCRIPT_DIR)

    if args.doctor:
        return run_doctor(cfg, engine)

    if args.test_notify:
        res = dispatch_alerts(
            [
                {
                    "event": "test",
                    "title": "拾务 TaskLine 推送测试成功",
                    "body": f"来自 {platform.node()} ({platform.system()}) 的测试提醒，锁屏通道已打通。",
                    "urgent": False,
                }
            ],
            bark=engine.bark,
            webhook=engine.webhook,
        )
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0 if res["sent"] > 0 else 1

    if args.once:
        report = engine.run_cycle(dry_run=args.dry_run)
        if args.dry_run:
            print(json.dumps(report, ensure_ascii=False, indent=2))
        return 0

    # Continuous background daemon loop (optionally paired with iPhone PWA HTTP server)
    stop_event = threading.Event()

    def _handle_signal(_signum: int, _frame: Any) -> None:
        _log("收到退出信号，正在停止采集器...")
        stop_event.set()

    signal.signal(signal.SIGINT, _handle_signal)
    signal.signal(signal.SIGTERM, _handle_signal)

    web_server: Optional[TaskLineWebServer] = None
    if args.serve:
        srv_cfg = cfg.get("server") or {}
        host = args.host or str(srv_cfg.get("host") or "0.0.0.0")
        port = args.port or int(srv_cfg.get("port") or 8787)
        token = str(srv_cfg.get("access_token") or "")
        web_server = TaskLineWebServer(
            host=host,
            port=port,
            sync_backend=engine.sync_backend,
            access_token=token,
            on_manual_sync=lambda: engine.run_cycle(dry_run=args.dry_run),
            state_lock=engine.lock,
        )
        bound_port = web_server.start()
        lan_ip = detect_lan_ip()
        _log(f"iPhone PWA 预览服务已启动：http://{lan_ip}:{bound_port} （Safari 打开 -> 分享 -> 添加到主屏幕）")

    interval = max(15, args.interval or int(cfg.get("poll_interval_seconds") or 180))
    _log(f"TaskLine PC Collector 已启动，每 {interval} 秒自动增量同步一次（后端：{engine.sync_backend.describe()}）")

    try:
        while not stop_event.is_set():
            try:
                engine.run_cycle(dry_run=args.dry_run)
            except Exception as exc:  # noqa: BLE001
                _log(f"本轮同步异常（将在下轮重试）: {exc}")
            stop_event.wait(interval)
    finally:
        if web_server is not None:
            web_server.shutdown()
        _log("TaskLine PC Collector 已安全退出。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
