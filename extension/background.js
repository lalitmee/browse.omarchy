const HOST_NAME = "com.lalitmee.browse";

let port = null;
let reconnectTimer = null;
let syncTimer = null;

function detectBrowserInfo() {
  const ua = (self.navigator && self.navigator.userAgent) ? self.navigator.userAgent : "";
  if (ua.includes("Vivaldi")) {
    return { id: "vivaldi", name: "Vivaldi" };
  }
  if (ua.includes("Brave")) {
    return { id: "brave", name: "Brave" };
  }
  if (ua.includes("Chromium")) {
    return { id: "chromium", name: "Chromium" };
  }
  if (ua.includes("Chrome")) {
    return { id: "chrome", name: "Google Chrome" };
  }
  return { id: "browser", name: "Browser" };
}

async function collectTabsSnapshot() {
  const browser = detectBrowserInfo();
  const [windows, tabs] = await Promise.all([
    chrome.windows.getAll({ populate: false }),
    chrome.tabs.query({})
  ]);

  const focusedWindowIds = new Set();
  for (const win of windows) {
    if (win.focused) {
      focusedWindowIds.add(win.id);
    }
  }

  const normalized = tabs
    .filter((t) => typeof t.id === "number" && typeof t.windowId === "number")
    .map((t) => ({
      tabId: t.id,
      windowId: t.windowId,
      index: typeof t.index === "number" ? t.index : 0,
      title: String(t.title || t.url || "Untitled Tab"),
      url: String(t.url || t.pendingUrl || ""),
      active: Boolean(t.active),
      pinned: Boolean(t.pinned),
      incognito: Boolean(t.incognito),
      audible: Boolean(t.audible),
      windowFocused: focusedWindowIds.has(t.windowId),
      favIconUrl: (typeof t.favIconUrl === "string" && t.favIconUrl.length <= 32768 && /^(https?:\/\/|data:image\/(png|jpeg|jpg|webp|gif|x-icon|vnd\.microsoft\.icon);base64,)/i.test(t.favIconUrl)) ? t.favIconUrl : "",
      lastAccessed: typeof t.lastAccessed === "number" ? t.lastAccessed : 0
    }));

  return {
    type: "tabs_snapshot",
    browserId: browser.id,
    browserName: browser.name,
    tabs: normalized
  };
}

async function pushSnapshot() {
  if (!port) {
    return;
  }
  try {
    const payload = await collectTabsSnapshot();
    if (port) {
      port.postMessage(payload);
    }
  } catch (err) {
    console.warn("browse.omarchy failed to collect tabs:", err);
  }
}

function schedulePushSnapshot() {
  if (syncTimer) {
    clearTimeout(syncTimer);
  }
  syncTimer = setTimeout(() => {
    syncTimer = null;
    pushSnapshot();
  }, 60);
}

async function handleHostMessage(msg) {
  if (!msg || typeof msg !== "object") {
    return;
  }

  if (msg.cmd === "ping") {
    if (port) {
      port.postMessage({ type: "pong", reqId: msg.reqId || "" });
    }
    return;
  }

  if (msg.cmd === "refresh") {
    await pushSnapshot();
    return;
  }

  if (msg.cmd === "focus") {
    const windowId = Number(msg.windowId);
    const tabId = Number(msg.tabId);
    try {
      if (Number.isFinite(windowId)) {
        await chrome.windows.update(windowId, { focused: true });
      }
      if (Number.isFinite(tabId)) {
        await chrome.tabs.update(tabId, { active: true });
      }
      if (port) {
        port.postMessage({ type: "ack", reqId: msg.reqId || "", ok: true });
      }
    } catch (err) {
      if (port) {
        port.postMessage({
          type: "ack",
          reqId: msg.reqId || "",
          ok: false,
          error: String(err)
        });
      }
    }
    schedulePushSnapshot();
    return;
  }

  if (msg.cmd === "close") {
    const tabId = Number(msg.tabId);
    try {
      if (Number.isFinite(tabId)) {
        await chrome.tabs.remove(tabId);
      }
      if (port) {
        port.postMessage({ type: "ack", reqId: msg.reqId || "", ok: true });
      }
    } catch (err) {
      if (port) {
        port.postMessage({
          type: "ack",
          reqId: msg.reqId || "",
          ok: false,
          error: String(err)
        });
      }
    }
    schedulePushSnapshot();
  }
}

function scheduleReconnect() {
  if (reconnectTimer) {
    return;
  }
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    connectNativeHost();
  }, 2000);
}

function connectNativeHost() {
  if (port) {
    return;
  }
  try {
    port = chrome.runtime.connectNative(HOST_NAME);
  } catch (err) {
    console.warn("browse.omarchy native host connect failed:", err);
    port = null;
    scheduleReconnect();
    return;
  }

  port.onMessage.addListener((msg) => {
    handleHostMessage(msg);
  });

  port.onDisconnect.addListener(() => {
    port = null;
    scheduleReconnect();
  });

  pushSnapshot();
}

chrome.runtime.onStartup.addListener(() => {
  connectNativeHost();
});

chrome.runtime.onInstalled.addListener(() => {
  connectNativeHost();
});

chrome.tabs.onCreated.addListener(schedulePushSnapshot);
chrome.tabs.onUpdated.addListener(schedulePushSnapshot);
chrome.tabs.onRemoved.addListener(schedulePushSnapshot);
chrome.tabs.onMoved.addListener(schedulePushSnapshot);
chrome.tabs.onAttached.addListener(schedulePushSnapshot);
chrome.tabs.onDetached.addListener(schedulePushSnapshot);
chrome.tabs.onActivated.addListener(schedulePushSnapshot);
chrome.windows.onFocusChanged.addListener(schedulePushSnapshot);

connectNativeHost();
