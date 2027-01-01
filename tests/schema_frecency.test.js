const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const Schema = require("../core/Schema.js");
const Frecency = require("../core/Frecency.js");

test("Schema.isSafeHttpUrl allows only http:// and https:// URLs", () => {
  assert.equal(Schema.isSafeHttpUrl("https://omarchy.org/"), true);
  assert.equal(Schema.isSafeHttpUrl("http://localhost:8080/path?x=1"), true);
  assert.equal(Schema.isSafeHttpUrl("HTTPS://EXAMPLE.COM/"), true);
  assert.equal(Schema.isSafeHttpUrl("javascript:alert(1)"), false);
  assert.equal(Schema.isSafeHttpUrl("file:///etc/passwd"), false);
  assert.equal(Schema.isSafeHttpUrl("data:text/html,hi"), false);
  assert.equal(Schema.isSafeHttpUrl("vbscript:msgbox(1)"), false);
  assert.equal(Schema.isSafeHttpUrl("https://"), false);
  assert.equal(Schema.isSafeHttpUrl("https:///missing-host"), false);
  assert.equal(Schema.isSafeHttpUrl("https://example.com/\nnewline"), false);
  assert.equal(Schema.isSafeHttpUrl(""), false);
  assert.equal(Schema.isSafeHttpUrl(null), false);
});

test("Schema.hasInputPlaceholder detects {input} and %s", () => {
  assert.equal(Schema.hasInputPlaceholder("https://www.google.com/search?q={input}"), true);
  assert.equal(Schema.hasInputPlaceholder("https://devdocs.io/#q=%s"), true);
  assert.equal(Schema.hasInputPlaceholder("https://omarchy.org/"), false);
  assert.equal(Schema.hasInputPlaceholder(null), false);
});

test("Schema.expandUrlTemplate encodes query and replaces all placeholders", () => {
  assert.equal(
    Schema.expandUrlTemplate("https://github.com/search?q={input}&type=code", "a&b #1/2"),
    "https://github.com/search?q=a%26b%20%231%2F2&type=code",
  );
  assert.equal(
    Schema.expandUrlTemplate("https://devdocs.io/#q=%s", "flex box"),
    "https://devdocs.io/#q=flex%20box",
  );
  assert.equal(
    Schema.expandUrlTemplate("https://example.com/?a={input}&b={input}", "x y"),
    "https://example.com/?a=x%20y&b=x%20y",
  );
  assert.equal(
    Schema.expandUrlTemplate("https://example.com/?a={input}&b=%s", "$100 $&"),
    "https://example.com/?a=%24100%20%24%26&b=%24100%20%24%26",
  );
});

test("Schema.expandUrlTemplate enforces empty query and safe URL guards", () => {
  assert.equal(Schema.expandUrlTemplate("https://www.google.com/search?q={input}", "   "), null);
  assert.equal(Schema.expandUrlTemplate("https://devdocs.io/#q=%s", ""), null);
  assert.equal(Schema.expandUrlTemplate("javascript:alert('{input}')", "1"), null);
  assert.equal(Schema.expandUrlTemplate("file:///etc/passwd", ""), null);
  assert.equal(Schema.expandUrlTemplate("https://omarchy.org/", ""), "https://omarchy.org/");
});

test("Schema.normalizeConfig supplies Spec 5.5 defaults and preserves valid overrides", () => {
  const defaults = Schema.normalizeConfig({});
  assert.equal(defaults.version, 1);
  assert.equal(defaults.onboardingCompleted, false);
  assert.equal(defaults.defaultBrowser, "system");
  assert.equal(defaults.deduplicateUrls, true);
  assert.equal(defaults.maxResults, 100);
  assert.deepEqual(defaults.externalBookmarkFiles, []);
  assert.deepEqual(defaults.syncBrowsers, {
    brave: false,
    vivaldi: false,
    "google-chrome": false,
    chromium: false,
    firefox: false,
    zen: false,
  });

  const custom = Schema.normalizeConfig({
    onboardingCompleted: true,
    defaultBrowser: "brave",
    syncBrowsers: { brave: true, zen: true },
    deduplicateUrls: false,
    externalBookmarkFiles: [" /tmp/work.json ", "", 42],
    maxResults: 25,
  });
  assert.equal(custom.onboardingCompleted, true);
  assert.equal(custom.defaultBrowser, "brave");
  assert.equal(custom.syncBrowsers.brave, true);
  assert.equal(custom.syncBrowsers.zen, true);
  assert.equal(custom.syncBrowsers.vivaldi, false);
  assert.equal(custom.deduplicateUrls, false);
  assert.deepEqual(custom.externalBookmarkFiles, ["/tmp/work.json"]);
  assert.equal(custom.maxResults, 25);

  const invalid = Schema.normalizeConfig(null);
  assert.equal(invalid.defaultBrowser, "system");
  assert.equal(invalid.maxResults, 100);
  assert.equal(invalid.windowSize, "standard");
  assert.equal(invalid.liveInputSuggestions, true);

  const sized = Schema.normalizeConfig({ windowSize: "large", liveInputSuggestions: false });
  assert.equal(sized.windowSize, "large");
  assert.equal(sized.liveInputSuggestions, false);
  assert.equal(Schema.normalizeConfig({ windowSize: "huge" }).windowSize, "standard");

  assert.equal(invalid.fontSize, "standard");
  const fontSized = Schema.normalizeConfig({ fontSize: " LARGE " });
  assert.equal(fontSized.fontSize, "large");
  assert.equal(Schema.normalizeConfig({ fontSize: "xlarge" }).fontSize, "xlarge");
  assert.equal(Schema.normalizeConfig({ fontSize: "compact" }).fontSize, "compact");
  assert.equal(Schema.normalizeConfig({ fontSize: "tiny" }).fontSize, "standard");
  assert.equal(Schema.normalizeConfig({ fontSize: 14 }).fontSize, "standard");
});

test("Schema.validateBookmarkInput validates required fields, URL safety, and prompt defaults", () => {
  assert.equal(Schema.validateBookmarkInput(null).ok, false);
  assert.equal(
    Schema.validateBookmarkInput({ title: "  ", url: "https://omarchy.org/" }).ok,
    false,
  );
  assert.equal(Schema.validateBookmarkInput({ title: "Test", url: "" }).ok, false);
  assert.equal(
    Schema.validateBookmarkInput({ title: "XSS", url: "javascript:alert(1)" }).ok,
    false,
  );
  assert.equal(
    Schema.validateBookmarkInput({ title: "Local", url: "file:///etc/passwd" }).ok,
    false,
  );

  const paramDefaultPrompt = Schema.validateBookmarkInput({
    title: "Search Docs",
    url: "https://devdocs.io/#q=%s",
  });
  assert.equal(paramDefaultPrompt.ok, true);
  assert.deepEqual(paramDefaultPrompt.value, {
    title: "Search Docs",
    url: "https://devdocs.io/#q=%s",
    prompt: "Enter query…",
    browser: "default",
    alias: "",
    tags: [],
  });

  const staticBookmark = Schema.validateBookmarkInput({
    title: "  Omarchy  ",
    url: " https://omarchy.org/ ",
    alias: " om ",
    tags: ["linux", " ", 123],
  });
  assert.equal(staticBookmark.ok, true);
  assert.deepEqual(staticBookmark.value, {
    title: "Omarchy",
    url: "https://omarchy.org/",
    prompt: "",
    browser: "default",
    alias: "om",
    tags: ["linux"],
  });

  const explicitPrompt = Schema.validateBookmarkInput({
    title: "GitHub Code",
    url: "https://github.com/search?q={input}&type=code",
    prompt: "Code keywords",
    browser: "brave",
  });
  assert.equal(explicitPrompt.ok, true);
  assert.equal(explicitPrompt.value.prompt, "Code keywords");
  assert.equal(explicitPrompt.value.browser, "brave");
});

test("Schema.normalizeBookmarks filters invalid entries and accepts defaults/bookmarks.json", () => {
  const normalized = Schema.normalizeBookmarks({
    bookmarks: [
      { title: "Valid", url: "https://omarchy.org/" },
      { title: "Unsafe", url: "javascript:alert(1)" },
      { title: "", url: "https://example.com/" },
    ],
  });
  assert.equal(normalized.version, 1);
  assert.equal(normalized.bookmarks.length, 1);
  assert.equal(normalized.bookmarks[0].title, "Valid");

  const starterPath = path.join(__dirname, "..", "defaults", "bookmarks.json");
  const starterRaw = JSON.parse(fs.readFileSync(starterPath, "utf8"));
  const starterNorm = Schema.normalizeBookmarks(starterRaw);
  assert.equal(starterNorm.bookmarks.length, starterRaw.bookmarks.length);
  assert.equal(starterNorm.bookmarks.length, 30);
});

test("Schema.normalizeState normalizes frecency entries and promptHistory safely", () => {
  assert.deepEqual(Schema.normalizeState(null), { version: 1, frecency: {}, promptHistory: {} });

  const state = Schema.normalizeState({
    frecency: {
      "https://omarchy.org/": { count: 4.8, lastUsed: 1700000000000 },
      "https://bad.example/": { count: -2, lastUsed: "nope" },
      "": { count: 1, lastUsed: 100 },
    },
    promptHistory: {
      "https://github.com/search?q={input}&type=repositories": [
        " dotfiles ",
        "omarchy",
        "dotfiles",
        "",
        42,
      ],
    },
  });
  assert.equal(state.version, 1);
  assert.deepEqual(state.frecency["https://omarchy.org/"], {
    count: 4,
    lastUsed: 1700000000000,
  });
  assert.deepEqual(state.frecency["https://bad.example/"], {
    count: 0,
    lastUsed: 0,
  });
  assert.equal(state.frecency[""], undefined);
  assert.deepEqual(state.promptHistory["https://github.com/search?q={input}&type=repositories"], [
    "dotfiles",
    "omarchy",
  ]);
});

test("Frecency.recordLaunch increments count, updates lastUsed, records promptHistory, and does not mutate input state", () => {
  const initial = Schema.normalizeState({});
  const t1 = 1796411200000;
  const t2 = t1 + 60000;

  const s1 = Frecency.recordLaunch(initial, "https://omarchy.org/", t1);
  assert.deepEqual(initial.frecency, {});
  assert.deepEqual(s1.frecency["https://omarchy.org/"], { count: 1, lastUsed: t1 });

  const s2 = Frecency.recordLaunch(s1, "https://omarchy.org/", t2);
  assert.deepEqual(s1.frecency["https://omarchy.org/"], { count: 1, lastUsed: t1 });
  assert.deepEqual(s2.frecency["https://omarchy.org/"], { count: 2, lastUsed: t2 });

  const s3 = Frecency.recordLaunch(
    s2,
    "https://github.com/search?q={input}",
    t2,
    "lalitmee/dotfiles",
  );
  const s4 = Frecency.recordLaunch(s3, "https://github.com/search?q={input}", t2 + 1000, "omarchy");
  const s5 = Frecency.recordLaunch(
    s4,
    "https://github.com/search?q={input}",
    t2 + 2000,
    "lalitmee/dotfiles",
  );
  assert.deepEqual(s5.promptHistory["https://github.com/search?q={input}"], [
    "lalitmee/dotfiles",
    "omarchy",
  ]);
});

test("Frecency.score ranks recent and frequent items higher than stale or unvisited items", () => {
  const now = 1796411200000;
  const dayMs = 24 * 60 * 60 * 1000;

  const unvisitedScore = Frecency.score(null, now);
  const zeroScore = Frecency.score({ count: 0, lastUsed: now }, now);
  const onceRecent = Frecency.score({ count: 1, lastUsed: now - 1000 }, now);
  const frequentRecent = Frecency.score({ count: 8, lastUsed: now - 1000 }, now);
  const onceStale = Frecency.score({ count: 1, lastUsed: now - 21 * dayMs }, now);

  assert.equal(unvisitedScore, 0);
  assert.equal(zeroScore, 0);
  assert.ok(onceRecent > 0);
  assert.ok(frequentRecent > onceRecent);
  assert.ok(onceRecent > onceStale);
  assert.ok(onceStale > unvisitedScore);
});
