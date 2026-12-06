"""Unified data models compatible with TaskLine Flutter/iOS/Desktop clients."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime
from typing import Any, Dict, List, Optional


DEFAULT_BLOCKED_KEYWORDS: List[str] = [
    "校圈",
    "家教",
    "麦当劳",
    "水果团购",
    "外卖",
    "神券",
    "拼房",
    "粉丝群",
    "单机",
    "二手",
    "Minecraft",
    "瓦友社",
    "拼车",
]


@dataclass
class RawMessage:
    source: str  # "qq" | "wechat"
    chat_name: str
    chat_id: str
    sender: str
    timestamp: datetime
    content: str
    is_at_all: bool = False
    has_attachment: bool = False
    is_group: bool = True

    @property
    def fingerprint(self) -> str:
        day = self.timestamp.strftime("%Y%m%d")
        norm = (
            self.content.replace(" ", "")
            .replace("\n", "")
            .replace("\r", "")
            .replace("@全体成员", "")
            .replace("@所有人", "")
        )
        head = norm[:28]
        return f"{self.source}:{self.chat_id}:{day}:{head}"

    def to_evidence_dict(self) -> Dict[str, Any]:
        return {
            "source": self.source,
            "chatName": self.chat_name,
            "chatId": self.chat_id,
            "sender": self.sender,
            "timestamp": self.timestamp.isoformat(),
            "content": self.content,
        }


@dataclass
class TodoTask:
    id: str
    title: str
    summary: str
    source: str  # "qq" | "wechat" | "manual"
    chat_name: str
    chat_id: str
    sender: str
    due_date: Optional[str]  # ISO 8601 string or None
    due_label: str
    message_time: str  # ISO 8601 string
    category: str = "other"  # homework|lab|exam|internship|life|event|notice|other
    priority: str = "normal"  # urgent|normal|low
    is_completed: bool = False
    completed_at: Optional[str] = None
    notes: str = ""
    evidences: List[Dict[str, Any]] = field(default_factory=list)
    extracted_by_ai: bool = False
    fingerprint: str = ""
    updated_at: str = field(default_factory=lambda: datetime.now().isoformat())

    def to_dict(self) -> Dict[str, Any]:
        return {
            "id": self.id,
            "title": self.title,
            "summary": self.summary,
            "source": self.source,
            "chatName": self.chat_name,
            "chatId": self.chat_id,
            "sender": self.sender,
            "dueDate": self.due_date,
            "dueLabel": self.due_label,
            "messageTime": self.message_time,
            "category": self.category,
            "priority": self.priority,
            "isCompleted": self.is_completed,
            "completedAt": self.completed_at,
            "notes": self.notes,
            "evidences": self.evidences,
            "extractedByAi": self.extracted_by_ai,
            "fingerprint": self.fingerprint,
            "updatedAt": self.updated_at,
        }

    @classmethod
    def from_dict(cls, data: Dict[str, Any]) -> "TodoTask":
        return cls(
            id=str(data.get("id") or ""),
            title=str(data.get("title") or ""),
            summary=str(data.get("summary") or ""),
            source=str(data.get("source") or "manual"),
            chat_name=str(data.get("chatName") or ""),
            chat_id=str(data.get("chatId") or ""),
            sender=str(data.get("sender") or ""),
            due_date=data.get("dueDate"),
            due_label=str(data.get("dueLabel") or "待确认时间"),
            message_time=str(data.get("messageTime") or datetime.now().isoformat()),
            category=str(data.get("category") or "other"),
            priority=str(data.get("priority") or "normal"),
            is_completed=bool(data.get("isCompleted", False)),
            completed_at=data.get("completedAt"),
            notes=str(data.get("notes") or ""),
            evidences=list(data.get("evidences") or []),
            extracted_by_ai=bool(data.get("extractedByAi", False)),
            fingerprint=str(data.get("fingerprint") or ""),
            updated_at=str(
                data.get("updatedAt")
                or data.get("completedAt")
                or data.get("messageTime")
                or datetime.now().isoformat()
            ),
        )


def merge_task_lists(
    local_tasks: List[TodoTask],
    remote_tasks: List[TodoTask],
    dismissed: set[str],
) -> List[TodoTask]:
    """Bidirectional last-write-wins merge keyed by task id / fingerprint."""
    by_id: Dict[str, TodoTask] = {}
    fp_to_id: Dict[str, str] = {}

    for t in local_tasks:
        if t.fingerprint and t.fingerprint in dismissed:
            continue
        by_id[t.id] = t
        if t.fingerprint:
            fp_to_id[t.fingerprint] = t.id

    for rt in remote_tasks:
        if rt.fingerprint and rt.fingerprint in dismissed:
            continue
        existing_id = rt.id if rt.id in by_id else fp_to_id.get(rt.fingerprint)
        if existing_id is None:
            by_id[rt.id] = rt
            if rt.fingerprint:
                fp_to_id[rt.fingerprint] = rt.id
            continue
        lt = by_id[existing_id]
        # Prefer newer updated_at; preserve completion if timestamps tie.
        if (rt.updated_at or "") > (lt.updated_at or ""):
            by_id[existing_id] = rt
        elif (rt.updated_at or "") == (lt.updated_at or "") and rt.is_completed and not lt.is_completed:
            by_id[existing_id] = rt

    merged = list(by_id.values())
    merged.sort(key=lambda t: (t.is_completed, t.due_date or "9999-12-31", t.message_time))
    return merged
