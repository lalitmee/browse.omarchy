const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const Schema = require("../core/Schema.js");
const Frecency = require("../core/Frecency.js");
const Bookmarks = require("../core/Bookmarks.js");
const Ranker = require("../core/Ranker.js");

function sampleChromiumTree() {
  return {
    checksum: "abc",
    version: 1,
    roots: {
      bookmark_bar: {
        name: "Bookmarks bar",
        type: "folder",
        children: [
          {
            name: "Root Link",
            type: "url",
            url: "https://omarchy.org/",
          },
          {
            name: "Dev",
            type: "folder",
            children: [
              {
                name: "Wayland",
                type: "folder",
                children: [
                  {
                    name: "Hyprland Wiki",
                    type: "url",
                    url: "https://wiki.hyprland.org/",
                  },
                  {
                    name: "Bad Bookmarklet",
                    type: "url",
                    url: "javascript:alert(1)",
                  },
                  {
                    name: "Local File",
                    type: "url",
                    url: "file:///etc/passwd",
                  },
                ],
              },
            ],
          },
        ],
      },
      other: {
        name: "Other bookmarks",
        type: "folder",
        children: [
          {
            name: "Empty Folder",
            type: "folder",
            children: [],
          },
          {
            name: "GitHub Search",
            type: "url",
            url: "https://github.com/search?q=%s",
          },
        ],
      },
      synced: {
        name: "Mobile bookmarks",
        type: "folder",
        children: [
          {
            name: "Mobile",
            type: "folder",
            children: [
              {
                name: "Arch Linux",
                type: "url",
                url: "https://archlinux.org/",
              },
              {
                name: "Chrome Internal",
                type: "url",
                url: "chrome://settings",
              },
            ],
          },
        ],
      },
    },
  };
}

test("Bookmarks.flattenChromiumBookmarks walks all roots, builds folder paths, and filters unsafe URLs", () => {
  const flattened = Bookmarks.flattenChromiumBookmarks(sampleChromiumTree(), "brave", "Brave");

  assert.equal(flattened.length, 4);

  assert.deepEqual(
    flattened.map((item) => ({
      title: item.title,
      url: item.url,
      folder: item.folder,
      sourceId: item.sourceId,
      sourceLabel: item.sourceLabel,
      sourceKind: item.sourceKind,
      parameterized: item.parameterized,
      globalIndex: item.globalIndex,
    })),
    [
      {
        title: "Root Link",
        url: "https://omarchy.org/",
        folder: "",
        sourceId: "brave",
        sourceLabel: "Brave",
        sourceKind: "browser",
        parameterized: false,
        globalIndex: -1,
      },
      {
        title: "Hyprland Wiki",
        url: "https://wiki.hyprland.org/",
        folder: "Dev / Wayland",
        sourceId: "brave",
        sourceLabel: "Brave",
        sourceKind: "browser",
        parameterized: false,
        globalIndex: -1,
      },
      {
        title: "GitHub Search",
        url: "https://github.com/search?q=%s",
        folder: "",
        sourceId: "brave",
        sourceLabel: "Brave",
        sourceKind: "browser",
        parameterized: true,
        globalIndex: -1,
      },
      {
        title: "Arch Linux",
        url: "https://archlinux.org/",
        folder: "Mobile",
        sourceId: "brave",
        sourceLabel: "Brave",
        sourceKind: "browser",
        parameterized: false,
        globalIndex: -1,
      },
    ],
  );

  assert.equal(flattened[2].prompt, "Enter query\u2026");
  assert.equal(flattened[0].prompt, "");

  // Also accepts raw JSON string and explicit deps injection (QML usage)
  const fromString = Bookmarks.flattenChromiumBookmarks(
    JSON.stringify(sampleChromiumTree()),
    "vivaldi",
    "Vivaldi",
    { Schema },
  );
  assert.equal(fromString.length, 4);
  assert.equal(fromString[1].sourceId, "vivaldi");
  assert.deepEqual(Bookmarks.flattenChromiumBookmarks("not-json", "brave", "Brave"), []);
  assert.deepEqual(Bookmarks.flattenChromiumBookmarks(null, "brave", "Brave"), []);
});

test("Bookmarks.mergeBookmarks deduplicates in priority global > external > browser", () => {
  const globalBookmarks = [
    {
      title: "Omarchy Custom Title",
      url: "https://omarchy.org/",
      prompt: "Custom prompt",
      browser: "firefox",
      alias: "om",
      tags: ["linux", "desktop"],
    },
    {
      title: "Gmail: From sender",
      url: "https://mail.google.com/mail/u/0/#search/from%3A{input}",
      prompt: "Sender email address or domain",
      browser: "default",
      alias: "gf",
      tags: ["mail", "search"],
    },
  ];

  const externalBookmarks = [
    {
      title: "Omarchy External Duplicate",
      url: "https://omarchy.org/",
      sourceId: "ext-work",
      sourceLabel: "work.yaml",
      folder: "Work",
    },
    {
      title: "DevDocs",
      url: "https://devdocs.io/#q=%s",
      sourceId: "ext-work",
      sourceLabel: "work.yaml",
      tags: ["docs"],
    },
  ];

  const browserBookmarks = [
    {
      title: "Omarchy Browser Copy",
      url: "https://omarchy.org/",
      folder: "Bookmarks",
      sourceId: "brave",
      sourceLabel: "Brave",
    },
    {
      title: "DevDocs Browser Copy",
      url: "https://devdocs.io/#q=%s",
      folder: "Docs",
      sourceId: "brave",
      sourceLabel: "Brave",
    },
    {
      title: "Hyprland Wiki",
      url: "https://wiki.hyprland.org/",
      folder: "Dev / Wayland",
      sourceId: "brave",
      sourceLabel: "Brave",
    },
  ];

  const merged = Bookmarks.mergeBookmarks({
    globalBookmarks,
    externalBookmarks,
    browserBookmarks,
    deduplicateUrls: true,
    deps: { Schema },
  });

  assert.equal(merged.length, 4);

  const omarchy = merged[0];
  assert.equal(omarchy.title, "Omarchy Custom Title");
  assert.equal(omarchy.alias, "om");
  assert.equal(omarchy.prompt, "Custom prompt");
  assert.equal(omarchy.browser, "firefox");
  assert.equal(omarchy.sourceKind, "global");
  assert.equal(omarchy.sourceId, "global");
  assert.equal(omarchy.globalIndex, 0);

  const gmail = merged[1];
  assert.equal(gmail.globalIndex, 1);
  assert.equal(gmail.parameterized, true);

  const devdocs = merged[2];
  assert.equal(devdocs.title, "DevDocs");
  assert.equal(devdocs.sourceKind, "external");
  assert.equal(devdocs.sourceId, "ext-work");
  assert.equal(devdocs.parameterized, true);

  const hyprland = merged[3];
  assert.equal(hyprland.title, "Hyprland Wiki");
  assert.equal(hyprland.sourceKind, "browser");
  assert.equal(hyprland.sourceId, "brave");
  assert.equal(hyprland.globalIndex, -1);
});

test("Bookmarks.mergeBookmarks keeps duplicates with distinct sourceIds when deduplicateUrls is false", () => {
  const merged = Bookmarks.mergeBookmarks({
    globalBookmarks: [{ title: "Omarchy Global", url: "https://omarchy.org/" }],
    externalBookmarks: [
      {
        title: "Omarchy External",
        url: "https://omarchy.org/",
        sourceId: "ext-notes",
        sourceLabel: "notes.txt",
      },
    ],
    browserBookmarks: [
      {
        title: "Omarchy Brave",
        url: "https://omarchy.org/",
        sourceId: "brave",
        sourceLabel: "Brave",
      },
    ],
    deduplicateUrls: false,
  });

  assert.equal(merged.length, 3);
  assert.deepEqual(
    merged.map((item) => item.sourceId),
    ["global", "ext-notes", "brave"],
  );
  assert.equal(new Set(merged.map((item) => item.id)).size, 3);
});

test("Bookmarks.sourceOptions always puts all first, global second, then present sourceIds in stable order", () => {
  const emptyOptions = Bookmarks.sourceOptions([]);
  assert.deepEqual(emptyOptions, [
    { id: "all", label: "All", count: 0 },
    { id: "global", label: "Global", count: 0 },
  ]);

  const entries = Bookmarks.mergeBookmarks({
    globalBookmarks: [{ title: "G1", url: "https://a.example/" }],
    externalBookmarks: [
      { title: "E1", url: "https://b.example/", sourceId: "ext-1", sourceLabel: "work.toml" },
    ],
    browserBookmarks: [
      { title: "B1", url: "https://c.example/", sourceId: "vivaldi", sourceLabel: "Vivaldi" },
      { title: "B2", url: "https://d.example/", sourceId: "brave", sourceLabel: "Brave" },
      { title: "B3", url: "https://e.example/", sourceId: "vivaldi", sourceLabel: "Vivaldi" },
    ],
    deduplicateUrls: true,
  });

  assert.deepEqual(Bookmarks.sourceOptions(entries), [
    { id: "all", label: "All", count: 5 },
    { id: "global", label: "Global", count: 1 },
    { id: "ext-1", label: "work.toml", count: 1 },
    { id: "vivaldi", label: "Vivaldi", count: 2 },
    { id: "brave", label: "Brave", count: 1 },
  ]);
});

test("Ranker.rankBookmarks boosts alias matches, matches across fields, filters by source, and respects maxResults", () => {
  const nowMs = 1796411200000;
  const entries = Bookmarks.mergeBookmarks({
    globalBookmarks: [
      {
        title: "GitHub Feed",
        url: "https://github.com/explore",
        tags: ["code"],
      },
      {
        title: "Gmail: From sender",
        url: "https://mail.google.com/mail/u/0/#search/from%3A{input}",
        prompt: "Sender email address or domain",
        alias: "gf",
        tags: ["mail", "search"],
      },
      {
        title: "Google Fonts",
        url: "https://fonts.google.com/",
        alias: "gfonts",
        tags: ["typography"],
      },
    ],
    browserBookmarks: [
      {
        title: "Compositor Docs",
        url: "https://wiki.hyprland.org/",
        folder: "Dev / Wayland",
        sourceId: "brave",
        sourceLabel: "Brave",
      },
      {
        title: "Package Registry",
        url: "https://crates.io/search?q={input}",
        folder: "Rust",
        sourceId: "vivaldi",
        sourceLabel: "Vivaldi",
      },
    ],
    deduplicateUrls: true,
  });

  // Even with high frecency on GitHub Feed, exact alias "gf" ranks Gmail: From sender first
  const frecencyMap = {
    "https://github.com/explore": { count: 25, lastUsed: nowMs - 1000 },
    "https://crates.io/search?q={input}": { count: 10, lastUsed: nowMs - 1000 },
  };

  const aliasRank = Ranker.rankBookmarks({
    entries,
    query: "gf",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
    maxResults: 10,
    deps: { Frecency },
  });
  assert.ok(aliasRank.totalMatched >= 2);
  assert.equal(aliasRank.items[0].title, "Gmail: From sender");

  // Matches by tag
  const tagRank = Ranker.rankBookmarks({
    entries,
    query: "typography",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
  });
  assert.equal(tagRank.totalMatched, 1);
  assert.equal(tagRank.items[0].title, "Google Fonts");

  // Matches by folder
  const folderRank = Ranker.rankBookmarks({
    entries,
    query: "Dev / Wayland",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
  });
  assert.equal(folderRank.totalMatched, 1);
  assert.equal(folderRank.items[0].title, "Compositor Docs");

  // Matches by URL
  const urlRank = Ranker.rankBookmarks({
    entries,
    query: "crates.io",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
  });
  assert.equal(urlRank.totalMatched, 1);
  assert.equal(urlRank.items[0].title, "Package Registry");

  // Filters by sourceFilter
  const braveOnly = Ranker.rankBookmarks({
    entries,
    query: "",
    sourceFilter: "brave",
    frecencyMap,
    nowMs,
  });
  assert.equal(braveOnly.totalMatched, 1);
  assert.equal(braveOnly.items[0].sourceId, "brave");

  // Caps output at maxResults while preserving totalMatched
  const capped = Ranker.rankBookmarks({
    entries,
    query: "",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
    maxResults: 2,
  });
  assert.equal(capped.totalMatched, 5);
  assert.equal(capped.items.length, 2);
  // Highest frecency items come first on empty query
  assert.equal(capped.items[0].title, "GitHub Feed");
  assert.equal(capped.items[1].title, "Package Registry");

  // Prefix alias match and multi-word query across folder breadcrumbs
  const prefixAlias = Ranker.rankBookmarks({
    entries,
    query: "gfo",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
  });
  assert.equal(prefixAlias.items[0].title, "Google Fonts");

  const multiToken = Ranker.rankBookmarks({
    entries,
    query: "dev wayland",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
  });
  assert.equal(multiToken.totalMatched, 1);
  assert.equal(multiToken.items[0].title, "Compositor Docs");

  // maxResults: 0 returns empty items while preserving totalMatched
  const zeroCap = Ranker.rankBookmarks({
    entries,
    query: "",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
    maxResults: 0,
  });
  assert.equal(zeroCap.totalMatched, 5);
  assert.deepEqual(zeroCap.items, []);

  // Unmatched query returns empty results
  const noMatch = Ranker.rankBookmarks({
    entries,
    query: "zzzznotfound",
    sourceFilter: "all",
    frecencyMap,
    nowMs,
  });
  assert.equal(noMatch.totalMatched, 0);
  assert.deepEqual(noMatch.items, []);
});

test("Bookmarks and Ranker run in QML-like JS context without require/module using deps injection", () => {
  const coreDir = path.join(__dirname, "..", "core");
  function loadIntoSandbox(filename) {
    const ctx = vm.createContext({
      console,
      Date,
      Math,
      JSON,
      Array,
      Object,
      String,
      Number,
      Boolean,
      RegExp,
      isFinite,
      encodeURIComponent,
    });
    vm.runInContext(fs.readFileSync(path.join(coreDir, filename), "utf8"), ctx, { filename });
    return ctx;
  }

  const schemaCtx = loadIntoSandbox("Schema.js");
  const frecencyCtx = loadIntoSandbox("Frecency.js");
  const bookmarksCtx = loadIntoSandbox("Bookmarks.js");
  const rankerCtx = loadIntoSandbox("Ranker.js");

  const flattened = bookmarksCtx.flattenChromiumBookmarks(sampleChromiumTree(), "brave", "Brave", {
    Schema: schemaCtx,
  });
  assert.equal(flattened.length, 4);

  const merged = bookmarksCtx.mergeBookmarks({
    globalBookmarks: [{ title: "Omarchy", url: "https://omarchy.org/", alias: "om" }],
    browserBookmarks: flattened,
    deduplicateUrls: true,
    deps: { Schema: schemaCtx },
  });
  assert.equal(merged.length, 4);

  const ranked = rankerCtx.rankBookmarks({
    entries: merged,
    query: "om",
    sourceFilter: "all",
    frecencyMap: { "https://archlinux.org/": { count: 20, lastUsed: 1796411200000 } },
    nowMs: 1796411200000,
    maxResults: 5,
    deps: { Frecency: frecencyCtx },
  });
  assert.equal(ranked.items[0].title, "Omarchy");
});
