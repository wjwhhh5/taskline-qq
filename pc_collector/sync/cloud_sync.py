"""Pluggable bidirectional sync backends (Local JSON, Supabase REST, WebDAV, Generic HTTP).

All backends operate using Python 3.9+ standard library only (zero pip dependencies)
and maintain 100% JSON compatibility with TaskLine Flutter/iOS/PWA clients.
"""

from __future__ import annotations

import base64
import json
import os
import urllib.error
import urllib.parse
import urllib.request
from abc import ABC, abstractmethod
from datetime import datetime
from typing import Any, Dict, List


DEFAULT_USER_AGENT = "TaskLineCollector/1.0"


def empty_snapshot() -> Dict[str, Any]:
    return {
        "tasks": [],
        "dismissedFingerprints": [],
        "blockedGroupKeywords": [],
        "lastSyncAt": None,
    }


def _normalize_snapshot(data: Any) -> Dict[str, Any]:
    if not isinstance(data, dict):
        return empty_snapshot()
    return {
        "tasks": list(data.get("tasks") or []),
        "dismissedFingerprints": list(data.get("dismissedFingerprints") or []),
        "blockedGroupKeywords": list(data.get("blockedGroupKeywords") or []),
        "lastSyncAt": data.get("lastSyncAt"),
    }


class SyncBackend(ABC):
    @abstractmethod
    def pull(self) -> Dict[str, Any]:
        """Pull latest snapshot (tasks, dismissedFingerprints, blockedGroupKeywords)."""

    @abstractmethod
    def push(self, snapshot: Dict[str, Any]) -> None:
        """Push merged snapshot back to storage/cloud."""

    @abstractmethod
    def describe(self) -> str:
        """Human-readable summary of backend destination (never leaks secrets)."""


class LocalFileBackend(SyncBackend):
    """Stores state in a local JSON file; preserves extra keys if sharing Flutter taskline_state.json."""

    def __init__(self, path: str) -> None:
        self.path = os.path.abspath(os.path.expanduser(path))

    def pull(self) -> Dict[str, Any]:
        if not os.path.isfile(self.path):
            return empty_snapshot()
        try:
            with open(self.path, "r", encoding="utf-8") as f:
                data = json.load(f)
            return _normalize_snapshot(data)
        except Exception:  # noqa: BLE001
            return empty_snapshot()

    def push(self, snapshot: Dict[str, Any]) -> None:
        os.makedirs(os.path.dirname(self.path) or ".", exist_ok=True)
        existing: Dict[str, Any] = {}
        if os.path.isfile(self.path):
            try:
                with open(self.path, "r", encoding="utf-8") as f:
                    loaded = json.load(f)
                    if isinstance(loaded, dict):
                        existing = loaded
            except Exception:  # noqa: BLE001
                existing = {}

        existing["tasks"] = list(snapshot.get("tasks") or [])
        existing["dismissedFingerprints"] = list(snapshot.get("dismissedFingerprints") or [])
        existing["blockedGroupKeywords"] = list(snapshot.get("blockedGroupKeywords") or [])
        existing["lastSyncAt"] = snapshot.get("lastSyncAt") or datetime.now().isoformat()

        tmp_path = f"{self.path}.tmp"
        with open(tmp_path, "w", encoding="utf-8") as f:
            json.dump(existing, f, ensure_ascii=False, indent=2)
        os.replace(tmp_path, self.path)

    def describe(self) -> str:
        return f"local_file ({self.path})"


class SupabaseBackend(SyncBackend):
    """Zero-dependency Supabase PostgREST sync using taskline_tasks & taskline_meta tables."""

    def __init__(
        self,
        *,
        project_url: str,
        api_key: str,
        user_id: str = "default",
        timeout: int = 15,
    ) -> None:
        self.project_url = project_url.strip().rstrip("/")
        self.api_key = api_key.strip()
        self.user_id = user_id.strip() or "default"
        self.timeout = timeout

    def _request(
        self,
        method: str,
        path: str,
        payload: Any = None,
        extra_headers: Dict[str, str] | None = None,
    ) -> Any:
        url = f"{self.project_url}/rest/v1/{path.lstrip('/')}"
        headers = {
            "User-Agent": DEFAULT_USER_AGENT,
            "apikey": self.api_key,
            "Authorization": f"Bearer {self.api_key}",
            "Accept": "application/json",
        }
        if extra_headers:
            headers.update(extra_headers)
        data = None
        if payload is not None:
            headers["Content-Type"] = "application/json"
            data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            raw = resp.read().decode("utf-8").strip()
            return json.loads(raw) if raw else None

    def pull(self) -> Dict[str, Any]:
        uid_q = urllib.parse.quote(self.user_id, safe="")
        rows = self._request("GET", f"taskline_tasks?user_id=eq.{uid_q}&select=id,payload,updated_at") or []
        tasks: List[Dict[str, Any]] = []
        for row in rows:
            if not isinstance(row, dict):
                continue
            payload = row.get("payload")
            if isinstance(payload, dict):
                if row.get("updated_at") and not payload.get("updatedAt"):
                    payload["updatedAt"] = row["updated_at"]
                tasks.append(payload)

        meta_rows = self._request("GET", f"taskline_meta?user_id=eq.{uid_q}&select=*") or []
        meta = meta_rows[0] if (isinstance(meta_rows, list) and meta_rows) else {}
        return {
            "tasks": tasks,
            "dismissedFingerprints": list(meta.get("dismissed_fingerprints") or []),
            "blockedGroupKeywords": list(meta.get("blocked_group_keywords") or []),
            "lastSyncAt": meta.get("last_sync_at"),
        }

    def push(self, snapshot: Dict[str, Any]) -> None:
        now_iso = snapshot.get("lastSyncAt") or datetime.now().isoformat()
        tasks = list(snapshot.get("tasks") or [])
        dismissed = list(snapshot.get("dismissedFingerprints") or [])
        blocked = list(snapshot.get("blockedGroupKeywords") or [])

        # Upsert all current tasks in batches of 100
        for i in range(0, len(tasks), 100):
            batch = tasks[i : i + 100]
            rows = [
                {
                    "user_id": self.user_id,
                    "id": str(t.get("id") or ""),
                    "title": str(t.get("title") or ""),
                    "source": str(t.get("source") or "manual"),
                    "due_date": t.get("dueDate"),
                    "is_completed": bool(t.get("isCompleted", False)),
                    "fingerprint": str(t.get("fingerprint") or ""),
                    "payload": t,
                    "updated_at": str(t.get("updatedAt") or now_iso),
                }
                for t in batch
                if t.get("id")
            ]
            if rows:
                self._request(
                    "POST",
                    "taskline_tasks?on_conflict=user_id,id",
                    payload=rows,
                    extra_headers={"Prefer": "resolution=merge-duplicates,return=minimal"},
                )

        # Delete remote tasks whose fingerprints were dismissed
        if dismissed:
            uid_q = urllib.parse.quote(self.user_id, safe="")
            for fp in dismissed[-50:]:
                fp_q = urllib.parse.quote(fp, safe="")
                try:
                    self._request(
                        "DELETE",
                        f"taskline_tasks?user_id=eq.{uid_q}&fingerprint=eq.{fp_q}",
                    )
                except Exception:  # noqa: BLE001
                    pass

        # Upsert metadata row
        self._request(
            "POST",
            "taskline_meta?on_conflict=user_id",
            payload={
                "user_id": self.user_id,
                "dismissed_fingerprints": dismissed,
                "blocked_group_keywords": blocked,
                "last_sync_at": now_iso,
            },
            extra_headers={"Prefer": "resolution=merge-duplicates,return=minimal"},
        )

    def describe(self) -> str:
        return f"supabase ({self.project_url}, user={self.user_id})"


class WebDavBackend(SyncBackend):
    """Syncs taskline_state.json via WebDAV (works with 坚果云 / Nextcloud / Synology)."""

    def __init__(self, *, url: str, username: str, password: str, timeout: int = 15) -> None:
        self.url = url.strip()
        self.username = username.strip()
        self.password = password
        self.timeout = timeout

    def _auth_header(self) -> str:
        raw = f"{self.username}:{self.password}".encode("utf-8")
        return "Basic " + base64.b64encode(raw).decode("ascii")

    def pull(self) -> Dict[str, Any]:
        req = urllib.request.Request(
            self.url,
            headers={
                "User-Agent": DEFAULT_USER_AGENT,
                "Authorization": self._auth_header(),
                "Accept": "application/json",
            },
            method="GET",
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                return _normalize_snapshot(json.loads(resp.read().decode("utf-8")))
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                return empty_snapshot()
            raise

    def push(self, snapshot: Dict[str, Any]) -> None:
        body = json.dumps(
            {
                "tasks": list(snapshot.get("tasks") or []),
                "dismissedFingerprints": list(snapshot.get("dismissedFingerprints") or []),
                "blockedGroupKeywords": list(snapshot.get("blockedGroupKeywords") or []),
                "lastSyncAt": snapshot.get("lastSyncAt") or datetime.now().isoformat(),
            },
            ensure_ascii=False,
            indent=2,
        ).encode("utf-8")
        req = urllib.request.Request(
            self.url,
            data=body,
            headers={
                "User-Agent": DEFAULT_USER_AGENT,
                "Authorization": self._auth_header(),
                "Content-Type": "application/json; charset=utf-8",
            },
            method="PUT",
        )
        with urllib.request.urlopen(req, timeout=self.timeout):
            pass

    def describe(self) -> str:
        return f"webdav ({self.url})"


class HttpSyncBackend(SyncBackend):
    """Generic Bearer-protected HTTP JSON sync (Cloudflare Workers / FastAPI / custom server)."""

    def __init__(self, *, url: str, token: str = "", timeout: int = 15) -> None:
        self.url = url.strip().rstrip("/")
        self.token = token.strip()
        self.timeout = timeout

    def _pull_url(self) -> str:
        if self.url.endswith("/api/state") or self.url.endswith("/sync"):
            return self.url
        return f"{self.url}/api/state"

    def _push_url(self) -> str:
        if self.url.endswith("/api/sync") or self.url.endswith("/sync"):
            return self.url
        if self.url.endswith("/api/state"):
            return self.url[: -len("/api/state")] + "/api/sync"
        return f"{self.url}/api/sync"

    def _headers(self) -> Dict[str, str]:
        h = {"User-Agent": DEFAULT_USER_AGENT, "Accept": "application/json"}
        if self.token:
            h["Authorization"] = f"Bearer {self.token}"
        return h

    def pull(self) -> Dict[str, Any]:
        req = urllib.request.Request(self._pull_url(), headers=self._headers(), method="GET")
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as resp:
                return _normalize_snapshot(json.loads(resp.read().decode("utf-8")))
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                return empty_snapshot()
            raise

    def push(self, snapshot: Dict[str, Any]) -> None:
        headers = self._headers()
        headers["Content-Type"] = "application/json; charset=utf-8"
        body = json.dumps(snapshot, ensure_ascii=False).encode("utf-8")
        req = urllib.request.Request(self._push_url(), data=body, headers=headers, method="POST")
        with urllib.request.urlopen(req, timeout=self.timeout):
            pass

    def describe(self) -> str:
        return f"http ({self.url})"


def create_sync_backend(sync_cfg: Dict[str, Any], default_local_path: str) -> SyncBackend:
    """Instantiate configured sync backend with safe fallback to local JSON."""
    backend_type = str(sync_cfg.get("backend") or "local").strip().lower()

    if backend_type == "supabase":
        sb = sync_cfg.get("supabase") or {}
        url = str(sb.get("url") or "").strip()
        key = str(sb.get("api_key") or "").strip()
        if url and key:
            return SupabaseBackend(
                project_url=url,
                api_key=key,
                user_id=str(sb.get("user_id") or "default"),
            )

    if backend_type == "webdav":
        wd = sync_cfg.get("webdav") or {}
        url = str(wd.get("url") or "").strip()
        user = str(wd.get("username") or "").strip()
        pwd = str(wd.get("password") or "")
        if url and user:
            return WebDavBackend(url=url, username=user, password=pwd)

    if backend_type == "http":
        hc = sync_cfg.get("http") or {}
        url = str(hc.get("url") or "").strip()
        if url:
            return HttpSyncBackend(url=url, token=str(hc.get("token") or ""))

    local_path = str(sync_cfg.get("local_state_path") or "").strip() or default_local_path
    return LocalFileBackend(local_path)
