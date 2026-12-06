import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

function createMemoryKV() {
  const store = new Map();
  return {
    async get(k) {
      return store.has(k) ? store.get(k) : null;
    },
    async put(k, v) {
      store.set(k, v);
    },
    async delete(k) {
      store.delete(k);
    },
  };
}

test("health check and CORS preflight", async () => {
  const env = { TASKLINE_KV: createMemoryKV() };
  const res = await worker.fetch(new Request("https://sync.example.com/health"), env);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.ok, true);

  const pre = await worker.fetch(new Request("https://sync.example.com/api/state", { method: "OPTIONS" }), env);
  assert.equal(pre.status, 204);
  assert.equal(pre.headers.get("Access-Control-Allow-Origin"), "*");
});

test("rejects missing or short token and isolates users by token hash", async () => {
  const env = { TASKLINE_KV: createMemoryKV() };
  const r401 = await worker.fetch(new Request("https://sync.example.com/api/state"), env);
  assert.equal(r401.status, 401);

  const authA = { Authorization: "Bearer token_user_alpha_123", "Content-Type": "application/json" };
  const authB = { Authorization: "Bearer token_user_beta_456", "Content-Type": "application/json" };

  // User A syncs a task
  const syncRes = await worker.fetch(
    new Request("https://sync.example.com/api/sync", {
      method: "POST",
      headers: authA,
      body: JSON.stringify({
        tasks: [
          {
            id: "t1",
            title: "交操作系统报告",
            source: "wechat",
            chatName: "操作系统课程群",
            dueDate: "2026-12-10T18:00:00",
            isCompleted: false,
            fingerprint: "fp1",
            updatedAt: "2026-12-06T10:00:00",
          },
        ],
      }),
    }),
    env
  );
  assert.equal(syncRes.status, 200);

  // User B sees empty state (strictly isolated)
  const bState = await (await worker.fetch(new Request("https://sync.example.com/api/state", { headers: authB }), env)).json();
  assert.equal(bState.tasks.length, 0);

  // User A toggles t1 on iPhone
  const tog = await worker.fetch(
    new Request("https://sync.example.com/api/tasks/t1/toggle", { method: "POST", headers: authA }),
    env
  );
  assert.equal(tog.status, 200);

  // Older PC push must NOT overwrite newer iPhone completion
  const olderPush = await worker.fetch(
    new Request("https://sync.example.com/api/sync", {
      method: "POST",
      headers: authA,
      body: JSON.stringify({
        tasks: [
          {
            id: "t1",
            title: "交操作系统报告",
            source: "wechat",
            chatName: "操作系统课程群",
            dueDate: "2026-12-10T18:00:00",
            isCompleted: false,
            fingerprint: "fp1",
            updatedAt: "2026-12-06T10:00:00",
          },
        ],
      }),
    }),
    env
  );
  const merged = await olderPush.json();
  assert.equal(merged.tasks[0].isCompleted, true);

  // User A creates a manual task and then deletes t1
  const addRes = await worker.fetch(
    new Request("https://sync.example.com/api/tasks", {
      method: "POST",
      headers: authA,
      body: JSON.stringify({ title: "买胶带" }),
    }),
    env
  );
  assert.equal(addRes.status, 200);

  const delRes = await worker.fetch(
    new Request("https://sync.example.com/api/tasks/t1", { method: "DELETE", headers: authA }),
    env
  );
  assert.equal(delRes.status, 200);

  const finalState = await (await worker.fetch(new Request("https://sync.example.com/api/state", { headers: authA }), env)).json();
  assert.equal(finalState.tasks.length, 1);
  assert.equal(finalState.tasks[0].title, "买胶带");
  assert.ok(finalState.dismissedFingerprints.includes("fp1"));
});

test("6-digit one-time pairing code create and claim", async () => {
  const env = { TASKLINE_KV: createMemoryKV() };
  const secretToken = "pc_secret_token_998877";

  const createRes = await worker.fetch(
    new Request("https://sync.example.com/api/pair/create", {
      method: "POST",
      headers: { Authorization: `Bearer ${secretToken}` },
    }),
    env
  );
  assert.equal(createRes.status, 200);
  const created = await createRes.json();
  assert.match(created.code, /^\d{6}$/);
  assert.equal(created.expiresIn, 600);

  // First claim succeeds and returns permanent token
  const claimRes = await worker.fetch(
    new Request("https://sync.example.com/api/pair/claim", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ code: `${created.code.slice(0, 3)} ${created.code.slice(3)}` }),
    }),
    env
  );
  assert.equal(claimRes.status, 200);
  const claimed = await claimRes.json();
  assert.equal(claimed.token, secretToken);

  // Second claim with same code is rejected (strictly one-time use)
  const reuseRes = await worker.fetch(
    new Request("https://sync.example.com/api/pair/claim", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ code: created.code }),
    }),
    env
  );
  assert.equal(reuseRes.status, 404);
});
