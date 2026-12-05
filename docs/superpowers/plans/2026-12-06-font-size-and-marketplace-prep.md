# Font Size Setting & Omarchy Plugin Marketplace Prep Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a preset-based `fontSize` setting (`compact`, `standard`, `large`, `xlarge`) across `browse.omarchy` and prepare the repository with live feature screenshots and documentation for `omacom/omarchy-plugin-marketplace`.

**Architecture:** `core/Schema.js` normalizes `config.fontSize` alongside `config.windowSize`. `LauncherWindow.qml` derives `fontScale` and `fontTokens` (`caption`, `body`, `subtitle`, `title`) from `Style.font.*` and passes them to all child views (`ResultRow`, `ActionPanel`, `ConfirmBar`, `QuicklinkForm`, `SettingsView`, `OnboardingView`), scaling fixed row/input heights when `fontScale > 1` so larger text never clips. Finally, we sync the plugin to `~/.config/omarchy/plugins/lalitmee.browse`, capture live Wayland screenshots via `omarchy-shell` + `grim`, and update `README.md`.

**Tech Stack:** QML (Quickshell / Omarchy 4.0 `qs.Commons`), JavaScript (`core/Schema.js`, Node `node:test`), Bash (`tests/run_all.sh`, `qmllint`), Hyprland/Wayland (`omarchy-shell`, `grim`, `hyprctl`).

**Spec:** `docs/superpowers/specs/2026-12-06-font-size-and-marketplace-prep-design.md`

## Global Constraints

- `config.fontSize` must be one of `"compact" | "standard" | "large" | "xlarge"`, defaulting to `"standard"`.
- Multipliers: `"compact"` = `0.9`, `"standard"` = `1.0`, `"large"` = `1.15`, `"xlarge"` = `1.3`; minimum computed pixel size is `8` (`Math.max(8, Math.round(Style.font.<token> * fontScale))`).
- `"standard"` (`1.0x`) must remain pixel-identical to the current UI.
- All `ui/*.qml` files must continue to pass `tests/ui_guards.test.js` (`PlainText` / `Text.PlainText`, `Style.duration()`, qualified `Commons.*`) and `qmllint` via `bash tests/run_all.sh`.
- Never commit or push without explicit user approval.

## Review Focus

- **Invalid/legacy `config.fontSize` values** (missing key, `null`, number, `"huge"`, uppercase `"LARGE "`): `Schema.normalizeConfig` must trim/lowercase strings and fall back to `"standard"`.
- **Sub-8px font collapse on small system font base**: `Math.max(8, ...)` prevents unreadable tiny text if Omarchy's global `Style.font.caption` is small and `compact` (`0.9x`) is chosen.
- **Text clipping at `large` / `xlarge` (`1.15x` / `1.3x`)**: Fixed-height containers (`ResultRow` `48`, `ActionPanel` row `34`, `QuicklinkForm` inputs `34`, `SettingsView` pills `28`, `LauncherWindow` header `54`) must scale by `Math.max(1, fontScale)` or `Math.max(Style.space(...), implicitHeight + ...)` so text and pills do not clip.
- **Keyboard navigation in `SettingsView`**: `fontSizeGroup` must be included in `_focusOrder()` and Left/Right arrow stepping (`stepFontSize`) must cycle cleanly just like `windowSizeGroup`.
- **`omarchy plugin validate` and `README.md` image paths**: Root `preview.png` and `assets/screenshot-*.png` must exist, be non-empty PNGs, and `omarchy plugin validate` must exit `0`.

---

### Task 1: Schema & i18n for `fontSize`

**Files:**
- Modify: `core/Schema.js`
- Modify: `i18n/en.json`
- Test: `tests/schema_frecency.test.js`

**Interfaces:**
- Produces: `Schema.normalizeConfig(raw).fontSize` returning `"compact" | "standard" | "large" | "xlarge"` (default `"standard"`), and `i18n/en.json` key `"settings.fontSize"`.

- [ ] **Step 1: Write the failing test in `tests/schema_frecency.test.js`**

Add assertions inside `test("Schema.normalizeConfig supplies Spec 5.5 defaults and preserves valid overrides", ...)` after line 116:
```javascript
  assert.equal(invalid.fontSize, "standard");
  const fontSized = Schema.normalizeConfig({ fontSize: " LARGE " });
  assert.equal(fontSized.fontSize, "large");
  assert.equal(Schema.normalizeConfig({ fontSize: "xlarge" }).fontSize, "xlarge");
  assert.equal(Schema.normalizeConfig({ fontSize: "compact" }).fontSize, "compact");
  assert.equal(Schema.normalizeConfig({ fontSize: "tiny" }).fontSize, "standard");
  assert.equal(Schema.normalizeConfig({ fontSize: 14 }).fontSize, "standard");
```

- [ ] **Step 2: Run test to verify it fails**

Run: `node --test /home/lalitmee/Projects/Personal/Github/browse.omarchy/tests/schema_frecency.test.js`
Expected: FAIL (`invalid.fontSize` is `undefined`, expected `"standard"`).

- [ ] **Step 3: Implement `FONT_SIZES` and `fontSize` normalization in `core/Schema.js` and add key to `i18n/en.json`**

In `core/Schema.js`:
- Add `var FONT_SIZES = ["compact", "standard", "large", "xlarge"];` next to `WINDOW_SIZES`.
- In `normalizeConfig(raw)`: normalize `src.fontSize` with `trim().toLowerCase()`, checking `FONT_SIZES.indexOf(rawFontSize) !== -1`, defaulting to `"standard"`, and include `fontSize: fontSize` in the returned object.
In `i18n/en.json`:
- Add `"settings.fontSize": "Font Size"` right after `"settings.windowSize"`.

- [ ] **Step 4: Run test to verify it passes**

Run: `node --test /home/lalitmee/Projects/Personal/Github/browse.omarchy/tests/schema_frecency.test.js`
Expected: PASS

---

### Task 2: `LauncherWindow` `fontScale`/`fontTokens` & `SettingsView` Font Size Selector

**Files:**
- Modify: `ui/LauncherWindow.qml`
- Modify: `ui/SettingsView.qml`
- Test: `tests/ui_guards.test.js`

**Interfaces:**
- Consumes: `currentConfig.fontSize` from Task 1.
- Produces on `LauncherWindow`:
  - `readonly property string fontSizeSetting`
  - `readonly property real fontScale` (`0.9 | 1.0 | 1.15 | 1.3`)
  - `readonly property var fontTokens` (`{ caption, body, subtitle, title }`)
- Produces on `SettingsView`:
  - `property var fontTokens` and `property real fontScale`
  - `fontSizeOptions`, `setFontSize(sizeId)`, `stepFontSize(delta)`, and `fontSizeGroup` in `_focusOrder()`.

- [ ] **Step 1: Add UI guard test in `tests/ui_guards.test.js`**

Add a test asserting:
- `ui/LauncherWindow.qml` defines `fontSizeSetting`, `fontScale`, and `fontTokens`.
- `ui/SettingsView.qml` defines `fontSizeOptions`, `setFontSize`, `stepFontSize`, and `fontSizeGroup`.
- Every `ui/*.qml` file (other than `PlainText.qml`) that uses `font.pixelSize:` references `fontTokens.` rather than hardcoded `Style.font.` (except as fallback default in `property var fontTokens`).

- [ ] **Step 2: Run UI guard test to verify it fails**

Run: `node --test /home/lalitmee/Projects/Personal/Github/browse.omarchy/tests/ui_guards.test.js`
Expected: FAIL (`LauncherWindow.qml` missing `fontSizeSetting` / `fontTokens`, `SettingsView.qml` missing `fontSizeGroup`).

- [ ] **Step 3: Implement `fontScale` / `fontTokens` in `ui/LauncherWindow.qml` and `fontSizeGroup` in `ui/SettingsView.qml`**

In `ui/LauncherWindow.qml`:
- Add `fontSizeSetting`, `fontScale`, and `fontTokens` right after `cardHeight` (around line 160).
- Replace all `Style.font.{caption,body,subtitle,title}` in `LauncherWindow.qml` with `window.fontTokens.{caption,body,subtitle,title}`.
- Scale fixed heights in `LauncherWindow.qml` when `fontScale > 1` (header `Style.space(Math.round(54 * Math.max(1, window.fontScale)))`, footer `Style.space(Math.round(36 * Math.max(1, window.fontScale)))` or existing `Math.max` equivalents).
- Pass `fontTokens: window.fontTokens` and `fontScale: window.fontScale` to `ResultRow` (both main list and `promptResultRow`), `ConfirmBar`, `ActionPanel`, `QuicklinkForm`, `OnboardingView`, and `SettingsView`.

In `ui/SettingsView.qml`:
- Add `property var fontTokens: ({ caption: Style.font.caption, body: Style.font.body, subtitle: Style.font.subtitle, title: Style.font.title })` and `property real fontScale: 1.0`.
- Add `fontSizeOptions` (`compact` -> `"Compact (0.9×)"`, `standard` -> `"Standard (1.0×)"`, `large` -> `"Large (1.15×)"`, `xlarge` -> `"Extra Large (1.3×)"`), `setFontSize(sizeId)`, and `stepFontSize(delta)`.
- Insert `fontSizeGroup` into `_focusOrder()` after `windowSizeGroup`, handle Left/Right keys for `fontSizeGroup.activeFocus` in `Keys.onPressed`, and add the `Font Size` pill `Flow` section right after `Window Size`.
- Replace `Style.font.{caption,body,subtitle,title}` in `SettingsView.qml` with `view.fontTokens.*` and scale pill/row heights with `Math.max(1, view.fontScale)` where fixed.

- [ ] **Step 4: Run `tests/ui_guards.test.js` (checking `LauncherWindow` & `SettingsView`)**

Run: `node --test /home/lalitmee/Projects/Personal/Github/browse.omarchy/tests/ui_guards.test.js`
Expected: Still fails ONLY on the remaining 5 UI files (`ResultRow`, `ActionPanel`, `ConfirmBar`, `QuicklinkForm`, `OnboardingView`) if they still use `Style.font.*` directly, or passes once Task 3 updates them.

---

### Task 3: Scale Remaining UI Components (`ResultRow`, `ActionPanel`, `ConfirmBar`, `QuicklinkForm`, `OnboardingView`)

**Files:**
- Modify: `ui/ResultRow.qml`
- Modify: `ui/ActionPanel.qml`
- Modify: `ui/ConfirmBar.qml`
- Modify: `ui/QuicklinkForm.qml`
- Modify: `ui/OnboardingView.qml`

**Interfaces:**
- Consumes: `fontTokens: { caption, body, subtitle, title }` and `fontScale: real` passed from `LauncherWindow.qml`.

- [ ] **Step 1: Add `fontTokens` and `fontScale` properties to all 5 components**

In each of `ResultRow.qml`, `ActionPanel.qml`, `ConfirmBar.qml`, `QuicklinkForm.qml`, `OnboardingView.qml`:
- Declare:
  ```qml
  property var fontTokens: ({
    caption: Style.font.caption,
    body: Style.font.body,
    subtitle: Style.font.subtitle,
    title: Style.font.title
  })
  property real fontScale: 1.0
  ```
- Replace every `font.pixelSize: Style.font.<token>` with `font.pixelSize: <rootId>.fontTokens.<token>`.
- Scale fixed row/input heights with `Math.max(1, <rootId>.fontScale)` (e.g., `ResultRow` row height `Style.space(Math.round(48 * Math.max(1, row.fontScale)))`, `ActionPanel` item height `Style.space(Math.round(34 * Math.max(1, panel.fontScale)))`, `QuicklinkForm` input height `Style.space(Math.round(34 * Math.max(1, form.fontScale)))`, `OnboardingView` rows where fixed).

- [ ] **Step 2: Run full test suite (`bash tests/run_all.sh`)**

Run: `bash /home/lalitmee/Projects/Personal/Github/browse.omarchy/tests/run_all.sh`
Expected: `ALL_TESTS_PASSED` (all 6 stages including `ui_guards.test.js`, `qml_services_check.sh`, and `qmllint`).

---

### Task 4: Live Plugin Sync, Marketplace Screenshots, & README/Validation

**Files:**
- Create: `preview.png`
- Create: `assets/screenshot-search.png`
- Create: `assets/screenshot-prompt.png`
- Create: `assets/screenshot-form.png`
- Create: `assets/screenshot-tabs.png`
- Create: `assets/screenshot-settings.png`
- Modify: `README.md`

- [ ] **Step 1: Sync updated plugin to `~/.config/omarchy/plugins/lalitmee.browse` and reload `omarchy-shell`**

Sync the repo files (excluding `.git`, `tests`, `docs`) to `~/.config/omarchy/plugins/lalitmee.browse` and restart/reload `omarchy-shell` so the live overlay runs the updated code.

- [ ] **Step 2: Capture live screenshots of all features using `omarchy-shell` + `grim`**

Query the `omarchy-menu` layer geometry via `hyprctl layers -j` (or active output + centered card bounds), summon each view, and capture:
1. `assets/screenshot-search.png` + `preview.png` — Main search view with bookmarks & aliases
2. `assets/screenshot-prompt.png` — Inline `{input}` parameterized search prompt
3. `assets/screenshot-form.png` — `QuicklinkForm` (new/edit bookmark)
4. `assets/screenshot-tabs.png` — Browser Tabs mode (`browse tabs`)
5. `assets/screenshot-settings.png` — Settings view showing `Window Size` and `Font Size`
Hide the overlay when done.

- [ ] **Step 3: Update `README.md`**

- Add a **Screenshots** section showcasing the 5 feature screenshots with concise captions.
- Document `"fontSize": "standard"` in the `config.json` example and note the `compact` / `standard` / `large` / `xlarge` presets.

- [ ] **Step 4: Run final validation**

Run:
- `bash /home/lalitmee/Projects/Personal/Github/browse.omarchy/tests/run_all.sh` -> Expected: `ALL_TESTS_PASSED`
- `omarchy plugin validate /home/lalitmee/Projects/Personal/Github/browse.omarchy` -> Expected: exit code `0`
