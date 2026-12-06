"""iOS lock-screen push notifications (Bark & generic Webhook) + deadline alert tracker."""

from __future__ import annotations

import json
import urllib.parse
import urllib.request
from datetime import datetime, timedelta
from typing import Any, Dict, Iterable, List, Optional, Set, Tuple

from extractors.models import TodoTask


class BarkNotifier:
    """Sends native iOS lock-screen alerts via Bark (https://apps.apple.com/app/id1403753865)."""

    def __init__(
        self,
        *,
        device_key: str,
        server_url: str = "https://api.day.app",
        group: str = "TaskLine",
        sound: str = "minuet",
        open_url: str = "",
        timeout: int = 10,
    ) -> None:
        self.device_key = device_key.strip()
        self.server_url = (server_url or "https://api.day.app").strip().rstrip("/")
        self.group = group.strip() or "TaskLine"
        self.sound = sound.strip()
        self.open_url = open_url.strip()
        self.timeout = timeout

    @property
    def enabled(self) -> bool:
        return bool(self.device_key)

    def send(
        self,
        *,
        title: str,
        body: str,
        urgent: bool = False,
        url: Optional[str] = None,
    ) -> Tuple[bool, str]:
        if not self.enabled:
            return False, "Bark device_key 未配置"

        endpoint = f"{self.server_url}/{urllib.parse.quote(self.device_key, safe='')}"
        payload: Dict[str, Any] = {
            "title": title,
            "body": body,
            "group": self.group,
            "isArchive": 1,
        }
        if self.sound:
            payload["sound"] = self.sound
        if urgent:
            # Time-sensitive iOS alert breaks through Focus mode gently
            payload["level"] = "timeSensitive"
        target_url = (url or self.open_url).strip()
        if target_url:
            payload["url"] = target_url

        req = urllib.request.Request(
            endpoint,
            data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers={
                "User-Agent": "TaskLineCollector/1.0",
                "Content-Type": "application/json; charset=utf-8",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                resp_body = resp.read().decode("utf-8")
                return True, resp_body[:200]
        except Exception as exc:  # noqa: BLE001
            return False, str(exc)


class WebhookNotifier:
    """Generic JSON webhook push (Feishu/WeCom/PushDeer/Gotify/custom APNs relay)."""

    def __init__(self, *, url: str, token: str = "", timeout: int = 10) -> None:
        self.url = url.strip()
        self.token = token.strip()
        self.timeout = timeout

    @property
    def enabled(self) -> bool:
        return bool(self.url)

    def send(
        self,
        *,
        title: str,
        body: str,
        event: str = "task",
        urgent: bool = False,
        task_dict: Optional[Dict[str, Any]] = None,
    ) -> Tuple[bool, str]:
        if not self.enabled:
            return False, "Webhook URL 未配置"
        headers = {
            "User-Agent": "TaskLineCollector/1.0",
            "Content-Type": "application/json; charset=utf-8",
        }
        if self.token:
            headers["Authorization"] = f"Bearer {self.token}"
        payload = {
            "event": event,
            "title": title,
            "body": body,
            "urgent": urgent,
            "timestamp": datetime.now().isoformat(),
            "task": task_dict,
        }
        req = urllib.request.Request(
            self.url,
            data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers=headers,
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                return True, resp.read().decode("utf-8")[:200]
        except Exception as exc:  # noqa: BLE001
            return False, str(exc)


class DeadlineAlertTracker:
    """Deduplicates newly-added task alerts and upcoming deadline pre-reminders."""

    def __init__(
        self,
        *,
        notified_ids: Iterable[str] = (),
        deadline_reminded_ids: Iterable[str] = (),
    ) -> None:
        self.notified_ids: Set[str] = set(notified_ids)
        self.deadline_reminded_ids: Set[str] = set(deadline_reminded_ids)

    def mark_all_seen(self, tasks: Iterable[TodoTask]) -> None:
        for t in tasks:
            if t.id:
                self.notified_ids.add(t.id)

    def collect_new_task_alerts(
        self,
        tasks: List[TodoTask],
        *,
        is_initial_run: bool = False,
        max_individual: int = 3,
    ) -> List[Dict[str, Any]]:
        """Return push payloads for newly discovered uncompleted tasks."""
        unseen = [
            t for t in tasks if (not t.is_completed) and t.id and (t.id not in self.notified_ids)
        ]
        for t in unseen:
            self.notified_ids.add(t.id)

        if is_initial_run or not unseen:
            return []

        alerts: List[Dict[str, Any]] = []
        if len(unseen) <= max_individual:
            for t in unseen:
                src_label = "QQ" if t.source == "qq" else ("微信" if t.source == "wechat" else "待办")
                alerts.append(
                    {
                        "event": "new_task",
                        "title": f"新待办 · {t.title}",
                        "body": f"[{src_label}·{t.chat_name}] 截止：{t.due_label}\n{t.summary[:90]}",
                        "urgent": t.priority == "urgent",
                        "task": t.to_dict(),
                    }
                )
        else:
            head_titles = "、".join(t.title[:16] for t in unseen[:3])
            has_urgent = any(t.priority == "urgent" for t in unseen)
            alerts.append(
                {
                    "event": "new_tasks_batch",
                    "title": f"发现 {len(unseen)} 条新待办",
                    "body": f"包含：{head_titles} 等，点击查看完整时间线",
                    "urgent": has_urgent,
                    "task": unseen[0].to_dict(),
                }
            )
        return alerts

    def collect_deadline_alerts(
        self,
        tasks: List[TodoTask],
        *,
        lead_minutes: int = 60,
        now: Optional[datetime] = None,
    ) -> List[Dict[str, Any]]:
        """Return time-sensitive alerts for uncompleted tasks due within ``lead_minutes``."""
        ref_now = now or datetime.now()
        window_end = ref_now + timedelta(minutes=lead_minutes)
        alerts: List[Dict[str, Any]] = []

        for t in tasks:
            if t.is_completed or not t.due_date or not t.id:
                continue
            if t.id in self.deadline_reminded_ids:
                continue
            try:
                due_dt = datetime.fromisoformat(t.due_date.replace("Z", "+00:00"))
                if due_dt.tzinfo is not None:
                    due_dt = due_dt.astimezone().replace(tzinfo=None)
            except ValueError:
                continue

            if ref_now <= due_dt <= window_end:
                mins_left = max(1, int((due_dt - ref_now).total_seconds() // 60))
                self.deadline_reminded_ids.add(t.id)
                alerts.append(
                    {
                        "event": "deadline_soon",
                        "title": f"即将截止（剩 {mins_left} 分钟）· {t.title}",
                        "body": f"来源：{t.chat_name}｜时间：{t.due_label}\n{t.summary[:90]}",
                        "urgent": True,
                        "task": t.to_dict(),
                    }
                )
        return alerts

    def to_state_dict(self) -> Dict[str, List[str]]:
        # Keep bounded history so state file stays small forever
        return {
            "notified_ids": sorted(self.notified_ids)[-2000:],
            "deadline_reminded_ids": sorted(self.deadline_reminded_ids)[-2000:],
        }


def dispatch_alerts(
    alerts: List[Dict[str, Any]],
    *,
    bark: Optional[BarkNotifier] = None,
    webhook: Optional[WebhookNotifier] = None,
) -> Dict[str, Any]:
    sent = 0
    errors: List[str] = []
    for alert in alerts:
        if bark and bark.enabled:
            ok, msg = bark.send(
                title=alert["title"],
                body=alert["body"],
                urgent=bool(alert.get("urgent")),
            )
            if ok:
                sent += 1
            else:
                errors.append(f"Bark: {msg}")
        if webhook and webhook.enabled:
            ok, msg = webhook.send(
                title=alert["title"],
                body=alert["body"],
                event=str(alert.get("event") or "task"),
                urgent=bool(alert.get("urgent")),
                task_dict=alert.get("task"),
            )
            if ok:
                sent += 1
            else:
                errors.append(f"Webhook: {msg}")
    return {"alerts_count": len(alerts), "sent": sent, "errors": errors}
