"""Cross-platform (Windows & macOS) QQ collector via NapCat OneBot 11 HTTP API."""

from __future__ import annotations

import json
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timedelta
from typing import Any, Dict, Iterable, List, Optional, Tuple

from .models import RawMessage
from .rule_filter import is_blocked_chat


COURSE_GROUP_HINTS = (
    "课",
    "实验",
    "班",
    "教务",
    "毕设",
    "大创",
    "实习",
    "作业",
    "考试",
    "通知",
    "竞赛",
    "学院",
)


def _post_onebot(
    base_url: str,
    endpoint: str,
    payload: Optional[Dict[str, Any]] = None,
    *,
    token: str = "",
    timeout: int = 8,
) -> Dict[str, Any]:
    url = f"{base_url.rstrip('/')}/{endpoint.lstrip('/')}"
    data = json.dumps(payload or {}).encode("utf-8")
    headers = {"Content-Type": "application/json"}
    if token.strip():
        headers["Authorization"] = f"Bearer {token.strip()}"
    req = urllib.request.Request(url, data=data, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def check_napcat_status(base_url: str, token: str = "", timeout: int = 4) -> Dict[str, Any]:
    """Quick connectivity check for --doctor and health display."""
    if not base_url.strip():
        return {"online": False, "error": "未配置 NapCat 地址"}
    try:
        res = _post_onebot(base_url, "get_login_info", {}, token=token, timeout=timeout)
        if res.get("status") == "ok" or res.get("retcode") == 0:
            info = res.get("data") or {}
            return {
                "online": True,
                "user_id": str(info.get("user_id") or ""),
                "nickname": str(info.get("nickname") or ""),
            }
        return {"online": False, "error": f"OneBot 返回异常: {res.get('message') or res.get('retcode')}"}
    except urllib.error.URLError as exc:
        return {"online": False, "error": f"无法连接 {base_url} ({exc.reason})"}
    except Exception as exc:  # noqa: BLE001
        return {"online": False, "error": str(exc)}


def _parse_onebot_segments(raw_msg: Any, fallback_text: str = "") -> Tuple[str, bool, bool]:
    """Convert OneBot 11 message segments into plain text + (is_at_all, has_attachment)."""
    is_at_all = False
    has_attachment = False
    parts: List[str] = []

    if isinstance(raw_msg, list):
        for seg in raw_msg:
            if not isinstance(seg, dict):
                continue
            seg_type = str(seg.get("type") or "")
            data = seg.get("data") or {}
            if seg_type == "text":
                parts.append(str(data.get("text") or ""))
            elif seg_type == "at":
                qq = str(data.get("qq") or "")
                if qq == "all":
                    is_at_all = True
                    parts.append("@全体成员 ")
                else:
                    name = str(data.get("name") or qq)
                    parts.append(f"@{name} ")
            elif seg_type == "image":
                has_attachment = True
                parts.append("[图片]")
            elif seg_type == "file":
                has_attachment = True
                fname = str(data.get("file") or data.get("name") or "")
                parts.append(f"[文件: {fname}]" if fname else "[文件]")
            elif seg_type in ("video", "record"):
                has_attachment = True
                parts.append(f"[{seg_type}]")
            elif seg_type == "json":
                has_attachment = True
                card_text = _extract_json_card_summary(str(data.get("data") or ""))
                if card_text:
                    parts.append(card_text)
            elif seg_type == "forward":
                has_attachment = True
                parts.append("[合并转发]")
    elif isinstance(raw_msg, str):
        parts.append(raw_msg)

    text = "".join(parts).strip() or fallback_text.strip()
    if "@全体成员" in text or "@所有人" in text:
        is_at_all = True
    return text, is_at_all, has_attachment


def _extract_json_card_summary(raw_json: str) -> str:
    if not raw_json.strip():
        return ""
    try:
        obj = json.loads(raw_json)
    except Exception:  # noqa: BLE001
        return ""
    if not isinstance(obj, dict):
        return ""
    prompt = str(obj.get("prompt") or "").strip()
    meta = obj.get("meta")
    title = ""
    desc = ""
    if isinstance(meta, dict):
        for val in meta.values():
            if isinstance(val, dict):
                title = title or str(val.get("title") or "").strip()
                desc = desc or str(val.get("desc") or val.get("tag") or "").strip()
    pieces = [p for p in (title, desc) if p]
    if pieces:
        return " ".join(pieces)
    return prompt


def _is_course_group(group_name: str) -> bool:
    return any(h in group_name for h in COURSE_GROUP_HINTS)


def collect_qq_messages(
    *,
    base_url: str,
    token: str = "",
    since_ts: float = 0.0,
    scan_days: int = 15,
    course_long_scan_days: int = 45,
    max_groups: int = 80,
    per_group_limit: int = 25,
    include_private_chats: bool = True,
    blocked_keywords: Iterable[str] = (),
    timeout: int = 8,
    now: Optional[datetime] = None,
) -> Tuple[List[RawMessage], Dict[str, Any]]:
    """Incrementally collect QQ group and recent private messages via NapCat OneBot 11."""
    ref_now = now or datetime.now()
    status = check_napcat_status(base_url, token=token, timeout=min(timeout, 5))
    if not status.get("online"):
        return [], {
            "online": False,
            "error": status.get("error", "NapCat 离线"),
            "groups_scanned": 0,
            "messages_fetched": 0,
            "max_ts": since_ts,
        }

    blocked_list = list(blocked_keywords)
    default_cutoff = (ref_now - timedelta(days=scan_days)).timestamp()
    course_cutoff = (ref_now - timedelta(days=course_long_scan_days)).timestamp()
    # Allow 60s overlap with saved bookmark; dedup handles overlap cleanly.
    bookmark_floor = max(0.0, since_ts - 60.0) if since_ts > 0 else 0.0

    messages: List[RawMessage] = []
    max_seen_ts = since_ts
    groups_scanned = 0

    try:
        grp_resp = _post_onebot(base_url, "get_group_list", {}, token=token, timeout=timeout)
        groups = grp_resp.get("data") or []
    except Exception as exc:  # noqa: BLE001
        return [], {
            "online": False,
            "error": f"拉取 QQ 群列表失败: {exc}",
            "groups_scanned": 0,
            "messages_fetched": 0,
            "max_ts": since_ts,
        }

    eligible_groups: List[Tuple[int, str, float]] = []
    for g in groups:
        if not isinstance(g, dict):
            continue
        gid = g.get("group_id")
        gname = str(g.get("group_name") or gid or "").strip()
        if gid is None or not gname:
            continue
        if is_blocked_chat(gname, blocked_list):
            continue
        window_floor = course_cutoff if _is_course_group(gname) else default_cutoff
        effective_floor = max(window_floor, bookmark_floor)
        eligible_groups.append((int(gid), gname, effective_floor))

    eligible_groups = eligible_groups[:max_groups]

    def _fetch_group(gid: int, gname: str, floor_ts: float) -> Tuple[List[RawMessage], float]:
        out: List[RawMessage] = []
        local_max = 0.0
        try:
            resp = _post_onebot(
                base_url,
                "get_group_msg_history",
                {"group_id": gid, "count": per_group_limit},
                token=token,
                timeout=timeout,
            )
            raw_list = (resp.get("data") or {}).get("messages") or []
        except Exception:  # noqa: BLE001
            return out, local_max

        for item in raw_list:
            if not isinstance(item, dict):
                continue
            ts = float(item.get("time") or 0)
            if ts <= 0:
                continue
            if ts > local_max:
                local_max = ts
            if ts < floor_ts:
                continue
            content, is_at_all, has_att = _parse_onebot_segments(
                item.get("message"), str(item.get("raw_message") or "")
            )
            if not content:
                continue
            sender_obj = item.get("sender") or {}
            sender_name = str(
                sender_obj.get("card")
                or sender_obj.get("nickname")
                or item.get("user_id")
                or "群成员"
            ).strip()
            out.append(
                RawMessage(
                    source="qq",
                    chat_name=gname,
                    chat_id=f"qq_group_{gid}",
                    sender=sender_name,
                    timestamp=datetime.fromtimestamp(ts),
                    content=content,
                    is_at_all=is_at_all,
                    has_attachment=has_att,
                    is_group=True,
                )
            )
        return out, local_max

    with ThreadPoolExecutor(max_workers=6) as pool:
        futures = {
            pool.submit(_fetch_group, gid, gname, floor_ts): gname
            for gid, gname, floor_ts in eligible_groups
        }
        for fut in as_completed(futures):
            groups_scanned += 1
            batch, local_max = fut.result()
            messages.extend(batch)
            if local_max > max_seen_ts:
                max_seen_ts = local_max

    # Optional recent private chats (best-effort; some OneBot builds omit get_recent_contact)
    private_scanned = 0
    if include_private_chats:
        try:
            recent_resp = _post_onebot(
                base_url, "get_recent_contact", {"count": 20}, token=token, timeout=timeout
            )
            recent_list = recent_resp.get("data") or []
            private_floor = max(default_cutoff, bookmark_floor)
            for contact in recent_list:
                if not isinstance(contact, dict):
                    continue
                if contact.get("chatType") not in (1, "private", None):
                    # NapCat chatType 1 = private, 2 = group
                    if contact.get("chatType") == 2:
                        continue
                peer_uid = contact.get("peerUin") or contact.get("user_id")
                if not peer_uid:
                    continue
                peer_name = str(contact.get("peerName") or contact.get("remark") or peer_uid).strip()
                if is_blocked_chat(peer_name, blocked_list):
                    continue
                try:
                    p_resp = _post_onebot(
                        base_url,
                        "get_friend_msg_history",
                        {"user_id": int(peer_uid), "count": 15},
                        token=token,
                        timeout=timeout,
                    )
                    p_msgs = (p_resp.get("data") or {}).get("messages") or []
                    private_scanned += 1
                except Exception:  # noqa: BLE001
                    continue

                for item in p_msgs:
                    if not isinstance(item, dict):
                        continue
                    ts = float(item.get("time") or 0)
                    if ts > max_seen_ts:
                        max_seen_ts = ts
                    if ts <= 0 or ts < private_floor:
                        continue
                    content, is_at_all, has_att = _parse_onebot_segments(
                        item.get("message"), str(item.get("raw_message") or "")
                    )
                    if not content:
                        continue
                    sender_obj = item.get("sender") or {}
                    sender_name = str(
                        sender_obj.get("nickname") or peer_name or item.get("user_id") or "好友"
                    ).strip()
                    messages.append(
                        RawMessage(
                            source="qq",
                            chat_name=peer_name,
                            chat_id=f"qq_private_{peer_uid}",
                            sender=sender_name,
                            timestamp=datetime.fromtimestamp(ts),
                            content=content,
                            is_at_all=is_at_all,
                            has_attachment=has_att,
                            is_group=False,
                        )
                    )
        except Exception:  # noqa: BLE001
            pass

    messages.sort(key=lambda m: m.timestamp)
    return messages, {
        "online": True,
        "nickname": status.get("nickname", ""),
        "groups_scanned": groups_scanned,
        "private_scanned": private_scanned,
        "messages_fetched": len(messages),
        "max_ts": max_seen_ts,
    }
