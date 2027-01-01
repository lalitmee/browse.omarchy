var SCHEMA_VERSION = 1;
var DEFAULT_PROMPT = "Enter query\u2026";
var KNOWN_SYNC_BROWSERS = ["brave", "vivaldi", "google-chrome", "chromium", "firefox", "zen"];
var WINDOW_SIZES = ["compact", "standard", "large"];
var FONT_SIZES = ["compact", "standard", "large", "xlarge"];

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

/**
 * Return true only for non-empty http:// or https:// URLs without control characters or spaces.
 */
function isSafeHttpUrl(url) {
  if (typeof url !== "string") {
    return false;
  }
  var trimmed = url.trim();
  // biome-ignore lint/suspicious/noControlCharactersInRegex: Reject control characters in untrusted URLs.
  if (!trimmed || /[\x00-\x1f\x7f\s]/.test(trimmed)) {
    return false;
  }
  return /^https?:\/\/[^/?#]+/i.test(trimmed);
}

/**
 * Return true if the URL template contains {input} or %s.
 */
function hasInputPlaceholder(url) {
  if (typeof url !== "string") {
    return false;
  }
  return url.indexOf("{input}") !== -1 || url.indexOf("%s") !== -1;
}

/**
 * Validate and expand a bookmark URL or parameterized template.
 * Returns null when the URL is unsafe or a parameterized query is blank.
 */
function expandUrlTemplate(url, input) {
  if (!isSafeHttpUrl(url)) {
    return null;
  }
  var target = url.trim();
  if (!hasInputPlaceholder(target)) {
    return target;
  }
  var rawInput = input === null || input === undefined ? "" : String(input);
  var trimmedInput = rawInput.trim();
  if (trimmedInput === "") {
    return null;
  }
  var encoded = encodeURIComponent(trimmedInput);
  return target.replace(/\{input\}|%s/g, function () {
    return encoded;
  });
}

function normalizeStringArray(rawList) {
  if (!Array.isArray(rawList)) {
    return [];
  }
  var result = [];
  for (var i = 0; i < rawList.length; i++) {
    if (typeof rawList[i] === "string") {
      var trimmed = rawList[i].trim();
      if (trimmed !== "") {
        result.push(trimmed);
      }
    }
  }
  return result;
}

/**
 * Validate and normalize a single bookmark entry.
 */
function validateBookmarkInput(entry) {
  if (!isPlainObject(entry)) {
    return { ok: false, error: "Bookmark entry must be an object." };
  }
  var title = typeof entry.title === "string" ? entry.title.trim() : "";
  if (title === "") {
    return { ok: false, error: "Title is required." };
  }
  var url = typeof entry.url === "string" ? entry.url.trim() : "";
  if (url === "") {
    return { ok: false, error: "URL is required." };
  }
  if (!isSafeHttpUrl(url)) {
    return { ok: false, error: "URL must use http:// or https://." };
  }

  var rawPrompt = typeof entry.prompt === "string" ? entry.prompt.trim() : "";
  var prompt = rawPrompt !== "" ? rawPrompt : hasInputPlaceholder(url) ? DEFAULT_PROMPT : "";
  var rawBrowser = typeof entry.browser === "string" ? entry.browser.trim() : "";
  var browser = rawBrowser !== "" ? rawBrowser : "default";
  var alias = typeof entry.alias === "string" ? entry.alias.trim() : "";
  var tags = normalizeStringArray(entry.tags);
  var container = entry.container;
  if (
    container !== undefined &&
    (browser !== "brave" ||
      typeof container !== "string" ||
      container.trim() === "" ||
      container.length > 128 ||
      container.split("").some(function (ch) {
        return ch.charCodeAt(0) < 32 || ch.charCodeAt(0) === 127;
      }))
  ) {
    return { ok: false, error: "A named container requires Brave." };
  }
  var value = {
    title: title,
    url: url,
    prompt: prompt,
    browser: browser,
    alias: alias,
    tags: tags,
  };
  if (container !== undefined) value.container = container.trim();
  return { ok: true, value: value };
}

function normalizeSyncBrowsers(rawSync) {
  var result = {};
  var i;
  for (i = 0; i < KNOWN_SYNC_BROWSERS.length; i++) {
    result[KNOWN_SYNC_BROWSERS[i]] = false;
  }
  if (!isPlainObject(rawSync)) {
    return result;
  }
  var keys = Object.keys(rawSync);
  for (i = 0; i < keys.length; i++) {
    var key = keys[i];
    if (typeof rawSync[key] === "boolean") {
      result[key] = rawSync[key];
    }
  }
  return result;
}

/**
 * Normalize raw config.json data against Spec 5.5 defaults.
 */
function normalizeConfig(raw) {
  var src = isPlainObject(raw) ? raw : {};
  var defaultBrowser =
    typeof src.defaultBrowser === "string" && src.defaultBrowser.trim() !== ""
      ? src.defaultBrowser.trim()
      : "system";
  var maxResults =
    typeof src.maxResults === "number" && isFinite(src.maxResults) && src.maxResults > 0
      ? Math.floor(src.maxResults)
      : 100;
  var rawWindowSize = typeof src.windowSize === "string" ? src.windowSize.trim().toLowerCase() : "";
  var windowSize = WINDOW_SIZES.indexOf(rawWindowSize) !== -1 ? rawWindowSize : "standard";
  var rawFontSize = typeof src.fontSize === "string" ? src.fontSize.trim().toLowerCase() : "";
  var fontSize = FONT_SIZES.indexOf(rawFontSize) !== -1 ? rawFontSize : "standard";

  return {
    version: SCHEMA_VERSION,
    onboardingCompleted:
      typeof src.onboardingCompleted === "boolean" ? src.onboardingCompleted : false,
    defaultBrowser: defaultBrowser,
    syncBrowsers: normalizeSyncBrowsers(src.syncBrowsers),
    deduplicateUrls: typeof src.deduplicateUrls === "boolean" ? src.deduplicateUrls : true,
    windowSize: windowSize,
    fontSize: fontSize,
    liveInputSuggestions:
      typeof src.liveInputSuggestions === "boolean" ? src.liveInputSuggestions : true,
    externalBookmarkFiles: normalizeStringArray(src.externalBookmarkFiles),
    maxResults: maxResults,
  };
}

/**
 * Normalize raw bookmarks.json data, keeping only valid http(s) entries.
 */
function normalizeBookmarks(raw) {
  var rawList = [];
  if (Array.isArray(raw)) {
    rawList = raw;
  } else if (isPlainObject(raw) && Array.isArray(raw.bookmarks)) {
    rawList = raw.bookmarks;
  }

  var bookmarks = [];
  for (var i = 0; i < rawList.length; i++) {
    var check = validateBookmarkInput(rawList[i]);
    if (check.ok) {
      bookmarks.push(check.value);
    }
  }

  return {
    version: SCHEMA_VERSION,
    bookmarks: bookmarks,
  };
}

/**
 * Normalize raw state.json frecency data.
 */
function normalizeState(raw) {
  var frecency = {};
  if (isPlainObject(raw) && isPlainObject(raw.frecency)) {
    var keys = Object.keys(raw.frecency);
    for (var i = 0; i < keys.length; i++) {
      var url = keys[i];
      if (typeof url !== "string" || url.trim() === "") {
        continue;
      }
      var entry = raw.frecency[url];
      if (!isPlainObject(entry)) {
        continue;
      }
      var count =
        typeof entry.count === "number" && isFinite(entry.count) && entry.count >= 0
          ? Math.floor(entry.count)
          : 0;
      var lastUsed =
        typeof entry.lastUsed === "number" && isFinite(entry.lastUsed) && entry.lastUsed >= 0
          ? entry.lastUsed
          : 0;
      frecency[url] = {
        count: count,
        lastUsed: lastUsed,
      };
    }
  }

  var promptHistory = {};
  if (isPlainObject(raw) && isPlainObject(raw.promptHistory)) {
    var phKeys = Object.keys(raw.promptHistory);
    for (var j = 0; j < phKeys.length; j++) {
      var tplUrl = phKeys[j];
      if (typeof tplUrl !== "string" || tplUrl.trim() === "" || tplUrl === "__proto__") {
        continue;
      }
      var rawQueries = raw.promptHistory[tplUrl];
      if (!Array.isArray(rawQueries)) {
        continue;
      }
      var cleanQueries = [];
      for (var k = 0; k < rawQueries.length && cleanQueries.length < 15; k++) {
        if (typeof rawQueries[k] !== "string") continue;
        var q = rawQueries[k].trim();
        if (q !== "" && cleanQueries.indexOf(q) === -1) {
          cleanQueries.push(q);
        }
      }
      if (cleanQueries.length > 0) {
        promptHistory[tplUrl] = cleanQueries;
      }
    }
  }

  return {
    version: SCHEMA_VERSION,
    frecency: frecency,
    promptHistory: promptHistory,
  };
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    normalizeConfig: normalizeConfig,
    normalizeBookmarks: normalizeBookmarks,
    normalizeState: normalizeState,
    isSafeHttpUrl: isSafeHttpUrl,
    hasInputPlaceholder: hasInputPlaceholder,
    expandUrlTemplate: expandUrlTemplate,
    validateBookmarkInput: validateBookmarkInput,
  };
}
