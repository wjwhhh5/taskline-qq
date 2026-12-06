"""Comprehensive unit & integration tests for TaskLine PC Collector (Win/Mac -> iOS)."""

from __future__ import annotations

import json
import os
import sqlite3
import sys
import tempfile
import unittest
import urllib.error
import urllib.request
from datetime import datetime, timedelta

COLLECTOR_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if COLLECTOR_ROOT not in sys.path:
    sys.path.insert(0, COLLECTOR_ROOT)

from extractors.deepseek_llm import build_calendar_hint  # noqa: E402
from extractors.models import RawMessage, TodoTask, merge_task_lists  # noqa: E402
from extractors.qq_napcat import _parse_onebot_segments  # noqa: E402
from extractors.rule_filter import (  # noqa: E402
    extract_tasks_by_rules,
    is_candidate_actionable,
    parse_chinese_deadline,
    redact_sensitive_text,
)
from extractors.wechat_windows import (  # noqa: E402
    _classify_windows_toast_app,
    collect_wechat_windows_sqlite,
)
from sync.cloud_sync import LocalFileBackend  # noqa: E402
from sync.notifier import DeadlineAlertTracker  # noqa: E402
from web_preview.server import TaskLineWebServer, _is_usable_lan_ip  # noqa: E402


class TestRuleFilterAndModels(unittest.TestCase):
    def test_chinese_deadline_parsing(self) -> None:
        # 2026-12-07 is Monday (weekday=0)
        ref = datetime(2026, 12, 7, 10, 0, 0)

        dt1, lbl1 = parse_chinese_deadline("明天 21:00 前提交实验报告", ref)
        self.assertEqual(dt1, datetime(2026, 12, 8, 21, 0))
        self.assertIn("12月8日", lbl1)

        dt2, _ = parse_chinese_deadline("本周四之前交作业", ref)
        self.assertEqual(dt2, datetime(2026, 12, 10, 18, 0))

        dt3, _ = parse_chinese_deadline("下周一早上 09:30 答辩", ref)
        self.assertEqual(dt3, datetime(2026, 12, 14, 9, 30))

        dt4, lbl4 = parse_chinese_deadline("请于12月31日完成报名", ref)
        self.assertEqual(dt4, datetime(2026, 12, 31, 18, 0))
        self.assertEqual(lbl4, "12月31日")

        dt5, lbl5 = parse_chinese_deadline("元旦前把表格发我", ref)
        self.assertEqual(dt5, datetime(2026, 12, 31, 18, 0))
        self.assertEqual(lbl5, "元旦假期前")

        dt6, lbl6 = parse_chinese_deadline("12/19 09:00 截止报名", ref)
        self.assertEqual(dt6, datetime(2026, 12, 19, 9, 0))
        self.assertEqual(lbl6, "12月19日 09:00")

        # Verify Clash/TUN fake-IP range is filtered out
        self.assertFalse(_is_usable_lan_ip("198.18.0.1"))
        self.assertTrue(_is_usable_lan_ip("192.168.1.25"))

    def test_calendar_hint(self) -> None:
        ref = datetime(2026, 12, 7, 10, 0, 0)
        hint = build_calendar_hint(ref, days=3)
        self.assertIn("2026-12-07 周一(今天)", hint)
        self.assertIn("2026-12-08 周二(明天)", hint)
        self.assertIn("2026-12-09 周三", hint)

    def test_pii_redaction(self) -> None:
        raw = "联系老师 13812345678，身份证 32010219990101123X，邮箱 student01@example.edu.cn"
        redacted = redact_sensitive_text(raw)
        self.assertNotIn("13812345678", redacted)
        self.assertIn("138****5678", redacted)
        self.assertNotIn("32010219990101123X", redacted)
        self.assertIn("3201************3X", redacted)
        self.assertNotIn("student01@example.edu.cn", redacted)
        self.assertIn("st***@example.edu.cn", redacted)

    def test_candidate_actionable_filtering(self) -> None:
        now = datetime(2026, 12, 7, 12, 0)
        spam_msg = RawMessage(
            source="wechat",
            chat_name="校园校圈62群",
            chat_id="wx_spam",
            sender="广告号",
            timestamp=now,
            content="明天拼喜茶外卖红包截止啦",
        )
        self.assertFalse(is_candidate_actionable(spam_msg, blocked_keywords=["校圈"]))

        at_all_img = RawMessage(
            source="qq",
            chat_name="计科23级通知群",
            chat_id="qq_1",
            sender="辅导员",
            timestamp=now,
            content="@全体成员 [图片]",
            is_at_all=True,
            has_attachment=True,
        )
        self.assertTrue(is_candidate_actionable(at_all_img))

        delivery = RawMessage(
            source="wechat",
            chat_name="菜鸟驿站通知",
            chat_id="wx_deliv",
            sender="菜鸟",
            timestamp=now,
            content="您的包裹已到达南区驿站，请凭取件码 12-3-4567 取件",
            is_group=False,
        )
        self.assertTrue(is_candidate_actionable(delivery, include_private_chats=True))
        self.assertFalse(is_candidate_actionable(delivery, include_private_chats=False))

    def test_bidirectional_merge_preserves_iphone_completion_and_dismiss(self) -> None:
        t_pc = TodoTask(
            id="task_1",
            title="提交数字逻辑实验报告",
            summary="发给助教",
            source="qq",
            chat_name="数字逻辑课程群",
            chat_id="qq_100",
            sender="助教",
            due_date="2026-12-10T18:00:00",
            due_label="12月10日",
            message_time="2026-12-07T09:00:00",
            is_completed=False,
            fingerprint="fp_1",
            updated_at="2026-12-07T09:05:00",
        )
        t_iphone_done = TodoTask.from_dict(
            {
                **t_pc.to_dict(),
                "isCompleted": True,
                "completedAt": "2026-12-07T11:30:00",
                "updatedAt": "2026-12-07T11:30:00",
            }
        )
        t_dismissed = TodoTask(
            id="task_2",
            title="已删除的通知",
            summary="",
            source="wechat",
            chat_name="测试群",
            chat_id="wx_2",
            sender="A",
            due_date=None,
            due_label="待确认时间",
            message_time="2026-12-07T10:00:00",
            fingerprint="fp_deleted",
            updated_at="2026-12-07T10:00:00",
        )

        merged = merge_task_lists([t_pc, t_dismissed], [t_iphone_done], {"fp_deleted"})
        self.assertEqual(len(merged), 1)
        self.assertEqual(merged[0].id, "task_1")
        self.assertTrue(merged[0].is_completed)

    def test_onebot_segment_parsing(self) -> None:
        segs = [
            {"type": "at", "data": {"qq": "all"}},
            {"type": "text", "data": {"text": "请明天前交作业"}},
            {"type": "file", "data": {"name": "实验模板.docx"}},
        ]
        text, is_at_all, has_att = _parse_onebot_segments(segs)
        self.assertTrue(is_at_all)
        self.assertTrue(has_att)
        self.assertIn("@全体成员", text)
        self.assertIn("实验模板.docx", text)


class TestWindowsWeChatCollector(unittest.TestCase):
    def test_toast_app_classifier(self) -> None:
        self.assertEqual(_classify_windows_toast_app("WeChat", "TencentWeChat"), "wechat")
        self.assertEqual(_classify_windows_toast_app("微信", ""), "wechat")
        self.assertEqual(_classify_windows_toast_app("QQ", "Tencent.QQNT"), "qq")
        self.assertIsNone(_classify_windows_toast_app("Microsoft Outlook", "Outlook"))

    def test_windows_sqlite_ro_collection(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            # Create mock WeChat 3.x MicroMsg.db + MSG0.db
            micro = sqlite3.connect(os.path.join(tmpdir, "MicroMsg.db"))
            micro.execute("CREATE TABLE Contact (UserName TEXT, Remark TEXT, NickName TEXT)")
            micro.execute("INSERT INTO Contact VALUES ('12345@chatroom', '', '计科23级1班通知群')")
            micro.execute("INSERT INTO Contact VALUES ('wxid_teacher', '王老师', 'Teacher')")
            micro.execute("INSERT INTO Contact VALUES ('99999@chatroom', '', '矿大校圈广告群')")
            micro.commit()
            micro.close()

            now = datetime(2026, 12, 7, 15, 0, 0)
            ts_old = int((now - timedelta(days=5)).timestamp())
            ts_new = int((now - timedelta(hours=2)).timestamp())
            ts_xml = int((now - timedelta(hours=1)).timestamp())

            msg_db = sqlite3.connect(os.path.join(tmpdir, "MSG0.db"))
            msg_db.execute(
                "CREATE TABLE MSG (StrTalker TEXT, StrContent TEXT, CreateTime INTEGER, Type INTEGER, IsSender INTEGER)"
            )
            msg_db.execute(
                "INSERT INTO MSG VALUES (?, ?, ?, ?, ?)",
                ("12345@chatroom", "wxid_teacher:\n@所有人 明天 20:00 前提交操作系统实验报告", ts_new, 1, 0),
            )
            msg_db.execute(
                "INSERT INTO MSG VALUES (?, ?, ?, ?, ?)",
                ("12345@chatroom", "wxid_teacher:\n上周已过期的通知", ts_old, 1, 0),
            )
            msg_db.execute(
                "INSERT INTO MSG VALUES (?, ?, ?, ?, ?)",
                (
                    "12345@chatroom",
                    "wxid_teacher:\n<msg><appmsg><title>期末考试安排表.pdf</title><des>请核对考场</des></appmsg></msg>",
                    ts_xml,
                    49,
                    0,
                ),
            )
            msg_db.execute(
                "INSERT INTO MSG VALUES (?, ?, ?, ?, ?)",
                ("99999@chatroom", "拼单优惠券", ts_new, 1, 0),
            )
            msg_db.commit()
            msg_db.close()

            # Incremental bookmark skips ts_old
            cursor_ts = (now - timedelta(days=1)).timestamp()
            msgs, meta = collect_wechat_windows_sqlite(
                db_dir=tmpdir,
                since_ts=cursor_ts,
                scan_days=15,
                blocked_keywords=["校圈"],
                now=now,
            )
            self.assertTrue(meta["available"])
            self.assertEqual(len(msgs), 2)
            self.assertEqual(msgs[0].chat_name, "计科23级1班通知群")
            self.assertEqual(msgs[0].sender, "王老师")
            self.assertTrue(msgs[0].is_at_all)
            self.assertIn("期末考试安排表.pdf", msgs[1].content)
            self.assertTrue(msgs[1].has_attachment)

            candidates = [m for m in msgs if is_candidate_actionable(m, blocked_keywords=["校圈"])]
            tasks = extract_tasks_by_rules(candidates, existing_tasks=[], dismissed=set(), now=now)
            self.assertEqual(len(tasks), 1)
            self.assertIn("操作系统实验报告", tasks[0].title)


class TestNotifierAndPwaServer(unittest.TestCase):
    def test_deadline_and_new_task_alert_tracker(self) -> None:
        now = datetime(2026, 12, 7, 17, 20, 0)
        t_soon = TodoTask(
            id="t1",
            title="提交计算机网络作业",
            summary="交到雨课堂",
            source="qq",
            chat_name="计网课程群",
            chat_id="qq_1",
            sender="老师",
            due_date="2026-12-07T18:00:00",
            due_label="今天 18:00",
            message_time="2026-12-07T09:00:00",
            priority="urgent",
        )
        t_done = TodoTask.from_dict({**t_soon.to_dict(), "id": "t2", "isCompleted": True})

        tracker = DeadlineAlertTracker()
        # First run suppresses historical new-task flood
        self.assertEqual(tracker.collect_new_task_alerts([t_soon, t_done], is_initial_run=True), [])

        # Deadline pre-reminder fires once inside 60-min window, skips completed task
        ddl_alerts = tracker.collect_deadline_alerts([t_soon, t_done], lead_minutes=60, now=now)
        self.assertEqual(len(ddl_alerts), 1)
        self.assertTrue(ddl_alerts[0]["urgent"])
        self.assertIn("即将截止", ddl_alerts[0]["title"])
        # Second check does not duplicate
        self.assertEqual(tracker.collect_deadline_alerts([t_soon, t_done], lead_minutes=60, now=now), [])

        # New task added after initialization notifies immediately
        t_new = TodoTask.from_dict({**t_soon.to_dict(), "id": "t3", "title": "填写大创中期表"})
        new_alerts = tracker.collect_new_task_alerts([t_soon, t_new], is_initial_run=False)
        self.assertEqual(len(new_alerts), 1)
        self.assertIn("填写大创中期表", new_alerts[0]["title"])

    def test_local_backend_preserves_extra_keys_and_pwa_server_crud(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            state_path = os.path.join(tmpdir, "taskline_state.json")
            with open(state_path, "w", encoding="utf-8") as f:
                json.dump(
                    {
                        "customFlutterSetting": "keep_me",
                        "tasks": [
                            {
                                "id": "task_a",
                                "title": "交概率论作业",
                                "summary": "第5章习题",
                                "source": "qq",
                                "chatName": "概率论课程群",
                                "chatId": "qq_9",
                                "sender": "助教",
                                "dueDate": "2026-12-09T18:00:00",
                                "dueLabel": "12月9日",
                                "messageTime": "2026-12-07T08:00:00",
                                "isCompleted": False,
                                "fingerprint": "fp_a",
                                "evidences": [],
                            },
                            {
                                "id": "task_b",
                                "title": "广告测试",
                                "summary": "",
                                "source": "wechat",
                                "chatName": "测试广告群",
                                "chatId": "wx_ad",
                                "sender": "bot",
                                "dueDate": None,
                                "dueLabel": "待确认",
                                "messageTime": "2026-12-07T08:00:00",
                                "isCompleted": False,
                                "fingerprint": "fp_b",
                                "evidences": [],
                            },
                        ],
                        "dismissedFingerprints": [],
                        "blockedGroupKeywords": [],
                    },
                    f,
                    ensure_ascii=False,
                )

            backend = LocalFileBackend(state_path)
            server = TaskLineWebServer(
                host="127.0.0.1",
                port=0,
                sync_backend=backend,
                access_token="secret123",
            )
            port = server.start()
            base = f"http://127.0.0.1:{port}"
            try:
                # HTML & manifest work without token
                with urllib.request.urlopen(f"{base}/") as r:
                    html = r.read().decode("utf-8")
                    self.assertIn("拾务 TaskLine", html)
                with urllib.request.urlopen(f"{base}/manifest.json") as r:
                    mf = json.loads(r.read().decode("utf-8"))
                    self.assertEqual(mf["display"], "standalone")

                # API rejects missing token
                with self.assertRaises(urllib.error.HTTPError) as ctx:
                    urllib.request.urlopen(f"{base}/api/state")
                self.assertEqual(ctx.exception.code, 401)

                headers = {"Authorization": "Bearer secret123", "Content-Type": "application/json"}

                # Toggle task_a completion
                req = urllib.request.Request(f"{base}/api/tasks/task_a/toggle", data=b"{}", headers=headers, method="POST")
                with urllib.request.urlopen(req) as r:
                    self.assertEqual(json.loads(r.read().decode("utf-8"))["ok"], True)

                # Block ad group -> removes task_b
                req = urllib.request.Request(
                    f"{base}/api/block-group",
                    data=json.dumps({"keyword": "测试广告群"}).encode("utf-8"),
                    headers=headers,
                    method="POST",
                )
                with urllib.request.urlopen(req) as r:
                    self.assertIn("测试广告群", json.loads(r.read().decode("utf-8"))["blockedGroupKeywords"])

                # Delete task_a -> records fp_a in dismissedFingerprints
                req = urllib.request.Request(f"{base}/api/tasks/task_a", headers=headers, method="DELETE")
                with urllib.request.urlopen(req) as r:
                    self.assertEqual(json.loads(r.read().decode("utf-8"))["deleted"], "task_a")

                # Verify extra Flutter key survived atomic updates
                with open(state_path, "r", encoding="utf-8") as f:
                    final_raw = json.load(f)
                self.assertEqual(final_raw["customFlutterSetting"], "keep_me")
                self.assertEqual(final_raw["tasks"], [])
                self.assertIn("fp_a", final_raw["dismissedFingerprints"])
            finally:
                server.shutdown()


if __name__ == "__main__":
    unittest.main()
