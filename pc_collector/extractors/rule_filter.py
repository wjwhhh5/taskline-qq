"""Local zero-cost pre-filtering, privacy redaction, and Chinese deadline parsing."""

from __future__ import annotations

import hashlib
import re
from datetime import datetime, timedelta
from typing import Iterable, List, Optional, Set, Tuple

from .models import RawMessage, TodoTask


ACTION_KEYWORDS = (
    "作业",
    "截止",
    "提交",
    "ddl",
    "DDL",
    "考试",
    "实验",
    "预习报告",
    "实验报告",
    "报名",
    "填写",
    "收集",
    "表格",
    "答辩",
    "汇报",
    "上传",
    "缴费",
    "医保",
    "准考证",
    "四六级",
    "取件",
    "快递",
    "面试",
    "简历",
    "网申",
    "缓考",
    "预审核",
    "毕设",
    "结题",
    "中期",
    "大创",
    "打卡",
    "值班",
    "补考",
    "选课",
    "开会",
    "签到",
)

STRONG_NOISE_PATTERNS = (
    "晚点名",
    "晚签到",
    "今天踢不踢",
    "拼喜茶",
    "跑腿订单",
    "买一送一",
    "交换人生",
    "避雷",
    "代画",
    "找工图",
    "登录操作通知",
    "不是中国大陆的账号",
    "优惠券",
    "外卖红包",
    "拼车",
)

DEADLINE_SIGNAL_RE = re.compile(
    r"(今天|明天|后天|今晚|明晚|本周|这周|下周|周[一二三四五六日天]|截止|之前|前交|元旦|"
    r"\d{1,2}月\d{1,2}[日号]?|\d{1,2}\.\d{1,2}|通知|记得|务必|抓紧|尽快|不要忘|取件)"
)

CN_WEEKDAY = {
    "一": 0,
    "二": 1,
    "三": 2,
    "四": 3,
    "五": 4,
    "六": 5,
    "日": 6,
    "天": 6,
}

# Privacy redaction patterns before optional cloud LLM calls
PHONE_RE = re.compile(r"(?<!\d)(1[3-9]\d)\d{4}(\d{4})(?!\d)")
ID_CARD_RE = re.compile(r"(?<!\d)(\d{4})\d{10,12}([0-9Xx]{2})(?!\d)")
EMAIL_RE = re.compile(r"([a-zA-Z0-9_.+-]{2})[a-zA-Z0-9_.+-]*(@[a-zA-Z0-9-]+\.[a-zA-Z0-9-.]+)")


def redact_sensitive_text(text: str) -> str:
    """Mask Chinese mobile numbers, national IDs, and email local parts."""
    masked = PHONE_RE.sub(r"\1****\2", text)
    masked = ID_CARD_RE.sub(r"\1************\2", masked)
    masked = EMAIL_RE.sub(r"\1***\2", masked)
    return masked


def is_blocked_chat(chat_name: str, blocked_keywords: Iterable[str]) -> bool:
    for kw in blocked_keywords:
        k = kw.strip()
        if k and k in chat_name:
            return True
    return False


def is_candidate_actionable(
    msg: RawMessage,
    *,
    blocked_keywords: Iterable[str] = (),
    include_private_chats: bool = True,
) -> bool:
    """Fast local gate: drops 90%+ chitchat and noise before LLM or rule parsing."""
    if not include_private_chats and not msg.is_group:
        return False
    if is_blocked_chat(msg.chat_name, blocked_keywords):
        return False

    t = msg.content.strip()
    if len(t) < 4:
        return False
    if any(p in t for p in STRONG_NOISE_PATTERNS):
        return False

    # Delivery / express service notifications are always actionable.
    if any(k in msg.chat_name for k in ("驿收发", "快递", "菜鸟", "丰巢", "顺丰")):
        return any(k in t for k in ("取件", "到达", "驿站", "包裹"))

    # @all with image/file attachment from a group should be flagged for user check.
    if msg.is_at_all and msg.has_attachment:
        return True

    has_action = any(k in t for k in ACTION_KEYWORDS)
    if not has_action:
        return False

    return msg.is_at_all or bool(DEADLINE_SIGNAL_RE.search(t))


def parse_chinese_deadline(text: str, ref_time: datetime) -> Tuple[Optional[datetime], str]:
    base_day = datetime(ref_time.year, ref_time.month, ref_time.day)

    # Extract optional explicit HH:MM time
    hour, minute = 18, 0
    tm = re.search(r"(\d{1,2})[:：](\d{2})", text)
    if tm:
        h, m = int(tm.group(1)), int(tm.group(2))
        if 0 <= h <= 23 and 0 <= m <= 59:
            hour, minute = h, m

    # 1. Explicit YYYY年M月D日 or M月D日 / M月D号
    m_cn = re.search(r"(?:(\d{4})年)?(\d{1,2})月(\d{1,2})[日号]?", text)
    if m_cn:
        year = int(m_cn.group(1)) if m_cn.group(1) else ref_time.year
        month, day = int(m_cn.group(2)), int(m_cn.group(3))
        if 1 <= month <= 12 and 1 <= day <= 31:
            try:
                dt = datetime(year, month, day, hour, minute)
                time_suffix = f" {hour:02d}:{minute:02d}" if tm else ""
                return dt, f"{month}月{day}日{time_suffix}"
            except ValueError:
                pass

    # 1b. Explicit M/D or YYYY/M/D (e.g. "12/19 09:00 截止")
    m_slash = re.search(r"(?<!\d)(?:(\d{4})[/-])?(\d{1,2})/(\d{1,2})(?!\d)", text)
    if m_slash:
        year = int(m_slash.group(1)) if m_slash.group(1) else ref_time.year
        month, day = int(m_slash.group(2)), int(m_slash.group(3))
        if 1 <= month <= 12 and 1 <= day <= 31:
            try:
                dt = datetime(year, month, day, hour, minute)
                time_suffix = f" {hour:02d}:{minute:02d}" if tm else ""
                return dt, f"{month}月{day}日{time_suffix}"
            except ValueError:
                pass

    # 2. 元旦前
    if "元旦" in text:
        return datetime(ref_time.year, 12, 31, 18, 0), "元旦假期前"

    # 3. 今天 / 今晚
    if "今天" in text or "今晚" in text:
        dt = base_day.replace(hour=hour if tm else 21, minute=minute)
        return dt, f"{dt.month}月{dt.day}日"

    # 4. 明天 / 明晚
    if "明天" in text or "明晚" in text:
        dt = (base_day + timedelta(days=1)).replace(hour=hour, minute=minute)
        return dt, f"{dt.month}月{dt.day}日"

    # 5. 后天
    if "后天" in text:
        dt = (base_day + timedelta(days=2)).replace(hour=hour, minute=minute)
        return dt, f"{dt.month}月{dt.day}日"

    # 6. 本周X / 这周X / 下周X
    m_wk = re.search(r"(本周|这周|下周)([一二三四五六日天])", text)
    if m_wk:
        is_next = m_wk.group(1) == "下周"
        target_wd = CN_WEEKDAY.get(m_wk.group(2))
        if target_wd is not None:
            diff = target_wd - base_day.weekday()
            if is_next:
                # Next week's target weekday relative to Monday of current week
                diff += 7
            elif diff < 0:
                diff += 7
            dt = (base_day + timedelta(days=diff)).replace(hour=hour, minute=minute)
            return dt, f"{dt.month}月{dt.day}日"

    # 7. Standalone 周X
    m_swk = re.search(r"周([一二三四五六日天])", text)
    if m_swk:
        target_wd = CN_WEEKDAY.get(m_swk.group(1))
        if target_wd is not None:
            diff = target_wd - base_day.weekday()
            if diff <= 0:
                diff += 7
            dt = (base_day + timedelta(days=diff)).replace(hour=hour, minute=minute)
            return dt, f"{dt.month}月{dt.day}日"

    if "取件" in text:
        dt = base_day.replace(hour=21, minute=0)
        return dt, f"{dt.month}月{dt.day}日取件"

    return None, "待确认时间"


def classify_category(chat_name: str, text: str) -> str:
    blob = f"{chat_name} {text}"
    if any(k in blob for k in ("取件", "快递", "驿收发", "菜鸟", "丰巢")):
        return "life"
    if any(k in blob for k in ("实习", "简历", "面试", "网申")):
        return "internship"
    if any(k in blob for k in ("实验", "预习报告")):
        return "lab"
    if any(k in blob for k in ("作业", "大作业", "论文", "视频修改")):
        return "homework"
    if any(k in blob for k in ("四六级", "考试", "准考证", "预审核", "缓考", "答辩")):
        return "exam"
    if any(k in blob for k in ("医保", "缴费", "通知", "教务")):
        return "notice"
    if any(k in blob for k in ("志愿", "活动", "讲座", "沙龙", "宣讲")):
        return "event"
    return "other"


def classify_priority(due_date: Optional[datetime], text: str, now: Optional[datetime] = None) -> str:
    ref = now or datetime.now()
    today = datetime(ref.year, ref.month, ref.day)
    if due_date is not None:
        due_day = datetime(due_date.year, due_date.month, due_date.day)
        diff = (due_day - today).days
        if -2 <= diff <= 1:
            return "urgent"
        if diff <= 7:
            return "normal"
    if any(k in text for k in ("务必", "紧急", "截止", "抓紧")):
        return "normal"
    return "low"


def build_rule_title(msg: RawMessage) -> str:
    clean = re.sub(r"\s+", " ", msg.content.replace("@全体成员", "").replace("@所有人", "")).strip()
    if any(k in msg.chat_name for k in ("驿收发", "快递", "菜鸟", "丰巢")):
        return f"{msg.chat_name} · 取件通知"
    if msg.is_at_all and msg.has_attachment and len(clean) < 20:
        return f"查看【{msg.chat_name}】图片/文件通知"
    first_sentence = re.split(r"[。！!\n]", clean)[0].strip()
    core = first_sentence or clean
    return core if len(core) <= 32 else f"{core[:32]}…"


def extract_tasks_by_rules(
    candidates: List[RawMessage],
    *,
    existing_tasks: List[TodoTask],
    dismissed: Set[str],
    now: Optional[datetime] = None,
) -> List[TodoTask]:
    ref_now = now or datetime.now()
    cutoff_past = datetime(ref_now.year, ref_now.month, ref_now.day) - timedelta(days=2)
    existing_fps = {t.fingerprint for t in existing_tasks if t.fingerprint}
    results: List[TodoTask] = []

    for msg in candidates:
        fp = msg.fingerprint
        if fp in existing_fps or fp in dismissed:
            continue

        due_dt, due_label = parse_chinese_deadline(msg.content, msg.timestamp)
        if due_dt is not None and due_dt < cutoff_past:
            continue

        clean_summary = msg.content.replace("@全体成员", "").replace("@所有人", "").strip()
        if len(clean_summary) > 180:
            clean_summary = clean_summary[:180] + "…"

        short_hash = hashlib.sha1(fp.encode("utf-8")).hexdigest()[:10]
        task = TodoTask(
            id=f"rule_{int(msg.timestamp.timestamp())}_{short_hash}",
            title=build_rule_title(msg),
            summary=clean_summary,
            source=msg.source,
            chat_name=msg.chat_name,
            chat_id=msg.chat_id,
            sender=msg.sender,
            due_date=due_dt.isoformat() if due_dt else None,
            due_label=due_label,
            message_time=msg.timestamp.isoformat(),
            category=classify_category(msg.chat_name, msg.content),
            priority=classify_priority(due_dt, msg.content, now=ref_now),
            extracted_by_ai=False,
            fingerprint=fp,
            evidences=[msg.to_evidence_dict()],
            updated_at=ref_now.isoformat(),
        )
        results.append(task)
        existing_fps.add(fp)

    return results
