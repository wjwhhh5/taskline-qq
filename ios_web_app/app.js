(() => {
  "use strict";

  const STORAGE_STATE_KEY = "taskline_ios_state_v1";
  const STORAGE_CFG_KEY = "taskline_ios_cfg_v1";
  const STORAGE_STYLE_KEY = "taskline_ios_ui_style_v1";
  const DEFAULT_CLOUD_SYNC_URL = "https://taskline-cloud-sync.wjwhhh5.workers.dev";

  let appState = loadCachedState();
  let pendingPairCode = null;
  let pendingPairSyncUrl = "";
  let cfg = loadConfig();
  let uiStyle = loadUiStyle();
  let activeFilter = "active";
  let searchQuery = "";
  let sameOriginApiAvailable = false;

  const $ = (id) => document.getElementById(id);

  function loadCachedState() {
    try {
      const raw = localStorage.getItem(STORAGE_STATE_KEY);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (parsed && Array.isArray(parsed.tasks)) return parsed;
      }
    } catch (_) {}
    return {
      tasks: [],
      dismissedFingerprints: [],
      blockedGroupKeywords: [],
      lastSyncAt: null
    };
  }

  function saveCachedState() {
    try {
      localStorage.setItem(STORAGE_STATE_KEY, JSON.stringify(appState));
    } catch (_) {}
  }

  function loadConfig() {
    const def = {
      mode: "auto",
      syncUrl: "",
      syncToken: "",
      sbUrl: "",
      sbKey: "",
      sbUser: "default"
    };
    try {
      const saved = JSON.parse(localStorage.getItem(STORAGE_CFG_KEY) || "{}");
      Object.assign(def, saved);
    } catch (_) {}

    // Support one-time 6-digit pairing QR (#pair=123456) or direct pairing link (#sync=...&token=...)
    const hashStr = (window.location.hash || "").replace(/^#/, "");
    const params = new URLSearchParams(hashStr || window.location.search);
    let updated = false;
    let shouldCleanUrl = false;
    if (params.get("pair")) {
      pendingPairCode = params.get("pair").replace(/\D/g, "");
      pendingPairSyncUrl = (params.get("sync") || "").trim().replace(/\/+$/, "");
      shouldCleanUrl = true;
    } else if (params.get("sync")) {
      def.mode = "cloud_http";
      def.syncUrl = params.get("sync").trim().replace(/\/+$/, "");
      updated = true;
      shouldCleanUrl = true;
    }
    if (params.get("token")) {
      def.syncToken = params.get("token").trim();
      updated = true;
      shouldCleanUrl = true;
    }
    if (params.get("sb_url") && params.get("sb_key")) {
      def.mode = "supabase";
      def.sbUrl = params.get("sb_url").trim().replace(/\/+$/, "");
      def.sbKey = params.get("sb_key").trim();
      def.sbUser = (params.get("sb_user") || "default").trim();
      updated = true;
      shouldCleanUrl = true;
    }
    if (updated) {
      localStorage.setItem(STORAGE_CFG_KEY, JSON.stringify(def));
    }
    if (shouldCleanUrl && window.history && window.history.replaceState) {
      window.history.replaceState(null, "", window.location.pathname);
    }
    return def;
  }

  function loadUiStyle() {
    const saved = localStorage.getItem(STORAGE_STYLE_KEY);
    return saved === "liquid-glass" ? "liquid-glass" : "flat";
  }

  function applyUiStyle(nextStyle, notify = false) {
    uiStyle = nextStyle === "liquid-glass" ? "liquid-glass" : "flat";
    localStorage.setItem(STORAGE_STYLE_KEY, uiStyle);
    document.body.dataset.uiStyle = uiStyle;
    const toggleBtn = $("styleToggleBtn");
    if (toggleBtn) {
      toggleBtn.textContent = uiStyle === "liquid-glass" ? "🫧" : "◻️";
      toggleBtn.title = uiStyle === "liquid-glass" ? "当前：液态玻璃（点击切换扁平化）" : "当前：扁平化（点击切换液态玻璃）";
    }
    document.querySelectorAll(".style-opt").forEach((el) => {
      const selected = el.dataset.style === uiStyle;
      el.classList.toggle("active", selected);
      el.setAttribute("aria-pressed", String(selected));
    });
    if (notify) {
      showToast(uiStyle === "liquid-glass" ? "已切换为液态玻璃风格" : "已切换为扁平化风格");
    }
  }

  function saveConfig() {
    localStorage.setItem(STORAGE_CFG_KEY, JSON.stringify(cfg));
  }

  function effectiveMode() {
    if (cfg.mode === "local_only") return "local_only";
    if (cfg.mode === "supabase" && cfg.sbUrl && cfg.sbKey) return "supabase";
    if (cfg.mode === "cloud_http" && cfg.syncUrl) return "cloud_http";
    if (cfg.mode === "auto") {
      if (cfg.syncUrl) return "cloud_http";
      if (cfg.sbUrl && cfg.sbKey) return "supabase";
      if (sameOriginApiAvailable) return "same_origin";
    }
    return "local_only";
  }

  function showToast(msg) {
    const el = $("toast");
    el.textContent = msg;
    el.style.display = "block";
    clearTimeout(window._tlToast);
    window._tlToast = setTimeout(() => {
      el.style.display = "none";
    }, 2400);
  }

  function escapeHtml(s) {
    return String(s || "").replace(/[&<>"']/g, (c) => ({
      "&": "&amp;",
      "<": "&lt;",
      ">": "&gt;",
      '"': "&quot;",
      "'": "&#39;"
    }[c]));
  }

  function authHeaders(extra = {}) {
    const h = { "Content-Type": "application/json", ...extra };
    if (cfg.syncToken) h["Authorization"] = "Bearer " + cfg.syncToken;
    return h;
  }

  function apiBaseUrl() {
    const m = effectiveMode();
    if (m === "same_origin") return "";
    if (m === "cloud_http") return cfg.syncUrl.replace(/\/+$/, "");
    return "";
  }

  async function probeSameOrigin() {
    try {
      const res = await fetch("./health", { cache: "no-store" });
      if (res.ok) {
        const j = await res.json();
        sameOriginApiAvailable = Boolean(j && j.ok);
      }
    } catch (_) {
      sameOriginApiAvailable = false;
    }
  }

  async function claimPairingCode(rawCode, customSyncUrl = "") {
    const code = String(rawCode || "").replace(/\D/g, "");
    if (code.length !== 6) {
      showToast("请输入电脑上显示的 6 位数字配对码");
      return false;
    }
    const baseUrl = (customSyncUrl || cfg.syncUrl || DEFAULT_CLOUD_SYNC_URL).replace(/\/+$/, "");
    showToast("正在连接电脑...");
    try {
      const res = await fetch(`${baseUrl}/api/pair/claim`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code })
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok || !data.token) {
        throw new Error(data.error || `配对失败 (${res.status})`);
      }
      cfg = {
        ...cfg,
        mode: "cloud_http",
        syncUrl: baseUrl,
        syncToken: data.token
      };
      saveConfig();
      closeAllSheets();
      showToast("配对成功！正在同步待办...");
      await pullState(false);
      return true;
    } catch (err) {
      showToast(err.message || "配对失败，请检查网络或刷新配对码");
      return false;
    }
  }

  async function pullState(showFeedback = false) {
    const mode = effectiveMode();
    if (mode === "local_only") {
      render();
      if (showFeedback) showToast("当前为本机离线模式，点击右上角 ⚙️ 可连接云端或电脑端");
      return;
    }

    try {
      if (mode === "supabase") {
        const uid = encodeURIComponent(cfg.sbUser || "default");
        const headers = {
          apikey: cfg.sbKey,
          Authorization: "Bearer " + cfg.sbKey,
          Accept: "application/json"
        };
        const [tRes, mRes] = await Promise.all([
          fetch(`${cfg.sbUrl}/rest/v1/taskline_tasks?user_id=eq.${uid}&select=payload,updated_at`, { headers }),
          fetch(`${cfg.sbUrl}/rest/v1/taskline_meta?user_id=eq.${uid}&select=*`, { headers })
        ]);
        if (!tRes.ok) throw new Error("Supabase 读取失败 " + tRes.status);
        const rows = await tRes.json();
        const metaRows = mRes.ok ? await mRes.json() : [];
        const meta = metaRows[0] || {};
        appState = {
          tasks: rows.map((r) => r.payload).filter(Boolean),
          dismissedFingerprints: meta.dismissed_fingerprints || [],
          blockedGroupKeywords: meta.blocked_group_keywords || [],
          lastSyncAt: meta.last_sync_at || new Date().toISOString()
        };
      } else {
        const base = apiBaseUrl();
        const res = await fetch(`${base}/api/state`, {
          headers: authHeaders(),
          cache: "no-store"
        });
        if (res.status === 401) {
          showToast("同步口令不正确，请在右上角 ⚙️ 重新填写");
          openSettings();
          return;
        }
        if (!res.ok) throw new Error("HTTP " + res.status);
        const data = await res.json();
        if (data && Array.isArray(data.tasks)) {
          appState = data;
        }
      }
      saveCachedState();
      render();
      if (showFeedback) showToast("已同步最新待办");
    } catch (err) {
      render();
      if (showFeedback) showToast("同步失败：" + err.message);
    }
  }

  async function pushSupabaseFull() {
    const uid = cfg.sbUser || "default";
    const nowIso = new Date().toISOString();
    const headers = {
      apikey: cfg.sbKey,
      Authorization: "Bearer " + cfg.sbKey,
      "Content-Type": "application/json",
      Prefer: "resolution=merge-duplicates,return=minimal"
    };
    const rows = (appState.tasks || []).map((t) => ({
      user_id: uid,
      id: t.id,
      title: t.title || "",
      source: t.source || "manual",
      due_date: t.dueDate || null,
      is_completed: Boolean(t.isCompleted),
      fingerprint: t.fingerprint || "",
      payload: t,
      updated_at: t.updatedAt || nowIso
    }));
    if (rows.length) {
      await fetch(`${cfg.sbUrl}/rest/v1/taskline_tasks?on_conflict=user_id,id`, {
        method: "POST",
        headers,
        body: JSON.stringify(rows)
      });
    }
    await fetch(`${cfg.sbUrl}/rest/v1/taskline_meta?on_conflict=user_id`, {
      method: "POST",
      headers,
      body: JSON.stringify({
        user_id: uid,
        dismissed_fingerprints: appState.dismissedFingerprints || [],
        blocked_group_keywords: appState.blockedGroupKeywords || [],
        last_sync_at: nowIso
      })
    });
  }

  async function toggleTask(taskId) {
    const nowIso = new Date().toISOString();
    const target = (appState.tasks || []).find((t) => t.id === taskId);
    if (!target) return;
    target.isCompleted = !target.isCompleted;
    target.completedAt = target.isCompleted ? nowIso : null;
    target.updatedAt = nowIso;
    saveCachedState();
    render();

    const mode = effectiveMode();
    try {
      if (mode === "same_origin" || mode === "cloud_http") {
        const res = await fetch(`${apiBaseUrl()}/api/tasks/${encodeURIComponent(taskId)}/toggle`, {
          method: "POST",
          headers: authHeaders(),
          body: "{}"
        });
        if (!res.ok) throw new Error("HTTP " + res.status);
      } else if (mode === "supabase") {
        await pushSupabaseFull();
      }
    } catch (e) {
      showToast("云端更新失败，已保存在本地：" + e.message);
    }
  }

  async function deleteTask(taskId) {
    const target = (appState.tasks || []).find((t) => t.id === taskId);
    appState.tasks = (appState.tasks || []).filter((t) => t.id !== taskId);
    if (target && target.fingerprint) {
      const set = new Set(appState.dismissedFingerprints || []);
      set.add(target.fingerprint);
      appState.dismissedFingerprints = Array.from(set);
    }
    saveCachedState();
    closeAllSheets();
    render();
    showToast("已删除，电脑端不会重复抓取此条");

    const mode = effectiveMode();
    try {
      if (mode === "same_origin" || mode === "cloud_http") {
        await fetch(`${apiBaseUrl()}/api/tasks/${encodeURIComponent(taskId)}`, {
          method: "DELETE",
          headers: authHeaders()
        });
      } else if (mode === "supabase") {
        const uid = encodeURIComponent(cfg.sbUser || "default");
        await fetch(
          `${cfg.sbUrl}/rest/v1/taskline_tasks?user_id=eq.${uid}&id=eq.${encodeURIComponent(taskId)}`,
          {
            method: "DELETE",
            headers: { apikey: cfg.sbKey, Authorization: "Bearer " + cfg.sbKey }
          }
        );
        await pushSupabaseFull();
      }
    } catch (_) {}
  }

  async function blockGroup(chatName) {
    if (!chatName) return;
    const list = new Set(appState.blockedGroupKeywords || []);
    list.add(chatName);
    appState.blockedGroupKeywords = Array.from(list);
    appState.tasks = (appState.tasks || []).filter((t) => !(t.chatName || "").includes(chatName));
    saveCachedState();
    closeAllSheets();
    render();
    showToast("已屏蔽群聊：" + chatName);

    const mode = effectiveMode();
    try {
      if (mode === "same_origin" || mode === "cloud_http") {
        await fetch(`${apiBaseUrl()}/api/block-group`, {
          method: "POST",
          headers: authHeaders(),
          body: JSON.stringify({ keyword: chatName })
        });
      } else if (mode === "supabase") {
        await pushSupabaseFull();
      }
    } catch (_) {}
  }

  async function addManualTask(title, dueInput, priority, summary) {
    const nowIso = new Date().toISOString();
    let dueDate = null;
    let dueLabel = "待确认时间";
    if (dueInput) {
      const dt = new Date(dueInput);
      if (!isNaN(dt.getTime())) {
        dueDate = dueInput.length === 16 ? dueInput + ":00" : dueInput;
        dueLabel = `${dt.getMonth() + 1}月${dt.getDate()}日 ${String(dt.getHours()).padStart(2, "0")}:${String(dt.getMinutes()).padStart(2, "0")}`;
      }
    }
    const task = {
      id: "manual_" + Date.now(),
      title: title.trim(),
      summary: (summary || "").trim(),
      source: "manual",
      chatName: "iPhone 手动添加",
      chatId: "manual_ios",
      sender: "我",
      dueDate,
      dueLabel,
      messageTime: nowIso,
      category: "other",
      priority: priority || "normal",
      isCompleted: false,
      completedAt: null,
      notes: "",
      evidences: [],
      extractedByAi: false,
      fingerprint: "manual:" + Date.now(),
      updatedAt: nowIso
    };
    appState.tasks = [task, ...(appState.tasks || [])];
    saveCachedState();
    closeAllSheets();
    render();
    showToast("已添加待办");

    const mode = effectiveMode();
    try {
      if (mode === "same_origin" || mode === "cloud_http") {
        await fetch(`${apiBaseUrl()}/api/tasks`, {
          method: "POST",
          headers: authHeaders(),
          body: JSON.stringify(task)
        });
      } else if (mode === "supabase") {
        await pushSupabaseFull();
      }
    } catch (_) {}
  }

  async function triggerSync() {
    const btn = $("syncBtn");
    btn.disabled = true;
    btn.textContent = "同步中";
    try {
      const mode = effectiveMode();
      if (mode === "same_origin") {
        await fetch("./api/sync", { method: "POST", headers: authHeaders(), body: "{}" });
      }
      await pullState(true);
    } finally {
      btn.disabled = false;
      btn.textContent = "同步";
    }
  }

  function classifyGroup(task) {
    if (task.isCompleted) return "done";
    if (!task.dueDate) return "undated";
    const due = new Date(task.dueDate);
    if (isNaN(due.getTime())) return "undated";
    const now = new Date();
    const startToday = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const startTomorrow = new Date(startToday.getTime() + 86400000);
    const startNextWeek = new Date(startToday.getTime() + 7 * 86400000);
    if (due < now) return "overdue";
    if (due < startTomorrow) return "today";
    if (due < startNextWeek) return "week";
    return "later";
  }

  function render() {
    const all = appState.tasks || [];
    const active = all.filter((t) => !t.isCompleted);
    const done = all.filter((t) => t.isCompleted);

    $("cntActive").textContent = String(active.length);
    $("cntUrgent").textContent = String(active.filter((t) => t.priority === "urgent").length);
    $("cntQq").textContent = String(active.filter((t) => t.source === "qq").length);
    $("cntWechat").textContent = String(active.filter((t) => t.source === "wechat").length);
    $("cntDone").textContent = String(done.length);

    const modeMap = {
      same_origin: "直连电脑端",
      cloud_http: "云端同步",
      supabase: "Supabase 云端",
      local_only: "离线模式"
    };
    const mLabel = modeMap[effectiveMode()] || "本地";
    const syncTime = appState.lastSyncAt ? appState.lastSyncAt.slice(5, 16).replace("T", " ") : "未同步";
    $("statusLine").textContent = `${mLabel} · 待办 ${active.length} 项 · ${syncTime}`;

    const q = searchQuery.trim().toLowerCase();
    const filtered = all.filter((t) => {
      if (activeFilter === "active" && t.isCompleted) return false;
      if (activeFilter === "done" && !t.isCompleted) return false;
      if (activeFilter === "urgent" && (t.isCompleted || t.priority !== "urgent")) return false;
      if (activeFilter === "qq" && (t.isCompleted || t.source !== "qq")) return false;
      if (activeFilter === "wechat" && (t.isCompleted || t.source !== "wechat")) return false;
      if (q) {
        const hay = `${t.title || ""} ${t.summary || ""} ${t.chatName || ""} ${t.sender || ""}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    const root = $("timelineRoot");
    if (!filtered.length) {
      const needConfig = effectiveMode() === "local_only" && !all.length;
      if (needConfig) {
        root.innerHTML = `
          <div class="pair-card">
            <div style="font-size:34px">🔗</div>
            <h3>输入 6 位配对码连接电脑</h3>
            <p>在 Windows 或 Mac 上打开「拾务采集器」，直接输入电脑页面上的 6 位数字（或用 iPhone 相机扫电脑上的二维码），1 秒自动绑定 QQ 与微信待办。</p>
            <input type="text" id="heroPairInput" class="pair-input" inputmode="numeric" maxlength="6" placeholder="000000" />
            <div>
              <button class="pair-submit" id="heroPairBtn" onclick="window._tlSubmitHeroPair()">立即连接电脑</button>
            </div>
            <button class="pair-sub-link" onclick="window._tlOpenSettings()">高级设置（自建云端 / Supabase / 局域网）</button>
          </div>`;
        return;
      }
      root.innerHTML = `
        <div class="empty-state">
          <div style="font-size:32px">✨</div>
          <h3>当前分类暂无待办</h3>
          <p>一切井井有条，也可以点右下角 ＋ 手动记一条。</p>
        </div>`;
      return;
    }

    const sections = [
      { key: "overdue", label: "已临期 / 逾期", cls: "overdue" },
      { key: "today", label: "今天截止", cls: "" },
      { key: "week", label: "未来 7 天", cls: "" },
      { key: "later", label: "更晚日程", cls: "" },
      { key: "undated", label: "待确认时间", cls: "" },
      { key: "done", label: "已完成", cls: "" }
    ];

    const grouped = {};
    for (const s of sections) grouped[s.key] = [];
    for (const t of filtered) {
      const k = activeFilter === "done" ? "done" : classifyGroup(t);
      (grouped[k] || grouped.undated).push(t);
    }

    let html = "";
    for (const s of sections) {
      const items = grouped[s.key];
      if (!items.length) continue;
      items.sort((a, b) => String(a.dueDate || "9999").localeCompare(String(b.dueDate || "9999")));
      html += `<div class="section-header ${s.cls}"><span>${s.label}</span><span>${items.length}</span></div>`;
      html += items.map(renderCard).join("");
    }
    root.innerHTML = html;
  }

  function renderCard(t) {
    const encId = encodeURIComponent(t.id);
    const srcLabel = t.source === "qq" ? "QQ" : (t.source === "wechat" ? "微信" : "手动");
    const srcCls = t.source === "qq" ? "qq" : (t.source === "wechat" ? "wechat" : "");
    const urgentCls = t.priority === "urgent" ? "urgent" : "";
    return `
      <article class="task-card ${t.isCompleted ? "done" : ""} ${urgentCls}">
        <div class="check-circle" onclick="window._tlToggle('${encId}')">${t.isCompleted ? "✓" : ""}</div>
        <div class="task-body" onclick="window._tlDetail('${encId}')">
          <div class="task-title">${escapeHtml(t.title)}</div>
          ${t.summary ? `<div class="task-summary">${escapeHtml(t.summary)}</div>` : ""}
          <div class="meta-row">
            <span class="tag ${srcCls}">${srcLabel}</span>
            <span class="tag ${urgentCls}">${escapeHtml(t.dueLabel || "待确认时间")}</span>
            ${t.chatName ? `<span class="tag">${escapeHtml(t.chatName)}</span>` : ""}
            ${t.extractedByAi ? '<span class="tag ai">AI</span>' : ""}
          </div>
        </div>
      </article>`;
  }

  function openDetail(encId) {
    const id = decodeURIComponent(encId);
    const t = (appState.tasks || []).find((x) => x.id === id);
    if (!t) return;
    const ev = (t.evidences && t.evidences[0]) ? t.evidences[0] : null;
    const quoteText = ev
      ? `${ev.sender || "成员"} · ${(ev.timestamp || "").slice(0, 16).replace("T", " ")}\n${ev.content || ""}`
      : "暂无原始聊天引文（手动创建或未附带原文）";

    $("detailSheet").innerHTML = `
      <div class="sheet-handle"></div>
      <h2 class="sheet-title">${escapeHtml(t.title)}</h2>
      <div class="meta-row" style="margin-bottom:12px">
        <span class="tag ${t.source === "qq" ? "qq" : (t.source === "wechat" ? "wechat" : "")}">${t.source === "qq" ? "QQ" : (t.source === "wechat" ? "微信" : "手动")}</span>
        <span class="tag ${t.priority === "urgent" ? "urgent" : ""}">截止：${escapeHtml(t.dueLabel || "待确认")}</span>
        ${t.chatName ? `<span class="tag">${escapeHtml(t.chatName)}</span>` : ""}
      </div>
      ${t.summary ? `<p style="font-size:14px;line-height:1.55;margin:8px 0 12px">${escapeHtml(t.summary)}</p>` : ""}
      <div style="font-size:12px;font-weight:600;color:var(--muted)">原始消息依据</div>
      <div class="evidence-box">${escapeHtml(quoteText)}</div>
      <div class="sheet-actions">
        ${t.chatName && t.source !== "manual" ? `<button class="btn-secondary" onclick="window._tlBlock('${encodeURIComponent(t.chatName)}')">屏蔽此群</button>` : ""}
        <button class="btn-danger" onclick="window._tlDelete('${encodeURIComponent(t.id)}')">删除</button>
        <button class="btn-primary" onclick="window._tlCloseSheets()">关闭</button>
      </div>`;
    $("detailBackdrop").classList.add("open");
  }

  function updateSettingsFieldVisibility() {
    const val = $("cfgMode").value;
    $("httpFields").classList.toggle("hidden", val !== "cloud_http" && val !== "auto");
    $("supabaseFields").classList.toggle("hidden", val !== "supabase");
  }

  function openSettings() {
    $("cfgMode").value = cfg.mode || "auto";
    $("cfgSyncUrl").value = cfg.syncUrl || "";
    $("cfgSyncToken").value = cfg.syncToken || "";
    $("cfgSbUrl").value = cfg.sbUrl || "";
    $("cfgSbKey").value = cfg.sbKey || "";
    $("cfgSbUser").value = cfg.sbUser || "default";
    const desc = {
      same_origin: "当前已自动连接同源电脑端服务",
      cloud_http: "当前已连接云端/自定义同步服务：" + (cfg.syncUrl || ""),
      supabase: "当前已连接 Supabase 云库",
      local_only: "当前为离线模式（配置云端或电脑端地址后即可自动同步）"
    }[effectiveMode()];
    $("modeBadge").textContent = desc;
    updateSettingsFieldVisibility();
    $("settingsBackdrop").classList.add("open");
  }

  function closeAllSheets() {
    $("detailBackdrop").classList.remove("open");
    $("addBackdrop").classList.remove("open");
    $("settingsBackdrop").classList.remove("open");
  }

  function bindEvents() {
    $("syncBtn").addEventListener("click", triggerSync);
    $("settingsBtn").addEventListener("click", openSettings);
    if ($("styleToggleBtn")) {
      $("styleToggleBtn").addEventListener("click", () => {
        applyUiStyle(uiStyle === "liquid-glass" ? "flat" : "liquid-glass", true);
      });
    }
    if ($("stylePicker")) {
      $("stylePicker").addEventListener("click", (e) => {
        const btn = e.target.closest(".style-opt");
        if (!btn) return;
        applyUiStyle(btn.dataset.style, true);
      });
    }
    $("addTaskFab").addEventListener("click", () => {
      $("addTaskForm").reset();
      $("addBackdrop").classList.add("open");
    });
    $("cancelAddBtn").addEventListener("click", closeAllSheets);
    $("closeSettingsBtn").addEventListener("click", closeAllSheets);
    $("cfgMode").addEventListener("change", updateSettingsFieldVisibility);

    for (const id of ["detailBackdrop", "addBackdrop", "settingsBackdrop"]) {
      $(id).addEventListener("click", (e) => {
        if (e.target === $(id)) closeAllSheets();
      });
    }

    $("searchInput").addEventListener("input", (e) => {
      searchQuery = e.target.value || "";
      render();
    });

    $("filterBar").addEventListener("click", (e) => {
      const btn = e.target.closest(".pill");
      if (!btn) return;
      activeFilter = btn.dataset.filter;
      document.querySelectorAll(".pill").forEach((p) => p.classList.toggle("active", p === btn));
      render();
    });

    $("addTaskForm").addEventListener("submit", async (e) => {
      e.preventDefault();
      await addManualTask(
        $("newTitle").value,
        $("newDueDate").value,
        $("newPriority").value,
        $("newSummary").value
      );
    });

    $("settingsForm").addEventListener("submit", async (e) => {
      e.preventDefault();
      cfg = {
        mode: $("cfgMode").value,
        syncUrl: $("cfgSyncUrl").value.trim().replace(/\/+$/, ""),
        syncToken: $("cfgSyncToken").value.trim(),
        sbUrl: $("cfgSbUrl").value.trim().replace(/\/+$/, ""),
        sbKey: $("cfgSbKey").value.trim(),
        sbUser: ($("cfgSbUser").value || "default").trim()
      };
      saveConfig();
      closeAllSheets();
      await pullState(true);
    });

    $("quickPairBtn").addEventListener("click", async () => {
      const code = $("quickPairCode").value;
      const ok = await claimPairingCode(code, $("cfgSyncUrl").value.trim());
      if (ok) $("quickPairCode").value = "";
    });

    $("copyPairBtn").addEventListener("click", async () => {
      const base = window.location.origin + window.location.pathname;
      const hash = new URLSearchParams();
      if (cfg.syncUrl) hash.set("sync", cfg.syncUrl);
      if (cfg.syncToken) hash.set("token", cfg.syncToken);
      const link = hash.toString() ? `${base}#${hash.toString()}` : base;
      try {
        await navigator.clipboard.writeText(link);
        showToast("已复制配对链接，发到 iPhone Safari 打开即可自动配好");
      } catch (_) {
        prompt("请复制以下配对链接：", link);
      }
    });
  }

  // Expose handlers for inline card callbacks
  window._tlToggle = (encId) => toggleTask(decodeURIComponent(encId));
  window._tlDetail = openDetail;
  window._tlDelete = (encId) => deleteTask(decodeURIComponent(encId));
  window._tlBlock = (encName) => blockGroup(decodeURIComponent(encName));
  window._tlCloseSheets = closeAllSheets;
  window._tlOpenSettings = openSettings;
  window._tlSubmitHeroPair = async () => {
    const inp = $("heroPairInput");
    const btn = $("heroPairBtn");
    if (!inp) return;
    if (btn) { btn.disabled = true; btn.textContent = "配对中..."; }
    try {
      await claimPairingCode(inp.value);
    } finally {
      if (btn && document.body.contains(btn)) {
        btn.disabled = false;
        btn.textContent = "立即连接电脑";
      }
    }
  };

  async function init() {
    applyUiStyle(uiStyle, false);
    bindEvents();
    if ("serviceWorker" in navigator && (location.protocol === "https:" || location.hostname === "localhost")) {
      navigator.serviceWorker.register("./sw.js").catch(() => {});
    }
    await probeSameOrigin();
    if (pendingPairCode) {
      const code = pendingPairCode;
      const customUrl = pendingPairSyncUrl;
      pendingPairCode = null;
      pendingPairSyncUrl = "";
      await claimPairingCode(code, customUrl);
      return;
    }
    render();
    await pullState(false);
    setInterval(() => pullState(false), 30000);
  }

  init();
})();
