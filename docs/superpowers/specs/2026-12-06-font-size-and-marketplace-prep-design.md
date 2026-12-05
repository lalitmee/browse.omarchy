# Font Size Setting & Omarchy Plugin Marketplace Prep

**Date:** 2026-12-06
**Status:** Draft (awaiting approval)

## Intent & Why

1. **Font Size Setting (`config.fontSize`):** Allow users to scale text inside `browse.omarchy` independently of Omarchy's global `[font] base-size` setting, matching the existing `windowSize` preset pattern.
2. **Omarchy Plugin Marketplace Prep:** Prepare `browse.omarchy` for submission to `omacom/omarchy-plugin-marketplace` with a root `preview.png` and feature screenshots in `assets/` documented in `README.md`.

## Goals & Non-Goals

- **Goals:**
  - Add `fontSize` (`"compact" | "standard" | "large" | "xlarge"`, default `"standard"`) to `Schema.normalizeConfig` and `SettingsView`.
  - Scale all UI text (`caption`, `body`, `subtitle`, `title`) via `fontScale` multipliers (`0.9`, `1.0`, `1.15`, `1.3`) while keeping `"standard"` (`1.0x`) pixel-identical to the current UI.
  - Scale key fixed-height rows/inputs proportionally when `fontScale > 1` so larger text does not clip.
  - Capture real Wayland/Hyprland screenshots of all major features (`Search`, `{input}` prompt, `Action Panel` / `Quicklink Form`, `Browser Tabs`, `Settings`) plus a root `preview.png`, and document them in `README.md`.
- **Non-Goals:**
  - Numeric pixel/percentage sliders or per-token font overrides.
  - Submitting the GitHub issue/PR to `omacom/omarchy-plugin-marketplace` automatically (we prepare the repo assets and verify `omarchy plugin validate`).

## Approaches Considered

- **Approach A (Chosen): `LauncherWindow` `fontScale` & `fontTokens` passed to child views**
  - `LauncherWindow` computes `fontScale` and `fontTokens` (`caption`, `body`, `subtitle`, `title`) from `currentConfig.fontSize` and passes them to `ResultRow`, `ActionPanel`, `ConfirmBar`, `QuicklinkForm`, `SettingsView`, and `OnboardingView`.
  - *Why:* Matches the existing `currentConfig`/`tr` prop-passing pattern, avoids adding a `qmldir` singleton that `omarchy-shell` might resolve differently, and keeps `qmllint` clean.
- **Approach B (Rejected): `pragma Singleton` `Theme.qml` + `qmldir` in `ui/`**
  - *Why not:* `ui/` currently has no `qmldir`, and plugin-local singletons add unnecessary import-path risk inside `omarchy-shell`.

## Design Summary

1. **Schema & i18n:**
   - `core/Schema.js`: Add `FONT_SIZES = ["compact", "standard", "large", "xlarge"]` (default `"standard"`), normalize `src.fontSize` in `normalizeConfig`.
   - `i18n/en.json`: Add `"settings.fontSize": "Font Size"` and option labels.
2. **UI Scaling (`ui/*.qml`):**
   - `LauncherWindow.qml`: Derive `fontSizeSetting`, `fontScale` (`0.9` / `1.0` / `1.15` / `1.3`), and `fontTokens` (`caption`, `body`, `subtitle`, `title` = `Math.max(8, Math.round(Style.font.<token> * fontScale))`).
   - Pass `fontTokens` and `fontScale` to `ResultRow`, `ActionPanel`, `ConfirmBar`, `QuicklinkForm`, `SettingsView`, and `OnboardingView`.
   - Use `Math.max(1, fontScale)` (or `Math.max(Style.space(...), implicitHeight + ...)`) on fixed-height rows/inputs (`ResultRow`, `ActionPanel`, `QuicklinkForm`, `LauncherWindow` header) so `"standard"` is unchanged and larger presets don't clip.
3. **Marketplace Prep & Screenshots:**
   - Sync updated plugin to `~/.config/omarchy/plugins/lalitmee.browse`, reload `omarchy-shell`, summon each view, and capture cropped screenshots via `grim` into `preview.png` and `assets/screenshot-*.png`.
   - Update `README.md` with a **Screenshots** section and `fontSize` in the `config.json` reference.
   - Verify with `bash tests/run_all.sh` and `omarchy plugin validate`.
