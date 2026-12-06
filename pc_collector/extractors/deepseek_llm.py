"""DeepSeek / OpenAI-compatible structured todo extractor with 14-day calendar hint."""

from __future__ import annotations

import hashlib
import json
import urllib.request
from datetime import datetime, timedelta
from typing import Any, Dict, List, Optional, Set

from .models import RawMessage, TodoTask
from .rule_filter import redact_sensitive_text


CN_WEEKDAYS = ("周一", "周二", "周三", "周四", "周五", "周六", "周日")


def build_calendar_hint(now: datetime, days: int = 14) -> str:
    base = datetime(now.year, now.month, now.day)
    parts = []
    for i in range(days):
        d = base + timedelta(days=i)
        tag = "(今天)" if i == 0 else ("(明天)" if i == 1 else "")
        parts.append(f"{d.strftime('%Y-%m-%d')} {CN_WEEKDAYS[d.weekday()]}{tag}")
    return "，".join(parts)


def _chat_completions_url(base_url: str) -> str:
    trimmed = base_url.strip().rstrip("/")
    if trimmed.endswith("/chat/completions"):
        return trimmed
    return f"{trimmed}/chat/completions"


def _extract_json_object(raw: str) -> str:
    start = raw.find("{")
    end = raw.rfind("}")
    if start != -1 and end > start:
        return raw[start : end + 1]
    return raw


def _materialize_ai_tasks(
    raw_tasks: List[Any],
    batch: List[RawMessage],
    dismissed: Set[str],
    ref_now: datetime,
) -> List[TodoTask]:
    results: List[TodoTask] = []
    for idx_t, item in enumerate(raw_tasks):
        if not isinstance(item, dict):
            continue
        title = str(item.get("title") or "").strip()
        if not title:
            continue

        indices = [
            int(i)
            for i in (item.get("sourceIndices") or [])
            if isinstance(i, int) and 0 <= i < len(batch)
        ]
        if not indices:
            indices = [0]
        primary = batch[indices[0]]
        evidences = [batch[i].to_evidence_dict() for i in indices]

        due_raw = item.get("dueDate")
        due_iso: Optional[str] = None
        if isinstance(due_raw, str) and due_raw.strip() and due_raw.strip().lower() != "null":
            try:
                due_iso = datetime.fromisoformat(due_raw.strip()).isoformat()
            except ValueError:
                due_iso = None

        title_hash = hashlib.sha1(title.encode("utf-8")).hexdigest()[:8]
        fp = f"ai:{primary.fingerprint}:{title_hash}"
        if fp in dismissed:
            continue

        results.append(
            TodoTask(
                id=f"ai_{int(ref_now.timestamp())}_{idx_t}_{title_hash}",
                title=title,
                summary=str(item.get("summary") or "").strip(),
                source=primary.source,
                chat_name=primary.chat_name,
                chat_id=primary.chat_id,
                sender=primary.sender,
                due_date=due_iso,
                due_label=str(item.get("dueLabel") or "待确认时间").strip(),
                message_time=primary.timestamp.isoformat(),
                category=str(item.get("category") or "other").strip(),
                priority=str(item.get("priority") or "normal").strip(),
                extracted_by_ai=True,
                fingerprint=fp,
                evidences=evidences,
                updated_at=ref_now.isoformat(),
            )
        )
    return results


def extract_tasks_via_cloud_ai(
    *,
    cloud_url: str,
    auth_token: str,
    candidates: List[RawMessage],
    existing_tasks: List[TodoTask],
    dismissed: Set[str],
    redact_pii: bool = True,
    now: Optional[datetime] = None,
    timeout: int = 45,
) -> List[TodoTask]:
    """Call locked-down Cloudflare Worker /api/extract without exposing any LLM key on client."""
    base = cloud_url.strip().rstrip("/")
    tok = auth_token.strip()
    if not base or len(tok) < 6 or not candidates:
        return []

    ref_now = now or datetime.now()
    batch = candidates[:30]
    cal_hint = build_calendar_hint(ref_now)
    existing_titles = [
        f"{t.title}（{t.chat_name}，{t.due_label}）"
        for t in existing_tasks
        if not t.is_completed
    ][:40]

    msg_payload: List[Dict[str, Any]] = []
    for idx, m in enumerate(batch):
        text = redact_sensitive_text(m.content) if redact_pii else m.content
        msg_payload.append(
            {
                "idx": idx,
                "platform": m.source,
                "chat": m.chat_name,
                "sender": m.sender,
                "time": m.timestamp.strftime("%Y-%m-%dT%H:%M"),
                "isAtAll": m.is_at_all,
                "hasAttachment": m.has_attachment,
                "text": text[:340],
            }
        )

    body = json.dumps(
        {
            "calendarHint": cal_hint,
            "existingTitles": existing_titles,
            "messages": msg_payload,
        },
        ensure_ascii=False,
    ).encode("utf-8")

    endpoint = base if base.endswith("/api/extract") else f"{base}/api/extract"
    req = urllib.request.Request(
        endpoint,
        data=body,
        headers={
            "User-Agent": "TaskLineCollector/1.0",
            "Content-Type": "application/json; charset=utf-8",
            "Authorization": f"Bearer {tok}",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        parsed = json.loads(resp.read().decode("utf-8"))
    raw_tasks = parsed.get("tasks") or []
    return _materialize_ai_tasks(raw_tasks, batch, dismissed, ref_now)


def extract_tasks_with_llm(
    *,
    api_key: str,
    base_url: str,
    model: str,
    candidates: List[RawMessage],
    existing_tasks: List[TodoTask],
    dismissed: Set[str],
    redact_pii: bool = True,
    now: Optional[datetime] = None,
    timeout: int = 45,
) -> List[TodoTask]:
    if not api_key.strip() or not candidates:
        return []

    ref_now = now or datetime.now()
    batch = candidates[:45]
    cal_hint = build_calendar_hint(ref_now)

    existing_lines = "\n".join(
        f"- {t.title}（来源：{t.chat_name}，截止：{t.due_label}）"
        for t in existing_tasks
        if not t.is_completed
    )[:2000]

    msg_payload: List[Dict[str, Any]] = []
    for idx, m in enumerate(batch):
        text = redact_sensitive_text(m.content) if redact_pii else m.content
        msg_payload.append(
            {
                "idx": idx,
                "platform": m.source,
                "chat": m.chat_name,
                "sender": m.sender,
                "time": m.timestamp.strftime("%Y-%m-%dT%H:%M"),
                "isAtAll": m.is_at_all,
                "hasAttachment": m.has_attachment,
                "text": text[:360],
            }
        )

    system_prompt = f"""你是面向高校学生与个人用户的 QQ/微信待办时间线提炼助手。
未来14天日期对照表（请严格按此换算“明天/本周五/下周三”等相对时间）：
{cal_hint}

请从候选通知消息中，提炼出**需要用户关注或行动的新待办/作业/实验/考试/报名/取件/截止日程**。

规则：
1. 严格忽略闲聊、广告、拼单、已过期超过2天的旧通知，以及「已有待办列表」中已经涵盖的同一件事。
2. 同一件事的多条提醒请合并为 1 条任务；如果新消息是改期或补充要求，请提取为更新任务。
3. 若某条群通知带 @全体成员 且正文仅为 [图片] 或 [文件]，请生成一条核对提醒（如「查看【群名】图片/文件通知」）。
4. 若全是无关闲聊，请返回 {{"tasks": []}}。
5. 必须严格输出合法 JSON 对象，字段如下：
{{
  "tasks": [
    {{
      "title": "简明任务标题（不超过28字）",
      "summary": "具体要求、地点、提交方式等（不超过120字）",
      "dueDate": "YYYY-MM-DDTHH:MM 或 null",
      "dueLabel": "简短截止标签，如 明天 21:00 / 12月12日 / 持续跟进",
      "category": "homework|lab|exam|internship|life|event|notice|other",
      "priority": "urgent|normal|low",
      "sourceIndices": [0]
    }}
  ]
}}"""

    user_prompt = (
        f"已有待办列表（请勿重复提取）：\n{existing_lines or '（无）'}\n\n"
        f"候选新消息：\n{json.dumps(msg_payload, ensure_ascii=False)}"
    )

    body = json.dumps(
        {
            "model": model.strip(),
            "temperature": 0.15,
            "response_format": {"type": "json_object"},
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_prompt},
            ],
        }
    ).encode("utf-8")

    req = urllib.request.Request(
        _chat_completions_url(base_url),
        data=body,
        headers={
            "User-Agent": "TaskLineCollector/1.0",
            "Content-Type": "application/json",
            "Authorization": f"Bearer {api_key.strip()}",
        },
        method="POST",
    )

    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw_resp = json.loads(resp.read().decode("utf-8"))

    content = str(raw_resp["choices"][0]["message"]["content"])
    parsed = json.loads(_extract_json_object(content))
    raw_tasks = parsed.get("tasks") or []
    return _materialize_ai_tasks(raw_tasks, batch, dismissed, ref_now)
