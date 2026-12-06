"""Windows QQ & WeChat collector: supports decrypted SQLite DBs, WinRT Toasts, and external CLI.

Three clean modes selectable via config:
1. ``sqlite_db``: Read-only incremental scan of decrypted Windows WeChat SQLite DBs
   (compatible with PyWxDump / WeFlow WeChat 3.x ``MSG*.db`` + ``MicroMsg.db`` and
   WeChat 4.x ``message_*.db`` + ``contact.db``).
2. ``win_notifications``: Zero-config Windows 10/11 native WinRT
   ``UserNotificationListener`` reading live desktop toast notifications from both
   Windows WeChat and Windows QQ (no DB decryption, no Docker!).
3. ``external_cli``: Invokes a user-configured command outputting JSON message records.
"""

from __future__ import annotations

import glob
import json
import os
import re
import shlex
import shutil
import sqlite3
import subprocess
import sys
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta
from typing import Any, Dict, Iterable, List, Optional, Tuple

from .models import RawMessage
from .rule_filter import is_blocked_chat


# PowerShell WinRT snippet for zero-config Windows 10/11 desktop notification capture.
WINRT_TOAST_PS_SCRIPT = r"""
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.UI.Notifications.Management.UserNotificationListener, Windows.UI.Notifications, ContentType=WindowsRuntime]
$null = [Windows.UI.Notifications.NotificationKinds, Windows.UI.Notifications, ContentType=WindowsRuntime]
$null = [Windows.UI.Notifications.KnownNotificationBindings, Windows.UI.Notifications, ContentType=WindowsRuntime]

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]

function Await-WinRT($winRtTask, $resultType) {
    $asTask = $asTaskGeneric.MakeGenericMethod($resultType)
    $netTask = $asTask.Invoke($null, @($winRtTask))
    $netTask.Wait(-1) | Out-Null
    return $netTask.Result
}

$listener = [Windows.UI.Notifications.Management.UserNotificationListener]::Current
$access = Await-WinRT ($listener.RequestAccessAsync()) ([Windows.UI.Notifications.Management.UserNotificationListenerAccessStatus])
if ($access.ToString() -ne "Allowed") {
    @{ status = "denied"; access = $access.ToString(); notifications = @() } | ConvertTo-Json -Compress
    exit 0
}

$notifs = Await-WinRT ($listener.GetNotificationsAsync([Windows.UI.Notifications.NotificationKinds]::Toast)) ([System.Collections.Generic.IReadOnlyList[Windows.UI.Notifications.UserNotification]])
$out = @()
foreach ($n in $notifs) {
    try {
        $appName = $n.AppInfo.DisplayInfo.DisplayName
        $aumid = $n.AppInfo.AppUserModelId
        $binding = $n.Notification.Visual.GetBinding([Windows.UI.Notifications.KnownNotificationBindings]::ToastGeneric)
        if ($null -eq $binding) { continue }
        $texts = @()
        foreach ($el in $binding.GetTextElements()) {
            if ($el.Text) { $texts += $el.Text }
        }
        if ($texts.Count -eq 0) { continue }
        $out += @{
            id = $n.Id
            app = $appName
            aumid = $aumid
            timestamp = $n.CreationTime.ToUnixTimeSeconds()
            texts = $texts
        }
    } catch {
        continue
    }
}
@{ status = "ok"; access = "Allowed"; notifications = $out } | ConvertTo-Json -Depth 5 -Compress
"""


def check_windows_collector_status(cfg: Dict[str, Any]) -> Dict[str, Any]:
    mode = str(cfg.get("mode") or "auto").strip().lower()
    db_dir = os.path.expanduser(str(cfg.get("db_dir") or "").strip())
    ext_cmd = str(cfg.get("external_cli_cmd") or "").strip()

    if mode == "auto":
        if db_dir and os.path.isdir(db_dir):
            resolved_mode = "sqlite_db"
        elif ext_cmd:
            resolved_mode = "external_cli"
        elif sys.platform == "win32":
            resolved_mode = "win_notifications"
        else:
            resolved_mode = "inactive"
    else:
        resolved_mode = mode

    if resolved_mode == "sqlite_db":
        if not db_dir or not os.path.isdir(db_dir):
            return {"available": False, "mode": "sqlite_db", "error": f"目录不存在: {db_dir or '(未配置)'}"}
        dbs = _find_wechat_msg_dbs(db_dir)
        return {
            "available": bool(dbs),
            "mode": "sqlite_db",
            "db_dir": db_dir,
            "db_count": len(dbs),
            "error": "" if dbs else "目录内未发现 MSG*.db 或 message*.db",
        }

    if resolved_mode == "external_cli":
        return {
            "available": bool(ext_cmd),
            "mode": "external_cli",
            "cmd": ext_cmd,
            "error": "" if ext_cmd else "未配置 external_cli_cmd",
        }

    if resolved_mode == "win_notifications":
        if sys.platform != "win32":
            return {"available": False, "mode": "win_notifications", "error": "仅在 Windows 10/11 可用"}
        ps = shutil.which("powershell.exe") or shutil.which("powershell")
        return {
            "available": bool(ps),
            "mode": "win_notifications",
            "powershell": ps or "",
            "error": "" if ps else "未找到 powershell.exe",
        }

    return {"available": False, "mode": resolved_mode, "error": "非 Windows 环境且未配置 Windows 数据库路径"}


def _open_ro_sqlite(path: str) -> sqlite3.Connection:
    # URI read-only mode guarantees collector never locks or modifies WeChat DB files.
    abs_path = os.path.abspath(path).replace("\\", "/")
    return sqlite3.connect(f"file:{abs_path}?mode=ro", uri=True, timeout=5.0)


def _find_wechat_msg_dbs(db_dir: str) -> List[str]:
    patterns = [
        os.path.join(db_dir, "MSG*.db"),
        os.path.join(db_dir, "Multi", "MSG*.db"),
        os.path.join(db_dir, "message_*.db"),
        os.path.join(db_dir, "message", "message_*.db"),
    ]
    found: List[str] = []
    for pat in patterns:
        found.extend(glob.glob(pat))
    return sorted(set(found))


def _load_contacts_map(db_dir: str) -> Dict[str, str]:
    """Load talker username -> display name map from MicroMsg.db (v3) or contact.db (v4)."""
    contacts: Dict[str, str] = {}
    candidates = [
        os.path.join(db_dir, "MicroMsg.db"),
        os.path.join(db_dir, "Multi", "MicroMsg.db"),
        os.path.join(db_dir, "contact.db"),
        os.path.join(db_dir, "contact", "contact.db"),
    ]
    for path in candidates:
        if not os.path.isfile(path):
            continue
        try:
            conn = _open_ro_sqlite(path)
            cur = conn.cursor()
            tables = {row[0] for row in cur.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if "Contact" in tables:
                for uname, remark, nick in cur.execute(
                    "SELECT UserName, Remark, NickName FROM Contact"
                ):
                    if uname:
                        contacts[str(uname)] = str(remark or nick or uname).strip()
            elif "contact" in tables:
                cols = {r[1] for r in cur.execute("PRAGMA table_info(contact)")}
                nick_col = "nick_name" if "nick_name" in cols else "nickname"
                remark_col = "remark" if "remark" in cols else nick_col
                for uname, remark, nick in cur.execute(
                    f"SELECT username, {remark_col}, {nick_col} FROM contact"
                ):
                    if uname:
                        contacts[str(uname)] = str(remark or nick or uname).strip()
            conn.close()
        except Exception:  # noqa: BLE001
            continue
    return contacts


def _clean_wechat_raw_content(raw_text: str, msg_type: int, is_group: bool) -> Tuple[str, str, bool, bool]:
    """Return (clean_text, parsed_sender_id, is_at_all, has_attachment)."""
    sender_id = ""
    text = (raw_text or "").strip()
    if is_group and ":\n" in text:
        head, rest = text.split(":\n", 1)
        if len(head) <= 64 and " " not in head and "<" not in head:
            sender_id = head.strip()
            text = rest.strip()

    has_attachment = msg_type in (3, 34, 43, 47, 49)
    # Parse XML appmsg (links, files, mini-programs, quotes)
    if text.startswith("<") and ("<msg>" in text or "<appmsg" in text):
        try:
            root = ET.fromstring(text)
            title = (root.findtext(".//title") or "").strip()
            des = (root.findtext(".//des") or "").strip()
            if title or des:
                text = " ".join(p for p in (title, des) if p)
                has_attachment = True
            else:
                text = "[卡片/附件消息]"
                has_attachment = True
        except ET.ParseError:
            m_title = re.search(r"<title>(.*?)</title>", text, flags=re.DOTALL)
            if m_title:
                text = m_title.group(1).strip()
                has_attachment = True
            else:
                text = "[附件消息]"
                has_attachment = True
    elif msg_type == 3 and not text:
        text = "[图片]"
    elif msg_type == 43 and not text:
        text = "[视频]"

    is_at_all = ("@所有人" in text) or ("@全体成员" in text)
    return text, sender_id, is_at_all, has_attachment


def collect_wechat_windows_sqlite(
    *,
    db_dir: str,
    since_ts: float = 0.0,
    scan_days: int = 15,
    max_messages: int = 1200,
    include_private_chats: bool = True,
    blocked_keywords: Iterable[str] = (),
    now: Optional[datetime] = None,
) -> Tuple[List[RawMessage], Dict[str, Any]]:
    """Read-only incremental scan of decrypted Windows WeChat SQLite databases."""
    resolved_dir = os.path.expanduser(db_dir.strip())
    if not resolved_dir or not os.path.isdir(resolved_dir):
        return [], {
            "available": False,
            "mode": "sqlite_db",
            "error": f"Windows 微信数据库目录不存在: {resolved_dir}",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    msg_dbs = _find_wechat_msg_dbs(resolved_dir)
    if not msg_dbs:
        return [], {
            "available": False,
            "mode": "sqlite_db",
            "error": f"目录 {resolved_dir} 中未找到 MSG*.db / message_*.db",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    ref_now = now or datetime.now()
    blocked_list = list(blocked_keywords)
    window_floor = (ref_now - timedelta(days=scan_days)).timestamp()
    bookmark_floor = max(0.0, since_ts - 60.0) if since_ts > 0 else 0.0
    effective_floor = int(max(window_floor, bookmark_floor))

    contacts = _load_contacts_map(resolved_dir)
    messages: List[RawMessage] = []
    max_seen_ts = since_ts
    dbs_scanned = 0

    for db_path in msg_dbs:
        try:
            conn = _open_ro_sqlite(db_path)
            cur = conn.cursor()
            tables = [r[0] for r in cur.execute("SELECT name FROM sqlite_master WHERE type='table'")]
            dbs_scanned += 1

            # WeChat 3.x MSG table
            if "MSG" in tables:
                rows = cur.execute(
                    """
                    SELECT StrTalker, StrContent, CreateTime, Type, IsSender
                    FROM MSG
                    WHERE CreateTime >= ?
                    ORDER BY CreateTime DESC
                    LIMIT ?
                    """,
                    (effective_floor, max_messages),
                ).fetchall()
                for talker, raw_content, ctime, mtype, is_sender in rows:
                    if not talker or not ctime:
                        continue
                    ts = float(ctime)
                    if ts > max_seen_ts:
                        max_seen_ts = ts
                    talker_str = str(talker)
                    is_group = talker_str.endswith("@chatroom")
                    if not is_group and not include_private_chats:
                        continue
                    chat_name = contacts.get(talker_str, talker_str)
                    if is_blocked_chat(chat_name, blocked_list):
                        continue
                    content_str = (
                        raw_content.decode("utf-8", errors="ignore")
                        if isinstance(raw_content, (bytes, bytearray))
                        else str(raw_content or "")
                    )
                    clean_text, parsed_sender_id, is_at_all, has_att = _clean_wechat_raw_content(
                        content_str, int(mtype or 1), is_group
                    )
                    if not clean_text:
                        continue
                    if is_sender:
                        sender_name = "我"
                    elif parsed_sender_id:
                        sender_name = contacts.get(parsed_sender_id, parsed_sender_id)
                    else:
                        sender_name = chat_name

                    messages.append(
                        RawMessage(
                            source="wechat",
                            chat_name=chat_name,
                            chat_id=f"wx_{talker_str}",
                            sender=sender_name,
                            timestamp=datetime.fromtimestamp(ts),
                            content=clean_text,
                            is_at_all=is_at_all,
                            has_attachment=has_att,
                            is_group=is_group,
                        )
                    )
            else:
                # WeChat 4.x decrypted tables (Msg_<hash> or message)
                msg_tables = [t for t in tables if t.startswith("Msg_") or t == "message"]
                for tbl in msg_tables:
                    cols = {r[1] for r in cur.execute(f'PRAGMA table_info("{tbl}")')}
                    if "create_time" not in cols:
                        continue
                    content_col = "message_content" if "message_content" in cols else ("content" if "content" in cols else None)
                    type_col = "local_type" if "local_type" in cols else ("type" if "type" in cols else None)
                    talker_col = "talker" if "talker" in cols else ("username" if "username" in cols else None)
                    if not content_col:
                        continue
                    select_talker = f'"{talker_col}"' if talker_col else f"'{tbl}'"
                    select_type = f'"{type_col}"' if type_col else "1"
                    rows = cur.execute(
                        f'SELECT {select_talker}, "{content_col}", create_time, {select_type} '
                        f'FROM "{tbl}" WHERE create_time >= ? ORDER BY create_time DESC LIMIT 200',
                        (effective_floor,),
                    ).fetchall()
                    for talker, raw_content, ctime, mtype in rows:
                        if not ctime:
                            continue
                        ts = float(ctime)
                        if ts > max_seen_ts:
                            max_seen_ts = ts
                        talker_str = str(talker or tbl)
                        is_group = talker_str.endswith("@chatroom") or tbl.startswith("Msg_")
                        if not is_group and not include_private_chats:
                            continue
                        chat_name = contacts.get(talker_str, talker_str)
                        if is_blocked_chat(chat_name, blocked_list):
                            continue
                        content_str = (
                            raw_content.decode("utf-8", errors="ignore")
                            if isinstance(raw_content, (bytes, bytearray))
                            else str(raw_content or "")
                        )
                        clean_text, parsed_sender_id, is_at_all, has_att = _clean_wechat_raw_content(
                            content_str, int(mtype or 1), is_group
                        )
                        if not clean_text:
                            continue
                        sender_name = contacts.get(parsed_sender_id, parsed_sender_id) if parsed_sender_id else chat_name
                        messages.append(
                            RawMessage(
                                source="wechat",
                                chat_name=chat_name,
                                chat_id=f"wx_{talker_str}",
                                sender=sender_name,
                                timestamp=datetime.fromtimestamp(ts),
                                content=clean_text,
                                is_at_all=is_at_all,
                                has_attachment=has_att,
                                is_group=is_group,
                            )
                        )
            conn.close()
        except Exception:  # noqa: BLE001
            continue

    messages.sort(key=lambda m: m.timestamp)
    return messages, {
        "available": True,
        "mode": "sqlite_db",
        "dbs_scanned": dbs_scanned,
        "contacts_loaded": len(contacts),
        "messages_fetched": len(messages),
        "max_ts": max_seen_ts,
    }


def _classify_windows_toast_app(app_name: str, aumid: str) -> Optional[str]:
    blob = f"{app_name} {aumid}".lower()
    if any(k in blob for k in ("wechat", "weixin", "微信")):
        return "wechat"
    if any(k in blob for k in ("tencent.qq", "qqnt", "qq.exe")) or app_name.strip().upper() == "QQ":
        return "qq"
    return None


def collect_windows_notifications(
    *,
    since_ts: float = 0.0,
    blocked_keywords: Iterable[str] = (),
    capture_qq_toasts: bool = True,
    capture_wechat_toasts: bool = True,
    timeout: int = 12,
) -> Tuple[List[RawMessage], Dict[str, Any]]:
    """Zero-config Windows 10/11 desktop notification listener via WinRT PowerShell."""
    if sys.platform != "win32":
        return [], {
            "available": False,
            "mode": "win_notifications",
            "skipped": True,
            "reason": "non-Windows",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    ps = shutil.which("powershell.exe") or shutil.which("powershell")
    if not ps:
        return [], {
            "available": False,
            "mode": "win_notifications",
            "error": "未找到 powershell.exe",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    try:
        proc = subprocess.run(
            [ps, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", WINRT_TOAST_PS_SCRIPT],
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except Exception as exc:  # noqa: BLE001
        return [], {
            "available": False,
            "mode": "win_notifications",
            "error": f"执行 Windows 通知读取脚本失败: {exc}",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    if proc.returncode != 0:
        return [], {
            "available": False,
            "mode": "win_notifications",
            "error": f"PowerShell 返回 {proc.returncode}: {proc.stderr.strip()[:220]}",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    try:
        payload = json.loads(proc.stdout.strip() or "{}")
    except json.JSONDecodeError as exc:
        return [], {
            "available": False,
            "mode": "win_notifications",
            "error": f"解析通知 JSON 失败: {exc}",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    if payload.get("status") == "denied":
        return [], {
            "available": False,
            "mode": "win_notifications",
            "error": "Windows 拒绝了通知读取权限（请在 系统设置 -> 隐私和安全性 -> 通知 中允许桌面应用访问通知）",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    raw_notifs = payload.get("notifications") or []
    if isinstance(raw_notifs, dict):
        raw_notifs = [raw_notifs]

    blocked_list = list(blocked_keywords)
    floor_ts = max(0.0, since_ts - 60.0) if since_ts > 0 else 0.0
    messages: List[RawMessage] = []
    max_seen_ts = since_ts

    for n in raw_notifs:
        if not isinstance(n, dict):
            continue
        app_name = str(n.get("app") or "")
        aumid = str(n.get("aumid") or "")
        source = _classify_windows_toast_app(app_name, aumid)
        if source is None:
            continue
        if source == "qq" and not capture_qq_toasts:
            continue
        if source == "wechat" and not capture_wechat_toasts:
            continue

        ts = float(n.get("timestamp") or 0)
        if ts <= 0:
            continue
        if ts > max_seen_ts:
            max_seen_ts = ts
        if ts < floor_ts:
            continue

        texts = [str(t).strip() for t in (n.get("texts") or []) if str(t).strip()]
        if not texts:
            continue
        title = texts[0]
        body = "\n".join(texts[1:]) if len(texts) > 1 else texts[0]

        if is_blocked_chat(title, blocked_list):
            continue

        # Parse "群名: 发送人: 内容" or "发送人: 内容" heuristic
        sender = title
        content = body
        if ":" in body or "：" in body:
            parts = re.split(r"[:：]", body, maxsplit=1)
            if len(parts) == 2 and 1 <= len(parts[0].strip()) <= 20:
                sender = parts[0].strip()
                content = parts[1].strip() or body

        is_group = any(k in title for k in ("群", "班", "课", "组", "通知", "实验室", "学院")) or (sender != title)
        messages.append(
            RawMessage(
                source=source,
                chat_name=title,
                chat_id=f"win_toast_{source}_{title}",
                sender=sender,
                timestamp=datetime.fromtimestamp(ts),
                content=content,
                is_at_all=("@所有人" in content or "@全体成员" in content),
                has_attachment=any(k in content for k in ("[图片]", "[文件]", "[链接]")),
                is_group=is_group,
            )
        )

    messages.sort(key=lambda m: m.timestamp)
    return messages, {
        "available": True,
        "mode": "win_notifications",
        "raw_toasts": len(raw_notifs),
        "messages_fetched": len(messages),
        "max_ts": max_seen_ts,
    }


def collect_wechat_windows_external_cli(
    *,
    command: str,
    since_ts: float = 0.0,
    blocked_keywords: Iterable[str] = (),
    timeout: int = 25,
) -> Tuple[List[RawMessage], Dict[str, Any]]:
    """Run an external CLI command returning JSON array of messages."""
    if not command.strip():
        return [], {
            "available": False,
            "mode": "external_cli",
            "error": "未配置 external_cli_cmd",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }
    try:
        args = shlex.split(command, posix=(sys.platform != "win32"))
        proc = subprocess.run(args, capture_output=True, text=True, timeout=timeout, check=False)
        if proc.returncode != 0:
            return [], {
                "available": False,
                "mode": "external_cli",
                "error": f"命令退出码 {proc.returncode}: {proc.stderr.strip()[:200]}",
                "max_ts": since_ts,
                "messages_fetched": 0,
            }
        items = json.loads(proc.stdout.strip() or "[]")
        if not isinstance(items, list):
            items = []
    except Exception as exc:  # noqa: BLE001
        return [], {
            "available": False,
            "mode": "external_cli",
            "error": str(exc),
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    blocked_list = list(blocked_keywords)
    floor_ts = max(0.0, since_ts - 60.0) if since_ts > 0 else 0.0
    messages: List[RawMessage] = []
    max_seen_ts = since_ts

    for item in items:
        if not isinstance(item, dict):
            continue
        chat_name = str(item.get("chat_name") or item.get("chatName") or "").strip()
        content = str(item.get("content") or "").strip()
        if not chat_name or not content or is_blocked_chat(chat_name, blocked_list):
            continue
        raw_ts = item.get("timestamp")
        if isinstance(raw_ts, (int, float)):
            ts = float(raw_ts)
            if ts > 1e12:
                ts /= 1000.0
            dt = datetime.fromtimestamp(ts)
        elif isinstance(raw_ts, str) and raw_ts.strip():
            dt = datetime.fromisoformat(raw_ts.strip().replace("Z", "+00:00")).replace(tzinfo=None)
            ts = dt.timestamp()
        else:
            continue
        if ts > max_seen_ts:
            max_seen_ts = ts
        if ts < floor_ts:
            continue
        messages.append(
            RawMessage(
                source=str(item.get("source") or "wechat"),
                chat_name=chat_name,
                chat_id=str(item.get("chat_id") or item.get("chatId") or f"ext_{chat_name}"),
                sender=str(item.get("sender") or chat_name),
                timestamp=dt,
                content=content,
                is_at_all=bool(item.get("is_at_all") or "@所有人" in content or "@全体成员" in content),
                has_attachment=bool(item.get("has_attachment")),
                is_group=bool(item.get("is_group", True)),
            )
        )

    messages.sort(key=lambda m: m.timestamp)
    return messages, {
        "available": True,
        "mode": "external_cli",
        "messages_fetched": len(messages),
        "max_ts": max_seen_ts,
    }


def collect_wechat_windows_messages(
    *,
    cfg: Dict[str, Any],
    since_ts: float = 0.0,
    scan_days: int = 15,
    include_private_chats: bool = True,
    blocked_keywords: Iterable[str] = (),
    now: Optional[datetime] = None,
) -> Tuple[List[RawMessage], Dict[str, Any]]:
    """Unified dispatcher for Windows WeChat (and optional zero-config QQ Toast) collection."""
    mode = str(cfg.get("mode") or "auto").strip().lower()
    db_dir = str(cfg.get("db_dir") or "").strip()
    ext_cmd = str(cfg.get("external_cli_cmd") or "").strip()

    if mode == "auto":
        if db_dir and os.path.isdir(os.path.expanduser(db_dir)):
            mode = "sqlite_db"
        elif ext_cmd:
            mode = "external_cli"
        elif sys.platform == "win32":
            mode = "win_notifications"
        else:
            return [], {
                "available": False,
                "skipped": True,
                "mode": "auto",
                "reason": "non-Windows",
                "max_ts": since_ts,
                "messages_fetched": 0,
            }

    if mode == "sqlite_db":
        return collect_wechat_windows_sqlite(
            db_dir=db_dir,
            since_ts=since_ts,
            scan_days=scan_days,
            include_private_chats=include_private_chats,
            blocked_keywords=blocked_keywords,
            now=now,
        )
    if mode == "win_notifications":
        return collect_windows_notifications(
            since_ts=since_ts,
            blocked_keywords=blocked_keywords,
            capture_qq_toasts=bool(cfg.get("capture_qq_toasts", True)),
            capture_wechat_toasts=bool(cfg.get("capture_wechat_toasts", True)),
        )
    if mode == "external_cli":
        return collect_wechat_windows_external_cli(
            command=ext_cmd,
            since_ts=since_ts,
            blocked_keywords=blocked_keywords,
        )
    return [], {
        "available": False,
        "mode": mode,
        "error": f"不支持的 Windows 抓取模式: {mode}",
        "max_ts": since_ts,
        "messages_fetched": 0,
    }
