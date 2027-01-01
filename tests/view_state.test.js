const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const ViewState = require("../core/ViewState.js");
const ROOT_DIR = path.resolve(__dirname, "..");

test("ViewState.onShow resets sessionBrowserOverride and routes onboarding iff needsOnboarding is true", () => {
  let state = ViewState.createState();
  state = ViewState.onShow(state, { needsOnboarding: false });
  assert.equal(state.shown, true);
  assert.equal(state.view, "search");
  assert.equal(state.sessionBrowserOverride, "default");

  // Simulate user switching browser via ^B, opening prompt/actionPanel, then closing
  state = Object.assign({}, state, {
    sessionBrowserOverride: "brave",
    actionPanelOpen: true,
    confirmDeleteOpen: true,
    view: "prompt",
    promptQuery: "omarchy",
  });
  state = ViewState.onHide(state);
  assert.equal(state.shown, false);

  // Next summon must reset sessionBrowserOverride to "default" and pop transient popups
  const nextSearch = ViewState.onShow(state, { needsOnboarding: false, query: "hypr" });
  assert.equal(nextSearch.shown, true);
  assert.equal(nextSearch.view, "search");
  assert.equal(nextSearch.sessionBrowserOverride, "default");
  assert.equal(nextSearch.actionPanelOpen, false);
  assert.equal(nextSearch.confirmDeleteOpen, false);
  assert.equal(nextSearch.promptQuery, "");
  assert.equal(nextSearch.query, "hypr");

  // First-run routes to onboarding iff needsOnboarding === true (even if initialView is "settings")
  const firstRun = ViewState.onShow(state, { needsOnboarding: true, initialView: "settings" });
  assert.equal(firstRun.shown, true);
  assert.equal(firstRun.view, "onboarding");
  assert.equal(firstRun.onboardingOrigin, "startup");
  assert.equal(firstRun.sessionBrowserOverride, "default");

  // Subsequent settings summon routes to settings when needsOnboarding is false
  const settingsOpen = ViewState.onShow(state, { needsOnboarding: false, initialView: "settings" });
  assert.equal(settingsOpen.shown, true);
  assert.equal(settingsOpen.view, "settings");
});

test("ViewState.unwindEscape unwinds actionPanel -> confirmDelete -> prompt -> editor -> settings -> hide", () => {
  // 1. Cascading overlays on prompt: actionPanel -> confirmDelete -> prompt -> search
  let state = ViewState.onShow(ViewState.createState(), { needsOnboarding: false });
  state = ViewState.enterPrompt(
    state,
    { title: "GitHub", url: "https://github.com/search?q={input}" },
    true,
  );
  state = Object.assign({}, state, {
    promptQuery: "wayland",
    confirmDeleteOpen: true,
    confirmTarget: { title: "X" },
    actionPanelOpen: true,
  });

  let step = ViewState.unwindEscape(state);
  assert.equal(step.effect, "closeActionPanel");
  assert.equal(step.state.actionPanelOpen, false);
  assert.equal(step.state.confirmDeleteOpen, true);
  assert.equal(step.state.view, "prompt");
  assert.equal(step.state.shown, true);

  step = ViewState.unwindEscape(step.state);
  assert.equal(step.effect, "closeConfirmDelete");
  assert.equal(step.state.confirmDeleteOpen, false);
  assert.equal(step.state.confirmTarget, null);
  assert.equal(step.state.view, "prompt");
  assert.equal(step.state.shown, true);

  step = ViewState.unwindEscape(step.state);
  assert.equal(step.effect, "popPrompt");
  assert.equal(step.state.view, "search");
  assert.equal(step.state.promptEntry, null);
  assert.equal(step.state.promptQuery, "");
  assert.equal(step.state.promptPrivate, false);
  assert.equal(step.state.shown, true);

  // 2. Editor -> search
  state = ViewState.openEditor(step.state, "edit", 2, {
    title: "Docs",
    url: "https://omarchy.org/",
  });
  assert.equal(state.view, "editor");
  step = ViewState.unwindEscape(state);
  assert.equal(step.effect, "popEditor");
  assert.equal(step.state.view, "search");
  assert.equal(step.state.editorIndex, -1);
  assert.equal(step.state.editorEntry, null);
  assert.equal(step.state.shown, true);

  // 3. Settings -> search
  state = ViewState.openSettings(step.state);
  assert.equal(state.view, "settings");
  step = ViewState.unwindEscape(state);
  assert.equal(step.effect, "popSettings");
  assert.equal(step.state.view, "search");
  assert.equal(step.state.shown, true);

  // 4. Search -> hide
  step = ViewState.unwindEscape(step.state);
  assert.equal(step.effect, "hide");
  assert.equal(step.state.shown, false);
  assert.equal(step.state.view, "search");
});

test("ViewState.unwindEscape handles onboarding startup skip vs settings rerun return", () => {
  const startupState = ViewState.onShow(ViewState.createState(), { needsOnboarding: true });
  const startupEsc = ViewState.unwindEscape(startupState);
  assert.equal(startupEsc.effect, "skipOnboarding");
  assert.equal(startupEsc.state.view, "search");
  assert.equal(startupEsc.state.shown, true);

  let settingsState = ViewState.onShow(ViewState.createState(), {
    needsOnboarding: false,
    initialView: "settings",
  });
  settingsState = ViewState.openOnboarding(settingsState, "settings");
  const rerunEsc = ViewState.unwindEscape(settingsState);
  assert.equal(rerunEsc.effect, "popOnboarding");
  assert.equal(rerunEsc.state.view, "settings");
  assert.equal(rerunEsc.state.shown, true);
});

test("ViewState.openRawInEditor triggers hide callback strictly before openInEditor", () => {
  const events = [];
  const callbacks = {
    hide: () => events.push("hide"),
    openInEditor: (target) => events.push("openInEditor:" + target),
  };

  const searchState = ViewState.onShow(ViewState.createState(), { needsOnboarding: false });
  let res = ViewState.openRawInEditor(searchState, null, callbacks);
  assert.equal(res.target, "bookmarks");
  assert.equal(res.state.shown, false);
  assert.deepEqual(events, ["hide", "openInEditor:bookmarks"]);

  events.length = 0;
  const editorState = ViewState.openEditor(searchState, "create", -1, null);
  res = ViewState.openRawInEditor(editorState, null, callbacks);
  assert.equal(res.target, "bookmarks");
  assert.equal(res.state.shown, false);
  assert.deepEqual(events, ["hide", "openInEditor:bookmarks"]);

  events.length = 0;
  const settingsState = ViewState.openSettings(searchState);
  res = ViewState.openRawInEditor(settingsState, null, callbacks);
  assert.equal(res.target, "config");
  assert.equal(res.state.shown, false);
  assert.deepEqual(events, ["hide", "openInEditor:config"]);
});

test("ViewState browser cycling and launch precedence match Spec 5.7.4", () => {
  const openers = [
    { id: "system", name: "System Default (Omarchy)" },
    { id: "brave", name: "Brave" },
    { id: "firefox", name: "Firefox" },
  ];
  const opts = ViewState.buildSessionBrowserOptions(openers);
  assert.deepEqual(
    opts.map((o) => o.id),
    ["default", "brave", "firefox", "system"],
  );

  assert.equal(ViewState.cycleOption("default", opts, 1), "brave");
  assert.equal(ViewState.cycleOption("brave", opts, 1), "firefox");
  assert.equal(ViewState.cycleOption("system", opts, 1), "default");
  assert.equal(ViewState.cycleOption("default", opts, -1), "system");

  // Precedence: sessionOverride > entry.browser > config.defaultBrowser
  assert.equal(ViewState.resolveLaunchBrowser("firefox", "brave", "system"), "firefox");
  assert.equal(ViewState.resolveLaunchBrowser("default", "brave", "system"), "brave");
  assert.equal(ViewState.resolveLaunchBrowser("default", "default", "vivaldi"), "vivaldi");
  assert.equal(ViewState.resolveLaunchBrowser("", "", ""), "system");
});

test("Launcher.qml and ui/LauncherWindow.qml wire required Omarchy 4.0 overlay and ViewState contracts", () => {
  const launcherQml = fs.readFileSync(path.join(ROOT_DIR, "Launcher.qml"), "utf8");
  assert.match(launcherQml, /\bproperty\s+bool\s+opened:\s*false\b/);
  for (const fn of ["open", "close", "toggle", "show", "hide"]) {
    assert.match(
      launcherQml,
      new RegExp(`\\bfunction\\s+${fn}\\s*\\(`),
      `Launcher.qml missing ${fn}()`,
    );
  }
  assert.match(launcherQml, /\bGlobalShortcut\s*\{[\s\S]*appid:\s*"browse"[\s\S]*name:\s*"toggle"/);
  assert.match(
    launcherQml,
    /\bGlobalShortcut\s*\{[\s\S]*appid:\s*"browse"[\s\S]*name:\s*"new-bookmark"/,
  );
  assert.match(launcherQml, /\bGlobalShortcut\s*\{[\s\S]*appid:\s*"browse"[\s\S]*name:\s*"tabs"/);
  assert.match(launcherQml, /\bIpcHandler\s*\{[\s\S]*target:\s*"browse"/);
  for (const ipcFn of [
    "toggle",
    "newBookmark",
    "tabs",
    "show",
    "hide",
    "search",
    "openSettings",
    "reload",
    "ping",
  ]) {
    assert.match(
      launcherQml,
      new RegExp(`\\bfunction\\s+${ipcFn}\\s*\\([^)]*\\)\\s*:\\s*string\\b`),
      `IpcHandler missing ${ipcFn}(): string`,
    );
  }

  const winQml = fs.readFileSync(path.join(ROOT_DIR, "ui", "LauncherWindow.qml"), "utf8");
  assert.match(winQml, /\bPanelWindow\s*\{/);
  assert.match(winQml, /\bWlrLayershell\.namespace:\s*"omarchy-menu"/);
  assert.match(winQml, /\bWlrLayershell\.layer:\s*WlrLayer\.Overlay/);
  assert.match(winQml, /\bWlrKeyboardFocus\.Exclusive\b/);
  assert.match(winQml, /\bWlrKeyboardFocus\.None\b/);
  assert.match(winQml, /\bExclusionMode\.Ignore\b/);
  assert.match(winQml, /\bRegion\s*\{/);
  assert.match(winQml, /window-glassy\.lua/);
  assert.match(winQml, /\b0\.65\b/);
  assert.match(winQml, /\bBorder\.surfaceSpec\s*\(\s*"menu"\s*,\s*"border"/);
  assert.match(winQml, /\bStyle\.duration\s*\(\s*150\s*\)/);
  assert.match(winQml, /\bStyle\.easeOut\b/);
  assert.match(winQml, /\bCommons\.Translations\b/);
  assert.match(winQml, /\["wl-copy"/);
  assert.match(winQml, /\bSchema\.isSafeHttpUrl\s*\(/);
  assert.match(winQml, /\bViewState\.onShow\s*\(/);
  assert.match(winQml, /\bViewState\.unwindEscape\s*\(/);
  assert.match(winQml, /\bViewState\.openRawInEditor\s*\(/);
});

test("ViewState supports tabs and editor initialView plus toggleTabs", () => {
  const state = ViewState.onShow(ViewState.createState(), {
    needsOnboarding: false,
    initialView: "tabs",
  });
  assert.equal(state.view, "tabs");
  assert.equal(state.shown, true);

  let toggled = ViewState.toggleTabs(state);
  assert.equal(toggled.view, "search");

  toggled = ViewState.toggleTabs(toggled);
  assert.equal(toggled.view, "tabs");

  const escFromTabs = ViewState.unwindEscape(toggled);
  assert.equal(escFromTabs.effect, "hide");
  assert.equal(escFromTabs.hidden, true);
  assert.equal(escFromTabs.state.shown, false);

  const editorInitial = ViewState.onShow(ViewState.createState(), {
    needsOnboarding: false,
    initialView: "editor",
  });
  assert.equal(editorInitial.view, "editor");
  assert.equal(editorInitial.editorMode, "create");
});
