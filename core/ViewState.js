function createState() {
  return {
    shown: false,
    view: "search",
    onboardingOrigin: "startup",
    actionPanelOpen: false,
    confirmDeleteOpen: false,
    confirmTarget: null,
    promptEntry: null,
    promptPrivate: false,
    promptQuery: "",
    sessionBrowserOverride: "default",
    sourceFilter: "all",
    query: "",
    editorMode: "create",
    editorIndex: -1,
    editorEntry: null,
  };
}

function cloneState(state) {
  var base = state && typeof state === "object" ? state : createState();
  return {
    shown: Boolean(base.shown),
    view: typeof base.view === "string" && base.view !== "" ? base.view : "search",
    onboardingOrigin: base.onboardingOrigin === "settings" ? "settings" : "startup",
    actionPanelOpen: Boolean(base.actionPanelOpen),
    confirmDeleteOpen: Boolean(base.confirmDeleteOpen),
    confirmTarget: base.confirmTarget || null,
    promptEntry: base.promptEntry || null,
    promptPrivate: Boolean(base.promptPrivate),
    promptQuery: typeof base.promptQuery === "string" ? base.promptQuery : "",
    sessionBrowserOverride:
      typeof base.sessionBrowserOverride === "string" && base.sessionBrowserOverride !== ""
        ? base.sessionBrowserOverride
        : "default",
    sourceFilter:
      typeof base.sourceFilter === "string" && base.sourceFilter !== "" ? base.sourceFilter : "all",
    query: typeof base.query === "string" ? base.query : "",
    editorMode:
      base.editorMode === "edit" || base.editorMode === "pin" ? base.editorMode : "create",
    editorIndex:
      typeof base.editorIndex === "number" && isFinite(base.editorIndex)
        ? Math.floor(base.editorIndex)
        : -1,
    editorEntry: base.editorEntry || null,
  };
}

/**
 * Prepare view state when the overlay is summoned.
 * Always resets sessionBrowserOverride to "default" and routes to "onboarding" iff needsOnboarding === true.
 */
function onShow(state, options) {
  var opts = options && typeof options === "object" ? options : {};
  var next = cloneState(state);

  next.shown = true;
  next.sessionBrowserOverride = "default";
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  next.promptEntry = null;
  next.promptPrivate = false;
  next.promptQuery = "";
  next.editorMode = "create";
  next.editorIndex = -1;
  next.editorEntry = null;
  next.query = typeof opts.query === "string" ? opts.query : "";
  if (typeof opts.sourceFilter === "string" && opts.sourceFilter.trim() !== "") {
    next.sourceFilter = opts.sourceFilter.trim();
  }

  if (opts.needsOnboarding === true) {
    next.view = "onboarding";
    next.onboardingOrigin = "startup";
  } else if (opts.initialView === "settings") {
    next.view = "settings";
    next.onboardingOrigin = "startup";
  } else if (opts.initialView === "onboarding") {
    next.view = "onboarding";
    next.onboardingOrigin = "startup";
  } else if (opts.initialView === "tabs") {
    next.view = "tabs";
    next.onboardingOrigin = "startup";
  } else if (opts.initialView === "editor") {
    next.view = "editor";
    next.onboardingOrigin = "startup";
  } else {
    next.view = "search";
    next.onboardingOrigin = "startup";
  }

  return next;
}

/**
 * Clear transient modal/prompt state when hiding the overlay.
 */
function onHide(state) {
  var next = cloneState(state);
  next.shown = false;
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  next.promptEntry = null;
  next.promptPrivate = false;
  next.promptQuery = "";
  next.editorIndex = -1;
  next.editorEntry = null;
  return next;
}

function openActionPanel(state) {
  var next = cloneState(state);
  next.actionPanelOpen = true;
  return next;
}

function closeActionPanel(state) {
  var next = cloneState(state);
  next.actionPanelOpen = false;
  return next;
}

function toggleActionPanel(state) {
  var next = cloneState(state);
  next.actionPanelOpen = !next.actionPanelOpen;
  return next;
}

function openConfirmDelete(state, entry) {
  var next = cloneState(state);
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = true;
  next.confirmTarget = entry || null;
  return next;
}

function closeConfirmDelete(state) {
  var next = cloneState(state);
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  return next;
}

function enterPrompt(state, entry, isPrivate) {
  var next = cloneState(state);
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  next.view = "prompt";
  next.promptEntry = entry || null;
  next.promptPrivate = Boolean(isPrivate);
  next.promptQuery = "";
  return next;
}

function openEditor(state, mode, index, entry) {
  var next = cloneState(state);
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  next.view = "editor";
  next.editorMode = mode === "edit" || mode === "pin" ? mode : "create";
  next.editorIndex = typeof index === "number" && isFinite(index) ? Math.floor(index) : -1;
  next.editorEntry = entry || null;
  return next;
}

function openSettings(state) {
  var next = cloneState(state);
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  next.view = "settings";
  return next;
}

function openTabs(state) {
  var next = cloneState(state);
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  next.promptEntry = null;
  next.promptPrivate = false;
  next.promptQuery = "";
  next.editorMode = "create";
  next.editorIndex = -1;
  next.editorEntry = null;
  next.view = "tabs";
  return next;
}

function toggleTabs(state) {
  var current = cloneState(state);
  if (current.view === "tabs") {
    current.actionPanelOpen = false;
    current.confirmDeleteOpen = false;
    current.confirmTarget = null;
    current.view = "search";
    return current;
  }
  return openTabs(current);
}

function openOnboarding(state, origin) {
  var next = cloneState(state);
  next.actionPanelOpen = false;
  next.confirmDeleteOpen = false;
  next.confirmTarget = null;
  next.view = "onboarding";
  next.onboardingOrigin = origin === "settings" ? "settings" : "startup";
  return next;
}

/**
 * Unwind one layer on Escape:
 * actionPanel -> confirmDelete -> prompt -> editor -> settings -> hide (plus onboarding skip/pop).
 */
function unwindEscape(state) {
  var next = cloneState(state);

  if (next.actionPanelOpen) {
    next.actionPanelOpen = false;
    return { effect: "closeActionPanel", hidden: false, state: next };
  }

  if (next.confirmDeleteOpen) {
    next.confirmDeleteOpen = false;
    next.confirmTarget = null;
    return { effect: "closeConfirmDelete", hidden: false, state: next };
  }

  if (next.view === "prompt") {
    next.view = "search";
    next.promptEntry = null;
    next.promptPrivate = false;
    next.promptQuery = "";
    return { effect: "popPrompt", hidden: false, state: next };
  }

  if (next.view === "editor") {
    next.view = "search";
    next.editorMode = "create";
    next.editorIndex = -1;
    next.editorEntry = null;
    return { effect: "popEditor", hidden: false, state: next };
  }

  if (next.view === "settings") {
    next.view = "search";
    return { effect: "popSettings", hidden: false, state: next };
  }

  if (next.view === "onboarding") {
    if (next.onboardingOrigin === "settings") {
      next.view = "settings";
      return { effect: "popOnboarding", hidden: false, state: next };
    }
    next.view = "search";
    return { effect: "skipOnboarding", hidden: false, state: next };
  }

  return { effect: "hide", hidden: true, state: onHide(next) };
}

/**
 * Hide overlay BEFORE invoking openInEditor so editor window receives compositor focus.
 */
function openRawInEditor(state, explicitTarget, callbacks) {
  var current = cloneState(state);
  var target =
    typeof explicitTarget === "string" && explicitTarget !== ""
      ? explicitTarget
      : current.view === "settings"
        ? "config"
        : "bookmarks";
  var nextState = onHide(current);
  if (callbacks && typeof callbacks.hide === "function") {
    callbacks.hide();
  }
  if (callbacks && typeof callbacks.openInEditor === "function") {
    callbacks.openInEditor(target);
  }
  return {
    target: target,
    state: nextState,
  };
}

/**
 * Build ^B session browser cycle list: "default" first, then specific browsers, then "system".
 */
function buildSessionBrowserOptions(openers) {
  var out = [{ id: "default", name: "Default" }];
  var seen = { default: true };
  var systemEntry = null;
  var list = Array.isArray(openers) ? openers : [];

  for (var i = 0; i < list.length; i++) {
    var item = list[i];
    if (!item || typeof item.id !== "string") {
      continue;
    }
    var bid = item.id.trim();
    if (bid === "" || seen[bid]) {
      continue;
    }
    seen[bid] = true;
    var opt = {
      id: bid,
      name: typeof item.name === "string" && item.name.trim() !== "" ? item.name.trim() : bid,
    };
    if (bid === "system") {
      systemEntry = opt;
    } else {
      out.push(opt);
    }
  }

  if (systemEntry) {
    out.push(systemEntry);
  }
  return out;
}

/**
 * Cycle through an array of { id, ... } options by delta (+1 or -1) with wraparound.
 */
function cycleOption(currentId, options, delta) {
  var list = Array.isArray(options) ? options : [];
  if (list.length === 0) {
    return typeof currentId === "string" ? currentId : "";
  }
  var step = typeof delta === "number" && delta < 0 ? -1 : 1;
  var idx = -1;
  for (var i = 0; i < list.length; i++) {
    if (list[i] && list[i].id === currentId) {
      idx = i;
      break;
    }
  }
  var nextIdx = idx < 0 ? 0 : (idx + step + list.length) % list.length;
  return list[nextIdx] && list[nextIdx].id ? String(list[nextIdx].id) : "";
}

/**
 * Resolve effective browser ID: sessionOverride > entryBrowser > configDefaultBrowser > "system".
 */
function resolveLaunchBrowser(sessionOverride, entryBrowser, configDefaultBrowser) {
  var s = typeof sessionOverride === "string" ? sessionOverride.trim() : "";
  if (s !== "" && s !== "default") {
    return s;
  }
  var b = typeof entryBrowser === "string" ? entryBrowser.trim() : "";
  if (b !== "" && b !== "default") {
    return b;
  }
  var d = typeof configDefaultBrowser === "string" ? configDefaultBrowser.trim() : "";
  if (d !== "" && d !== "default") {
    return d;
  }
  return "system";
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    createState: createState,
    cloneState: cloneState,
    onShow: onShow,
    onHide: onHide,
    openActionPanel: openActionPanel,
    closeActionPanel: closeActionPanel,
    toggleActionPanel: toggleActionPanel,
    openConfirmDelete: openConfirmDelete,
    closeConfirmDelete: closeConfirmDelete,
    enterPrompt: enterPrompt,
    openEditor: openEditor,
    openSettings: openSettings,
    openTabs: openTabs,
    toggleTabs: toggleTabs,
    openOnboarding: openOnboarding,
    unwindEscape: unwindEscape,
    openRawInEditor: openRawInEditor,
    buildSessionBrowserOptions: buildSessionBrowserOptions,
    cycleOption: cycleOption,
    resolveLaunchBrowser: resolveLaunchBrowser,
  };
}
