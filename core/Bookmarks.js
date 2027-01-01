var DEFAULT_PROMPT = "Enter query\u2026";
var cachedSchema = null;

function resolveSchema(deps) {
  if (deps && deps.Schema) {
    return deps.Schema;
  }
  if (!cachedSchema && typeof require === "function") {
    cachedSchema = require("./Schema.js");
  }
  return cachedSchema;
}

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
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

function normalizeUrlKey(url) {
  var trimmed = typeof url === "string" ? url.trim() : "";
  if (trimmed === "") {
    return "";
  }
  return trimmed.replace(/^(https?:\/\/)([^/?#]+)/i, function (_match, scheme, host) {
    return scheme.toLowerCase() + host.toLowerCase();
  });
}

function makeUnifiedEntry(fields) {
  var entry = {
    id: fields.id,
    title: fields.title,
    url: fields.url,
    prompt: fields.prompt,
    browser: fields.browser,
    alias: fields.alias,
    tags: fields.tags,
    folder: fields.folder,
    sourceId: fields.sourceId,
    sourceLabel: fields.sourceLabel,
    sourceKind: fields.sourceKind,
    parameterized: fields.parameterized,
    globalIndex: fields.globalIndex,
  };
  if (fields.container !== undefined) entry.container = fields.container;
  return entry;
}

/**
 * Flatten a Chromium Bookmarks JSON tree (bookmark_bar, other, synced) into UnifiedEntry items.
 */
function flattenChromiumBookmarks(rawJson, browserId, browserLabel, deps) {
  var schema = resolveSchema(deps);
  if (!schema) {
    return [];
  }

  var parsed = rawJson;
  if (typeof rawJson === "string") {
    try {
      parsed = JSON.parse(rawJson);
    } catch (_err) {
      return [];
    }
  }
  if (!isPlainObject(parsed) || !isPlainObject(parsed.roots)) {
    return [];
  }

  var safeSourceId =
    typeof browserId === "string" && browserId.trim() !== "" ? browserId.trim() : "chromium";
  var safeSourceLabel =
    typeof browserLabel === "string" && browserLabel.trim() !== ""
      ? browserLabel.trim()
      : safeSourceId;

  var entries = [];

  function walk(node, folderParts) {
    if (!isPlainObject(node)) {
      return;
    }

    var isFolder = node.type === "folder" || (!node.url && Array.isArray(node.children));
    if (isFolder) {
      var nextParts = folderParts.slice();
      if (typeof node.name === "string" && node.name.trim() !== "") {
        nextParts.push(node.name.trim());
      }
      if (Array.isArray(node.children)) {
        for (var i = 0; i < node.children.length; i++) {
          walk(node.children[i], nextParts);
        }
      }
      return;
    }

    if (typeof node.url !== "string" || !schema.isSafeHttpUrl(node.url)) {
      return;
    }

    var url = node.url.trim();
    var rawTitle = typeof node.name === "string" ? node.name.trim() : "";
    var title = rawTitle !== "" ? rawTitle : url;
    var parameterized = schema.hasInputPlaceholder(url);

    entries.push(
      makeUnifiedEntry({
        id: "browser:" + safeSourceId + ":" + entries.length,
        title: title,
        url: url,
        prompt: parameterized ? DEFAULT_PROMPT : "",
        browser: "default",
        alias: "",
        tags: [],
        folder: folderParts.join(" / "),
        sourceId: safeSourceId,
        sourceLabel: safeSourceLabel,
        sourceKind: "browser",
        parameterized: parameterized,
        globalIndex: -1,
      }),
    );
  }

  var rootKeys = ["bookmark_bar", "other", "synced"];
  for (var r = 0; r < rootKeys.length; r++) {
    var rootNode = parsed.roots[rootKeys[r]];
    if (!isPlainObject(rootNode)) {
      continue;
    }
    if (Array.isArray(rootNode.children)) {
      for (var c = 0; c < rootNode.children.length; c++) {
        walk(rootNode.children[c], []);
      }
    } else if (rootNode.type !== "folder" && typeof rootNode.url === "string") {
      walk(rootNode, []);
    }
  }

  return entries;
}

function normalizeEntryForMerge(
  raw,
  kind,
  defaultSourceId,
  defaultSourceLabel,
  globalIndex,
  seq,
  schema,
) {
  if (!isPlainObject(raw)) {
    return null;
  }
  var url = typeof raw.url === "string" ? raw.url.trim() : "";
  if (!schema.isSafeHttpUrl(url)) {
    return null;
  }
  var rawTitle = typeof raw.title === "string" ? raw.title.trim() : "";
  if (rawTitle === "") {
    return null;
  }

  var parameterized = schema.hasInputPlaceholder(url);
  var rawPrompt = typeof raw.prompt === "string" ? raw.prompt.trim() : "";
  var prompt = rawPrompt !== "" ? rawPrompt : parameterized ? DEFAULT_PROMPT : "";
  var rawBrowser = typeof raw.browser === "string" ? raw.browser.trim() : "";
  var browser = rawBrowser !== "" ? rawBrowser : "default";
  var container = raw.container;
  if (
    container !== undefined &&
    (browser !== "brave" ||
      typeof container !== "string" ||
      container.trim() === "" ||
      container.length > 128 ||
      container.split("").some(function (ch) {
        return ch.charCodeAt(0) < 32 || ch.charCodeAt(0) === 127;
      }))
  )
    return null;
  var alias = typeof raw.alias === "string" ? raw.alias.trim() : "";
  var tags = normalizeStringArray(raw.tags);
  var folder = typeof raw.folder === "string" ? raw.folder.trim() : "";

  var sourceId = defaultSourceId;
  if (kind !== "global") {
    if (typeof raw.sourceId === "string" && raw.sourceId.trim() !== "") {
      sourceId = raw.sourceId.trim();
    } else if (typeof raw.browserId === "string" && raw.browserId.trim() !== "") {
      sourceId = raw.browserId.trim();
    }
  }

  var sourceLabel = defaultSourceLabel;
  if (kind !== "global") {
    if (typeof raw.sourceLabel === "string" && raw.sourceLabel.trim() !== "") {
      sourceLabel = raw.sourceLabel.trim();
    } else if (typeof raw.browserLabel === "string" && raw.browserLabel.trim() !== "") {
      sourceLabel = raw.browserLabel.trim();
    } else {
      sourceLabel = sourceId;
    }
  }

  return makeUnifiedEntry({
    id: kind + ":" + sourceId + ":" + seq,
    title: rawTitle,
    url: url,
    prompt: prompt,
    browser: browser,
    container: container === undefined ? undefined : container.trim(),
    alias: alias,
    tags: tags,
    folder: folder,
    sourceId: sourceId,
    sourceLabel: sourceLabel,
    sourceKind: kind,
    parameterized: parameterized,
    globalIndex: globalIndex,
  });
}

/**
 * Merge global, external, and browser bookmark lists with priority global > external > browser.
 */
function mergeBookmarks(options, maybeDeps) {
  var opts = isPlainObject(options) ? options : {};
  var deps = maybeDeps || opts.deps;
  var schema = resolveSchema(deps);
  if (!schema) {
    return [];
  }

  var deduplicate = opts.deduplicateUrls !== false;
  var seenUrls = {};
  var merged = [];
  var seq = 0;

  function appendList(list, kind, defaultSourceId, defaultSourceLabel, trackGlobalIndex) {
    if (!Array.isArray(list)) {
      return;
    }
    for (var i = 0; i < list.length; i++) {
      var gIndex = trackGlobalIndex ? i : -1;
      var entry = normalizeEntryForMerge(
        list[i],
        kind,
        defaultSourceId,
        defaultSourceLabel,
        gIndex,
        seq,
        schema,
      );
      seq += 1;
      if (!entry) {
        continue;
      }
      if (deduplicate) {
        var urlKey = JSON.stringify([normalizeUrlKey(entry.url), entry.container || ""]);
        if (seenUrls[urlKey]) {
          continue;
        }
        seenUrls[urlKey] = true;
      }
      merged.push(entry);
    }
  }

  appendList(opts.globalBookmarks, "global", "global", "Global", true);
  appendList(opts.externalBookmarks, "external", "external", "External", false);
  appendList(opts.browserBookmarks, "browser", "browser", "Browser", false);

  return merged;
}

/**
 * Compute source filter pills: always "all" first, "global" second, then present sources in stable order.
 */
function sourceOptions(entries) {
  var allOption = { id: "all", label: "All", count: 0 };
  var globalOption = { id: "global", label: "Global", count: 0 };
  var otherList = [];
  var byId = {};

  if (Array.isArray(entries)) {
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i];
      if (!isPlainObject(entry)) {
        continue;
      }
      allOption.count += 1;
      var sourceId = typeof entry.sourceId === "string" ? entry.sourceId.trim() : "";
      if (sourceId === "global") {
        globalOption.count += 1;
      } else if (sourceId !== "" && sourceId !== "all") {
        if (!byId[sourceId]) {
          var label =
            typeof entry.sourceLabel === "string" && entry.sourceLabel.trim() !== ""
              ? entry.sourceLabel.trim()
              : sourceId;
          byId[sourceId] = {
            id: sourceId,
            label: label,
            count: 0,
          };
          otherList.push(byId[sourceId]);
        }
        byId[sourceId].count += 1;
      }
    }
  }

  return [allOption, globalOption].concat(otherList);
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    flattenChromiumBookmarks: flattenChromiumBookmarks,
    mergeBookmarks: mergeBookmarks,
    sourceOptions: sourceOptions,
  };
}
