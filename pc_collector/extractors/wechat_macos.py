"""macOS WeChat incremental collector backed by local wx-cli (read-only SQLCipher)."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timedelta
from typing import Any, Dict, Iterable, List, Optional, Tuple

from .models import RawMessage
from .rule_filter import is_blocked_chat


DELIVERY_CHAT_HINTS = ("驿收发", "快递", "菜鸟", "丰巢", "顺丰")


def resolve_wx_cli_path(configured_path: str = "") -> Optional[str]:
    candidates = []
    if configured_path.strip():
        candidates.append(os.path.expanduser(configured_path.strip()))
    found = shutil.which("wx-cli")
    if found:
        candidates.append(found)
    candidates.append(os.path.expanduser("~/.local/bin/wx-cli"))
    candidates.append("/usr/local/bin/wx-cli")
    candidates.append("/opt/homebrew/bin/wx-cli")

    for path in candidates:
        if path and os.path.isfile(path) and os.access(path, os.X_OK):
            return path
    return None


def _run_wx_cli(wx_cli: str, args: List[str], timeout: int = 20) -> Tuple[int, str, str]:
    proc = subprocess.run(
        [wx_cli, *args],
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    return proc.returncode, proc.stdout, proc.stderr


def _parse_json_stdout(stdout: str) -> Any:
    raw = stdout.strip()
    if not raw:
        return None
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        # Handle any accidental non-JSON banner lines before '[' or '{'
        idx_arr = raw.find("[")
        idx_obj = raw.find("{")
        starts = [i for i in (idx_arr, idx_obj) if i != -1]
        if not starts:
            return None
        return json.loads(raw[min(starts) :])


def check_wechat_macos_status(wx_cli_path: str = "") -> Dict[str, Any]:
    if sys.platform != "darwin":
        return {"available": False, "error": "当前不是 macOS 环境"}
    binary = resolve_wx_cli_path(wx_cli_path)
    if not binary:
        return {"available": False, "error": "未找到 wx-cli（请确认 ~/.local/bin/wx-cli 已安装）"}
    try:
        code, out, err = _run_wx_cli(binary, ["status"], timeout=10)
        summary = (out or err).strip().splitlines()
        first_line = summary[0] if summary else ""
        return {
            "available": code == 0,
            "path": binary,
            "summary": first_line,
            "error": "" if code == 0 else (err.strip() or out.strip() or f"exit {code}"),
        }
    except Exception as exc:  # noqa: BLE001
        return {"available": False, "path": binary, "error": str(exc)}


def _parse_timestamp(value: Any) -> Optional[datetime]:
    if value is None:
        return None
    if isinstance(value, (int, float)):
        ts = float(value)
        if ts > 1e12:
            ts /= 1000.0
        if ts <= 0:
            return None
        try:
            return datetime.fromtimestamp(ts)
        except (OverflowError, OSError, ValueError):
            return None
    if isinstance(value, str):
        s = value.strip()
        if not s:
            return None
        if s.isdigit():
            return _parse_timestamp(int(s))
        try:
            # Python 3.9 fromisoformat does not accept trailing 'Z'
            if s.endswith("Z"):
                s = s[:-1] + "+00:00"
            dt = datetime.fromisoformat(s)
            if dt.tzinfo is not None:
                dt = dt.astimezone().replace(tzinfo=None)
            return dt
        except ValueError:
            for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M"):
                try:
                    return datetime.strptime(s, fmt)
                except ValueError:
                    continue
    return None


def _extract_wx_content(item: Dict[str, Any]) -> Tuple[str, bool, bool]:
    """Extract clean message text, is_at_all, has_attachment from wx-cli JSON item."""
    is_at_all = False
    has_attachment = False
    text = ""

    content = item.get("content")
    if isinstance(content, dict):
        if "Text" in content:
            text = str(content.get("Text") or "")
        elif "File" in content and isinstance(content["File"], dict):
            has_attachment = True
            title = str(content["File"].get("title") or content["File"].get("name") or "")
            text = f"[文件: {title}]" if title else "[文件]"
        elif "Link" in content and isinstance(content["Link"], dict):
            has_attachment = True
            link = content["Link"]
            title = str(link.get("title") or "").strip()
            desc = str(link.get("description") or link.get("desc") or "").strip()
            text = " ".join(p for p in (title, desc) if p)
        elif "Image" in content or "Video" in content or "Voice" in content:
            has_attachment = True
            kind = next(iter(content.keys()))
            text = f"[{kind}]"
        else:
            # Generic fallback for other enum variants
            for key, val in content.items():
                if isinstance(val, str) and val.strip():
                    text = val.strip()
                    break
                if isinstance(val, dict):
                    t = str(val.get("title") or val.get("text") or val.get("desc") or "").strip()
                    if t:
                        text = t
                        has_attachment = key not in ("Text",)
                        break
    elif isinstance(content, str):
        text = content

    snippet = str(item.get("snippet") or item.get("text") or "").strip()
    if not text.strip() and snippet:
        text = snippet

    text = text.strip()
    if any(tok in text for tok in ("@所有人", "@全体成员")):
        is_at_all = True
    if any(tok in text for tok in ("[图片]", "[文件", "[Image]", "[Video]", "[Link]")):
        has_attachment = True
    return text, is_at_all, has_attachment


def _clean_display_name(name: str) -> str:
    # Strip wx-cli's trailing "（123456@chatroom）" suffix for clean UI labels.
    cleaned = name.strip()
    for open_ch, close_ch in (("（", "）"), ("(", ")")):
        if cleaned.endswith(f"@chatroom{close_ch}") and open_ch in cleaned:
            idx = cleaned.rfind(open_ch)
            prefix = cleaned[:idx].strip()
            if prefix:
                cleaned = prefix
    return cleaned


def _extract_items_list(parsed: Any) -> List[Dict[str, Any]]:
    if isinstance(parsed, list):
        return [x for x in parsed if isinstance(x, dict)]
    if isinstance(parsed, dict):
        for key in ("messages", "sessions", "items", "data", "results"):
            val = parsed.get(key)
            if isinstance(val, list):
                return [x for x in val if isinstance(x, dict)]
    return []


def collect_wechat_macos_messages(
    *,
    wx_cli_path: str = "",
    since_ts: float = 0.0,
    scan_days: int = 15,
    max_groups: int = 60,
    per_group_limit: int = 25,
    include_private_chats: bool = True,
    blocked_keywords: Iterable[str] = (),
    now: Optional[datetime] = None,
) -> Tuple[List[RawMessage], Dict[str, Any]]:
    """Incrementally collect macOS WeChat group + delivery + private messages via wx-cli."""
    if sys.platform != "darwin":
        return [], {
            "available": False,
            "skipped": True,
            "reason": "non-macOS",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    binary = resolve_wx_cli_path(wx_cli_path)
    if not binary:
        return [], {
            "available": False,
            "error": "未找到 wx-cli 可执行文件",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    ref_now = now or datetime.now()
    blocked_list = list(blocked_keywords)
    window_floor = (ref_now - timedelta(days=scan_days)).timestamp()
    bookmark_floor = max(0.0, since_ts - 60.0) if since_ts > 0 else 0.0
    effective_floor = max(window_floor, bookmark_floor)

    # Compute tight --since Nd argument for wx-cli based on effective_floor
    days_needed = max(1, min(scan_days, int((ref_now.timestamp() - effective_floor) / 86400.0) + 2))
    since_arg = f"{days_needed}d"

    # Step 1: Enumerate sessions so high-traffic spam groups cannot truncate quiet class groups
    try:
        code, stdout, stderr = _run_wx_cli(
            binary,
            ["sessions", "--no-server", "--limit", "150", "--format", "json"],
            timeout=20,
        )
    except Exception as exc:  # noqa: BLE001
        return [], {
            "available": False,
            "error": f"执行 wx-cli sessions 失败: {exc}",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    if code != 0:
        return [], {
            "available": False,
            "error": f"wx-cli sessions 返回码 {code}: {stderr.strip()[:200]}",
            "max_ts": since_ts,
            "messages_fetched": 0,
        }

    sessions = _extract_items_list(_parse_json_stdout(stdout))
    target_chats: List[Tuple[str, str, bool]] = []  # (username, display_name, is_group)

    for sess in sessions:
        username = str(
            sess.get("username")
            or sess.get("chat_id")
            or sess.get("talker")
            or sess.get("id")
            or ""
        ).strip()
        if not username:
            continue
        display_name = _clean_display_name(
            str(
                sess.get("display_name")
                or sess.get("name")
                or sess.get("nick_name")
                or sess.get("remark")
                or username
            )
        )

        if is_blocked_chat(display_name, blocked_list):
            continue

        # Skip sessions whose last activity is older than effective_floor
        last_dt = _parse_timestamp(
            sess.get("last_timestamp")
            or sess.get("last_time")
            or sess.get("timestamp")
            or sess.get("sort_timestamp")
        )
        if last_dt is not None and last_dt.timestamp() < effective_floor:
            continue

        is_group = username.endswith("@chatroom") or str(sess.get("chat_type") or "") == "group"
        is_delivery = any(h in display_name for h in DELIVERY_CHAT_HINTS)

        if is_group or is_delivery:
            target_chats.append((username, display_name, is_group))

    target_chats = target_chats[:max_groups]

    messages: List[RawMessage] = []
    max_seen_ts = since_ts
    chats_queried = 0

    def _query_chat(username: str, display_name: str, is_group: bool) -> Tuple[List[RawMessage], float]:
        out: List[RawMessage] = []
        local_max = 0.0
        try:
            c_code, c_out, _ = _run_wx_cli(
                binary,
                [
                    "query",
                    username,
                    "--no-server",
                    "--since",
                    since_arg,
                    "--limit",
                    str(per_group_limit),
                    "--format",
                    "json",
                ],
                timeout=18,
            )
            if c_code != 0:
                return out, local_max
            items = _extract_items_list(_parse_json_stdout(c_out))
        except Exception:  # noqa: BLE001
            return out, local_max

        for item in items:
            dt = _parse_timestamp(
                item.get("timestamp")
                or item.get("create_time")
                or item.get("sent_at")
                or item.get("time")
            )
            if dt is None:
                continue
            ts = dt.timestamp()
            if ts > local_max:
                local_max = ts
            if ts < effective_floor:
                continue
            text, is_at_all, has_att = _extract_wx_content(item)
            if not text:
                continue
            sender = str(
                item.get("sender_display_name")
                or item.get("sender_name")
                or item.get("sender")
                or item.get("from")
                or display_name
            ).strip()
            out.append(
                RawMessage(
                    source="wechat",
                    chat_name=display_name,
                    chat_id=f"wx_{username}",
                    sender=sender,
                    timestamp=dt,
                    content=text,
                    is_at_all=is_at_all,
                    has_attachment=has_att,
                    is_group=is_group,
                )
            )
        return out, local_max

    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = [
            pool.submit(_query_chat, uname, dname, is_grp)
            for uname, dname, is_grp in target_chats
        ]
        for fut in as_completed(futures):
            chats_queried += 1
            batch, local_max = fut.result()
            messages.extend(batch)
            if local_max > max_seen_ts:
                max_seen_ts = local_max

    # Step 2: Private chat timeline (single fast command)
    private_fetched = 0
    if include_private_chats:
        try:
            p_code, p_out, _ = _run_wx_cli(
                binary,
                [
                    "timeline",
                    "--no-server",
                    "--since",
                    since_arg,
                    "--chat-type",
                    "private",
                    "--limit",
                    "250",
                    "--format",
                    "json",
                ],
                timeout=20,
            )
            if p_code == 0:
                p_items = _extract_items_list(_parse_json_stdout(p_out))
                for item in p_items:
                    dt = _parse_timestamp(
                        item.get("timestamp")
                        or item.get("create_time")
                        or item.get("sent_at")
                        or item.get("time")
                    )
                    if dt is None:
                        continue
                    ts = dt.timestamp()
                    if ts > max_seen_ts:
                        max_seen_ts = ts
                    if ts < effective_floor:
                        continue
                    chat_name = _clean_display_name(
                        str(
                            item.get("talker_display_name")
                            or item.get("chat_name")
                            or item.get("session_name")
                            or item.get("sender_display_name")
                            or item.get("sender_name")
                            or item.get("talker")
                            or "微信好友"
                        )
                    )
                    if is_blocked_chat(chat_name, blocked_list):
                        continue
                    chat_uid = str(
                        item.get("chat_id")
                        or item.get("talker")
                        or item.get("username")
                        or chat_name
                    ).strip()
                    text, is_at_all, has_att = _extract_wx_content(item)
                    if not text:
                        continue
                    sender = str(
                        item.get("sender_display_name")
                        or item.get("sender_name")
                        or item.get("sender")
                        or chat_name
                    ).strip()
                    messages.append(
                        RawMessage(
                            source="wechat",
                            chat_name=chat_name,
                            chat_id=f"wx_{chat_uid}",
                            sender=sender,
                            timestamp=dt,
                            content=text,
                            is_at_all=is_at_all,
                            has_attachment=has_att,
                            is_group=False,
                        )
                    )
                    private_fetched += 1
        except Exception:  # noqa: BLE001
            pass

    messages.sort(key=lambda m: m.timestamp)
    return messages, {
        "available": True,
        "path": binary,
        "sessions_total": len(sessions),
        "chats_queried": chats_queried,
        "private_fetched": private_fetched,
        "messages_fetched": len(messages),
        "max_ts": max_seen_ts,
    }
