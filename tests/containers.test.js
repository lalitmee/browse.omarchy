const test = require("node:test");
const assert = require("node:assert/strict");
const Bookmarks = require("../core/Bookmarks.js");
const Schema = require("../core/Schema.js");
test("named containers retain distinct same-URL bookmarks and refuse unsafe metadata", () => {
  const a = {
    title: "Fixture A",
    url: "https://example.com/",
    browser: "brave",
    container: "Fixture A",
  };
  const b = { ...a, title: "Fixture B", container: "Fixture B" };
  assert.equal(Schema.validateBookmarkInput(a).value.container, "Fixture A");
  assert.equal(Schema.validateBookmarkInput({ ...a, browser: "system" }).ok, false);
  assert.equal(Schema.validateBookmarkInput({ ...a, container: "" }).ok, false);
  const merged = Bookmarks.mergeBookmarks({
    externalBookmarks: [a, b, a, { ...a, browser: "system" }, { title: "Normal", url: a.url }],
  });
  assert.deepEqual(
    merged.map((x) => x.title),
    ["Fixture A", "Fixture B", "Normal"],
  );
});

const Ranker = require("../core/Ranker.js");
test("search preserves four same-URL container entries and exact aliases", () => {
  const fixtures = ["alpha", "beta", "gamma", "delta"].map((name) => ({
    title: `Example ${name}`,
    url: "https://example.com/",
    browser: "brave",
    container: `Container ${name}`,
    alias: `example-${name}`,
  }));
  const entries = Bookmarks.mergeBookmarks({ externalBookmarks: fixtures, deduplicateUrls: true });
  assert.equal(Ranker.rankBookmarks({ entries, query: "example" }).totalMatched, 4);
  for (const fixture of fixtures) {
    const found = Ranker.rankBookmarks({ entries, query: fixture.alias });
    assert.equal(found.items[0].container, fixture.container);
  }
});
