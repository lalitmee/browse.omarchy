#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

STORE_QML="$ROOT_DIR/services/BrowseStore.qml"
SYNC_QML="$ROOT_DIR/services/BrowserSync.qml"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# 1. File existence checks
test -f "$STORE_QML" || fail "services/BrowseStore.qml missing"
test -f "$SYNC_QML" || fail "services/BrowserSync.qml missing"

# 2. Static QML safety, import, path, and API surface checks
node - "$STORE_QML" "$SYNC_QML" <<'NODE'
const fs = require("node:fs");
const assert = require("node:assert/strict");

const [storePath, syncPath] = process.argv.slice(2);
const files = [
  { name: "services/BrowseStore.qml", path: storePath },
  { name: "services/BrowserSync.qml", path: syncPath },
];

function stripComments(source) {
  return source
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .split("\n")
    .map((line) => line.replace(/(^|\s)\/\/.*$/, ""))
    .join("\n");
}

for (const file of files) {
  const raw = fs.readFileSync(file.path, "utf8");
  assert.ok(raw.trim().length > 0, `${file.name} must not be empty`);

  const code = stripComments(raw);

  // Never invoke shell interpolation (sh -c / bash -c / zsh -c)
  assert.equal(
    /\b(?:ba|z)?sh\b[^;\n]*\s-[a-zA-Z]*c\b/.test(code),
    false,
    `${file.name} must not invoke sh -c / bash -c`
  );
  assert.equal(
    /["'](?:ba|z)?sh["']\s*,\s*["']-[a-zA-Z]*c["']/.test(code),
    false,
    `${file.name} must not pass -c to shell`
  );

  // Must resolve browse-helper.py via Qt.resolvedUrl("../bin/browse-helper.py")
  assert.ok(
    code.includes('Qt.resolvedUrl("../bin/browse-helper.py")'),
    `${file.name} must resolve ../bin/browse-helper.py via Qt.resolvedUrl`
  );
  assert.ok(
    code.includes('replace(/^file:\\/\\//, "")'),
    `${file.name} must convert resolved file:// URL to local path`
  );

  // Must import Quickshell and Quickshell.Io
  const imports = new Set([...code.matchAll(/^import\s+("[^"]+"|[\w.]+)/gm)].map((m) => m[1]));
  assert.ok(imports.has("QtQuick"), `${file.name} must import QtQuick`);
  assert.ok(imports.has("Quickshell"), `${file.name} must import Quickshell`);
  assert.ok(imports.has("Quickshell.Io"), `${file.name} must import Quickshell.Io`);

  // Must use FileView with watchChanges: true and onFileChanged reload
  assert.ok(/FileView\s*\{/.test(code), `${file.name} must use FileView`);
  assert.ok(/watchChanges:\s*true/.test(code), `${file.name} must set watchChanges: true on FileView`);
  assert.ok(/onFileChanged:[^\n]*reload\(\)/.test(code), `${file.name} must reload on FileView.onFileChanged`);

  // Must not instantiate bare Text without PlainText
  assert.equal(
    /\bText\s*\{/.test(code),
    false,
    `${file.name} should not render UI Text elements directly`
  );

  // Must not touch legacy ~/.config/browse/
  assert.equal(
    /\.config\/browse\b/.test(code),
    false,
    `${file.name} must never reference legacy ~/.config/browse`
  );
}

// BrowseStore specific contracts
const storeCode = stripComments(fs.readFileSync(storePath, "utf8"));
assert.ok(storeCode.includes('"../core/Schema.js"'), "BrowseStore.qml must import ../core/Schema.js");
assert.ok(storeCode.includes('"../core/Frecency.js"'), "BrowseStore.qml must import ../core/Frecency.js");
assert.ok(storeCode.includes('Qt.resolvedUrl("../defaults/bookmarks.json")'), "BrowseStore.qml must resolve ../defaults/bookmarks.json");
assert.ok(storeCode.includes("XDG_CONFIG_HOME"), "BrowseStore.qml must honor XDG_CONFIG_HOME");
assert.ok(storeCode.includes("XDG_STATE_HOME"), "BrowseStore.qml must honor XDG_STATE_HOME");
assert.ok(storeCode.includes("/omarchy/browse"), "BrowseStore.qml must store data under /omarchy/browse");

for (const prop of [
  "config",
  "globalBookmarks",
  "frecencyState",
  "needsOnboarding",
  "configError",
  "bookmarksError",
  "loaded",
]) {
  assert.ok(
    new RegExp(`\\bproperty\\s+[^\\n]*\\b${prop}\\b`).test(storeCode),
    `BrowseStore.qml missing property: ${prop}`
  );
}

for (const fn of [
  "reloadAll",
  "completeOnboarding",
  "skipOnboarding",
  "saveConfig",
  "upsertGlobalBookmark",
  "deleteGlobalBookmark",
  "recordLaunch",
  "openInEditor",
]) {
  assert.ok(
    new RegExp(`\\bfunction\\s+${fn}\\s*\\(`).test(storeCode),
    `BrowseStore.qml missing method: ${fn}()`
  );
}

// BrowserSync specific contracts
const syncCode = stripComments(fs.readFileSync(syncPath, "utf8"));
assert.ok(syncCode.includes('"../core/Schema.js"'), "BrowserSync.qml must import ../core/Schema.js");
assert.ok(syncCode.includes('"../core/Bookmarks.js"'), "BrowserSync.qml must import ../core/Bookmarks.js");
assert.ok(
  /flattenChromiumBookmarks\([^)]*Schema/.test(syncCode),
  "BrowserSync.qml must pass Schema dependency into Bookmarks.flattenChromiumBookmarks"
);

for (const prop of [
  "openers",
  "bookmarkSources",
  "browserBookmarks",
  "externalBookmarks",
  "syncing",
  "warnings",
]) {
  assert.ok(
    new RegExp(`\\bproperty\\s+[^\\n]*\\b${prop}\\b`).test(syncCode),
    `BrowserSync.qml missing property: ${prop}`
  );
}

for (const fn of ["discover", "refreshSync", "launchUrl"]) {
  assert.ok(
    new RegExp(`\\bfunction\\s+${fn}\\s*\\(`).test(syncCode),
    `BrowserSync.qml missing method: ${fn}()`
  );
}

console.log("Static QML contract and safety checks passed.");
NODE

# 3. Quickshell syntax + live behavioral verification (headless offscreen)
if ! command -v quickshell >/dev/null 2>&1; then
  if command -v qmllint >/dev/null 2>&1; then
    qmllint "$STORE_QML" "$SYNC_QML"
  fi
  echo "PASS: static QML checks passed (quickshell not installed for live test)"
  exit 0
fi

TMP_ROOT="$(mktemp -d)"
cleanup() {
  rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT

mkdir -p "$TMP_ROOT/runtime"
chmod 700 "$TMP_ROOT/runtime"

run_quickshell_harness() {
  local name="$1"
  local qml_file="$2"
  local sentinel="$3"
  local timeout_s="${4:-10}"
  local log_file="$TMP_ROOT/${name}.log"

  : > "$log_file"
  env -u WAYLAND_DISPLAY \
    QT_QPA_PLATFORM=offscreen \
    XDG_RUNTIME_DIR="$TMP_ROOT/runtime" \
    quickshell --no-duplicate -p "$qml_file" >"$log_file" 2>&1 &
  local qs_pid=$!

  local deadline=$(( $(date +%s) + timeout_s ))
  local status="timeout"
  while (( $(date +%s) < deadline )); do
    if grep -q "HARNESS_FAIL:" "$log_file" 2>/dev/null; then
      status="fail"
      break
    fi
    if grep -q "$sentinel" "$log_file" 2>/dev/null; then
      status="ok"
      break
    fi
    if ! kill -0 "$qs_pid" 2>/dev/null; then
      status="exited"
      break
    fi
    sleep 0.05
  done

  kill "$qs_pid" 2>/dev/null || true
  wait "$qs_pid" 2>/dev/null || true

  if [[ "$status" != "ok" ]]; then
    echo "=== Quickshell log ($name: $status) ===" >&2
    cat "$log_file" >&2
    echo "======================================" >&2
    fail "Quickshell harness '$name' failed ($status)"
  fi

  if grep -E "ERROR:|WARN qml:|ReferenceError|TypeError|SyntaxError" "$log_file" >/dev/null 2>&1; then
    echo "=== Unexpected QML errors/warnings ($name) ===" >&2
    cat "$log_file" >&2
    echo "=============================================" >&2
    fail "Quickshell harness '$name' emitted QML errors/warnings"
  fi
}

# --- Scenario 1: BrowseStore normal lifecycle ---
S1_DIR="$TMP_ROOT/s1"
mkdir -p "$S1_DIR/home" "$S1_DIR/xdg_config" "$S1_DIR/xdg_state" "$S1_DIR/bin"
S1_EDITOR_LOG="$S1_DIR/editor.log"
cat > "$S1_DIR/bin/omarchy-launch-editor" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_EDITOR_LOG"
EOF
chmod +x "$S1_DIR/bin/omarchy-launch-editor"

cat > "$S1_DIR/Harness.qml" <<EOF
import QtQuick
import Quickshell
import Quickshell.Io
import "file://$ROOT_DIR/services" as Services

Scope {
  id: root
  property int stage: 0
  property int ticks: 0

  Services.BrowseStore {
    id: store
  }

  function assert(cond, msg) {
    if (!cond) {
      console.log("HARNESS_FAIL: " + msg)
      failTimer.stop()
      pollTimer.stop()
    }
  }

  Timer {
    id: failTimer
    interval: 6000
    running: true
    onTriggered: console.log("HARNESS_FAIL: timeout at stage " + root.stage)
  }

  Timer {
    id: pollTimer
    interval: 40
    repeat: true
    running: true
    onTriggered: {
      root.ticks++
      if (root.stage === 0) {
        if (!store.loaded) return
        root.assert(store.needsOnboarding === true, "expected needsOnboarding === true initially")
        root.assert(store.configError === "", "unexpected configError: " + store.configError)
        root.assert(store.bookmarksError === "", "unexpected bookmarksError: " + store.bookmarksError)
        root.assert(store.globalBookmarks.length === 0, "expected empty globalBookmarks initially")
        root.assert(store.config.defaultBrowser === "system", "expected defaultBrowser === system")

        store.completeOnboarding({
          defaultBrowser: "brave",
          syncBrowsers: { brave: true, firefox: false },
          includeStarters: true
        })
        root.stage = 1
      } else if (root.stage === 1) {
        if (store.needsOnboarding !== false || store.globalBookmarks.length !== 30) return
        root.assert(store.config.defaultBrowser === "brave", "expected defaultBrowser === brave")
        root.assert(store.config.syncBrowsers.brave === true, "expected brave sync enabled")
        root.assert(store.config.syncBrowsers.firefox === false, "expected firefox sync disabled")

        var badRes = store.upsertGlobalBookmark(-1, { title: "", url: "javascript:alert(1)" })
        root.assert(badRes && badRes.ok === false, "invalid bookmark input must fail")
        root.assert(store.globalBookmarks.length === 30, "invalid upsert must not mutate globalBookmarks")

        var addRes = store.upsertGlobalBookmark(-1, {
          title: "Custom Entry",
          url: "https://example.com/?q={input}",
          alias: "ex",
          tags: ["test"]
        })
        root.assert(addRes && addRes.ok === true, "expected upsert add ok")
        root.assert(store.globalBookmarks.length === 31, "expected 31 bookmarks after add")
        root.assert(store.globalBookmarks[30].prompt === "Enter query\u2026", "expected default prompt")

        var editRes = store.upsertGlobalBookmark(30, {
          title: "Updated Entry",
          url: "https://example.org/",
          browser: "brave"
        })
        root.assert(editRes && editRes.ok === true, "expected upsert edit ok")
        root.assert(store.globalBookmarks[30].title === "Updated Entry", "expected updated title")

        var delRes = store.deleteGlobalBookmark(0)
        root.assert(delRes && delRes.ok === true, "expected delete ok")
        root.assert(store.globalBookmarks.length === 30, "expected 30 bookmarks after delete")
        root.assert(store.globalBookmarks[0].title === "Search YouTube", "expected first entry shifted")

        store.recordLaunch("https://example.org/")
        root.assert(
          store.frecencyState.frecency["https://example.org/"]
          && store.frecencyState.frecency["https://example.org/"].count === 1,
          "expected frecency count === 1"
        )

        var nextCfg = JSON.parse(JSON.stringify(store.config))
        nextCfg.syncBrowsers.vivaldi = true
        nextCfg.maxResults = 50
        store.saveConfig(nextCfg)
        root.assert(store.config.maxResults === 50, "expected maxResults === 50")

        store.openInEditor("bookmarks")
        store.openInEditor("config")
        root.stage = 2
      } else if (root.stage === 2) {
        // Wait for queued async write-json operations to flush to disk
        if (store.writing) return
        root.stage = 3
        console.log("S1_PASS")
      }
    }
  }
}
EOF

HOME="$S1_DIR/home" \
XDG_CONFIG_HOME="$S1_DIR/xdg_config" \
XDG_STATE_HOME="$S1_DIR/xdg_state" \
PATH="$S1_DIR/bin:$PATH" \
TEST_EDITOR_LOG="$S1_EDITOR_LOG" \
  run_quickshell_harness "store-lifecycle" "$S1_DIR/Harness.qml" "S1_PASS" 10

test -f "$S1_DIR/xdg_config/omarchy/browse/config.json" || fail "config.json not written"
test -f "$S1_DIR/xdg_config/omarchy/browse/bookmarks.json" || fail "bookmarks.json not written"
test -f "$S1_DIR/xdg_state/omarchy/browse/state.json" || fail "state.json not written"
test ! -e "$S1_DIR/home/.config/browse" || fail "legacy ~/.config/browse must not exist"

jq -e '.onboardingCompleted == true and .defaultBrowser == "brave" and .syncBrowsers.vivaldi == true and .maxResults == 50' \
  "$S1_DIR/xdg_config/omarchy/browse/config.json" >/dev/null || fail "persisted config.json mismatch"
jq -e '.version == 1 and (.bookmarks | length == 30) and .bookmarks[29].title == "Updated Entry"' \
  "$S1_DIR/xdg_config/omarchy/browse/bookmarks.json" >/dev/null || fail "persisted bookmarks.json mismatch"
jq -e '.version == 1 and .frecency["https://example.org/"].count == 1' \
  "$S1_DIR/xdg_state/omarchy/browse/state.json" >/dev/null || fail "persisted state.json mismatch"

grep -q "$S1_DIR/xdg_config/omarchy/browse/bookmarks.json" "$S1_EDITOR_LOG" || fail "openInEditor bookmarks did not invoke editor"
grep -q "$S1_DIR/xdg_config/omarchy/browse/config.json" "$S1_EDITOR_LOG" || fail "openInEditor config did not invoke editor"

# --- Scenario 2: Corrupt JSON protection + skipOnboarding seeding ---
S2_DIR="$TMP_ROOT/s2"
mkdir -p "$S2_DIR/home" "$S2_DIR/xdg_config/omarchy/browse" "$S2_DIR/xdg_state"
printf '%s' '{corrupt-config' > "$S2_DIR/xdg_config/omarchy/browse/config.json"
printf '%s' '{corrupt-bookmarks' > "$S2_DIR/xdg_config/omarchy/browse/bookmarks.json"

cat > "$S2_DIR/Harness.qml" <<EOF
import QtQuick
import Quickshell
import "file://$ROOT_DIR/services" as Services

Scope {
  id: root
  property bool checked: false

  Services.BrowseStore {
    id: store
  }

  function assert(cond, msg) {
    if (!cond) {
      console.log("HARNESS_FAIL: " + msg)
      failTimer.stop()
      pollTimer.stop()
    }
  }

  Timer {
    id: failTimer
    interval: 5000
    running: true
    onTriggered: console.log("HARNESS_FAIL: scenario 2 timeout")
  }

  Timer {
    id: pollTimer
    interval: 40
    repeat: true
    running: true
    onTriggered: {
      if (!store.loaded || root.checked) return
      root.checked = true
      root.assert(store.configError !== "", "corrupt config.json must set configError")
      root.assert(store.bookmarksError !== "", "corrupt bookmarks.json must set bookmarksError")
      root.assert(store.needsOnboarding === false, "corrupt config.json must not set needsOnboarding")

      var cfgSaved = store.saveConfig({ defaultBrowser: "brave", onboardingCompleted: true })
      root.assert(cfgSaved === false, "saveConfig must return false when configError is set")
      store.completeOnboarding({ defaultBrowser: "brave", syncBrowsers: {}, includeStarters: true })
      store.skipOnboarding()

      var upsertRes = store.upsertGlobalBookmark(-1, { title: "Bad", url: "https://example.com/" })
      root.assert(upsertRes && upsertRes.ok === false, "upsertGlobalBookmark must refuse overwrite on bookmarksError")
      var delRes = store.deleteGlobalBookmark(0)
      root.assert(delRes && delRes.ok === false, "deleteGlobalBookmark must refuse overwrite on bookmarksError")

      console.log("S2_PASS")
    }
  }
}
EOF

HOME="$S2_DIR/home" \
XDG_CONFIG_HOME="$S2_DIR/xdg_config" \
XDG_STATE_HOME="$S2_DIR/xdg_state" \
  run_quickshell_harness "corrupt-json-guard" "$S2_DIR/Harness.qml" "S2_PASS" 8

[[ "$(cat "$S2_DIR/xdg_config/omarchy/browse/config.json")" == "{corrupt-config" ]] || fail "corrupt config.json was overwritten"
[[ "$(cat "$S2_DIR/xdg_config/omarchy/browse/bookmarks.json")" == "{corrupt-bookmarks" ]] || fail "corrupt bookmarks.json was overwritten"

# Scenario 2b: skipOnboarding seeds defaults/bookmarks.json when missing
S2B_DIR="$TMP_ROOT/s2b"
mkdir -p "$S2B_DIR/home" "$S2B_DIR/xdg_config" "$S2B_DIR/xdg_state"
cat > "$S2B_DIR/Harness.qml" <<EOF
import QtQuick
import Quickshell
import "file://$ROOT_DIR/services" as Services

Scope {
  id: root
  property int stage: 0

  Services.BrowseStore {
    id: store
  }

  Timer {
    id: failTimer
    interval: 5000
    running: true
    onTriggered: console.log("HARNESS_FAIL: scenario 2b timeout at stage " + root.stage)
  }

  Timer {
    id: pollTimer
    interval: 40
    repeat: true
    running: true
    onTriggered: {
      if (root.stage === 0) {
        if (!store.loaded) return
        store.skipOnboarding()
        root.stage = 1
      } else if (root.stage === 1) {
        if (store.writing) return
        if (store.needsOnboarding !== false) return
        console.log("S2B_PASS")
        pollTimer.stop()
      }
    }
  }
}
EOF

HOME="$S2B_DIR/home" \
XDG_CONFIG_HOME="$S2B_DIR/xdg_config" \
XDG_STATE_HOME="$S2B_DIR/xdg_state" \
  run_quickshell_harness "skip-onboarding-seed" "$S2B_DIR/Harness.qml" "S2B_PASS" 8

jq -e '.onboardingCompleted == true and .defaultBrowser == "system" and (.syncBrowsers | to_entries | all(.value == false))' \
  "$S2B_DIR/xdg_config/omarchy/browse/config.json" >/dev/null || fail "skipOnboarding config.json mismatch"
jq -e '.version == 1 and (.bookmarks | length == 30)' \
  "$S2B_DIR/xdg_config/omarchy/browse/bookmarks.json" >/dev/null || fail "skipOnboarding did not seed 30 starter bookmarks"

# Scenario 2c: includeStarters: false leaves bookmarks.json absent; existing bookmarks.json is never overwritten; reloadAll picks up disk edits
S2C_DIR="$TMP_ROOT/s2c"
mkdir -p "$S2C_DIR/home" "$S2C_DIR/xdg_config/omarchy/browse" "$S2C_DIR/xdg_state/omarchy/browse"
printf '%s' '{corrupt-state' > "$S2C_DIR/xdg_state/omarchy/browse/state.json"

cat > "$S2C_DIR/Harness.qml" <<EOF
import QtQuick
import Quickshell
import Quickshell.Io
import "file://$ROOT_DIR/services" as Services

Scope {
  id: root
  property int stage: 0

  Services.BrowseStore {
    id: store
  }

  function assert(cond, msg) {
    if (!cond) {
      console.log("HARNESS_FAIL: " + msg)
      failTimer.stop()
      pollTimer.stop()
    }
  }

  Timer {
    id: failTimer
    interval: 6000
    running: true
    onTriggered: console.log("HARNESS_FAIL: scenario 2c timeout at stage " + root.stage)
  }

  Process {
    id: extEdit
    running: false
    onExited: function(code) {
      root.assert(code === 0, "external bookmarks seed process failed")
      store.reloadAll()
      root.stage = 2
    }
  }

  Timer {
    id: pollTimer
    interval: 40
    repeat: true
    running: true
    onTriggered: {
      if (root.stage === 0) {
        if (!store.loaded) return
        root.assert(store.stateError !== "", "corrupt state.json must set stateError")
        root.assert(store.recordLaunch("https://omarchy.org/") === false, "recordLaunch must refuse overwrite on stateError")

        store.completeOnboarding({
          defaultBrowser: "system",
          syncBrowsers: {},
          includeStarters: false
        })
        root.stage = 1
      } else if (root.stage === 1) {
        if (store.writing) return
        root.assert(store._bookmarksMissing === true, "includeStarters:false must not create bookmarks.json")
        extEdit.command = [
          "python3", "$ROOT_DIR/bin/browse-helper.py", "cli-add",
          "--title", "Preexisting", "--url", "https://omarchy.org/news/",
          "--config-dir", "$S2C_DIR/xdg_config/omarchy/browse"
        ]
        extEdit.running = true
        root.stage = 15
      } else if (root.stage === 2) {
        if (store.globalBookmarks.length !== 1) return
        root.assert(store.globalBookmarks[0].title === "Preexisting", "reloadAll must load externally added bookmark")
        store.skipOnboarding()
        root.stage = 3
      } else if (root.stage === 3) {
        if (store.writing) return
        root.assert(store.globalBookmarks.length === 1, "skipOnboarding must not overwrite existing bookmarks.json")
        console.log("S2C_PASS")
        pollTimer.stop()
      }
    }
  }
}
EOF

HOME="$S2C_DIR/home" \
XDG_CONFIG_HOME="$S2C_DIR/xdg_config" \
XDG_STATE_HOME="$S2C_DIR/xdg_state" \
  run_quickshell_harness "no-starters-and-reloadAll" "$S2C_DIR/Harness.qml" "S2C_PASS" 10

[[ "$(cat "$S2C_DIR/xdg_state/omarchy/browse/state.json")" == "{corrupt-state" ]] || fail "corrupt state.json was overwritten"
jq -e '.bookmarks | length == 1 and .[0].title == "Preexisting"' \
  "$S2C_DIR/xdg_config/omarchy/browse/bookmarks.json" >/dev/null || fail "existing bookmarks.json overwritten by skipOnboarding"

# --- Scenario 3: BrowserSync discovery, Chromium FileView, SQLite/external sync, launchUrl ---
S3_DIR="$TMP_ROOT/s3"
mkdir -p \
  "$S3_DIR/home/.mozilla/firefox/test.default-release" \
  "$S3_DIR/xdg_config/BraveSoftware/Brave-Browser/Default" \
  "$S3_DIR/xdg_data/applications" \
  "$S3_DIR/bin"

cat > "$S3_DIR/bin/brave" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$S3_DIR/bin/brave"

cat > "$S3_DIR/bin/uwsm-app" <<'EOF'
#!/usr/bin/env bash
printf 'UWSM:%s\n' "$*" >> "$TEST_LAUNCH_LOG"
EOF
chmod +x "$S3_DIR/bin/uwsm-app"

cat > "$S3_DIR/bin/omarchy-launch-browser" <<'EOF'
#!/usr/bin/env bash
printf 'SYS:%s\n' "$*" >> "$TEST_LAUNCH_LOG"
EOF
chmod +x "$S3_DIR/bin/omarchy-launch-browser"

cat > "$S3_DIR/xdg_data/applications/brave-browser.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Brave
Exec=brave %U
Categories=Network;WebBrowser;
EOF

cat > "$S3_DIR/xdg_config/BraveSoftware/Brave-Browser/Default/Bookmarks" <<'EOF'
{
  "roots": {
    "bookmark_bar": {
      "type": "folder",
      "children": [
        {
          "type": "folder",
          "name": "Dev",
          "children": [
            {
              "type": "folder",
              "name": "Wayland",
              "children": [
                { "type": "url", "name": "Hyprland Wiki", "url": "https://wiki.hyprland.org/" }
              ]
            }
          ]
        },
        { "type": "url", "name": "XSS", "url": "javascript:alert(1)" }
      ]
    },
    "other": { "type": "folder", "children": [] },
    "synced": { "type": "folder", "children": [] }
  }
}
EOF

python3 - "$S3_DIR/home/.mozilla/firefox/test.default-release/places.sqlite" <<'PY'
import sqlite3, sys
conn = sqlite3.connect(sys.argv[1])
conn.execute("CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT, title TEXT)")
conn.execute("CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, guid TEXT)")
conn.execute("INSERT INTO moz_places VALUES (1, 'https://omarchy.org/manual/', 'Omarchy Manual')")
conn.execute("INSERT INTO moz_bookmarks VALUES (1, 2, NULL, 0, 0, '', 'root________')")
conn.execute("INSERT INTO moz_bookmarks VALUES (2, 2, NULL, 1, 0, 'menu', 'menu________')")
conn.execute("INSERT INTO moz_bookmarks VALUES (3, 1, 1, 2, 0, 'Omarchy Manual', 'bm1_________')")
conn.commit()
conn.close()
PY

cat > "$S3_DIR/work.yaml" <<'EOF'
Dev:
  Search Crates: https://crates.io/search?q=%s
EOF

cat > "$S3_DIR/Harness.qml" <<EOF
import QtQuick
import Quickshell
import Quickshell.Io
import "file://$ROOT_DIR/services" as Services

Scope {
  id: root
  property int stage: 0

  Services.BrowserSync {
    id: sync
    config: ({
      version: 1,
      onboardingCompleted: true,
      defaultBrowser: "brave",
      syncBrowsers: {
        brave: true,
        firefox: true,
        vivaldi: false,
        "google-chrome": false,
        chromium: false,
        zen: false
      },
      deduplicateUrls: true,
      externalBookmarkFiles: ["$S3_DIR/work.yaml"],
      maxResults: 100
    })
  }

  Component.onCompleted: sync.discover()

  function assert(cond, msg) {
    if (!cond) {
      console.log("HARNESS_FAIL: " + msg)
      failTimer.stop()
      pollTimer.stop()
    }
  }

  Timer {
    id: failTimer
    interval: 9000
    running: true
    onTriggered: console.log("HARNESS_FAIL: scenario 3 timeout at stage " + root.stage)
  }

  Process {
    id: updateBraveProc
    running: false
    onExited: function(code) {
      root.assert(code === 0, "updateBraveProc failed")
      sync.refreshSync()
      root.stage = 2
    }
  }

  Process {
    id: corruptBraveProc
    running: false
    onExited: function(code) {
      root.assert(code === 0, "corruptBraveProc failed")
      sync.refreshSync()
      root.stage = 4
    }
  }

  Timer {
    id: pollTimer
    interval: 50
    repeat: true
    running: true
    onTriggered: {
      if (root.stage === 0) {
        if (sync.syncing) return
        if (sync.openers.length < 2 || sync.bookmarkSources.length < 6) return
        if (sync.browserBookmarks.length < 2 || sync.externalBookmarks.length < 1) return

        root.assert(sync.openers[0].id === "system", "first opener must be system")
        var hasBraveOpener = sync.openers.some(function(o) { return o.id === "brave" })
        root.assert(hasBraveOpener, "expected brave opener")

        var urls = sync.browserBookmarks.map(function(b) { return b.url })
        root.assert(urls.indexOf("https://wiki.hyprland.org/") !== -1, "expected Brave bookmark")
        root.assert(urls.indexOf("https://omarchy.org/manual/") !== -1, "expected Firefox SQLite bookmark")
        root.assert(urls.indexOf("javascript:alert(1)") === -1, "disallowed javascript: URL must be filtered")

        var hypr = sync.browserBookmarks.filter(function(b) { return b.url === "https://wiki.hyprland.org/" })[0]
        root.assert(hypr.folder === "Dev / Wayland", "expected nested folder breadcrumb")

        root.assert(sync.externalBookmarks[0].url === "https://crates.io/search?q=%s", "expected external yaml bookmark")

        var blockedLaunch = sync.launchUrl("javascript:alert(1)", "system", false)
        root.assert(blockedLaunch === false, "launchUrl must block javascript: URL")

        var okBrave = sync.launchUrl("https://omarchy.org/", "brave", true)
        root.assert(okBrave === true, "launchUrl must allow https:// URL for brave")
        var okDefault = sync.launchUrl("https://omarchy.org/news/", "default", false)
        root.assert(okDefault === true, "launchUrl must resolve default browser from config")
        var okSystem = sync.launchUrl("https://omarchy.org/discord", "system", false)
        root.assert(okSystem === true, "launchUrl must allow https:// URL for system")

        // Mutate Brave Bookmarks JSON on disk and verify refreshSync reloads Chromium FileView
        updateBraveProc.command = [
          "python3", "-c",
          "import json, os, sys; p=sys.argv[1]; d={'roots':{'bookmark_bar':{'type':'folder','children':[{'type':'url','name':'Updated Brave','url':'https://archlinux.org/'}]},'other':{'type':'folder','children':[]},'synced':{'type':'folder','children':[]}}}; t=p+'.tmp'; open(t,'w').write(json.dumps(d)); os.replace(t,p)",
          "$S3_DIR/xdg_config/BraveSoftware/Brave-Browser/Default/Bookmarks"
        ]
        updateBraveProc.running = true
        root.stage = 1
      } else if (root.stage === 2) {
        if (sync.syncing) return
        var urls2 = sync.browserBookmarks.map(function(b) { return b.url })
        if (urls2.indexOf("https://archlinux.org/") === -1) return

        // Corrupt Brave Bookmarks JSON -> must emit warning without crashing Firefox sync
        corruptBraveProc.command = [
          "python3", "-c",
          "import os, sys; p=sys.argv[1]; t=p+'.tmp'; open(t,'w').write('{corrupt'); os.replace(t,p)",
          "$S3_DIR/xdg_config/BraveSoftware/Brave-Browser/Default/Bookmarks"
        ]
        corruptBraveProc.running = true
        root.stage = 3
      } else if (root.stage === 4) {
        if (sync.syncing) return
        if (sync.warnings.length === 0) return
        // Disable all browsers in config -> browserBookmarks must clear immediately
        sync.config = {
          version: 1,
          onboardingCompleted: true,
          defaultBrowser: "brave",
          syncBrowsers: {
            brave: false,
            firefox: false,
            vivaldi: false,
            "google-chrome": false,
            chromium: false,
            zen: false
          },
          deduplicateUrls: true,
          externalBookmarkFiles: ["$S3_DIR/work.yaml"],
          maxResults: 100
        }
        root.stage = 5
      } else if (root.stage === 5) {
        if (sync.syncing) return
        root.assert(sync.browserBookmarks.length === 0, "disabling all browsers must clear browserBookmarks")
        console.log("S3_PASS")
        pollTimer.stop()
      }
    }
  }
}
EOF

HOME="$S3_DIR/home" \
XDG_CONFIG_HOME="$S3_DIR/xdg_config" \
XDG_DATA_HOME="$S3_DIR/xdg_data" \
XDG_DATA_DIRS="" \
PATH="$S3_DIR/bin:$PATH" \
TEST_LAUNCH_LOG="$S3_DIR/launch.log" \
  run_quickshell_harness "browser-sync" "$S3_DIR/Harness.qml" "S3_PASS" 12

# Wait briefly for detached launch helper to write log
for _ in $(seq 1 40); do
  if [[ -f "$S3_DIR/launch.log" ]] \
    && grep -q "UWSM:-- brave --incognito https://omarchy.org/" "$S3_DIR/launch.log" \
    && grep -q "UWSM:-- brave https://omarchy.org/news/" "$S3_DIR/launch.log" \
    && grep -q "SYS:https://omarchy.org/discord" "$S3_DIR/launch.log"; then
    break
  fi
  sleep 0.05
done

test -f "$S3_DIR/launch.log" || fail "launch.log not created for valid launchUrl"
grep -q "UWSM:-- brave --incognito https://omarchy.org/" "$S3_DIR/launch.log" || fail "brave private launch log mismatch: $(cat "$S3_DIR/launch.log")"
grep -q "UWSM:-- brave https://omarchy.org/news/" "$S3_DIR/launch.log" || fail "default->brave launch log mismatch: $(cat "$S3_DIR/launch.log")"
grep -q "SYS:https://omarchy.org/discord" "$S3_DIR/launch.log" || fail "system launch log mismatch: $(cat "$S3_DIR/launch.log")"
if grep -q "javascript:" "$S3_DIR/launch.log"; then
  fail "javascript: URL must never be launched"
fi

echo "PASS: QML services syntax, safety, and live Quickshell tests passed"
