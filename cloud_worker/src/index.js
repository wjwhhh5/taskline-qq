/**
 * TaskLine Cloud Sync API — Cloudflare Workers + KV
 *
 * Zero-cost serverless sync bridge between Windows/macOS PC Collector and iOS Web App (PWA).
 * Each user's Bearer token is hashed via SHA-256 to isolate their private KV namespace.
 */

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
  "Access-Control-Max-Age": "86400",
};

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...CORS_HEADERS,
    },
  });
}

function emptySnapshot() {
  return {
    tasks: [],
    dismissedFingerprints: [],
    blockedGroupKeywords: [],
    lastSyncAt: null,
  };
}

function normalizeSnapshot(raw) {
  if (!raw || typeof raw !== "object") return emptySnapshot();
  return {
    tasks: Array.isArray(raw.tasks) ? raw.tasks : [],
    dismissedFingerprints: Array.isArray(raw.dismissedFingerprints) ? raw.dismissedFingerprints : [],
    blockedGroupKeywords: Array.isArray(raw.blockedGroupKeywords) ? raw.blockedGroupKeywords : [],
    lastSyncAt: raw.lastSyncAt || null,
  };
}

export function mergeSnapshots(stored, incoming) {
  const base = normalizeSnapshot(stored);
  const next = normalizeSnapshot(incoming);
  const dismissed = new Set([...base.dismissedFingerprints, ...next.dismissedFingerprints]);
  const blocked = Array.from(new Set([...base.blockedGroupKeywords, ...next.blockedGroupKeywords]));

  const byId = new Map();
  const fpToId = new Map();

  for (const t of base.tasks) {
    if (!t || !t.id) continue;
    if (t.fingerprint && dismissed.has(t.fingerprint)) continue;
    byId.set(t.id, t);
    if (t.fingerprint) fpToId.set(t.fingerprint, t.id);
  }

  for (const rt of next.tasks) {
    if (!rt || !rt.id) continue;
    if (rt.fingerprint && dismissed.has(rt.fingerprint)) continue;
    const existingId = byId.has(rt.id) ? rt.id : (rt.fingerprint ? fpToId.get(rt.fingerprint) : undefined);
    if (!existingId) {
      byId.set(rt.id, rt);
      if (rt.fingerprint) fpToId.set(rt.fingerprint, rt.id);
      continue;
    }
    const lt = byId.get(existingId);
    const lUpdated = String(lt.updatedAt || lt.completedAt || lt.messageTime || "");
    const rUpdated = String(rt.updatedAt || rt.completedAt || rt.messageTime || "");
    if (rUpdated > lUpdated || (rUpdated === lUpdated && rt.isCompleted && !lt.isCompleted)) {
      byId.set(existingId, rt);
    }
  }

  const mergedTasks = Array.from(byId.values()).sort((a, b) => {
    if (Boolean(a.isCompleted) !== Boolean(b.isCompleted)) {
      return a.isCompleted ? 1 : -1;
    }
    return String(a.dueDate || "9999-12-31").localeCompare(String(b.dueDate || "9999-12-31"));
  });

  return {
    tasks: mergedTasks,
    dismissedFingerprints: Array.from(dismissed).slice(-2000),
    blockedGroupKeywords: blocked.slice(-500),
    lastSyncAt: new Date().toISOString(),
  };
}

async function sha256Hex(text) {
  const bytes = new TextEncoder().encode(text);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function generateSixDigitCode() {
  const arr = new Uint32Array(1);
  crypto.getRandomValues(arr);
  return String(100000 + (arr[0] % 900000));
}

async function resolveStorageKey(request, env) {
  const auth = request.headers.get("Authorization") || "";
  const url = new URL(request.url);
  let token = "";
  if (auth.startsWith("Bearer ")) {
    token = auth.slice(7).trim();
  } else if (url.searchParams.get("token")) {
    token = url.searchParams.get("token").trim();
  }

  // Optional single-tenant lock via Worker secret ADMIN_TOKEN
  if (env.ADMIN_TOKEN) {
    if (token !== env.ADMIN_TOKEN) return null;
    return "taskline:state:admin";
  }

  if (!token || token.length < 6) {
    return null;
  }
  const hash = await sha256Hex(token);
  return `taskline:state:${hash}`;
}

async function readState(env, kvKey) {
  const raw = await env.TASKLINE_KV.get(kvKey);
  if (!raw) return emptySnapshot();
  try {
    return normalizeSnapshot(JSON.parse(raw));
  } catch {
    return emptySnapshot();
  }
}

async function writeState(env, kvKey, snapshot) {
  await env.TASKLINE_KV.put(kvKey, JSON.stringify(snapshot));
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (request.method === "GET" && (path === "/" || path === "/health")) {
      return jsonResponse({
        ok: true,
        service: "taskline-cloud-sync",
        endpoints: ["/api/pair/create", "/api/pair/claim", "/api/state", "/api/sync", "/api/tasks", "/api/block-group"],
      });
    }

    if (!env.TASKLINE_KV) {
      return jsonResponse({ error: "TASKLINE_KV binding not configured" }, 500);
    }

    // One-time 6-digit pairing claim (no Bearer header required)
    if (request.method === "POST" && path === "/api/pair/claim") {
      const body = await request.json().catch(() => ({}));
      const code = String(body.code || "").replace(/\D/g, "");
      if (!/^\d{6}$/.test(code)) {
        return jsonResponse({ error: "请输入 6 位数字配对码" }, 400);
      }
      const pairKey = `taskline:pair:${code}`;
      const raw = await env.TASKLINE_KV.get(pairKey);
      if (!raw) {
        return jsonResponse({ error: "配对码无效或已过期，请在电脑端点击刷新配对码" }, 404);
      }
      await env.TASKLINE_KV.delete(pairKey);
      try {
        const parsed = JSON.parse(raw);
        if (!parsed.token) {
          return jsonResponse({ error: "配对数据异常" }, 500);
        }
        return jsonResponse({ ok: true, token: parsed.token });
      } catch {
        return jsonResponse({ error: "配对数据解析失败" }, 500);
      }
    }

    const kvKey = await resolveStorageKey(request, env);
    if (!kvKey) {
      return jsonResponse({ error: "unauthorized: Bearer token (>=6 chars) required" }, 401);
    }

    // Create a 10-minute one-time 6-digit pairing code for this PC's permanent token
    if (request.method === "POST" && path === "/api/pair/create") {
      const auth = request.headers.get("Authorization") || "";
      const token = auth.startsWith("Bearer ") ? auth.slice(7).trim() : "";
      if (!token || token.length < 6) {
        return jsonResponse({ error: "missing valid Bearer token" }, 401);
      }
      let code = generateSixDigitCode();
      for (let i = 0; i < 4; i++) {
        const exists = await env.TASKLINE_KV.get(`taskline:pair:${code}`);
        if (!exists) break;
        code = generateSixDigitCode();
      }
      await env.TASKLINE_KV.put(
        `taskline:pair:${code}`,
        JSON.stringify({ token, createdAt: new Date().toISOString() }),
        { expirationTtl: 600 }
      );
      return jsonResponse({ ok: true, code, expiresIn: 600 });
    }

    if (request.method === "GET" && path === "/api/state") {
      const state = await readState(env, kvKey);
      return jsonResponse(state);
    }

    if ((request.method === "POST" || request.method === "PUT") && path === "/api/sync") {
      const incoming = await request.json().catch(() => null);
      if (!incoming || typeof incoming !== "object") {
        return jsonResponse({ error: "invalid JSON body" }, 400);
      }
      const existing = await readState(env, kvKey);
      const merged = mergeSnapshots(existing, incoming);
      await writeState(env, kvKey, merged);
      return jsonResponse(merged);
    }

    if (request.method === "POST" && path === "/api/tasks") {
      const task = await request.json().catch(() => null);
      if (!task || !task.title) {
        return jsonResponse({ error: "missing task title" }, 400);
      }
      const nowIso = new Date().toISOString();
      const normalizedTask = {
        id: String(task.id || `manual_${Date.now()}`),
        title: String(task.title).trim(),
        summary: String(task.summary || "").trim(),
        source: String(task.source || "manual"),
        chatName: String(task.chatName || "iPhone 手动添加"),
        chatId: String(task.chatId || "manual_ios"),
        sender: String(task.sender || "我"),
        dueDate: task.dueDate || null,
        dueLabel: String(task.dueLabel || "待确认时间"),
        messageTime: String(task.messageTime || nowIso),
        category: String(task.category || "other"),
        priority: String(task.priority || "normal"),
        isCompleted: Boolean(task.isCompleted),
        completedAt: task.completedAt || null,
        notes: String(task.notes || ""),
        evidences: Array.isArray(task.evidences) ? task.evidences : [],
        extractedByAi: Boolean(task.extractedByAi),
        fingerprint: String(task.fingerprint || `manual:${Date.now()}`),
        updatedAt: nowIso,
      };
      const existing = await readState(env, kvKey);
      const merged = mergeSnapshots(existing, { tasks: [normalizedTask] });
      await writeState(env, kvKey, merged);
      return jsonResponse({ ok: true, task: normalizedTask });
    }

    if (request.method === "POST" && path.startsWith("/api/tasks/") && path.endsWith("/toggle")) {
      const taskId = decodeURIComponent(path.slice("/api/tasks/".length, -"/toggle".length));
      const state = await readState(env, kvKey);
      const nowIso = new Date().toISOString();
      let found = false;
      for (const t of state.tasks) {
        if (String(t.id) === taskId) {
          t.isCompleted = !Boolean(t.isCompleted);
          t.completedAt = t.isCompleted ? nowIso : null;
          t.updatedAt = nowIso;
          found = true;
          break;
        }
      }
      if (!found) return jsonResponse({ error: "task_not_found" }, 404);
      state.lastSyncAt = nowIso;
      await writeState(env, kvKey, state);
      return jsonResponse({ ok: true, id: taskId });
    }

    if (request.method === "DELETE" && path.startsWith("/api/tasks/")) {
      const taskId = decodeURIComponent(path.slice("/api/tasks/".length));
      const state = await readState(env, kvKey);
      const dismissed = new Set(state.dismissedFingerprints);
      state.tasks = state.tasks.filter((t) => {
        if (String(t.id) === taskId) {
          if (t.fingerprint) dismissed.add(t.fingerprint);
          return false;
        }
        return true;
      });
      state.dismissedFingerprints = Array.from(dismissed).slice(-2000);
      state.lastSyncAt = new Date().toISOString();
      await writeState(env, kvKey, state);
      return jsonResponse({ ok: true, deleted: taskId });
    }

    if (request.method === "POST" && path === "/api/block-group") {
      const body = await request.json().catch(() => ({}));
      const kw = String(body.keyword || "").trim();
      if (!kw) return jsonResponse({ error: "missing keyword" }, 400);
      const state = await readState(env, kvKey);
      if (!state.blockedGroupKeywords.includes(kw)) {
        state.blockedGroupKeywords.push(kw);
      }
      state.tasks = state.tasks.filter((t) => !String(t.chatName || "").includes(kw));
      state.lastSyncAt = new Date().toISOString();
      await writeState(env, kvKey, state);
      return jsonResponse({ ok: true, blockedGroupKeywords: state.blockedGroupKeywords });
    }

    return jsonResponse({ error: "not_found" }, 404);
  },
};
